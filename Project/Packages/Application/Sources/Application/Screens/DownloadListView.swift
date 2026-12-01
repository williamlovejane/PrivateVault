//
//  DownloadListView.swift
//  PrivateVault
//
//  Dedicated page for web downloads. Tasks can be paused, resumed or removed,
//  and the destination folder can be changed before a download completes.
//  Multiple tasks can be selected and deleted at once.
//

import CoreData
import FolderEditor
import Persistence
import Shared
import SwiftUI

public struct DownloadListView: View {
	@Environment(\.dismiss) private var dismiss
	@ObservedObject private var downloads = DownloadManager.shared

	@FetchRequest(
		sortDescriptors: [NSSortDescriptor(keyPath: \Folder.name, ascending: true)]
	) private var folders: FetchedResults<Folder>

	@State private var showFolderPicker = false
	@State private var isSelecting = false
	@State private var selectedIDs: Set<UUID> = []
	@State private var confirmBulkDelete = false

	public init() {}

	public var body: some View {
		NavigationStack {
			Group {
				if downloads.tasks.isEmpty {
					VStack(spacing: 12) {
						Image(systemName: "arrow.down.circle")
							.font(.system(size: 44))
							.foregroundColor(.secondary)
						Text(L("No download tasks"))
							.font(.headline)
						Text(L("Downloads started in websites appear here."))
							.font(.caption)
							.foregroundColor(.secondary)
							.multilineTextAlignment(.center)
					}
					.frame(maxWidth: .infinity, maxHeight: .infinity)
				} else {
					List {
						Section(header: Text(L("Save To"))) {
							Button {
								showFolderPicker = true
							} label: {
								HStack {
									Label(destinationName, systemImage: "folder")
									Spacer()
									Image(systemName: "chevron.right")
										.font(.footnote.weight(.semibold))
										.foregroundColor(Color(.tertiaryLabel))
								}
							}
							.foregroundColor(.primary)
						}
						Section(header: Text(L("Tasks"))) {
							ForEach(downloads.tasks) { task in
								DownloadTaskRow(task: task,
								                downloads: downloads,
								                isSelecting: isSelecting,
								                isSelected: selectedIDs.contains(task.id)) {
									toggleSelection(task.id)
								}
							}
						}
					}
					.listStyle(InsetGroupedListStyle())
				}
			}
			.navigationTitle(L("Downloads"))
			.toolbar {
				ToolbarItem(placement: .navigationBarLeading) {
					if !downloads.tasks.isEmpty {
						Button(isSelecting ? L("Done") : L("Select")) {
							withAnimation {
								isSelecting.toggle()
								selectedIDs.removeAll()
							}
						}
					}
				}
				ToolbarItem(placement: .confirmationAction) {
					if isSelecting {
						Button(role: .destructive) {
							confirmBulkDelete = true
						} label: {
							Text(L("Delete Selected"))
						}
						.disabled(selectedIDs.isEmpty)
					} else {
						Button(L("Done")) { dismiss() }
					}
				}
			}
			.sheet(isPresented: $showFolderPicker) {
				DownloadFolderPickerView(currentIdentifier: downloads.destinationFolderIdentifier) { folder in
					downloads.destinationFolderIdentifier = folder?.identifier
					showFolderPicker = false
				}
			}
			.alert(L("Delete Selected Downloads"), isPresented: $confirmBulkDelete) {
				Button(L("Delete"), role: .destructive) {
					downloads.remove(ids: selectedIDs)
					selectedIDs.removeAll()
					isSelecting = false
				}
				Button(L("Cancel"), role: .cancel) {}
			} message: {
				Text(String(format: L("Delete %lld selected downloads and their files? This cannot be undone."),
				            selectedIDs.count))
			}
		}
	}

	private func toggleSelection(_ id: UUID) {
		if selectedIDs.contains(id) { selectedIDs.remove(id) } else { selectedIDs.insert(id) }
	}

	private var destinationName: String {
		guard let identifier = downloads.destinationFolderIdentifier else { return L("Vault Root") }
		return folders.first { $0.identifier == identifier }?.name ?? L("Vault Root")
	}
}

private struct DownloadTaskRow: View {
	let task: DownloadTaskInfo
	@ObservedObject var downloads: DownloadManager
	let isSelecting: Bool
	let isSelected: Bool
	let toggleSelection: () -> Void
	@State private var showRetryConfirm = false
	@State private var showDeleteConfirm = false

