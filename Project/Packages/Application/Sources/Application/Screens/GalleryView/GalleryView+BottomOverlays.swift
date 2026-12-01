//
//  GalleryView+BottomOverlays.swift
//  PrivateVault
//
//  Created by Emilio Peláez on 27/2/21.
//

import Shared
import ImportScreens
import Middleware
import Persistence
import SharedUI
import SwiftUI
import Tags

extension GalleryView {

	/// Bottom row in normal browsing mode: import "+", home, search toggle,
	/// lock and browser entry — all in the same glass button style.
	var actionButtons: some View {
		ZStack(alignment: .bottomLeading) {
			Color.clear
			if showTags {
				tagCloseView
			}
			VStack(alignment: .leading, spacing: 12) {
				if showTags {
					FiltersView(filter: filter) {
						withAnimation {
							showTags = false
							currentSheet = .tags
						}
					}
					.transition(.scale(scale: .ulpOfOne, anchor: .bottomLeading))
				}
				HStack(alignment: .bottom, spacing: 12) {
					homeButton
					FileTypePickerView(action: selectType)
					lockButton
				}
			}
			.padding(.horizontal, 12)
			.padding(.bottom, 10)
		}
	}

	var selectionButtons: some View {
		ZStack(alignment: .bottomLeading) {
			Color.clear
			HStack {
				ColorButton(color: .blue, imageName: allItemsSelected ? "checkmark.circle.fill" : "circle") {
					toggleSelectAll()
				}
				ColorButton(color: .green, imageName: "folder.badge.plus") {
					moveSelectedItems()
				}
				ColorButton(color: .red, imageName: "trash") {
					switch selectedItems.count {
					case 1:
						currentAlert = .deleteItemConfirmation(selectedItems.map { $0 }[0])
					case 2...:
						currentAlert = .deleteItemsConfirmation(selectedItems)
					case _:
						withAnimation {
							multipleSelection = false
							selectedItems = []
						}
					}
					guard settings.sound else { return }
					SoundEffect.close.play()
				}
				ColorButton(color: .orange, imageName: "square.and.arrow.up") {
					guard !selectedItems.isEmpty else {
						guard settings.sound else { return }
						SoundEffect.failure.play()
						return
					}
					let items = selectedItems.filter { $0.dataType != .url }
					let urls = selectedItems.filter { $0.dataType == .url }.compactMap { $0.remoteUrl }
					if items.isEmpty, !urls.isEmpty {
						self.currentSheet = .share(urls)
					} else {
					diskStore.add(items.map { $0 }) { result in
						let diskItems = result.compactMap { try? $0.get() }
						self.sharedDiskItems = diskItems
						self.currentSheet = .share(diskItems.map(\.url) + urls)
					}
					}

					guard settings.sound else { return }
					SoundEffect.open.play()
				}
			}
			.padding(.horizontal)
			.padding(.bottom, 10)
		}
	}

	var tagCloseView: some View {
		Color(white: 0, opacity: 0.001)
			.onTapGesture {
				withAnimation {
					showTags = false
				}
			}
	}

	/// Returns to the root (home) folder.
	var homeButton: some View {
		ColorButton(color: .teal, imageName: "house.fill") {
			withAnimation { appState.currentFolder = nil }
		}
	}

	/// Pulling the gallery down at the top opens the full browser mode. The
	/// site page is full-screen, so a still-open page is already gone by then;
	/// fall back to the URL remembered when a website was last opened.
	func openBrowser() {
		isSearching = false
		appState.pendingBrowserURL = openSite?.url ?? appState.lastSiteURL
		settings.appMode = .browser
	}

	/// Immediately locks the vault.
	var lockButton: some View {
		ColorButton(color: .red, imageName: "lock.circle") {
			withAnimation { isLocked = true }
		}
	}

	/// Browsing configuration menu shown in the top-right toolbar, next to
	/// the settings gear. Contains the former bottom `...` menu items.
	var configMenu: some View {
		Menu {
			Button {
				withAnimation {
					selectedItems = []
					multipleSelection = true
				}
			}
			label: {
				Text(L("Select"))
				Image(systemName: "checkmark.circle")
			}
			Button {
				withAnimation { settings.showDetails.toggle() }
			}
			label: {
				if settings.showDetails {
					Text(L("Hide Details"))
				} else {
					Text(L("Show Details"))
				}
				Image(systemName: "info.circle")
			}
			Menu {
				ForEach(GalleryLayout.allCases) { layout in
					Button {
						withAnimation { settings.layout = layout }
					}
					label: {
						HStack {
							if layout == .grid {
								Text(L("Grid"))
							} else {
								Text(L("List"))
							}
							Image(systemName: layout.systemImageName)
							if settings.layout == layout {
								Image(systemName: "checkmark")
							}
						}
					}
				}
			} label: {
				Text(L("Layout"))
				Image(systemName: "chevron.right")
			}
			Menu {
				ForEach(1 ..< 6) { columns in
					Button {
						withAnimation { settings.columns = columns }
					}
					label: {
						if columns == 1 {
							Text(String(format: L("%lld Column"), columns))
						} else {
							Text(String(format: L("%lld Columns"), columns))
						}
						Image(systemName: "\(columns).circle")
					}
				}
			} label: {
				Text(L("Columns"))
				Image(systemName: "chevron.right")
			}
			Menu {
				ForEach([0.7, 0.85, 1.0, 1.15, 1.3], id: \.self) { size in
					Button {
						withAnimation { settings.iconSize = size }
					}
					label: {
						HStack {
							Text("\(Int(size * 100))%")
							if settings.iconSize == size {
								Image(systemName: "checkmark")
							}
						}
					}
				}
			} label: {
				Text(L("Icon Size"))
				Image(systemName: "chevron.right")
			}
			Menu {
				ForEach(SortMethod.allCases) { method in
					Button {
						withAnimation { settings.sort = method }
					}
					label: {
						Text(method.description)
						Image(systemName: method.systemImageName)
					}
				}
			} label: {
				Text(L("Sort By"))
				Image(systemName: "chevron.right")
			}
			Divider()
			Button {
				tagButtonAction()
			}
			label: {
				if showTags {
					Text(L("Hide Tags"))
				} else {
					Text(L("Show Tags"))
				}
				Image(systemName: "tag")
			}
		} label: {
			Image(systemName: "ellipsis.circle")
		}
	}

	var processingView: some View {
		ZStack(alignment: .bottomTrailing) {
			Color.clear
			if showProcessing {
				ImportProcessView()
					.transition(.opacity.combined(with: .move(edge: .bottom)))
			}
		}
		.padding()
		.onChange(of: persistenceController.creatingFiles) { _, creating in
			withAnimation { showProcessing = creating }
		}
	}

	func tagButtonAction() {
		withAnimation { showTags.toggle() }
		guard settings.sound else { return }
		if showTags {
			SoundEffect.open.play()
		} else {
			SoundEffect.close.play()
		}
	}
}
