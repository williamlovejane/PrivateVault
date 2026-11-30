//
//  StorageInspectorView.swift
//  PrivateVault
//
//  Inspects the app's on-disk storage, including Core Data's hidden
//  _EXTERNAL_DATA directory. Shows real disk usage, lets the user browse every
//  raw file (size + modification date), and flags media blobs that are no
//  longer referenced by the database — e.g. leftovers from an interrupted
//  import that crashed before Core Data committed its save.
//
//  All disk work runs on a background queue; the UI keeps showing the previous
//  results (or a lightweight loading row on first run) while scanning.
//

import Foundation
import Persistence
import SwiftUI

// MARK: - Formatting helpers (file-scope private, shared by the nested views)

private func formatBytes(_ bytes: Int64) -> String {
	let formatter = ByteCountFormatter()
	formatter.countStyle = .file
	return formatter.string(fromByteCount: bytes)
}

private let storageDateFormatter: DateFormatter = {
	let formatter = DateFormatter()
	formatter.dateStyle = .medium
	formatter.timeStyle = .short
	return formatter
}()

// MARK: - Main view

struct StorageInspectorView: View {
	fileprivate struct StorageFile: Identifiable {
		enum Category: String {
			case database
			case media
			case other
		}

		let url: URL
		let name: String
		let size: Int64
		let modified: Date?
		let category: Category

		var id: String { url.path }
		var isProtected: Bool { category == .database }
	}

	@State private var files: [StorageFile] = []
	@State private var referencedNames: Set<String> = []
	// Keep these separate: `isScanning` is the in-flight flag used by rescan(),
	// `hasScanned` tells the UI that the first pass has finished (even if no
	// files were found). Starting with isScanning = true made the first
	// onAppear() call to rescan() bail out immediately and spin forever.
	@State private var isScanning = false
	@State private var hasScanned = false
	@State private var isDeleting = false
	@State private var fileToDelete: StorageFile?
	@State private var showDeleteConfirm = false
	@State private var showDeleteAllConfirm = false
	@State private var deleteError: String?

	var body: some View {
		List {
			Section(header: Text("Usage")) {
				if (isScanning || !hasScanned) && files.isEmpty {
					HStack {
						ProgressView()
						Text("Scanning storage…")
							.foregroundColor(.secondary)
					}
				} else {
					HStack(spacing: 12) {
						Image(systemName: "internaldrive")
							.font(.title2)
							.foregroundColor(.blue)
							.frame(width: 30)
						VStack(alignment: .leading, spacing: 2) {
							Text("Total on disk")
							Text("\(files.count) files")
								.font(.caption)
								.foregroundColor(.secondary)
						}
						Spacer()
						Text(formatBytes(totalSize))
							.font(.title3.weight(.semibold))
					}

					usageRow(title: "Database", size: size(of: .database), color: .purple, icon: "cylinder.split.1x2")
					usageRow(title: "Media files", size: size(of: .media), color: .blue, icon: "photo.stack")
					usageRow(title: "Other", size: size(of: .other), color: .gray, icon: "doc")

					if !orphanFiles.isEmpty {
						NavigationLink {
							OrphanListView(files: orphanFiles, referencedNames: referencedNames) { file in
								fileToDelete = file
								showDeleteConfirm = true
							}
						} label: {
							orphanRow
						}

						Button(role: .destructive) {
							showDeleteAllConfirm = true
						} label: {
							HStack(spacing: 12) {
								Image(systemName: "trash")
									.foregroundColor(.red)
									.frame(width: 30)
								Text("Delete All Orphans")
								Spacer()
								Text("\(orphanFiles.count)")
									.foregroundColor(.secondary)
							}
						}
					}
				}
			}

			Section(
				header: Text("Raw Files"),
				footer: Text("Sorted by modification date, newest first. Videos live as extension-less files in a hidden folder, which is why the Files app never shows them as videos. Files with an ⚠️ aren't referenced by the vault database.")
			) {
				if (isScanning || !hasScanned) && files.isEmpty {
					HStack {
						ProgressView()
						Text("Loading files…")
							.foregroundColor(.secondary)
					}
				} else if files.isEmpty {
					Text("No files found").foregroundColor(.secondary)
				} else {
					ForEach(files) { file in
						NavigationLink {
							FileDetailView(file: file, referencedNames: referencedNames) {
								fileToDelete = file
								showDeleteConfirm = true
							}
						} label: {
							fileRow(file)
						}
					}
				}
			}
		}
		.navigationTitle("Storage")
		.navigationBarTitleDisplayMode(.inline)
		.toolbar {
			ToolbarItem(placement: .navigationBarTrailing) {
				Button { rescan() } label: {
					Image(systemName: isScanning ? "arrow.triangle.2.circlepath" : "arrow.clockwise")
				}
			}
		}
		.onAppear(perform: rescan)
		.alert("Delete File?", isPresented: $showDeleteConfirm) {
			Button("Delete", role: .destructive) { performDelete() }
			Button("Cancel", role: .cancel) {}
		} message: {
			Text("This permanently removes the file from disk. If the file is still used by an item in your vault, that item will stop working.")
		}
		.alert("Delete All Orphaned Files?", isPresented: $showDeleteAllConfirm) {
			Button("Delete \(orphanFiles.count) Files", role: .destructive) { deleteAllOrphans() }
			Button("Cancel", role: .cancel) {}
		} message: {
			Text("This permanently removes \(orphanFiles.count) unreferenced files totaling \(formatBytes(orphanSize)). This cannot be undone.")
		}
		.alert(
			"Delete Failed",
			isPresented: Binding(get: { deleteError != nil }, set: { if !$0 { deleteError = nil } })
		) {
			Button("OK", role: .cancel) {}
		} message: {
			Text(deleteError ?? "")
		}
		.overlay {
			if isDeleting {
				ZStack {
					Color.black.opacity(0.35).ignoresSafeArea()
					VStack(spacing: 14) {
						ProgressView()
						Text("Deleting files…")
							.foregroundColor(.primary)
					}
					.padding(24)
					.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
				}
			}
		}
	}

