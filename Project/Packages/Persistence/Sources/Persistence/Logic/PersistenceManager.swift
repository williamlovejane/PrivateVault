//
//  AppPersistenceManager.swift
//  PrivateVault
//
//  Created by Emilio Peláez on 20/2/21.
//

import Combine
import CoreData

/// Progress of the one-time pass that fingerprints items imported before the
/// `contentHash` column existed.
public struct FingerprintProgress: Equatable {
	public let completed: Int
	public let total: Int

	public init(completed: Int, total: Int) {
		self.completed = completed
		self.total = total
	}
}

public class PersistenceManager: ObservableObject {
	private let operationQueue = ObservableOperationQueue()
	public let container: NSPersistentContainer
	public var context: NSManagedObjectContext { container.viewContext }

	/// Flips to true once the store has finished loading, which is when the
	/// context can be fetched from.
	@Published public private(set) var ready = false
	@Published public var creatingFiles = false
	@Published public var errorString: String?
	@Published public var fatalErrorString: String?
	/// Non-nil while the fingerprint backfill is running.
	@Published public private(set) var fingerprintProgress: FingerprintProgress?
	private var isFingerprinting = false
	/// Where the SQLite store lives, so the backfill can read blob references
	/// without asking Core Data for the blobs themselves.
	public private(set) var storeURL: URL?
	public var importErrors: [ImportError] = []
	//	Set when an imported file is larger than `largeFileSize`, cleared with `flushLargeFileWarning`
	public var importedLargeFile = false
	
	public var bag: Set<AnyCancellable> = []
	
	public enum Usage {
		case main
		case preview
		case importExtension
		case screenshots
	}
	
	public static let cloudKitIdentifier = "iCloud.com.emiliopelaez.Private-Vault"
	
	//	Loaded once and shared, the model lives in this package's bundle
	private static let model: NSManagedObjectModel = {
		guard let url = Bundle.module.url(forResource: "Model", withExtension: "momd") else {
			fatalError("Missing resource URL")
		}
		guard let model = NSManagedObjectModel(contentsOf: url) else {
			fatalError("Invalid object model")
		}
		return model
	}()
	
	public convenience init(usage: Usage) {
		switch usage {
		case .main:
			// No preview/share files can be live at launch. Clear anything left
			// behind by a killed preview or a share sheet from a previous run.
			Self.cleanTemporaryDirectory()
			// Local/sideloaded builds have no CloudKit/iCloud entitlement. Use a plain
			// local Core Data store so the app can launch without iCloud access.
			self.init(modelName: "Model", model: Self.model, baseUrl: .container, inMemory: false)
		case .preview:
			self.init(modelName: "Model", model: Self.model, inMemory: true)
		case .importExtension:
			self.init(modelName: "Model", model: Self.model, baseUrl: .container)
		case .screenshots:
			self.init(modelName: "Model", model: Self.model, baseUrl: Bundle.main.bundleURL)
		}

		// Import one file at a time. Each import reads the whole file into memory
		// and Core Data only flushes external blobs on save; running several large
		// videos concurrently causes a memory spike and gets the app killed.
		operationQueue.maxConcurrentOperationCount = 1

		combine()
	}
	
