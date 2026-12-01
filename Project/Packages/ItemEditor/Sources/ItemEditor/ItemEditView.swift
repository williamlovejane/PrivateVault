//
//  ItemEditView.swift
//  PrivateVault
//
//  Created by Emilio Peláez on 20/2/21.
//

import CoreData
import Persistence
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
	@State private var isFetchingIcon = false
	@State private var showInvalidAddressAlert = false

	public init(item: StoredItem) {
		self.item = item
	}

	public var body: some View {
		NavigationView {
			List {
				Section(header: Text("Name")) {
					TextField("Name", text: $item.name.default(""))
				}
				if item.dataType == .url {
					Section(header: Text("Address")) {
						TextField("https://example.com", text: $urlDraft)
							.keyboardType(.URL)
							.autocapitalization(.none)
							.disableAutocorrection(true)
					}
					Section(header: Text("Icon")) {
						HStack(spacing: 16) {
							iconPreview
								.frame(width: 64, height: 64)
								.background(Color(.secondarySystemBackground))
								.cornerRadius(10)
							Button {
								showIconImporter = true
							} label: {
								Label("Choose File", systemImage: "folder")
							}
							Button {
								Task { await fetchIcon() }
							} label: {
								if isFetchingIcon {
									ProgressView()
								} else {
									Label("Fetch", systemImage: "arrow.down.circle")
								}
							}
							.disabled(isFetchingIcon)
						}
					}
				}
				Section(header: Text("Tags")) {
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
			.navigationTitle("Edit")
			.onAppear {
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
						Text("Save")
					}
				}
			}
			.fileImporter(isPresented: $showIconImporter, allowedContentTypes: [.image], allowsMultipleSelection: false) { result in
				guard case let .success(urls) = result, let url = urls.first else { return }
				let secured = url.startAccessingSecurityScopedResource()
				defer { if secured { url.stopAccessingSecurityScopedResource() } }
				guard let data = try? Data(contentsOf: url),
				      let image = UIImage(data: data),
				      let square = image.square(200) else { return }
				item.previewData = square.jpegData(compressionQuality: 0.85)
				PreviewCache.shared.invalidate(item: item)
			}
			.alert("Invalid Address", isPresented: $showInvalidAddressAlert) {
				Button("OK", role: .cancel) {}
			} message: {
				Text("Enter a valid web address, for example https://example.com")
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
	func applyAddressDraft() {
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
