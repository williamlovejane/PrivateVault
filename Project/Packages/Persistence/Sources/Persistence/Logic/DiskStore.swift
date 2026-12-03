//
//  DiskStore.swift
//  PrivateVault
//
//  Created by Emilio Peláez on 2/3/21.
//

import Combine
import Foundation

public class DiskStore: ObservableObject {
	
	public enum StoreError: Swift.Error {
		case missingId
		case missingData
		case missingName
		case missingExtension
		case writingFailed
		case remoteURLItem
	}
	
	public struct Item: Identifiable {
		public let stored: StoredItem
		public let url: URL
		
		public var id: String? { stored.id }
	}
	
	public init() {}

	/// Where previews, share copies and the player's working copies go.
	///
	/// A folder of its own instead of the tmp root so it can be emptied as a
	/// unit: these are decrypted copies of vault contents, and they must not
	/// outlive the session that needed them.
	public static var previewDirectory: URL {
		FileManager.default.temporaryDirectory.appendingPathComponent("Preview", isDirectory: true)
	}

	/// Deletes every extracted copy at once.
	///
	/// Safe at any time: `_addItem` checks that a reused file still exists and
	/// re-extracts it when it does not, so emptying this folder can never
	/// leave a preview pointing at nothing.
	public static func purgePreviewFiles() {
		try? FileManager.default.removeItem(at: previewDirectory)
	}

	public func url(for item: StoredItem, in folder: URL = DiskStore.previewDirectory) throws -> URL {
		guard let id = item.id else { throw StoreError.missingId }
		guard let fileExtension = item.fileExtension else { throw StoreError.missingExtension }
		var url = folder.appendingPathComponent(id)
		if let name = item.name {
			url = url.appendingPathComponent(name)
		}
		url = url.appendingPathExtension(fileExtension)
		return url
	}
	
	public func add(_ item: StoredItem, completion: @escaping (Result<Item, Error>) -> Void) {
		_addItem(item).receive(on: RunLoop.main).result(handler: completion).store(in: &bag)
	}
	
	public func add(_ items: [StoredItem], completion: @escaping ([Result<Item, Error>]) -> Void) {
		var results: [Result<Item, Error>] = []
		
		let group = DispatchGroup()
		let queue = DispatchQueue(label: "ArrayAppend", attributes: .concurrent)
		
		items.map(_addItem).forEach {
			group.enter()
			$0.result { result in
				queue.async(flags: .barrier) {
					results.append(result)
				}
				group.leave()
			}
			.store(in: &bag)
		}
		
		group.notify(queue: .main) {
			completion(results)
		}
	}
	
	public func remove(_ item: Item) {
		remove(item.stored)
	}
	
	public func remove(_ item: StoredItem) {
		guard let id = item.id else { return }
		guard let diskItem = stored[id] else { return }
		diskItem.references -= 1
		if diskItem.references == 0 {
			stored.removeValue(forKey: id)
			cleanup(for: diskItem)
		}
	}
	
	private func _addItem(_ item: StoredItem) -> AnyPublisher<Item, Error> {
		guard item.dataType != .url else {
			return Fail<Item, Error>(error: StoreError.remoteURLItem).eraseToAnyPublisher()
		}
		guard let id = item.id else {
			return Fail<Item, Error>(error: StoreError.missingId).eraseToAnyPublisher()
		}
		if let diskItem = stored[id] {
			// Only reuse the extracted file while it is still there: the
			// preview folder can be emptied by a purge or by iOS reclaiming
			// tmp, and handing out a URL to a file that is gone is what made
			// previews show the system's "cannot preview" page.
			if let url = diskItem.completedURL, FileManager.default.fileExists(atPath: url.path) {
				diskItem.references += 1
				return diskItem.task.map { Item(stored: item, url: $0) }.eraseToAnyPublisher()
			}
			// Either the file was removed, or the last attempt failed. Both
			// cases start over instead of replaying a stale result.
			stored[id] = nil
		}
		
		do {
			let diskItem = try createDiskItem(for: item)
			return diskItem.task.map { Item(stored: item, url: $0) }.eraseToAnyPublisher()
		} catch {
			return Fail<Item, Error>(error: error).eraseToAnyPublisher()
		}
	}
	
	private class DiskItem {
		enum State {
			case inProgress
			case completed
		}
		
		var references: Int
		var state: State
		var task: AnyPublisher<URL, Error>
		/// Set once the file is on disk; `nil` while writing or after failure.
		var completedURL: URL?
		
		init(task: AnyPublisher<URL, Error>) {
			self.references = 1
			self.state = .inProgress
			self.task = task
		}
	}
	
	private var stored: [String: DiskItem] = [:]
	private let queue = DispatchQueue(label: "DiskStore", qos: .userInitiated)
	private var bag: Set<AnyCancellable> = []
	
	private func createDiskItem(for item: StoredItem) throws -> DiskItem {
		guard let id = item.id else { throw StoreError.missingId }
		if let diskItem = stored[id] { return diskItem }
		let task = Future<URL, Error> { [self] promise in
			queue.async {
				do {
					let fileUrl = try self.url(for: item)
					try FileManager.default.createDirectory(at: fileUrl.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: nil)
					try? FileManager.default.removeItem(at: fileUrl)
					guard let data = item.data else {
						throw StoreError.missingData
					}
					try data.write(to: fileUrl)
					if let diskItem = self.stored[id] {
						diskItem.completedURL = fileUrl
						diskItem.task = Just(fileUrl)
							.setFailureType(to: Error.self)
							.eraseToAnyPublisher()
					}
					promise(.success(fileUrl))
				} catch {
					promise(.failure(error))
				}
			}
		}
		.eraseToAnyPublisher()
		let diskItem = DiskItem(task: task)
		stored[id] = diskItem
		return diskItem
	}
	
	private func cleanup(for item: DiskItem) {
		item.task
			.tryMap { try FileManager.default.removeItem(at: $0) }
			.result { _ in }
			.store(in: &bag)
	}
	
}
