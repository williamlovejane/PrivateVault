//
//  GalleryView+Enums.swift
//  PrivateVault
//
//  Created by Emilio Peláez on 1/3/21.
//

import Foundation
import Persistence

extension GalleryView {
	enum SheetItem: Identifiable {
		case tags
		case settings
		case cameraPicker
		case documentScanner
		case share([Any])
		case itemEdit(StoredItem)
		case addNewFolder
		case editFolder(Folder)
		case folderSelection(Nestable)
		case batchFolderSelection(Set<StoredItem>)
		case addURL
		case downloads

		var id: Int {
			switch self {
			case .tags: return 0
			case .settings: return 1
			case .cameraPicker: return 3
			case .documentScanner: return 5
			case .share: return 6
			case .itemEdit: return 7
			case .addNewFolder: return 8
			case .editFolder: return 9
			case .folderSelection: return 10
			case .batchFolderSelection: return 11
			case .addURL: return 12
			case .downloads: return 13
			}
		}
	}
	
	enum AlertItem: Identifiable {
		case showPermissionAlert
		case deleteItemConfirmation(StoredItem)
		case deleteItemsConfirmation(Set<StoredItem>)
		case emptyClipboard
		case persistenceError(String)
		case persistenceFatalError(String)
		case importErrors([ImportError])
	case deleteFolderConfirmation(Folder)
	case deleteDuplicatesConfirmation(duplicates: [StoredItem], groups: Int, folders: Int, bytes: Int64)
	case noDuplicatesFound
	case fingerprintsInProgress(completed: Int, total: Int)
	
	var id: Int {
		switch self {
		case .showPermissionAlert: return 0
		case .deleteItemConfirmation: return 1
		case .deleteItemsConfirmation: return 2
		case .emptyClipboard: return 3
		case .persistenceError: return 4
		case .persistenceFatalError: return 5
		case .importErrors: return 6
		case .deleteFolderConfirmation: return 7
		case .deleteDuplicatesConfirmation: return 8
		case .noDuplicatesFound: return 9
		case .fingerprintsInProgress: return 10
		}
	}
	}
}

extension GalleryView.SheetItem: Equatable {
	static func ==(lhs: GalleryView.SheetItem, rhs: GalleryView.SheetItem) -> Bool {
		lhs.id == rhs.id
	}
}
