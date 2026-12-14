//
//  GalleryGridView.swift
//  PrivateVault
//
//  Created by Emilio Peláez on 20/2/21.
//

import CoreData
import Middleware
import Persistence
import SwiftUI

public struct GalleryGridView<M: View, N: View>: View {
	
	@EnvironmentObject private var appState: AppState
	@EnvironmentObject private var settings: UserSettings
	@EnvironmentObject var filter: ItemFilter
	@Binding var multipleSelection: Bool
	@Binding var selectedItems: Set<StoredItem>
	
	let selection: (StoredItem, [StoredItem]) -> Void
	/// Invoked when the gallery is pulled down while already at the top.
	/// Used to summon the full browser.
	let onPullDown: () -> Void
	let contextMenu: (StoredItem) -> M
	let folderContextMenu: (Folder) -> N
	
	private var itemsFetchRequest: FetchRequest<StoredItem>
	private var foldersFetchRequest: FetchRequest<Folder>
	
	private let folder: Folder?
	
	private var items: FetchedResults<StoredItem> {
		itemsFetchRequest.wrappedValue
	}
	
	private var folders: FetchedResults<Folder> {
		foldersFetchRequest.wrappedValue
	}

	var sortedFolders: [Folder] {
		folders.sorted(by: settings.sort.apply)
	}
	
	var filteredItems: [StoredItem] {
		items.filter(filter.apply).sorted(by: settings.sort.apply)
	}

	/// Copies per content hash across the rows currently listed. Built from the
	/// in-memory objects (no blob access) so it is cheap enough to recompute on
	/// every body evaluation.
	private var duplicateCounts: [String: Int] {
		var counts: [String: Int] = [:]
		for item in filteredItems {
			guard let hash = item.contentHash, !hash.isEmpty else { continue }
			counts[hash, default: 0] += 1
		}
		return counts
	}
	
	public init(multipleSelection: Binding<Bool>, selectedItems: Binding<Set<StoredItem>>, folder: Folder?, selection: @escaping (StoredItem, [StoredItem]) -> Void, onPullDown: @escaping () -> Void = {}, contextMenu: @escaping (StoredItem) -> M, folderContextMenu: @escaping (Folder) -> N) {
		self._multipleSelection = multipleSelection
		self._selectedItems = selectedItems
		self.selection = selection
		self.onPullDown = onPullDown
		self.contextMenu = contextMenu
		self.folderContextMenu = folderContextMenu
		let itemsPredicate = NSPredicate(format: "folder == %@", folder ?? NSNull())
		let folderPredicate = NSPredicate(format: "parent == %@", folder ?? NSNull())
		itemsFetchRequest = FetchRequest<StoredItem>(entity: StoredItem.entity(), sortDescriptors: [NSSortDescriptor(keyPath: \StoredItem.timestamp, ascending: false)], predicate: itemsPredicate)
		foldersFetchRequest = FetchRequest<Folder>(entity: Folder.entity(), sortDescriptors: [NSSortDescriptor(keyPath: \Folder.name, ascending: false)], predicate: folderPredicate)
		self.folder = folder
	}
	
	public var body: some View {
		if items.isEmpty && folders.isEmpty && folder != nil {
			emptyState {
				EmptyFolderView()
					.frame(maxWidth: 280)
			}
		} else if items.isEmpty && folders.isEmpty {
			emptyState {
				EmptyGalleryView()
					.frame(maxWidth: 280)
			}
		} else if filteredItems.isEmpty && folders.isEmpty {
			emptyState {
				FilteredGalleryView {
					withAnimation { filter.clear() }
				}
				.frame(maxWidth: 280)
			}
		} else if settings.layout == .list {
			GalleryListView(folders: sortedFolders,
			                items: filteredItems,
			                multipleSelection: $multipleSelection,
			                selectedItems: $selectedItems,
			                selectFolder: { appState.currentFolder = $0 },
			                selectItem: { self.selection($0, filteredItems) },
			                onPullDown: onPullDown,
			                duplicateCounts: duplicateCounts,
			                contextMenu: contextMenu,
			                folderContextMenu: folderContextMenu)
		} else {
			ScrollView {
				// Folders and items share a single grid so they flow together
				// in the same rows instead of being laid out in separate blocks.
				LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: settings.columns), spacing: 4) {
					ForEach(sortedFolders) { folder in
						GalleryGridFolderCell(folder: folder, style: .folder)
							.contentShape(Rectangle())
							.onTapGesture {
								withAnimation { appState.currentFolder = folder }
							}
							.contextMenu { folderContextMenu(folder) }
					}
					ForEach(filteredItems) { item in
						GalleryGridCell(item: item, selection: selection(for: item))
							.onTapGesture { selection(item, filteredItems) }
							.contextMenu { contextMenu(item) }
					}
				}
				.padding(4)
				.padding(.bottom, 69)
			}
		}
	}
	
	func selection(for item: StoredItem) -> GalleryGridCell.Selection {
		guard multipleSelection else { return .disabled }
		return selectedItems.contains(item) ? .selected : .unselected
	}

	/// Empty galleries are wrapped in a scroll view so the screen keeps the same
	/// bounce as a populated gallery.
	private func emptyState<Content: View>(@ViewBuilder content: () -> Content) -> some View {
		let placeholder = content()
		return GeometryReader { proxy in
			ScrollView {
				ZStack {
					Color.clear
					placeholder
				}
				.frame(maxWidth: .infinity)
				.frame(minHeight: proxy.size.height + 1)
			}
		}
	}
}

struct GalleryGridView_Previews: PreviewProvider {
	static let preview = PreviewEnvironment()

	static var previews: some View {
		GalleryGridView(multipleSelection: .constant(false),
		                selectedItems: .constant([]),
		                folder: preview.folder,
		                selection: { _, _ in },
		                contextMenu: { _ in EmptyView() },
		                folderContextMenu: { _ in EmptyView() })
			.environment(\.managedObjectContext, preview.context)
			.environmentObject(preview.controller)
			.environmentObject(UserSettings())
	}
}
