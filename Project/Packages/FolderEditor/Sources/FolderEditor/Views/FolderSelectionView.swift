//
//  FolderSelectionView.swift
//  PrivateVault
//
//  Created by Elena Meneghini on 05/08/2021.
//

import Shared
import CoreData
import ItemViews
import Persistence
import SwiftUI

public struct FolderSelectionView: View {
	let item: Nestable
	
	@EnvironmentObject private var persistenceController: PersistenceManager
	@Environment(\.presentationMode) var presentationMode
	
	public init(item: Nestable) {
		self.item = item
	}
	
	@FetchRequest(
		sortDescriptors: [NSSortDescriptor(keyPath: \Folder.name, ascending: true)],
		predicate: NSPredicate(format: "parent == nil"),
		animation: .default
	) private var folders: FetchedResults<Folder>
	
	public var body: some View {
		NavigationView {
			Group {
				if folders.isEmpty {
					VStack {
						FolderIconView()
							.frame(height: 50)
						Text(L("No Folders"))
							.foregroundColor(.secondary)
							.font(.headline)
					}
				} else {
					List(Array(folders), children: \.children) { folder in
						FolderListItem(name: folder.name ?? "Untitled Folder",
						               isSelected: item.belongs(to: folder),
						               isSelectable: item.canBelong(to: folder)) {
							didSelectFolder(folder)
						}
					}
				}
			}
			
			.navigationTitle(L("Add to Folder"))
			.toolbar {
				ToolbarItem(placement: .navigationBarLeading) {
					Button {
						presentationMode.wrappedValue.dismiss()
					}
					label: {
						Image(systemName: "xmark.circle.fill")
					}
				}
			}
		}
	}
	
	func didSelectFolder(_ folder: Folder) {
		if item.belongs(to: folder) {
			item.remove(from: folder)
		} else {
			item.add(to: folder)
		}
		persistenceController.save()
	}
}

struct FolderSelectionView_Previews: PreviewProvider {
	static let preview = PreviewEnvironment()
	
	static var previews: some View {
		FolderSelectionView(item: preview.item)
	}
}
