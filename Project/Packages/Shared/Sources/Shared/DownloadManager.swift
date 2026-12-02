//
//  DownloadManager.swift
//  Shared
//
//  App-owned downloads triggered from the embedded web views. Tasks survive
//  view changes, support pause/resume through URLSession resume data, and are
//  handed to the vault importer when finished.
//

import Combine
import Foundation
import UIKit
import UserNotifications

public enum DownloadState: String, Codable {
	case downloading
	case paused
	case completed
	case failed
}

public struct DownloadRequest: Identifiable, Hashable {
	public let id: UUID
	public let url: URL
	public let fileName: String?
	/// Destination chosen for this download only; does not change the global
	/// default used by the downloads list.
	public var folderIdentifier: String?

	public init(id: UUID = UUID(),
	            url: URL,
	            fileName: String? = nil,
	            folderIdentifier: String? = nil) {
		self.id = id
		self.url = url
		self.fileName = fileName
		self.folderIdentifier = folderIdentifier
	}
}

public struct DownloadTaskInfo: Identifiable, Codable, Hashable {
	public let id: UUID
	public var url: URL
	public var fileName: String
	public var folderIdentifier: String?
	public var state: DownloadState
	public var receivedBytes: Int64
	public var totalBytes: Int64
	public var errorMessage: String?
	public var createdAt: Date

	public var progress: Double {
		guard totalBytes > 0 else { return 0 }
		return min(1, Double(receivedBytes) / Double(totalBytes))
	}

	public init(id: UUID = UUID(),
	            url: URL,
	            fileName: String,
	            folderIdentifier: String? = nil,
	            state: DownloadState = .downloading,
	            receivedBytes: Int64 = 0,
	            totalBytes: Int64 = 0,
	            errorMessage: String? = nil,
	            createdAt: Date = Date()) {
		self.id = id
		self.url = url
		self.fileName = fileName
		self.folderIdentifier = folderIdentifier
		self.state = state
		self.receivedBytes = receivedBytes
		self.totalBytes = totalBytes
		self.errorMessage = errorMessage
		self.createdAt = createdAt
	}
}

@MainActor
public final class DownloadManager: ObservableObject {
	public static let shared = DownloadManager()

	public static let didFinishNotification = Notification.Name("DownloadManagerDidFinish")
	public static let didRequestNotification = Notification.Name("DownloadManagerDidRequest")
	public static let didRejectNotification = Notification.Name("DownloadManagerDidReject")
	public static var finishPublisher: AnyPublisher<Notification, Never> {
		NotificationCenter.default.publisher(for: didFinishNotification).eraseToAnyPublisher()
	}
	public static var requestPublisher: AnyPublisher<Notification, Never> {
		NotificationCenter.default.publisher(for: didRequestNotification).eraseToAnyPublisher()
	}
	public static var rejectPublisher: AnyPublisher<Notification, Never> {
		NotificationCenter.default.publisher(for: didRejectNotification).eraseToAnyPublisher()
	}

	/// A web link asked to download but is waiting for the user to confirm the
	/// destination folder. Only one request is shown at a time.
	@Published public private(set) var pendingRequest: DownloadRequest?
	@Published public private(set) var tasks: [DownloadTaskInfo] = []
	@Published public var destinationFolderIdentifier: String? {
		didSet {
			UserDefaults.standard.set(destinationFolderIdentifier, forKey: "downloadFolderIdentifier")
			for index in tasks.indices where tasks[index].state != .completed {
				tasks[index].folderIdentifier = destinationFolderIdentifier
			}
			saveTasks()
		}
	}

	fileprivate static let storageRoot: URL = {
		let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
			?? FileManager.default.temporaryDirectory
		return base.appendingPathComponent("Downloads", isDirectory: true)
	}()

