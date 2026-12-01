//
//  GalleryListView.swift
//  PrivateVault
//
//  List layout: one row per folder/file, icon on the left and the complete
//  name on the right.
//

import ItemViews
import Middleware
import Persistence
import Shared
import SwiftUI

public struct GalleryListView<M: View, N: View>: View {
	@Binding var multipleSelection: Bool
	@Binding var selectedItems: Set<StoredItem>

	let folders: [Folder]
	let items: [StoredItem]

	let selectFolder: (Folder) -> Void
	let selectItem: (StoredItem) -> Void
	/// Invoked when the list is pulled down while already at the top.
	let onPullDown: () -> Void
	let contextMenu: (StoredItem) -> M
	let folderContextMenu: (Folder) -> N

	/// Size of the square icon shown at the leading edge of each row.
	private let iconSide: CGFloat = 38

	public init(folders: [Folder],
	            items: [StoredItem],
	            multipleSelection: Binding<Bool>,
	            selectedItems: Binding<Set<StoredItem>>,
	            selectFolder: @escaping (Folder) -> Void,
	            selectItem: @escaping (StoredItem) -> Void,
	            onPullDown: @escaping () -> Void = {},
	            contextMenu: @escaping (StoredItem) -> M,
	            folderContextMenu: @escaping (Folder) -> N) {
		self.folders = folders
		self.items = items
		self._multipleSelection = multipleSelection
		self._selectedItems = selectedItems
		self.selectFolder = selectFolder
		self.selectItem = selectItem
		self.onPullDown = onPullDown
		self.contextMenu = contextMenu
		self.folderContextMenu = folderContextMenu
	}

	public var body: some View {
		ScrollView {
			LazyVStack(spacing: 0) {
				ForEach(folders) { folder in
					GalleryListRow(title: folder.name ?? L("Untitled Folder"),
					               selection: .disabled,
					               iconSide: iconSide) {
						FolderIconView()
					}
					.contentShape(Rectangle())
					.onTapGesture { selectFolder(folder) }
					.contextMenu { folderContextMenu(folder) }
					Divider().padding(.leading, iconSide + 28)
				}
				ForEach(items) { item in
					GalleryListRow(title: item.name ?? L("Untitled"),
					               selection: selection(for: item),
					               iconSide: iconSide) {
						ItemPreview(item: item)
					}
					.contentShape(Rectangle())
					.onTapGesture { selectItem(item) }
					.contextMenu { contextMenu(item) }
					Divider().padding(.leading, iconSide + 28)
				}
			}
			.padding(.top, 2)
			.padding(.bottom, 69)
		}
		.refreshable { onPullDown() }
	}

	private func selection(for item: StoredItem) -> GalleryGridCell.Selection {
		guard multipleSelection else { return .disabled }
		return selectedItems.contains(item) ? .selected : .unselected
	}
}

struct GalleryListRow<Icon: View>: View {
	let title: String
	let selection: GalleryGridCell.Selection
	let iconSide: CGFloat
	let icon: Icon

	init(title: String,
	     selection: GalleryGridCell.Selection,
	     iconSide: CGFloat,
	     @ViewBuilder icon: () -> Icon) {
		self.title = title
		self.selection = selection
		self.iconSide = iconSide
		self.icon = icon()
	}

	var body: some View {
		HStack(spacing: 12) {
			icon
				.padding(2)
				.frame(width: iconSide, height: iconSide)
			// No line limit: the whole file name stays visible and wraps when
			// it's too long for a single line.
			Text(title)
				.font(.body)
				.foregroundColor(.primary)
				.multilineTextAlignment(.leading)
				.fixedSize(horizontal: false, vertical: true)
				.frame(maxWidth: .infinity, alignment: .leading)
				.layoutPriority(1)
			if selection != .disabled {
				ItemSelectionView(selected: selection == .selected)
			}
		}
		.padding(.horizontal, 14)
		.padding(.vertical, 7)
		.background(selection == .selected ? Color.accentColor.opacity(0.12) : Color.clear)
	}
}