	// MARK: Computed

	private var totalSize: Int64 { files.reduce(0) { $0 + $1.size } }

	private func size(of category: StorageFile.Category) -> Int64 {
		files.filter { $0.category == category }.reduce(0) { $0 + $1.size }
	}

	private var orphanFiles: [StorageFile] { files.filter { isOrphan($0) } }

	private var orphanSize: Int64 { orphanFiles.reduce(0) { $0 + $1.size } }

	private func isOrphan(_ file: StorageFile) -> Bool {
		guard file.category == .media else { return false }
		return !referencedNames.contains(file.name)
	}

	// MARK: Rows

	private var orphanRow: some View {
		HStack(spacing: 12) {
			Image(systemName: "exclamationmark.triangle.fill")
				.foregroundColor(.orange)
				.frame(width: 30)
			VStack(alignment: .leading, spacing: 2) {
				Text("Possible orphaned files")
				Text("Not found in the vault database")
					.font(.caption)
					.foregroundColor(.secondary)
			}
			Spacer()
			VStack(alignment: .trailing, spacing: 2) {
				Text(formatBytes(orphanSize))
				Text("\(orphanFiles.count) files")
					.font(.caption)
					.foregroundColor(.secondary)
			}
		}
	}

	private func usageRow(title: String, size: Int64, color: Color, icon: String) -> some View {
		HStack(spacing: 12) {
			Image(systemName: icon)
				.foregroundColor(color)
				.frame(width: 30)
			Text(title)
			Spacer()
			Text(formatBytes(size))
				.foregroundColor(.secondary)
		}
	}

	private func fileRow(_ file: StorageFile) -> some View {
		HStack(spacing: 12) {
			Image(systemName: icon(for: file))
				.foregroundColor(color(for: file))
				.frame(width: 26)
			VStack(alignment: .leading, spacing: 2) {
				Text(file.name)
					.font(.system(.body, design: .monospaced))
					.lineLimit(1)
					.truncationMode(.middle)
				if let date = file.modified {
					Text(storageDateFormatter.string(from: date))
						.font(.caption)
						.foregroundColor(.secondary)
				}
			}
			Spacer(minLength: 4)
			if isOrphan(file) {
				Image(systemName: "exclamationmark.triangle.fill")
					.foregroundColor(.orange)
			}
			Text(formatBytes(file.size))
				.foregroundColor(.secondary)
		}
	}