	private var metadataURL: URL { Self.storageRoot.appendingPathComponent("tasks.json") }
	private func resumeURL(for id: UUID) -> URL {
		Self.storageRoot.appendingPathComponent("resume/\(id.uuidString).dat")
	}
	fileprivate func fileDirectory(for id: UUID) -> URL {
		Self.storageRoot.appendingPathComponent("files/\(id.uuidString)", isDirectory: true)
	}

	/// Background sessions are scoped by this identifier. Keep it stable: the
	/// system uses it to hand finished transfers back to the app after a
	/// relaunch, and changing it would orphan anything already in flight.
	public static let backgroundSessionIdentifier = "com.emiliopelaez.Private-Vault.downloads"

	/// A background `URLSession` runs its transfers in the system's own daemon,
	/// so a download keeps going while the app is suspended or the screen is
	/// locked. The trade-off is that progress callbacks pause with the app:
	/// the byte count freezes at its last reported value and the finished file
	/// is handed over on the next launch (or background wake-up).
	private lazy var session: URLSession = {
		let configuration = URLSessionConfiguration.background(withIdentifier: Self.backgroundSessionIdentifier)
		// A download the user just asked for should start now, not whenever
		// the system feels like spending the battery.
		configuration.isDiscretionary = false
		configuration.sessionSendsLaunchEvents = true
		configuration.waitsForConnectivity = true
		let delegate = DownloadSessionDelegate()
		delegate.manager = self
		return URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
	}()

	/// Held between `handleEventsForBackgroundURLSession` and
	/// `urlSessionDidFinishEvents`. The system expects it to be called exactly
	/// once, otherwise it stops waking the app for this session.
	private var backgroundEventsCompletion: (() -> Void)?

	/// Tasks whose import is already running during this launch. A finished
	/// download can be announced twice (completion callback + gallery
	/// appearing), and importing twice would duplicate the file.
	private var importingImports: Set<UUID> = []
	/// Notification permission is asked for at most once per launch.
	private var didRequestNotificationAuthorization = false

	private var activeTasks: [UUID: URLSessionDownloadTask] = [:]
	/// Tasks explicitly removed by the user. The session delegate consults
	/// this before writing a finished download back to disk, so a late
	/// callback cannot resurrect a deleted temporary file.
	fileprivate let discarded = DiscardTracker()

	private init() {
		let storedFolder = UserDefaults.standard.string(forKey: "downloadFolderIdentifier")
		createDirectories()
		loadTasks()
		// Assign after loading so the didSet propagates the folder to restored
		// tasks without overwriting their saved metadata first.
		destinationFolderIdentifier = storedFolder
		pruneOrphanFiles()
		// A transfer may have finished while the app was suspended: the file is
		// already staged and only the import is missing.
		DispatchQueue.main.async { [self] in
			redeliverPendingImports()
		}
		// Tasks the system kept alive across the launch are marked as running
		// again; the rest stay resumable.
		reconcileSystemTasks()
	}

	private func createDirectories() {
		do {
			try FileManager.default.createDirectory(at: Self.storageRoot.appendingPathComponent("resume"),
			                                        withIntermediateDirectories: true)
			try FileManager.default.createDirectory(at: Self.storageRoot.appendingPathComponent("files"),
			                                        withIntermediateDirectories: true)
		} catch {
			// Nothing else to do; downloads will report a failure if paths are missing.
		}
	}

	/// Removes staged/resume files whose task metadata no longer exists. This
	/// covers crashes between a delete/retry and the corresponding file cleanup.
	private func pruneOrphanFiles() {
		let validIDs = Set(tasks.map(\.id))
		let fm = FileManager.default
		for folder in ["files", "resume"] {
			let root = Self.storageRoot.appendingPathComponent(folder, isDirectory: true)
			guard let entries = try? fm.contentsOfDirectory(at: root,
			                                                includingPropertiesForKeys: nil)
			else { continue }
			for entry in entries {
				let stem = entry.deletingPathExtension().lastPathComponent
				guard let id = UUID(uuidString: stem), !validIDs.contains(id) else { continue }
				try? fm.removeItem(at: entry)
			}
		}
	}

