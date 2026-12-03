//
//  StoreBlobIndex.swift
//  Persistence
//
//  Locates an item's bytes without reading them.
//

import CoreData
import Foundation
import SQLite3

/// Where Core Data actually keeps a given item's bytes.
///
/// Core Data can tell you this only by handing back the whole blob, which
/// costs its full size in memory: a 400 MB video pushed resident memory up by
/// ~300 MB when measured, and a vault with a few big videos gets the app
/// killed mid-pass. The store file itself already records the answer, so this
/// type reads the reference out of SQLite (cheap) and lets callers hash the
/// file from disk in chunks (constant memory).
enum BlobLocation {
	/// Bytes live in `.<store>_SUPPORT/_EXTERNAL_DATA/<name>`. Large payloads
	/// always end up here.
	case externalFile(URL, size: Int64)
	/// Small enough to sit in the row itself; the size is all that's needed
	/// here because reading those is harmless.
	case inline(size: Int64)
	/// Nothing to hash (website entries).
	case noPayload
}

/// Snapshot of the blob references in a Core Data store.
///
/// Built once, then queried per object. The SQLite connection is read-only and
/// closed as soon as the snapshot is taken, so it never holds a read
/// transaction open while the caller writes through Core Data.
struct StoreBlobIndex {
	private let locations: [Int64: BlobLocation]

	init?(storeURL: URL, entityName: String) {
		guard let db = Self.openReadOnly(storeURL) else { return nil }
		defer { sqlite3_close(db) }

		let externalDirectory = storeURL
			.deletingLastPathComponent()
			.appendingPathComponent(".\(storeURL.deletingPathExtension().lastPathComponent)_SUPPORT")
			.appendingPathComponent("_EXTERNAL_DATA")

		// Core Data names the table after the entity: `Z` + uppercased name.
		let table = "Z" + entityName.uppercased()
		var statement: OpaquePointer?
		guard sqlite3_prepare_v2(db, "SELECT Z_PK, ZDATA FROM \(table)", -1, &statement, nil) == SQLITE_OK else {
			sqlite3_finalize(statement)
			return nil
		}
		defer { sqlite3_finalize(statement) }

		var locations: [Int64: BlobLocation] = [:]
		while sqlite3_step(statement) == SQLITE_ROW {
			let key = sqlite3_column_int64(statement, 0)
			let length = Int(sqlite3_column_bytes(statement, 1))
			guard length > 0, let raw = sqlite3_column_blob(statement, 1) else {
				locations[key] = .noPayload
				continue
			}
			let bytes = raw.assumingMemoryBound(to: UInt8.self)
			switch bytes[0] {
			case 0x02:
				// `0x02` + NUL-terminated file name.
				let name = UnsafeBufferPointer(start: bytes + 1, count: length - 1)
					.prefix { $0 != 0 }
				guard !name.isEmpty else {
					locations[key] = .noPayload
					continue
				}
				let url = externalDirectory.appendingPathComponent(String(decoding: name, as: UTF8.self))
				let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).flatMap { $0 }.map(Int64.init) ?? 0
				locations[key] = .externalFile(url, size: size)
			case 0x01:
				// `0x01` + the bytes inline in the row.
				locations[key] = .inline(size: Int64(length - 1))
			default:
				// An encoding this build doesn't know. Leaving the item out means
				// it is simply retried later instead of being written off as empty.
				continue
			}
		}
		guard !locations.isEmpty else { return nil }
		self.locations = locations
	}

	/// `nil` when the store has nothing to say about this object (unknown
	/// encoding, or a primary key that could not be parsed); callers leave
	/// those items untouched so a later build can pick them up.
	func location(for objectID: NSManagedObjectID) -> BlobLocation? {
		guard let key = Self.primaryKey(of: objectID) else { return nil }
		return locations[key]
	}

	/// Core Data stores the primary key as the last path component of the
	/// object ID's URI (`x-coredata://…/StoredItem/p12`).
	static func primaryKey(of objectID: NSManagedObjectID) -> Int64? {
		guard !objectID.isTemporaryID else { return nil }
		let last = objectID.uriRepresentation().lastPathComponent
		guard last.hasPrefix("p") else { return nil }
		return Int64(last.dropFirst())
	}

	/// Read-only is enough, but a WAL store may need to touch its `-shm` file
	/// to be readable, which read-only handles refuse; falling back to
	/// read/write keeps that working without ever writing.
	private static func openReadOnly(_ url: URL) -> OpaquePointer? {
		var db: OpaquePointer?
		if sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK {
			return db
		}
		if let db { sqlite3_close(db) }
		var retry: OpaquePointer?
		if sqlite3_open_v2(url.path, &retry, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK {
			return retry
		}
		if let retry { sqlite3_close(retry) }
		return nil
	}
}
