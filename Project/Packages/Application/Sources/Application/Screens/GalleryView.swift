//
//  GalleryView.swift
//  PrivateVault
//
//  Created by Emilio Peláez on 19/2/21.
//

import CoreData
import Gallery
import ImportScreens
import ItemViews
import Middleware
import Persistence
import PhotosUI
import Settings
import Shared
import SwiftUI

struct GalleryView: View {
	
	@EnvironmentObject var appState: AppState
	@EnvironmentObject var persistenceController: PersistenceManager
	@EnvironmentObject var settings: UserSettings
	@EnvironmentObject var diskStore: DiskStore
	@EnvironmentObject var filter: ItemFilter
	@State var dragOver = false
	@State var showLayoutMenu = false
	@State var showImageActionSheet = false
	@State var showPermissionAlert = false
	@State var showPhotosPicker = false
	@State var showFileImporter = false
	@State var pickedPhotos: [PhotosPickerItem] = []
	@State var showTags = demoTags
	@State var showProcessing = false
	@State var isSearching = false
	@State var multipleSelection = false
	@State var selectedItems: Set<StoredItem> = []
	@State var currentSheet: SheetItem?
	/// Disk-backed files created only for the active share sheet. They must be
	/// released when the sheet closes, otherwise their tmp copies accumulate.
	@State var sharedDiskItems: [DiskStore.Item] = []
	@State var currentAlert: AlertItem?
	@State var previewSelection: PreviewSelection?
	@State var itemBeingDeleted: StoredItem?
	@State var currentFolder: Folder?
	/// Website file currently opened as a standalone page (no browser chrome).
	@State var openSite: OpenSite?
	/// Disguised entry opened as a photo. Its real address is only reachable
	/// through the tap sequence inside that screen.
	@State var camouflagedItem: StoredItem?
	/// Cache of standalone website pages so reopening the same site reuses
	/// the already-loaded page instead of creating a new one.
	@StateObject var sitePageStore = SitePageStore()
	@Binding var isLocked: Bool
	
	@FetchRequest(sortDescriptors: [], animation: .default)
	var tags: FetchedResults<Tag>
	
	@FetchRequest(sortDescriptors: [], animation: .default)
	var folders: FetchedResults<Folder>
	
	var body: some View {
		ZStack {
			mainContent
			bottomControls
			processingView
		}
		.toolbar {
			leadingButtons
			trailingButtons
		}
		.alert(item: $currentAlert, content: alert)
		.photosPicker(isPresented: $showPhotosPicker, selection: $pickedPhotos, matching: .any(of: [.images, .videos]))
		.onChange(of: pickedPhotos) { _, items in
			guard !items.isEmpty else { return }
			persistenceController.receiveItems(items, folder: appState.currentFolder)
			pickedPhotos = []
		}
		.sheet(isPresented: $showFileImporter) {
			DocumentPicker(allowedContentTypes: .supportedTypes, allowsMultipleSelection: true) { urls in
				showFileImporter = false
				persistenceController.receiveURLs(urls, folder: appState.currentFolder)
			} onCancel: {
				showFileImporter = false
			}
		}
		.onChange(of: isLocked) { _, isLocked in
			guard isLocked else { return }
			showImageActionSheet = false
			showPermissionAlert = false
			showPhotosPicker = false
			showFileImporter = false
			currentSheet = nil
			previewSelection = nil
			openSite = nil
			camouflagedItem = nil
			itemBeingDeleted = nil
		}
		.onChange(of: currentSheet) { _, newValue in
			if newValue == nil {
				let released = sharedDiskItems
				sharedDiskItems = []
				released.forEach(diskStore.remove)
			}
		}
		.onChange(of: persistenceController.errorString) { _, error in
			error.map { currentAlert = .persistenceError($0) }
		}
		.onChange(of: persistenceController.creatingFiles) { _, creating in
			guard !creating else { return }
			guard !persistenceController.importErrors.isEmpty else { return }
			currentAlert = .importErrors(persistenceController.importErrors)
			persistenceController.flushErrors()
		}
		.onChange(of: appState.currentFolder) { _, folder in
			withAnimation {
				currentFolder = folder
			}
		}
		.onAppear {
			// The vault view is torn down whenever the app locks, but AppState
			// keeps the last folder. Sync it here: otherwise tapping that same
			// folder after unlocking does nothing, because AppState's value
			// never actually changes and the onChange below never fires.
			if let folder = appState.currentFolder {
				currentFolder = folder.isDeleted ? nil : folder
			} else {
				currentFolder = nil
			}
			persistenceController.fatalErrorString.map { currentAlert = .persistenceFatalError($0) }
			// Items imported before fingerprints existed need a one-time pass so
			// the list can show sizes and flag duplicates.
			persistenceController.indexMissingFingerprints()
			if demoContent && !demoFolders {
				appState.currentFolder = folders.first { $0.name == "My Files" }
			}
		}
		.onDrop(of: [.fileURL], delegate: self)
	}

	// MARK: Body pieces (extracted to keep the main body type-checkable)

	var mainContent: some View {
		VStack(spacing: 0) {
			// The breadcrumb row was removed (it only created empty space
			// under the toolbar); the search bar appears only while
			// searching (bottom magnifier button).
			if isSearching {
				GalleryHeaderView(isSearching: $isSearching, text: $filter.searchText, placeholder: "Search...")
			}
			Color(.secondarySystemBackground)
				.frame(height: 1)
			GalleryGridView(multipleSelection: $multipleSelection,
			                selectedItems: $selectedItems,
			                folder: currentFolder,
			                selection: select,
			                contextMenu: contextMenu,
			                folderContextMenu: folderContextMenu)
				.id(currentFolder?.identifier ?? "Home Folder")
				.transition(.opacity)
		}
		.fullScreenCover(item: $previewSelection, content: quickLookView)
	}

	var bottomControls: some View {
		Group {
			if multipleSelection {
				selectionButtons
					.transition(.move(edge: .leading))
			} else {
				actionButtons
					.transition(.move(edge: .leading))
			}
		}
		.sheet(item: $currentSheet, content: sheetFor)
		.fullScreenCover(item: $openSite, content: siteCover)
		.fullScreenCover(item: $camouflagedItem, content: camouflageCover)
	}

	func siteCover(_ site: OpenSite) -> some View {
		SitePageView(store: sitePageStore, url: site.url) {
			openSite = nil
		}
	}

	/// The photo looks like any other picture; the gallery only learns the
	/// address when the hidden sequence in it completes. The short delay lets
	/// the photo close before the page cover comes up.
	func camouflageCover(_ item: StoredItem) -> some View {
		CamouflageImageView(item: item) { url in
			camouflagedItem = nil
			DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
				openSite = OpenSite(url: url)
			}
		}
	}
}

struct GalleryView_Previews: PreviewProvider {
	static let preview = PreviewEnvironment()
	
	static var previews: some View {
		GalleryView(isLocked: .constant(false))
			.environment(\.managedObjectContext, preview.context)
			.environmentObject(preview.controller)
			.environmentObject(UserSettings())
			.environmentObject(DiskStore())
	}
}