	// MARK: - Background session handover

	/// Called from the app delegate when iOS relaunches the app to deliver
	/// events for the background session. The session (and its delegate) must
	/// exist before this returns, or the pending events are dropped.
	public func attachBackgroundSession(completionHandler: @escaping () -> Void) {
		backgroundEventsCompletion = completionHandler
		_ = session
		reconcileSystemTasks()
	}

	fileprivate func backgroundEventsDidFinish() {
		let handler = backgroundEventsCompletion
		backgroundEventsCompletion = nil
		handler?()
	}

	/// Lines the in-memory task list up with what the system actually has in
	/// flight. A task is only shown as running once it is backed by a real
	/// system task, so `pause` and `remove` can always reach it.
	private func reconcileSystemTasks() {
		session.getAllTasks { [weak self] systemTasks in
			let downloads = systemTasks.compactMap { $0 as? URLSessionDownloadTask }
			Task { @MainActor in
				guard let self else { return }
				var live: [UUID: URLSessionDownloadTask] = [:]
				for task in downloads {
					guard let id = Self.identifier(from: task.taskDescription) else { continue }
					live[id] = task
				}
				for index in self.tasks.indices {
					let id = self.tasks[index].id
					if let task = live[id] {
						self.activeTasks[id] = task
						self.tasks[index].state = .downloading
						self.tasks[index].errorMessage = nil
					} else if self.tasks[index].state == .downloading {
						// Nothing is carrying it any more; offer it as resumable
						// instead of showing a progress bar that never moves.
						self.tasks[index].state = .paused
					}
				}
				self.saveTasks()
			}
		}
	}

	/// Re-reads the system's in-flight transfers. Call when the app returns to
	/// the foreground: a transfer can finish or fail while suspended, and the
	/// list should not keep showing a stale progress bar.
	public func refreshFromSystem() {
		reconcileSystemTasks()
	}

	private static func identifier(from description: String?) -> UUID? {
		guard let first = description?.split(separator: "|", maxSplits: 1).first else { return nil }
		return UUID(uuidString: String(first))
	}

	/// Re-hands finished downloads to the vault. Safe to call more than once:
	/// the importer refuses a task it is already working on, and a successful
	/// import removes the staged file so it is never offered again.
	public func redeliverPendingImports() {
		for task in tasks where task.state == .completed {
			let files = (try? FileManager.default.contentsOfDirectory(at: fileDirectory(for: task.id),
			                                                         includingPropertiesForKeys: nil)) ?? []
			guard let file = files.first else { continue }
			NotificationCenter.default.post(name: Self.didFinishNotification,
			                                object: nil,
			                                userInfo: [
													"id": task.id,
													"url": file,
													"folderID": task.folderIdentifier ?? "",
												])
		}
	}

	/// Claims a finished download for import. Returns false when the same task
	/// is already being imported.
	public func beginImport(id: UUID) -> Bool {
		guard !importingImports.contains(id) else { return false }
		importingImports.insert(id)
		return true
	}

	// MARK: - Public actions

	/// A web link asked for a download. Hold it until the user confirms the
	/// destination folder, and ignore repeats of a URL that is already queued.
	@discardableResult
	public func requestDownload(url: URL, fileName: String? = nil) -> UUID? {
		guard !Self.isDuplicate(url, pending: pendingRequest, tasks: tasks) else { return nil }
		let request = DownloadRequest(url: url,
		                              fileName: fileName,
		                              folderIdentifier: destinationFolderIdentifier)
		pendingRequest = request
		NotificationCenter.default.post(name: Self.didRequestNotification, object: nil)
		return request.id
	}

	public func confirmPending() {
		guard let request = pendingRequest else { return }
		pendingRequest = nil
		enqueue(url: request.url,
		        fileName: request.fileName,
		        folderIdentifier: request.folderIdentifier)
	}