	private func icon(for file: StorageFile) -> String {
		switch file.category {
		case .database: return "cylinder.split.1x2"
		case .media: return "doc.fill"
		case .other: return "doc"
		}
	}

	private func color(for file: StorageFile) -> Color {
		switch file.category {
		case .database: return .purple
		case .media: return .blue
		case .other: return .gray
		}
	}

	// MARK: Scanning (background)

	private func rescan() {
		guard !isScanning else { return }
		isScanning = true
		hasScanned = false
		let root = URL.container

		DispatchQueue.global(qos: .userInitiated).async {
			let scanned = Self.scanFiles(in: root)
			let referenced = Self.referencedNames(in: root, files: scanned)

			DispatchQueue.main.async {
				self.files = scanned
				self.referencedNames = referenced
				self.hasScanned = true
				self.isScanning = false
			}
		}
	}

	/// Uses a single directory enumeration that pre-fetches size/date via
	/// `includingPropertiesForKeys`, instead of a separate stat() per file.
	/// Returns relative counts keyed by normalized path so we don't hold URLs
	/// across threads longer than needed.
	private static func scanFiles(in root: URL) -> [StorageFile] {
		let fm = FileManager.default
		let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey, .isDirectoryKey]

		guard let enumerator = fm.enumerator(
			at: root,
			includingPropertiesForKeys: Array(keys),
			options: [],
			errorHandler: nil
		) else { return [] }

		var scanned: [StorageFile] = []
		for case let url as URL in enumerator {
			guard let values = try? url.resourceValues(forKeys: keys),
			      let isDirectory = values.isDirectory,
			      !isDirectory else { continue }

			let name = url.lastPathComponent
			let loweredPath = url.path.lowercased()
			var category: StorageFile.Category = .other
			if loweredPath.contains("external_data") || loweredPath.contains("_support") {
				category = .media
			} else if name.hasPrefix("Model.sqlite") {
				category = .database
			}

			scanned.append(StorageFile(
				url: url,
				name: name,
				size: Int64(values.fileSize ?? 0),
				modified: values.contentModificationDate,
				category: category
			))
		}
		return scanned.sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
	}

	/// Core Data external blobs are named with a UUID and the store keeps that
	/// UUID as a 36-byte ASCII string inside the sqlite BLOB (verified format:
	/// `0x02` + UUID + `0x00`). Instead of scanning the whole database once per
	/// file, walk the bytes a single time and collect UUID-shaped tokens, then
	/// intersect them with the names on disk. Mapped reads avoid copying a big
	/// WAL into memory.
	private static func referencedNames(in root: URL, files: [StorageFile]) -> Set<String> {
		let mediaNames = Set(files.filter { $0.category == .media }.map(\.name))
		guard !mediaNames.isEmpty else { return [] }

		var databaseData = Data()
		for name in ["Model.sqlite", "Model.sqlite-wal"] {
			if let data = try? Data(contentsOf: root.appendingPathComponent(name), options: .mappedIfSafe) {
				databaseData.append(data)
			}
		}
		guard !databaseData.isEmpty else { return [] }

		var referenced = Set<String>()
		databaseData.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
			let bytes = raw.bindMemory(to: UInt8.self)
			let dash: UInt8 = 0x2D
			var window: [UInt8] = []
			window.reserveCapacity(36)
			let isHexOrDash: (UInt8) -> Bool = { byte in
				(byte >= 0x30 && byte <= 0x39) ||   // 0-9
				(byte >= 0x41 && byte <= 0x46) ||   // A-F
				(byte >= 0x61 && byte <= 0x66) ||   // a-f
				byte == dash
			}

			for byte in bytes {
				guard isHexOrDash(byte) else {
					window.removeAll(keepingCapacity: true)
					continue
				}
				window.append(byte)
				if window.count > 36 { window.removeFirst() }
				guard window.count == 36,
				      window[8] == dash, window[13] == dash,
				      window[18] == dash, window[23] == dash,
				      let candidate = String(bytes: window, encoding: .utf8),
				      mediaNames.contains(candidate) else { continue }
				referenced.insert(candidate)
			}
		}
		return referenced
	}

	// MARK: Deleting

	private func performDelete() {
		guard let file = fileToDelete, !file.isProtected else {
			fileToDelete = nil
			return
		}
		do {
			try FileManager.default.removeItem(at: file.url)
			deleteError = nil
			fileToDelete = nil
			rescan()
		} catch {
			deleteError = error.localizedDescription
			fileToDelete = nil
		}
	}

	private func deleteAllOrphans() {
		let targets = orphanFiles.filter { !$0.isProtected }
		guard !targets.isEmpty else { return }
		isDeleting = true
		let urls = targets.map { $0.url }

		DispatchQueue.global(qos: .userInitiated).async {
			var failed = 0
			for url in urls {
				do { try FileManager.default.removeItem(at: url) }
				catch { failed += 1 }
			}
			DispatchQueue.main.async {
				self.isDeleting = false
				self.deleteError = failed > 0 ? "\(failed) file(s) could not be deleted." : nil
				self.rescan()
			}
		}
	}
}

