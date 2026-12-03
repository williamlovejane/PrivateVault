//
//  ByteSize.swift
//  Shared
//
//  Human-readable file sizes shared by the gallery and the storage screens.
//

import Foundation

public enum ByteSize {
	/// File-style units (1 KB = 1000 bytes) so the numbers match what iOS
	/// shows in Settings. Negative values are clamped, unknown sizes render
	/// as a dash rather than "Zero KB".
	public static func string(_ bytes: Int64) -> String {
		guard bytes > 0 else { return "—" }
		let formatter = ByteCountFormatter()
		formatter.countStyle = .file
		formatter.allowedUnits = [.useKB, .useMB, .useGB]
		formatter.isAdaptive = true
		return formatter.string(fromByteCount: bytes)
	}
}