	public func setPendingFolder(_ identifier: String?) {
		guard var request = pendingRequest else { return }
		request.folderIdentifier = identifier
		pendingRequest = request
	}

	public func cancelPending() {
		pendingRequest = nil
	}

	private static func normalizedKey(_ url: URL) -> String {
		guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
			return url.absoluteString
		}
		components.queryItems = components.queryItems?.filter { $0.name.lowercased() != "token" }
		components.fragment = nil
		return components.url?.absoluteString ?? url.absoluteString
	}

	private static func isDuplicate(_ url: URL,
	                                pending: DownloadRequest?,
	                                tasks: [DownloadTaskInfo]) -> Bool {
		let key = normalizedKey(url)
		if let pending, normalizedKey(pending.url) == key {
			// The confirmation window may have failed to appear (e.g. after a
			// scene change). Re-notify so the presenter can try again, while
			// still keeping only one pending request.
			NotificationCenter.default.post(name: Self.didRequestNotification, object: nil)
			return true
		}
		// Only an in-flight (or resumable/failed) task counts as a duplicate.
		// Completed downloads may be requested again deliberately.
		return tasks.contains { task in
			guard task.state != .completed else { return false }
			guard normalizedKey(task.url) == key else { return false }
			NotificationCenter.default.post(name: Self.didRejectNotification, object: nil)
			return true
		}
	}

	@discardableResult
	public func enqueue(url: URL,
	                    fileName: String? = nil,
	                    folderIdentifier: String? = nil) -> UUID {
		let name = Self.sanitizedFileName(fileName ?? url.lastPathComponent)
		let info = DownloadTaskInfo(url: url,
		                            fileName: name.isEmpty ? "download" : name,
		                            folderIdentifier: folderIdentifier ?? destinationFolderIdentifier)
		tasks.insert(info, at: 0)
		saveTasks()
		requestNotificationAuthorizationIfNeeded()
		start(info)
		return info.id
	}

	public func pause(id: UUID) {
		guard let task = activeTasks.removeValue(forKey: id) else { return }
		task.cancel(byProducingResumeData: { [weak self] data in
			guard let data else { return }
			Task { @MainActor in
				self?.saveResumeData(data, for: id)
			}
		})
		update(id: id, state: .paused, errorMessage: nil)
	}

	public func resume(id: UUID) {
		guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
		guard tasks[index].state != .downloading else { return }
		tasks[index].state = .downloading
		tasks[index].errorMessage = nil
		saveTasks()
		start(tasks[index])
	}

	public func retry(id: UUID) {
		guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
		// A failed task normally has no active URLSession task, but cancel any
		// stale one so a retry always gets a fresh request.
		activeTasks.removeValue(forKey: id)?.cancel()
		removeResumeData(for: id)
		tasks[index].receivedBytes = 0
		tasks[index].totalBytes = 0
		tasks[index].errorMessage = nil
		tasks[index].state = .downloading
		saveTasks()
		objectWillChange.send()
		start(tasks[index])
	}

	public func remove(id: UUID) {
		discarded.mark(id)
		activeTasks.removeValue(forKey: id)?.cancel()
		removeResumeData(for: id)
		try? FileManager.default.removeItem(at: fileDirectory(for: id))
		tasks.removeAll { $0.id == id }
		saveTasks()
	}

	/// Removes all given tasks and their staged/resume files in one pass.
	public func remove(ids: Set<UUID>) {
		guard !ids.isEmpty else { return }
		for id in ids { remove(id: id) }
	}

	public func markImported(id: UUID, success: Bool) {
		importingImports.remove(id)
		guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
		if success {
			tasks[index].state = .completed
			tasks[index].errorMessage = nil
			tasks[index].receivedBytes = tasks[index].totalBytes > 0 ? tasks[index].totalBytes : tasks[index].receivedBytes
			try? FileManager.default.removeItem(at: fileDirectory(for: id))
		} else {
			tasks[index].state = .failed
			tasks[index].errorMessage = L("Downloaded file could not be imported")
		}
		saveTasks()
	}

	public func formattedBytes(_ bytes: Int64) -> String {
		guard bytes > 0 else { return "0 B" }
		let formatter = ByteCountFormatter()
		formatter.countStyle = .file
		return formatter.string(fromByteCount: bytes)
	}

	// MARK: - Internal flow

	fileprivate func start(_ info: DownloadTaskInfo) {
		guard activeTasks[info.id] == nil else { return }
		let taskDescription = "\(info.id.uuidString)|\(info.fileName)"
		let task: URLSessionDownloadTask
		if let data = try? Data(contentsOf: resumeURL(for: info.id)) {
			task = session.downloadTask(withResumeData: data)
		} else {
			task = session.downloadTask(with: URLRequest(url: info.url))
		}
		task.taskDescription = taskDescription
		activeTasks[info.id] = task
		task.resume()
	}

	fileprivate func update(id: UUID,
	                        state: DownloadState? = nil,
	                        received: Int64? = nil,
	                        total: Int64? = nil,
	                        errorMessage: String? = nil) {
		guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
		if let state { tasks[index].state = state }
		if let received { tasks[index].receivedBytes = received }
		if let total, total > 0 { tasks[index].totalBytes = total }
		if let errorMessage { tasks[index].errorMessage = errorMessage }
		saveTasks()
	}

	fileprivate func complete(id: UUID, fileURL: URL) {
		activeTasks.removeValue(forKey: id)
		removeResumeData(for: id)
		update(id: id, state: .completed, received: 1, total: 1)
		guard let info = tasks.first(where: { $0.id == id }) else { return }
		notifyFinished(info)
		NotificationCenter.default.post(name: Self.didFinishNotification,
		                                object: nil,
		                                userInfo: [
											"id": id,
											"url": fileURL,
											"folderID": info.folderIdentifier ?? "",
										])
	}

	/// A background transfer can finish while the app has no visible UI, so a
	/// local notification is the only way the user learns about it.
	private func notifyFinished(_ info: DownloadTaskInfo) {
		guard UIApplication.shared.applicationState != .active else { return }
		let content = UNMutableNotificationContent()
		content.title = L("Download complete")
		content.body = info.fileName
		content.sound = .default
		let request = UNNotificationRequest(identifier: "download-\(info.id.uuidString)",
		                                    content: content,
		                                    trigger: nil)
		UNUserNotificationCenter.current().add(request)
	}

	private func requestNotificationAuthorizationIfNeeded() {
		guard !didRequestNotificationAuthorization else { return }
		didRequestNotificationAuthorization = true
		UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
	}

	fileprivate func rename(id: UUID, to name: String) {
		guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
		tasks[index].fileName = name
		saveTasks()
	}

	fileprivate func fail(id: UUID, message: String) {
		activeTasks.removeValue(forKey: id)
		update(id: id, state: .failed, errorMessage: message)
	}

	private func saveResumeData(_ data: Data, for id: UUID) {
		try? data.write(to: resumeURL(for: id), options: .atomic)
	}

	private func removeResumeData(for id: UUID) {
		try? FileManager.default.removeItem(at: resumeURL(for: id))
	}

	private func loadTasks() {
		guard let data = try? Data(contentsOf: metadataURL),
		      let decoded = try? JSONDecoder().decode([DownloadTaskInfo].self, from: data)
		else { return }
		// URLSession tasks do not survive a process launch. Anything that was
		// in flight becomes resumable rather than showing a fake running state.
		tasks = decoded.map { task in
			var task = task
			if task.state == .downloading { task.state = .paused }
			return task
		}
	}

	private func saveTasks() {
		guard let data = try? JSONEncoder().encode(tasks) else { return }
		try? data.write(to: metadataURL, options: .atomic)
	}

	fileprivate nonisolated static func sanitizedFileName(_ name: String) -> String {
		let invalid = CharacterSet(charactersIn: "/\\:\u{0000}")
		return name.components(separatedBy: invalid).joined().trimmingCharacters(in: .whitespacesAndNewlines)
	}
}