// MARK: - File detail

private struct FileDetailView: View {
	let file: StorageInspectorView.StorageFile
	let referencedNames: Set<String>
	let onDelete: () -> Void

	var body: some View {
		Form {
			Section(header: Text("File")) {
				LabeledContent("Name") { Text(file.name) }
				LabeledContent("Size") { Text(formatBytes(file.size)) }
				LabeledContent("Exact size") { Text("\(file.size) bytes") }
				if let date = file.modified {
					LabeledContent("Modified") { Text(storageDateFormatter.string(from: date)) }
				}
				LabeledContent("Type") { Text(file.category.rawValue.capitalized) }
				if file.category == .media {
					LabeledContent("Status") {
						Text(referencedNames.contains(file.name) ? "Referenced" : "Not referenced")
							.foregroundColor(referencedNames.contains(file.name) ? .primary : .orange)
					}
				}
			}

			Section(header: Text("Location")) {
				Text(file.url.path)
					.font(.footnote)
					.textSelection(.enabled)
			}

			if file.category == .media && !referencedNames.contains(file.name) {
				Section {
					Text("This file could not be found in the vault database. It may be a leftover from an interrupted import and is likely safe to delete.")
						.font(.footnote)
						.foregroundColor(.orange)
				}
			}

			Section {
				Button(role: .destructive, action: onDelete) {
					Label("Delete File", systemImage: "trash")
				}
				.disabled(file.isProtected)
			} footer: {
				if file.isProtected {
					Text("Database files can't be deleted here — doing so would erase your whole vault.")
				} else {
					Text("Deleting is permanent. Only delete files you're sure aren't in use.")
				}
			}
		}
		.navigationTitle("File Details")
		.navigationBarTitleDisplayMode(.inline)
	}
}

// MARK: - Orphan list

private struct OrphanListView: View {
	let files: [StorageInspectorView.StorageFile]
	let referencedNames: Set<String>
	let onDelete: (StorageInspectorView.StorageFile) -> Void

	var body: some View {
		List {
			Section(
				header: Text("Possible Orphans"),
				footer: Text("These files were not found in the vault database — often leftovers from an import that crashed before Core Data saved. Deleting is permanent; make sure you don't need them.")
			) {
				ForEach(files) { file in
					NavigationLink {
						FileDetailView(file: file, referencedNames: referencedNames) { onDelete(file) }
					} label: {
						HStack {
							Image(systemName: "doc.fill")
								.foregroundColor(.orange)
							Text(file.name)
								.font(.system(.body, design: .monospaced))
								.lineLimit(1)
								.truncationMode(.middle)
							Spacer()
							Text(formatBytes(file.size))
								.foregroundColor(.secondary)
						}
					}
				}
			}
		}
		.navigationTitle("Orphaned Files")
		.navigationBarTitleDisplayMode(.inline)
	}
}