	private init(modelName: String, model: NSManagedObjectModel? = nil, storeName: String? = nil, cloudKitIdentifier: String? = nil, baseUrl: URL? = nil, readOnly: Bool = false, inMemory: Bool = false) {
		
		if let model = model, cloudKitIdentifier != nil {
			self.container = NSPersistentCloudKitContainer(name: modelName, managedObjectModel: model)
		} else if let model = model {
			self.container = NSPersistentContainer(name: modelName, managedObjectModel: model)
		} else if cloudKitIdentifier != nil {
			self.container = NSPersistentCloudKitContainer(name: modelName)
		} else {
			self.container = NSPersistentContainer(name: modelName)
		}
		
		if let baseUrl = baseUrl ?? (inMemory ? URL(fileURLWithPath: "/dev/null") : nil) {
			// The vault can hold tens of gigabytes of media. Keeping it out of
			// device backups protects the iCloud quota and stops a second,
			// plaintext copy of every file from leaving the device.
			Self.excludeFromBackup(baseUrl)
			let storeUrl = baseUrl.appendingPathComponent(storeName ?? modelName).appendingPathExtension("sqlite")
			self.storeURL = storeUrl
			let description = NSPersistentStoreDescription(url: storeUrl)
			description.isReadOnly = readOnly
			
			container.persistentStoreDescriptions = [description]
		}
		
		guard let description = container.persistentStoreDescriptions.first else {
			assertionFailure("Container has no description")
			return
		}
		
		if let cloudKitIdentifier = cloudKitIdentifier {
			description.cloudKitContainerOptions = NSPersistentCloudKitContainerOptions(containerIdentifier: cloudKitIdentifier)
		}
		
		description.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
		description.setOption(true as NSNumber, forKey: NSPersistentStoreRemoteChangeNotificationPostOptionKey)
		
		container.loadPersistentStores { _, error in
			if let error = error as NSError? {
				self.fatalErrorString = error.localizedDescription
			}
			self.ready = true
			// History tracking is enabled on this store. Without pruning, its
			// tables and the WAL grow for the lifetime of the vault.
			self.pruneHistory()
		}
		
		container.viewContext.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
		container.viewContext.transactionAuthor = "App"
		container.viewContext.automaticallyMergesChangesFromParent = true
		do {
			try container.viewContext.setQueryGenerationFrom(.current)
		} catch {
			assertionFailure("Failed to pin viewContext to the current generation: \(error)")
		}
	}
	
	private func combine() {
		operationQueue.$isRunning.assign(to: &$creatingFiles)
		operationQueue.$isRunning
			.dropFirst()
			.filter { !$0 }
			.map { _ in }
			.sink { [weak self] in self?.save() }
			.store(in: &bag)
	}
	
	public func addOperation(block: @escaping (@escaping () -> Void) -> Void) {
		let operation = AsynchronousOperation { complete in
			// Drain temporary CGImage/UIImage allocations from each import.
			autoreleasepool { block(complete) }
		}
		operationQueue.addOperation(operation)
	}
	
	public func flushErrors() {
		importErrors = []
	}
	
	public func flushLargeFileWarning() {
		importedLargeFile = false
	}