// MARK: - Cancellation tracking

/// Thread-safe set of task IDs the user deleted. URLSession callbacks arrive
/// on a delegate queue and can race with deletion; this keeps them from
/// writing a file back into a staging directory that was just removed.
fileprivate final class DiscardTracker {
	private let lock = NSLock()
	private var ids: Set<UUID> = []

	func mark(_ id: UUID) {
		lock.lock()
		ids.insert(id)
		lock.unlock()
	}

	func contains(_ id: UUID) -> Bool {
		lock.lock()
		defer { lock.unlock() }
		return ids.contains(id)
	}
}

// MARK: - URLSession delegate

private final class DownloadSessionDelegate: NSObject, URLSessionDownloadDelegate {
	weak var manager: DownloadManager?

	private func identifiers(from task: URLSessionTask) -> (UUID, String)? {
		let parts = (task.taskDescription ?? "").split(separator: "|", maxSplits: 1)
		guard let first = parts.first, let id = UUID(uuidString: String(first)) else { return nil }
		let name = parts.count > 1 ? String(parts[1]) : "download"
		return (id, name)
	}

	func urlSession(_ session: URLSession,
	                downloadTask: URLSessionDownloadTask,
	                didWriteData bytesWritten: Int64,
	                totalBytesWritten: Int64,
	                totalBytesExpectedToWrite: Int64) {
		guard let (id, _) = identifiers(from: downloadTask),
		      self.manager?.discarded.contains(id) == false else { return }
		Task { @MainActor in
			self.manager?.update(id: id,
			                     received: totalBytesWritten,
			                     total: totalBytesExpectedToWrite)
		}
	}

