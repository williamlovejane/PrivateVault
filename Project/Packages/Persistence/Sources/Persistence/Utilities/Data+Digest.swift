//
//  Data+Digest.swift
//  Persistence
//
//  Content fingerprint used to recognise the same file imported twice.
//

import CryptoKit
import Foundation

public extension Data {
	/// Lowercase hex MD5 of the receiver.
	///
	/// MD5 is deliberate here: it is only compared against other files the
	/// user already imported, never used for authentication or integrity, and
	/// it is fast enough to hash multi-gigabyte videos on device.
	var md5Hex: String {
		Insecure.MD5.hash(data: self).map { String(format: "%02x", $0) }.joined()
	}
}

public enum FileDigest {
	/// MD5 of a file on disk, read in fixed-size chunks.
	///
	/// Matches `Data.md5Hex` byte for byte; it exists so multi-gigabyte blobs
	/// can be fingerprinted without ever being resident in memory.
	public static func md5(contentsOf url: URL, chunkSize: Int = 1 << 20) -> (hash: String, size: Int64)? {
		guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
		defer { try? handle.close() }

		var hasher = Insecure.MD5()
		var size: Int64 = 0
		while true {
			let chunk: Data
			do {
				guard let read = try handle.read(upToCount: chunkSize) else { break }
				chunk = read
			} catch {
				return nil
			}
			if chunk.isEmpty { break }
			hasher.update(data: chunk)
			size += Int64(chunk.count)
		}
		let hash = hasher.finalize().map { String(format: "%02x", $0) }.joined()
		return (hash, size)
	}
}
