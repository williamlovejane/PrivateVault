//
//  GalleryView+Items.swift
//  PrivateVault
//
//  Created by Emilio Peláez on 27/2/21.
//

import Shared
import ImportScreens
import ItemViews
import Persistence
import Photos
import SharedUI
import SwiftUI
import UIKit

extension GalleryView {
	
	func contextMenu(for item: StoredItem) -> some View {
		Group {
			Button {
				currentSheet = .itemEdit(item)
			} label: {
				Text(L("Edit"))
				Image(systemName: "square.and.pencil")
			}
			Button {
				share(item)
			} label: {
				Text(L("Share"))
				Image(systemName: "square.and.arrow.up")
			}
			Button {
				currentSheet = .folderSelection(item)
			} label: {
				Text(L("Move"))
				Image(systemName: "folder.badge.plus")
			}
			Divider()
			Button {
				currentAlert = .deleteItemConfirmation(item)
			} label: {
				Text(L("Delete"))
				Image(systemName: "trash")
			}
		}
	}
	
	func select(_ item: StoredItem, list: [StoredItem]) {
		withAnimation {
			if multipleSelection {
				if selectedItems.contains(item) {
					selectedItems.remove(item)
				} else {
					selectedItems.insert(item)
				}
		} else if item.dataType == .url, let url = item.remoteUrl {
			// Website items open as standalone pages (no browser chrome),
			// reusing the already-open page for the same site. Remember the URL
			// so the full browser can pick it up after the page is closed.
			appState.lastSiteURL = url
			openSite = OpenSite(url: url)
		} else {
				previewSelection = PreviewSelection(item: item, list: list)
			}
		}
	}
	
	/// Items currently visible in the grid (current folder + active filters),
	/// matching what the user sees and can tap.
	var visibleItems: [StoredItem] {
		let request = StoredItem.fetchRequest()
		request.predicate = NSPredicate(format: "folder == %@", currentFolder ?? NSNull())
		let all = (try? persistenceController.context.fetch(request)) ?? []
		return all.filter(filter.apply).sorted(by: settings.sort.apply)
	}
	
	var allItemsSelected: Bool {
		!visibleItems.isEmpty && visibleItems.allSatisfy { selectedItems.contains($0) }
	}
	
	func toggleSelectAll() {
		withAnimation {
			if allItemsSelected {
				selectedItems = []
			} else {
				selectedItems = Set(visibleItems)
			}
		}
		guard settings.sound else { return }
		SoundEffect.open.play()
	}
	
	func moveSelectedItems() {
		guard !selectedItems.isEmpty else {
			guard settings.sound else { return }
			SoundEffect.failure.play()
			return
		}
		currentSheet = .batchFolderSelection(selectedItems)
		guard settings.sound else { return }
		SoundEffect.open.play()
	}
	
	func share(_ item: StoredItem) {
		if item.dataType != .url {
			diskStore.add(item) { result in
				switch result {
				case let .success(diskItem):
					self.sharedDiskItems = [diskItem]
					self.currentSheet = .share([diskItem.url])
				case .failure: break
				}
			}
		} else if let url = item.remoteUrl {
			currentSheet = .share([url])
		}
	}
	
	func delete(_ item: StoredItem) {
		delete([item])
	}
	
	func delete(_ items: Set<StoredItem>) {
		persistenceController.delete(items.map { $0 })
		withAnimation {
			multipleSelection = false
			selectedItems = []
		}
	}
	
	func quickLookView(_ selection: PreviewSelection) -> some View {
		Group {
			switch selection {
			case let .url(url): SafariView(url: url)
			case let .quickLook(selection):
			if selection.selectedItemIsVideo {
				VideoPlayerView(store: diskStore, selection: selection)
			} else {
				QuickLookView(store: diskStore, selection: selection)
			}
			}
		}
		.ignoresSafeArea()
	}
	
	func selectType(_ type: FileTypePickerView.FileType) {
		switch type {
		case .camera: requestCameraAuthorization()
		case .album: showPhotosPicker = true
		case .document: showFileImporter = true
		case .scan: currentSheet = .documentScanner
		case .clipboard: importFromClipboard()
		case .website: currentSheet = .addURL
		case .folder: currentSheet = .addNewFolder
		}
	}
	
	func requestCameraAuthorization() {
		switch AVCaptureDevice.authorizationStatus(for: .video) {
		case .authorized: currentSheet = .cameraPicker
		case .notDetermined: AVCaptureDevice.requestAccess(for: .video) { _ in }
		default: showPermissionAlert = true
		}
	}
	
	func importFromClipboard() {
		let clipboard = UIPasteboard.general
		guard clipboard.numberOfItems > 0 else {
			currentAlert = .emptyClipboard
			return
		}
		persistenceController.receiveItems(clipboard.itemProviders, folder: appState.currentFolder)
	}
}