	func urlSession(_ session: URLSession,
	                downloadTask: URLSessionDownloadTask,
	                didFinishDownloadingTo location: URL) {
		guard let (id, fallbackName) = identifiers(from: downloadTask),
		      self.manager?.discarded.contains(id) == false else {
			// A deleted task's partial file must not be moved into a staging
			// directory that no longer exists (or be resurrected).
			if let (id, _) = identifiers(from: downloadTask),
			   self.manager?.discarded.contains(id) == true {
				try? FileManager.default.removeItem(at: location)
			}
			return
		}
		// URLSession treats HTTP errors as a successful transfer of the error
		// page. Fail explicitly so retry shows a real reason instead of trying
		// to import a 401/404 HTML body as a downloaded file.
		if let http = downloadTask.response as? HTTPURLResponse,
		   http.statusCode >= 400 {
			try? FileManager.default.removeItem(at: location)
			let message = String(format: L("HTTP %lld failed"), http.statusCode)
			Task { @MainActor in
				self.manager?.fail(id: id, message: message)
			}
			return
		}
		// Links opened through the JS bridge have no file name in the URL; the
		// server supplies the real one through Content-Disposition.
		let fileName = DownloadDetector.suggestedFileName(from: downloadTask.response)
			.map { DownloadManager.sanitizedFileName($0) }
			?? fallbackName
		let directory = DownloadManager.storageRoot.appendingPathComponent("files/\(id.uuidString)",
		                                                                  isDirectory: true)
		do {
			try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
			let destination = directory.appendingPathComponent(fileName)
			if FileManager.default.fileExists(atPath: destination.path) {
				try FileManager.default.removeItem(at: destination)
			}
			try FileManager.default.moveItem(at: location, to: destination)
			Task { @MainActor in
				self.manager?.rename(id: id, to: fileName)
				self.manager?.complete(id: id, fileURL: destination)
			}
		} catch {
			Task { @MainActor in
				self.manager?.update(id: id, state: .failed, errorMessage: error.localizedDescription)
			}
		}
	}

