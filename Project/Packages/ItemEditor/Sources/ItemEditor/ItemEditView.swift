//
//  ItemEditView.swift
//  PrivateVault
//
//  Created by Emilio Peláez on 20/2/21.
//

import Shared
import CoreData
import Persistence
import PhotosUI
import SharedUI
import SwiftUI
import UniformTypeIdentifiers
import UIKit

public struct ItemEditView: View {
	@EnvironmentObject private var persistenceController: PersistenceManager
	@Environment(\.presentationMode) var presentationMode
	@FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \Tag.name, ascending: true)], animation: .default)
	var tags: FetchedResults<Tag>

	@ObservedObject var item: StoredItem
	@State private var urlDraft = ""
	@State private var showIconImporter = false
	@State private var showPhotoPicker = false
	@State private var selectedPhoto: PhotosPickerItem?
	@State private var isFetchingIcon = false
	@State private var showInvalidAddressAlert = false
	/// The label the disguised entry had when the editor opened, used to keep
	/// it from ending up blank if the field is cleared.
	@State private var originalName: String = ""

	public init(item: StoredItem) {
		self.item = item
	}

	public var body: some View {
		NavigationView {
			List {
				Section(header: Text(L("Name"))) {
					TextField("Name", text: $item.name.default(""))
				}
				if item.dataType == .url, !item.isCamouflaged {
					Section(header: Text(L("Address"))) {
						TextField("https://example.com", text: $urlDraft)
							.keyboardType(.URL)
							.autocapitalization(.none)
							.disableAutocorrection(true)
					}
					Section(header: Text(L("Icon"))) {
						HStack(spacing: 16) {
							iconPreview
								.frame(width: 64, height: 64)
								.background(Color(.systemBackground))
								.cornerRadius(10)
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
							Button {
								Task { await fetchIcon() }
							} label: {
								if isFetchingIcon {
									ProgressView()
								} else {
									Label(L("Fetch"), systemImage: "arrow.down.circle")
								}
							}
							.disabled(isFetchingIcon)
						}
					}
				}
				Section(header: Text(L("Tags"))) {
					ForEach(tags) { tag in
						Button {
							toggleTag(tag)
						} label: {
							HStack {
								Text(tag.name ?? "??")
									.foregroundColor(.primary)
								Spacer()
								RadioButton(selected: tagSelected(tag), size: 20, color: .blue)
							}
						}
						.padding(.horizontal)
						.padding(.vertical, 8)
					}
				}
			}
			.listStyle(InsetGroupedListStyle())
			.navigationTitle(L(item.isCamouflaged ? "Rename" : "Edit"))
			.onAppear {
				if originalName.isEmpty {
					originalName = item.name ?? ""
				}
				if urlDraft.isEmpty {
					urlDraft = item.remoteUrl?.absoluteString ?? ""
				}
			}
			.toolbar {
				ToolbarItem(placement: .confirmationAction) {
					Button {
						applyAddressDraft()
					}
					label: {
						Text(L("Save"))
					}
				}
			}
			.fileImporter(isPresented: $showIconImporter, allowedContentTypes: [.image], allowsMultipleSelection: false) { result in
				guard case let .success(urls) = result, let url = urls.first else { return }
				let secured = url.startAccessingSecurityScopedResource()
				defer { if secured { url.stopAccessingSecurityScopedResource() } }
				guard let data = try? Data(contentsOf: url),
				      let image = UIImage(data: data),
				      let icon = image.squarePNGData() else { return }
				item.previewData = icon
				PreviewCache.shared.invalidate(item: item)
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
						item.previewData = icon
						PreviewCache.shared.invalidate(item: item)
						selectedPhoto = nil
					}
				}
			}
			.alert(Text(L("Invalid Address")), isPresented: $showInvalidAddressAlert) {
				Button(L("OK"), role: .cancel) {}
			} message: {
				Text(L("Enter a valid web address, for example https://example.com"))
			}
		}
	}

	@ViewBuilder
	var iconPreview: some View {
		if let data = item.previewData, let image = UIImage(data: data) {
			Image(uiImage: image)
				.resizable()
				.scaledToFit()
				.padding(5)
		} else {
			Image(systemName: "link")
				.font(.title)
				.foregroundColor(.secondary)
		}
	}

	/// Normalizes the address draft (adds https:// when missing) and returns
	/// a valid URL, or nil when the text is not a usable web address.
	func normalizedDraftURL() -> URL? {
		var text = urlDraft.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !text.isEmpty else { return nil }
		if !text.contains("://") { text = "https://" + text }
		guard let url = URL(string: text), let host = url.host, !host.isEmpty else { return nil }
		return url
	}

	/// Saves the edited address; if the draft is invalid, shows an alert and
	/// keeps the editor open so nothing is silently lost.
	///
	/// A disguised entry has no address field on purpose — the editor is only
	/// there to let its label be renamed — so nothing is validated or written
	/// for it beyond the name the field already binds to.
	func applyAddressDraft() {
		if item.isCamouflaged {
			let trimmed = (item.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
			item.name = trimmed.isEmpty ? originalName : trimmed
			presentationMode.wrappedValue.dismiss()
			persistenceController.save()
			return
		}
		if item.dataType == .url {
			guard let url = normalizedDraftURL() else {
				showInvalidAddressAlert = true
				return
			}
			item.remoteUrl = url
		}
		presentationMode.wrappedValue.dismiss()
		persistenceController.save()
	}

	func fetchIcon() async {
		// Fetch uses the address currently typed in the editor, so the user can
		// update the URL and immediately re-fetch the icon without saving first.
		if let url = normalizedDraftURL() {
			item.remoteUrl = url
		}
		guard let url = item.remoteUrl else { return }
		isFetchingIcon = true
		let result = await WebsiteIconFetcher.fetch(for: url)
		if let data = result.iconData {
			item.previewData = data
			PreviewCache.shared.invalidate(item: item)
		}
		isFetchingIcon = false
	}

	func tagSelected(_ tag: Tag) -> Bool {
		item.tags?.contains(tag) ?? false
	}

	func toggleTag(_ tag: Tag) {
		withAnimation {
			if tagSelected(tag) {
				item.removeFromTags(tag)
			} else {
				item.addToTags(tag)
			}
		}
	}
}

struct ItemTagsView_Previews: PreviewProvider {
	static let preview = PreviewEnvironment()

	static var previews: some View {
		ItemEditView(item: preview.item)
			.environment(\.managedObjectContext, preview.context)
			.environmentObject(preview.controller)
			.previewLayout(.sizeThatFits)
	}
}
