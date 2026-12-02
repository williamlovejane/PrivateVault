//
//  MotaStorage.swift
//  Application
//
//  Save slots for the disguised game.
//
//  The engine (libs/utils.js) routes every save through `window.jsinterface`
//  when it exists — that hook exists so the game can run inside a native
//  shell. We answer it from Swift and keep the data in a plain JSON file, so
//  the game never touches IndexedDB (which is unreliable under a custom
//  scheme) and never writes anywhere near the vault's own store.
//

import Foundation

final class MotaStorage {
	private var store: [String: String]
	private let fileURL: URL
	private let queue = DispatchQueue(label: "com.privatevault.mota.storage", qos: .utility)

	/// `name` lets the entry editor run its own throwaway slot: playing a
	/// fresh game there must never overwrite the real save.
	init(name: String = "player.sav.json") {
		let support = (try? FileManager.default.url(for: .applicationSupportDirectory,
		                                            in: .userDomainMask,
		                                            appropriateFor: nil,
		                                            create: true))
			?? URL(fileURLWithPath: NSTemporaryDirectory())
		let folder = support.appendingPathComponent("Mota", isDirectory: true)
		try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		fileURL = folder.appendingPathComponent(name)

		if let data = try? Data(contentsOf: fileURL),
		   let decoded = try? JSONSerialization.jsonObject(with: data) as? [String: String] {
			store = decoded
		} else {
			store = [:]
		}
	}

	/// Injected into the page before any script runs, so the engine finds the
	/// previous session's saves on its very first read.
	func seedJSON() -> String {
		let data = (try? JSONSerialization.data(withJSONObject: store, options: [.sortedKeys])) ?? Data("{}".utf8)
		return String(data: data, encoding: .utf8) ?? "{}"
	}

	func set(_ value: String?, for key: String?) {
		guard let key else { return }
		store[key] = value ?? ""
		persist()
	}

	func remove(_ key: String?) {
		guard let key else { return }
		store.removeValue(forKey: key)
		persist()
	}

	func clear() {
		store.removeAll()
		persist()
	}

	private func persist() {
		let snapshot = store
		let url = fileURL
		queue.async {
			guard let data = try? JSONSerialization.data(withJSONObject: snapshot, options: [.sortedKeys]) else { return }
			try? data.write(to: url, options: .atomic)
		}
	}
}
