//
//  AddURLView.swift
//  PrivateVault
//

import Shared
import Middleware
import Persistence
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct AddURLView: View {
	@EnvironmentObject private var persistenceController: PersistenceManager
	@EnvironmentObject private var appState: AppState
	@Environment(\.dismiss) private var dismiss
	@State private var urlString = ""
	@State private var name = ""
	@State private var iconData: Data?
	@State private var isFetching = false
	@State private var showIconImporter = false
	@State private var showPhotoPicker = false
	@State private var selectedPhoto: PhotosPickerItem?
	@State private var showInvalidAlert = false

	var body: some View {
		NavigationView {
			Form {
				Section(header: Text(L("Address"))) {
					TextField("https://example.com", text: $urlString)
						.textInputAutocapitalization(.never)
						.keyboardType(.URL)
						.disableAutocorrection(true)
					Button {
						Task { await fetchMetadata() }
					} label: {
						HStack {
							Label(L("Fetch Title & Icon"), systemImage: "arrow.down.circle")
							if isFetching { Spacer(); ProgressView() }
						}
					}
					.disabled(normalizedURL == nil || isFetching)
				}
				Section(header: Text(L("Name"))) {
					TextField("Optional", text: $name)
				}
				Section(header: Text(L("Icon"))) {
					HStack(spacing: 16) {
						iconPreview
							.frame(width: 72, height: 72)
							.background(Color(.systemBackground))
							.cornerRadius(12)
						Menu {
							Button {
								showIconImporter = true
							} label: {
								Label(L("From Files"), systemImage: "folder")
							}
							Button {
								showPhotoPicker = true
							} label: {
								Label(L("From Photos"), systemImage: "photo")
							}
						} label: {
							Label(L("Choose"), systemImage: "photo.on.rectangle")
						}
						if iconData != nil {
							Button(role: .destructive) {
								iconData = nil
							} label: {
								Image(systemName: "trash")
							}
						}
					}
				}
			}
			.navigationTitle(L("Add Website"))
			.navigationBarItems(
				leading: Button(L("Cancel")) { dismiss() },
				trailing: Button(L("Add")) { addWebsite() }
					.disabled(normalizedURL == nil)
			)
			.fileImporter(isPresented: $showIconImporter, allowedContentTypes: [.image], allowsMultipleSelection: false) { result in
				guard case let .success(urls) = result, let url = urls.first else { return }
				let secured = url.startAccessingSecurityScopedResource()
				defer { if secured { url.stopAccessingSecurityScopedResource() } }
				guard let data = try? Data(contentsOf: url),
				      let image = UIImage(data: data),
				      let icon = image.squarePNGData() else { return }
				iconData = icon
			}
			.photosPicker(isPresented: $showPhotoPicker, selection: $selectedPhoto, matching: .images)
			.onChange(of: selectedPhoto) { _, newPhoto in
				guard let newPhoto else { return }
				Task {
					guard let data = try? await newPhoto.loadTransferable(type: Data.self),
					      let image = UIImage(data: data),
					      let icon = image.squarePNGData() else {
						selectedPhoto = nil
						return
					}
					await MainActor.run {
						iconData = icon
						selectedPhoto = nil
					}
				}
			}
			.alert(Text(L("Invalid Address")), isPresented: $showInvalidAlert) {
				Button(L("OK"), role: .cancel) {}
			} message: {
				Text(L("Enter a valid web address, for example https://example.com"))
			}
		}
	}

	@ViewBuilder
	private var iconPreview: some View {
		if let data = iconData, let image = UIImage(data: data) {
			Image(uiImage: image)
				.resizable()
				.scaledToFit()
				.padding(6)
		} else {
			Image(systemName: "link")
				.font(.largeTitle)
				.foregroundColor(.secondary)
		}
	}

	private var normalizedURL: URL? {
		var text = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !text.isEmpty else { return nil }
		if !text.contains("://") { text = "https://" + text }
		guard let url = URL(string: text), let host = url.host, !host.isEmpty else { return nil }
		return url
	}

	private func fetchMetadata() async {
		guard let url = normalizedURL else { return }
		isFetching = true
		let result = await WebsiteIconFetcher.fetch(for: url)
		if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
		   let title = result.title, !title.isEmpty {
			name = title
		}
		if let data = result.iconData { iconData = data }
		isFetching = false
	}

	private func addWebsite() {
		guard let url = normalizedURL else {
			showInvalidAlert = true
			return
		}
		let displayName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
			? (url.host ?? url.absoluteString)
			: name.trimmingCharacters(in: .whitespacesAndNewlines)
		let item = StoredItem(context: persistenceController.context,
		                      url: url,
		                      previewData: iconData,
		                      name: displayName,
		                      folder: appState.currentFolder)
		// Sites covered by the camouflage are stored as a photo: the gallery
		// shows the preset picture under a picture-style name, and the address
		// only opens through the hidden tap sequence.
		let camouflage = CamouflageConfig.shared
		if camouflage.isReady, CamouflageConfig.matches(url) {
			item.isCamouflaged = true
			item.name = CamouflageConfig.decoyName()
			if let thumbnail = camouflage.thumbnailData {
				item.previewData = thumbnail
				// List mode prints a size under every file name; a photo with
				// a blank line there would be the one row that looks odd.
				item.size = Int64(thumbnail.count)
			}
		}
		persistenceController.save()
		dismiss()
	}
}
