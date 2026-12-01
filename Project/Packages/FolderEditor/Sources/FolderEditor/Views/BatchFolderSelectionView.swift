//
//  BatchFolderSelectionView.swift
//  PrivateVault
//

import CoreData
import ItemViews
import Persistence
import SwiftUI

/// Moves a set of stored items into a single destination folder.
public struct BatchFolderSelectionView: View {
	let items: [StoredItem]
	let completion: () -> Void
	
	@EnvironmentObject private var persistenceController: PersistenceManager
	@Environment(\.presentationMode) var presentationMode
	
	@FetchRequest(
		sortDescriptors: [NSSortDescriptor(keyPath: \Folder.name, ascending: true)],
		predicate: NSPredicate(format: "parent == nil"),
		animation: .default
	) private var folders: FetchedResults<Folder>
	
	public init(items: [StoredItem], completion: @escaping () -> Void = {}) {
		self.items = items
		self.completion = completion
	}
	
	public var body: some View {
		NavigationView {
			Group {
				if folders.isEmpty {
					VStack {
						FolderShape()
							.folderStyle()
							.frame(width: 50, height: 50 / FolderShape.preferredAspectRatio)
						Text("No Folders")
							.foregroundColor(.secondary)
							.font(.headline)
					}
				} else {
					List(Array(folders), children: \.children) { folder in
						FolderListItem(name: folder.name ?? "Untitled Folder",
						               isSelected: false,
						               isSelectable: true) {
							didSelectFolder(folder)
						}
					}
				}
			}
			.navigationTitle("Move \(items.count) Items")
			.toolbar {
				ToolbarItem(placement: .navigationBarLeading) {
					Button {
						presentationMode.wrappedValue.dismiss()
					} label: {
						Image(systemName: "xmark.circle.fill")
					}
				}
			}
		}
	}
	
	func didSelectFolder(_ folder: Folder) {
		for item in items where !item.isDeleted {
			item.add(to: folder)
		}
		persistenceController.save()
		completion()
		presentationMode.wrappedValue.dismiss()
	}
}
