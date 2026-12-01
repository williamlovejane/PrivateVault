//
//  DuressGalleryView.swift
//  PrivateVault
//
//  Shown when the app is unlocked with the decoy passcode. It deliberately
//  contains NO Core Data fetch requests and touches NO real vault data.
//
//  It mimics a fully working vault: a ➕ menu, a new-folder button, a search
//  bar, a thumbnail grid, and Quick Look previews. Any file the user picks is
//  held purely in memory as a DecoyItem (real name, real thumbnail, original
//  security-scoped URL for preview) — nothing is copied into the app, nothing
//  is written to disk, and everything disappears when the app exits.
//
//  There is intentionally no settings gear: resetting the real passcode from
//  here must not be possible.
//

import Shared
import Gallery
import ImportScreens
import Middleware
import PhotosUI
import SharedUI
import SwiftUI
import UniformTypeIdentifiers

struct DuressGalleryView: View {
	@Binding var isLocked: Bool

	@State private var searchText = ""
	@State private var items: [DecoyItem] = []
	@State private var showFileImporter = false
	@State private var showPhotosPicker = false
	@State private var showNewFolderAlert = false
	@State private var newFolderName = ""
	@State private var previewItem: DecoyItem?
	@State private var openedFolder: DecoyItem?
	@State private var selectedPhoto: PhotosPickerItem?

	private var previewableItems: [DecoyItem] { items.filter { $0.url != nil } }

	var body: some View {
		ZStack {
			VStack(spacing: 0) {
				decoyHeader
				Color(.secondarySystemBackground)
					.frame(height: 1)
				if items.isEmpty {
					EmptyGalleryView()
						.frame(maxWidth: 280)
				} else {
					grid
				}
			}

			actionButtons

			if let folder = openedFolder {
				emptyFolderOverlay(name: folder.name)
			}
		}
		.navigationTitle(openedFolder?.name ?? "Vault")
		.toolbar {
			ToolbarItemGroup(placement: .navigationBarLeading) {
				// No settings gear here on purpose: the real passcode could be
				// reset from Settings. Only the lock button is available.
				Button {
					withAnimation { isLocked = true }
				} label: {
					Image(systemName: "lock.circle")
				}
			}
		}
		.sheet(isPresented: $showFileImporter) {
			DocumentPicker(
				allowedContentTypes: .supportedTypes,
				allowsMultipleSelection: true,
				onPick: { urls in
					withAnimation {
						items.append(contentsOf: urls.map { DecoyItem.from(url: $0) })
					}
					showFileImporter = false
				},
				onCancel: { showFileImporter = false }
			)
		}
		.photosPicker(isPresented: $showPhotosPicker, selection: $selectedPhoto, matching: .images)
		.onChange(of: selectedPhoto) { _, newPhoto in
			guard let newPhoto else { return }
			Task {
				guard let data = try? await newPhoto.loadTransferable(type: Data.self),
				      let image = UIImage(data: data) else { return }
				await MainActor.run {
					withAnimation {
						items.append(DecoyItem(
							name: "IMG_\(String(format: "%04d", items.count + 1)).jpg",
							url: nil,
							kind: .image,
							thumbnail: image
						))
					}
					selectedPhoto = nil
				}
			}
		}
		.alert(Text(L("New Folder")), isPresented: $showNewFolderAlert) {
			TextField("Folder name", text: $newFolderName)
			Button(L("Cancel"), role: .cancel) { newFolderName = "" }
			Button(L("Create")) {
				let name = newFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
				withAnimation {
					items.append(.folder(name: name.isEmpty ? "New Folder" : name))
				}
				newFolderName = ""
			}
		}
		.fullScreenCover(item: $previewItem) { item in
			if let index = previewableItems.firstIndex(where: { $0.id == item.id }) {
				DecoyQuickLookView(items: previewableItems, selectedIndex: index) {
					previewItem = nil
				}
				.ignoresSafeArea()
			} else if let image = item.thumbnail {
				Image(uiImage: image)
					.resizable()
					.scaledToFit()
					.frame(maxWidth: .infinity, maxHeight: .infinity)
					.background(Color.black)
					.overlay(alignment: .topLeading) {
						Button {
							previewItem = nil
						} label: {
							Image(systemName: "xmark.circle.fill")
								.font(.title)
								.foregroundStyle(.white)
								.padding()
						}
					}
					.ignoresSafeArea()
			}
		}
	}