	/// Tells the system the app has processed everything for this background
	/// session. Without it iOS stops relaunching the app for future transfers.
	func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
		guard let manager else { return }
		Task { @MainActor in
			manager.backgroundEventsDidFinish()
		}
	}

	func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
		guard let error else { return }
		let nsError = error as NSError
		// Cancellation is handled explicitly by pause()/remove(), which stores
		// resume data before marking the task paused.
		if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled { return }
		guard let (id, _) = identifiers(from: task),
		      self.manager?.discarded.contains(id) == false else { return }
		Task { @MainActor in
			self.manager?.fail(id: id, message: error.localizedDescription)
		}
	}
}

// MARK: - WebKit response detection

public enum DownloadDetector {
	public static let downloadableExtensionSet: Set<String> = [
		"zip", "rar", "7z", "tar", "gz", "bz2", "xz", "apk", "dmg",
		"exe", "msi", "deb", "pkg", "ipa", "torrent", "bin", "iso",
	]

	private static let downloadableMIMETypes: Set<String> = [
		"application/zip", "application/x-zip-compressed", "application/x-rar-compressed",
		"application/x-7z-compressed", "application/x-tar", "application/gzip",
		"application/vnd.android.package-archive", "application/octet-stream",
	]

	/// Returns the download URL and a usable file name when a web response
	/// should be handled by the app instead of rendered by WKWebView.
	public static func download(from response: URLResponse) -> (URL, String)? {
		guard let url = response.url else { return nil }
		let disposition = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition") ?? ""
		let mime = (response.mimeType ?? "").lowercased()
		let pathExtension = url.pathExtension.lowercased()
		let isAttachment = disposition.lowercased().contains("attachment")
		guard isAttachment
			|| Self.downloadableExtensionSet.contains(pathExtension)
			|| downloadableMIMETypes.contains(mime) else { return nil }
		return (url, suggestedName(from: disposition) ?? url.lastPathComponent)
	}

	/// Extracts a usable file name from Content-Disposition. Prefers the
	/// RFC 5987 `filename*` form (percent-encoded UTF-8) and falls back to the
	/// plain ASCII `filename` parameter.
	public static func suggestedFileName(from response: URLResponse?) -> String? {
		guard let response,
		      let disposition = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")
		else { return nil }
		return suggestedName(from: disposition)
	}

	private static func suggestedName(from disposition: String) -> String? {
		// RFC 5987: filename*=UTF-8''percent-encoded-name
		if let range = disposition.range(of: "filename*=", options: .caseInsensitive) {
			var value = String(disposition[range.upperBound...]).trimmingCharacters(in: .whitespaces)
			let parts = value.split(separator: "'", maxSplits: 2, omittingEmptySubsequences: false)
			if parts.count >= 3 {
				value = String(parts[2])
			}
			value = value.components(separatedBy: ";").first?.trimmingCharacters(in: .whitespaces) ?? value
			if value.hasPrefix("\""), let end = value.dropFirst().firstIndex(of: "\"") {
				value = String(value.dropFirst()[..<end])
			}
			let decoded = value.removingPercentEncoding ?? value
			if !decoded.isEmpty { return decoded }
		}
		guard let range = disposition.range(of: "filename=", options: .caseInsensitive) else { return nil }
		var value = String(disposition[range.upperBound...]).trimmingCharacters(in: .whitespaces)
		if value.hasPrefix("\""), let end = value.dropFirst().firstIndex(of: "\"") {
			value = String(value.dropFirst()[..<end])
		}
		value = value.components(separatedBy: ";").first?.trimmingCharacters(in: .whitespaces) ?? value
		return value.isEmpty ? nil : value
	}
}
