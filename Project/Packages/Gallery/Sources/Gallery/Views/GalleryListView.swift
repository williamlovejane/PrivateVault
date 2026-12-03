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
	/// How many items share each content hash, for the rows currently listed.
	/// Hashes appearing once (or not yet fingerprinted) are absent.
	let duplicateCounts: [String: Int]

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
	            duplicateCounts: [String: Int] = [:],
	            contextMenu: @escaping (StoredItem) -> M,
	            folderContextMenu: @escaping (Folder) -> N) {
		self.folders = folders
		self.items = items
		self.duplicateCounts = duplicateCounts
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
					               subtitle: subtitle(for: item),
					               duplicateCount: duplicateCount(for: item),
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
	}

	private func selection(for item: StoredItem) -> GalleryGridCell.Selection {
		guard multipleSelection else { return .disabled }
		return selectedItems.contains(item) ? .selected : .unselected
	}

	/// Size line under the name. Website entries carry no payload, so they get
	/// no second line at all (their row stays as compact as it was) — except a
	/// disguised one, which is presented as a photo and should show a size
	/// like every other row.
	private func subtitle(for item: StoredItem) -> String? {
		guard item.isCamouflaged || item.dataType != .url, item.size > 0 else { return nil }
		return ByteSize.string(item.size)
	}

	private func duplicateCount(for item: StoredItem) -> Int {
		guard let hash = item.contentHash, !hash.isEmpty else { return 0 }
		return duplicateCounts[hash] ?? 0
	}
}

struct GalleryListRow<Icon: View>: View {
	let title: String
	let subtitle: String?
	/// Number of copies of this file in the current folder. 0 or 1 means the
	/// row is not marked as a duplicate.
	let duplicateCount: Int
	let selection: GalleryGridCell.Selection
	let iconSide: CGFloat
	let icon: Icon

	init(title: String,
	     subtitle: String? = nil,
	     duplicateCount: Int = 0,
	     selection: GalleryGridCell.Selection,
	     iconSide: CGFloat,
	     @ViewBuilder icon: () -> Icon) {
		self.title = title
		self.subtitle = subtitle
		self.duplicateCount = duplicateCount
		self.selection = selection
		self.iconSide = iconSide
		self.icon = icon()
	}

	var body: some View {
		HStack(spacing: 12) {
			icon
				.padding(2)
				.frame(width: iconSide, height: iconSide)
			VStack(alignment: .leading, spacing: 3) {
				// No line limit: the whole file name stays visible and wraps when
				// it's too long for a single line.
				Text(title)
					.font(.body)
					.foregroundColor(.primary)
					.multilineTextAlignment(.leading)
					.fixedSize(horizontal: false, vertical: true)
					.frame(maxWidth: .infinity, alignment: .leading)
					.layoutPriority(1)
				if subtitle != nil || duplicateCount > 1 {
					HStack(spacing: 6) {
						if let subtitle {
							Text(subtitle)
								.font(.caption)
								.foregroundColor(.secondary)
						}
						if duplicateCount > 1 {
							Text(String(format: L("Duplicate ×%lld"), duplicateCount))
								.font(.caption2.weight(.semibold))
								.foregroundColor(.orange)
								.padding(.horizontal, 6)
								.padding(.vertical, 1)
								.background(Capsule().fill(Color.orange.opacity(0.15)))
						}
					}
				}
			}
			if selection != .disabled {
				ItemSelectionView(selected: selection == .selected)
			}
		}
		.padding(.horizontal, 14)
		.padding(.vertical, 7)
		.background(selection == .selected ? Color.accentColor.opacity(0.12) : Color.clear)
	}
}