	// A static, data-free search header. It looks like the real one but never
	// reads folders or items from the vault.
	private var decoyHeader: some View {
		HStack {
			HStack {
				Image(systemName: "magnifyingglass")
					.foregroundColor(Color(.secondaryLabel))
				Text(searchText.isEmpty ? "Search..." : searchText)
					.foregroundColor(searchText.isEmpty ? Color(.placeholderText) : .primary)
				Spacer()
			}
			.padding(.horizontal, 12)
			.padding(.vertical, 9)
			.background(Color(.secondarySystemBackground))
			.clipShape(RoundedRectangle(cornerRadius: 10))
		}
		.padding(.horizontal, 16)
		.padding(.vertical, 8)
	}

	private var grid: some View {
		ScrollView {
			LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
				ForEach(items) { item in
					DecoyGridCell(item: item)
						.onTapGesture {
							if item.isFolder {
								openedFolder = item
							} else {
								previewItem = item
							}
						}
				}
			}
			.padding(4)
			.padding(.bottom, 69)
		}
	}

	private var actionButtons: some View {
		VStack {
			Spacer()
			HStack(alignment: .bottom, spacing: 16) {
				FileTypePickerView(action: handleType)
				ColorButton(color: .orange, imageName: "folder.fill.badge.plus") {
					showNewFolderAlert = true
				}
			}
			.padding(.horizontal)
			.padding(.bottom, 10)
		}
	}

	private func emptyFolderOverlay(name: String) -> some View {
		VStack(spacing: 24) {
			HStack {
				Button {
					openedFolder = nil
				} label: {
					Image(systemName: "chevron.left")
						.font(.title2)
				}
				Spacer()
			}
			.padding()
			Spacer()
			Image(systemName: "folder")
				.font(.system(size: 70))
				.foregroundColor(Color(.tertiaryLabel))
			Text(L("This folder is empty"))
				.font(.title2)
				.foregroundColor(Color(.secondaryLabel))
			Spacer()
		}
		.background(Color(.systemBackground))
	}

	private func handleType(_ type: FileTypePickerView.FileType) {
		switch type {
		case .document:
			showFileImporter = true
		case .album:
			showPhotosPicker = true
		case .camera, .scan, .clipboard:
			// These would require capturing/reading real content. They are
			// intentionally inert in the decoy vault; the menu still looks real.
			break
		case .website:
			// No browser in the decoy vault; inert entry point.
			break
		case .folder:
			showNewFolderAlert = true
		}
	}
}

private struct DecoyGridCell: View {
	@EnvironmentObject private var settings: UserSettings
	let item: DecoyItem

	var body: some View {
		VStack(alignment: .leading, spacing: 0) {
			ZStack {
				Color(.secondarySystemBackground)
				if let thumbnail = item.thumbnail {
					Image(uiImage: thumbnail)
						.resizable()
						.scaledToFill()
						.scaleEffect(CGFloat(settings.iconSize))
				} else {
					Image(systemName: item.systemImageName)
						.font(.system(size: 34))
						.foregroundColor(item.isFolder ? .orange : .secondary)
						.scaleEffect(CGFloat(settings.iconSize))
				}
			}
			.aspectRatio(1, contentMode: .fill)
			.clipped()
			Text(item.name)
				.font(.caption)
				.lineLimit(1)
				.foregroundColor(.primary)
				.padding(.horizontal, 4)
				.padding(.vertical, 5)
		}
		.background(Color(.systemBackground))
	}
}

	struct DuressGalleryView_Previews: PreviewProvider {
	static var previews: some View {
		NavigationView {
			DuressGalleryView(isLocked: .constant(false))
				.environmentObject(UserSettings())
		}
	}
}