	/// Fills `contentHash`/`size` for items imported before those columns
	/// existed, so duplicate detection also works on an existing library.
	///
	/// Runs off the main thread, works through the store in batches and never
	/// holds a blob in memory: external payloads are hashed straight from disk
	/// in 1 MB chunks, so a library full of multi-gigabyte videos no longer
	/// risks a memory kill halfway through.
	public func indexMissingFingerprints() {
		guard !isFingerprinting else { return }
		let pending = NSFetchRequest<StoredItem>(entityName: "StoredItem")
		// Disguised entries hold the same preset picture on purpose; hashing
		// them would group them as duplicates of each other.
		pending.predicate = NSPredicate(format: "contentHash == nil AND data != nil AND isCamouflaged == NO")
		guard let total = try? context.count(for: pending), total > 0 else { return }
		isFingerprinting = true
		fingerprintProgress = FingerprintProgress(completed: 0, total: total)
		
		let bgContext = container.newBackgroundContext()
		bgContext.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
		bgContext.perform { [weak self] in
			guard let self else { return }
			func finish() {
				DispatchQueue.main.async {
					self.fingerprintProgress = nil
					self.isFingerprinting = false
				}
			}
			
			let request = NSFetchRequest<StoredItem>(entityName: "StoredItem")
			request.predicate = NSPredicate(format: "contentHash == nil AND data != nil AND isCamouflaged == NO")
			// Faults only: fetching values here would pull every blob into memory
			// before the loop even starts.
			request.includesPropertyValues = false
			guard let objects = try? bgContext.fetch(request), !objects.isEmpty else { return finish() }
			let identifiers = objects.map(\.objectID)
			
			// The bytes themselves are never fetched: on a big vault a single
			// faulted video can add hundreds of megabytes of resident memory and
			// get the app killed partway through the pass. The store file knows
			// where each blob lives, so large ones are hashed from disk instead.
			guard let storeURL = self.storeURL,
			      let index = StoreBlobIndex(storeURL: storeURL, entityName: "StoredItem") else {
				// Without the index the only way left is the memory-hungry one.
				// Leaving the items unmarked retries on the next launch instead of
				// risking a crash.
				return finish()
			}
			
			var pendingSave = 0
			for (position, id) in identifiers.enumerated() {
				autoreleasepool {
					guard let item = try? bgContext.existingObject(with: id) as? StoredItem else { return }
					switch index.location(for: id) {
					case let .externalFile(url, size):
						if let digest = FileDigest.md5(contentsOf: url) {
							item.size = digest.size
							item.contentHash = digest.hash
						} else {
							// The file vanished or can't be read. Record the size we know
							// and mark it so it is not retried on every launch.
							item.size = size
							item.contentHash = ""
						}
					case .inline:
						// Inline blobs are a few kilobytes; reading them is harmless.
						if let data = item.data {
							item.size = Int64(data.count)
							item.contentHash = data.md5Hex
						} else {
							item.contentHash = ""
						}
					case .noPayload:
						// No bytes to hash (website entry). Mark it so the pass
						// doesn't pick it up again on every launch.
						item.contentHash = ""
					case nil:
						// The store couldn't describe this row; leave it alone.
						break
					}
				}
				
				pendingSave += 1
				if pendingSave >= 20 {
					pendingSave = 0
					// Saving in batches keeps the write-ahead log and the view
					// context merge (which redraws the gallery) quiet.
					try? bgContext.save()
					bgContext.reset()
					let snapshot = position + 1
					DispatchQueue.main.async {
						self.fingerprintProgress = FingerprintProgress(completed: snapshot, total: total)
					}
					// Give browsing the disk back for a moment.
					Thread.sleep(forTimeInterval: 0.02)
				}
			}
			try? bgContext.save()
			finish()
		}
	}

	/// Keeps Core Data's persistent history from growing without bound.
	public func pruneHistory(olderThanDays: Int = 7) {
		let cutoff = Date().addingTimeInterval(-Double(olderThanDays) * 24 * 60 * 60)
		let request = NSPersistentHistoryChangeRequest.deleteHistory(before: cutoff)
		let context = container.newBackgroundContext()
		context.perform {
			try? context.execute(request)
			try? context.save()
		}
	}

	/// Temporary previews and share copies live in the app's tmp directory.
	/// iOS normally purges it, but sideloaded containers (LiveContainer) can
	/// keep it for a long time, so start each main-app launch from a clean tmp.
	private static func cleanTemporaryDirectory() {
		let fm = FileManager.default
		let tmp = fm.temporaryDirectory
		guard let contents = try? fm.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil) else { return }
		for url in contents {
			try? fm.removeItem(at: url)
		}
	}

	/// Marks the store directory as excluded from device backups. Set on the
	/// directory rather than on individual files, so Core Data's `_SUPPORT`
	/// folder and every external blob written later inherit the flag.
	/// Failure is non-fatal: the store still opens, it just stays in backups.
	private static func excludeFromBackup(_ url: URL) {
		let fm = FileManager.default
		if !fm.fileExists(atPath: url.path) {
			try? fm.createDirectory(at: url, withIntermediateDirectories: true)
		}
		var directory = url
		var values = URLResourceValues()
		values.isExcludedFromBackup = true
		try? directory.setResourceValues(values)
	}
}
