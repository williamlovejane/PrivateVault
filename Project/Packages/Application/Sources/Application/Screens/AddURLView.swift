//
//  AddURLView.swift
//  PrivateVault
//

import Middleware
import Persistence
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
	@State private var showInvalidAlert = false

	var body: some View {
		NavigationView {
			Form {
				Section(header: Text("Address")) {
					TextField("https://example.com", text: $urlString)
						.textInputAutocapitalization(.never)
						.keyboardType(.URL)
						.disableAutocorrection(true)
					Button {
						Task { await fetchMetadata() }
					} label: {
						HStack {
							Label("Fetch Title & Icon", systemImage: "arrow.down.circle")
							if isFetching { Spacer(); ProgressView() }
						}
					}
					.disabled(normalizedURL == nil || isFetching)
				}
				Section(header: Text("Name")) {
					TextField("Optional", text: $name)
				}
				Section(header: Text("Icon")) {
					HStack(spacing: 16) {
						iconPreview
							.frame(width: 72, height: 72)
							.background(Color(.secondarySystemBackground))
							.cornerRadius(12)
						Button {
							showIconImporter = true
						} label: {
							Label("Choose File", systemImage: "folder")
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
			.navigationTitle("Add Website")
			.navigationBarItems(
				leading: Button("Cancel") { dismiss() },
				trailing: Button("Add") { addWebsite() }
					.disabled(normalizedURL == nil)
			)
			.fileImporter(isPresented: $showIconImporter, allowedContentTypes: [.image], allowsMultipleSelection: false) { result in
				guard case let .success(urls) = result, let url = urls.first else { return }
				let secured = url.startAccessingSecurityScopedResource()
				defer { if secured { url.stopAccessingSecurityScopedResource() } }
				guard let data = try? Data(contentsOf: url),
				      let image = UIImage(data: data),
				      let square = image.square(200) else { return }
				iconData = square.jpegData(compressionQuality: 0.85)
			}
			.alert("Invalid Address", isPresented: $showInvalidAlert) {
				Button("OK", role: .cancel) {}
			} message: {
				Text("Enter a valid web address, for example https://example.com")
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
		_ = StoredItem(context: persistenceController.context,
		               url: url,
		               previewData: iconData,
		               name: displayName,
		               folder: appState.currentFolder)
		persistenceController.save()
		dismiss()
	}
}