	var body: some View {
		Group {
			if isSelecting {
				rowContent
					.contentShape(Rectangle())
					.onTapGesture(perform: toggleSelection)
			} else {
				// Do not install a row-level tap gesture in normal mode: it can
				// swallow taps on the nested Pause/Resume/Retry/Delete buttons.
				rowContent
			}
		}
	}

	private var rowContent: some View {
		HStack(spacing: 12) {
			if isSelecting {
				Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
					.foregroundColor(isSelected ? .accentColor : .secondary)
					.onTapGesture(perform: toggleSelection)
			}
			content
		}
	}

	@ViewBuilder
	private var content: some View {
		VStack(alignment: .leading, spacing: 8) {
			HStack(alignment: .firstTextBaseline) {
				Text(task.fileName)
					.font(.subheadline.weight(.semibold))
					.lineLimit(1)
				Spacer()
				Text(statusTitle)
					.font(.caption)
					.foregroundColor(statusColor)
			}
			if task.state == .downloading {
				ProgressView(value: task.progress)
			}
			HStack {
				Text("\(downloads.formattedBytes(task.receivedBytes)) / \(downloads.formattedBytes(task.totalBytes))")
					.font(.caption)
					.foregroundColor(.secondary)
				Spacer()
				if let error = task.errorMessage {
					Text(error)
						.font(.caption2)
						.foregroundColor(.red)
						.lineLimit(1)
				}
			}
				if !isSelecting {
					HStack(spacing: 20) {
						switch task.state {
						case .downloading:
							Button(L("Pause")) { downloads.pause(id: task.id) }
						case .paused:
							Button(L("Resume")) { downloads.resume(id: task.id) }
						case .failed:
							Button(L("Retry")) { showRetryConfirm = true }
						case .completed:
							EmptyView()
						}
						Spacer(minLength: 24)
						Button(role: .destructive) {
							showDeleteConfirm = true
						} label: {
							Text(L("Delete"))
						}
					}
					.font(.footnote)
					.buttonStyle(.plain)
					.alert(L("Retry Download?"), isPresented: $showRetryConfirm) {
						Button(L("Retry"), role: .destructive) {
							downloads.retry(id: task.id)
						}
						Button(L("Cancel"), role: .cancel) {}
					} message: {
						Text(L("Partial temporary data will be discarded and the download restarts from the beginning. The task stays in this list."))
					}
					.alert(L("Delete Download?"), isPresented: $showDeleteConfirm) {
						Button(L("Delete"), role: .destructive) {
							downloads.remove(id: task.id)
						}
						Button(L("Cancel"), role: .cancel) {}
					} message: {
						Text(L("The task and its temporary files will be removed. This cannot be undone."))
					}
				}
		}
		.padding(.vertical, 4)
	}

	private var statusTitle: String {
		switch task.state {
		case .downloading: return L("Downloading")
		case .paused: return L("Paused")
		case .completed: return L("Completed")
		case .failed: return L("Failed")
		}
	}

	private var statusColor: Color {
		switch task.state {
		case .downloading: return .accentColor
		case .paused: return .secondary
		case .completed: return .green
		case .failed: return .red
		}
	}
}

private struct DownloadFolderPickerView: View {
	@Environment(\.dismiss) private var dismiss
	let currentIdentifier: String?
	let onSelect: (Folder?) -> Void

	@FetchRequest(
		sortDescriptors: [NSSortDescriptor(keyPath: \Folder.name, ascending: true)],
		predicate: NSPredicate(format: "parent == nil"),
		animation: .default
	) private var folders: FetchedResults<Folder>

	var body: some View {
		NavigationStack {
			List {
				Button {
					onSelect(nil)
					dismiss()
				} label: {
					FolderListItem(name: L("Vault Root"),
					               isSelected: currentIdentifier == nil,
					               isSelectable: true) {}
				}
				.buttonStyle(.plain)
				if folders.isEmpty {
					Text(L("No Folders"))
						.foregroundColor(.secondary)
				} else {
					OutlineGroup(Array(folders), id: \.identifier, children: \.children) { folder in
						FolderListItem(name: folder.name ?? L("Untitled Folder"),
						               isSelected: folder.identifier == currentIdentifier,
						               isSelectable: true) {
							onSelect(folder)
							dismiss()
						}
					}
				}
			}
			.navigationTitle(L("Select Folder"))
			.toolbar {
				ToolbarItem(placement: .cancellationAction) {
					Button(L("Cancel")) { dismiss() }
				}
			}
		}
	}
}
