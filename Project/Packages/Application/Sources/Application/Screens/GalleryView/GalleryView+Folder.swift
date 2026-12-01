//
//  GalleryView+Folder.swift
//  PrivateVault
//
//  Created by Elena Meneghini on 11/08/2021.
//

import Shared
import Persistence
import SwiftUI

extension GalleryView {
	func folderContextMenu(for folder: Folder) -> some View {
		Group {
			Button {
				currentSheet = .editFolder(folder)
			} label: {
				Text(L("Edit"))
				Image(systemName: "square.and.pencil")
			}
			Button {
				currentSheet = .folderSelection(folder)
			} label: {
				Text(L("Move"))
				Image(systemName: "folder.badge.plus")
			}
			Divider()
			Button {
				currentAlert = .deleteFolderConfirmation(folder)
			} label: {
				Text(L("Delete"))
				Image(systemName: "trash")
			}
		}
	}
	
	func deleteFolder(_ folder: Folder) {
		persistenceController.delete(folder)
	}
}
