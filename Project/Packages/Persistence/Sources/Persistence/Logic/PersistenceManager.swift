//
//  AppPersistenceManager.swift
//  PrivateVault
//
//  Created by Emilio Peláez on 20/2/21.
//

import Combine
import CoreData

public class PersistenceManager: ObservableObject {
	private let operationQueue = ObservableOperationQueue()
	public let container: NSPersistentContainer
	public var context: NSManagedObjectContext { container.viewContext }
	
	@Published private(set) var ready = false
	@Published public var creatingFiles = false
	@Published public var errorString: String?
	@Published public var fatalErrorString: String?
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
			let storeUrl = baseUrl.appendingPathComponent(storeName ?? modelName).appendingPathExtension("sqlite")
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
}
