//
//  ItemEditView.swift
//  PrivateVault
//
//  Created by Emilio Peláez on 20/2/21.
//

import CoreData
import Persistence
import PhotosUI
import SharedUI
import SwiftUI
import UIKit

public struct ItemEditView: View {
	@EnvironmentObject private var persistenceController: PersistenceManager
	@Environment(\.presentationMode) var presentationMode
	@FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \Tag.name, ascending: true)], animation: .default)
	var tags: FetchedResults<Tag>

	@ObservedObject var item: StoredItem
	@State private var pickedPhoto: PhotosPickerItem?
	@State private var isFetchingIcon = false
	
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
					Section(header: Text("Icon")) {
						HStack(spacing: 16) {
							iconPreview
								.frame(width: 64, height: 64)
								.background(Color(.secondarySystemBackground))
								.cornerRadius(10)
							PhotosPicker(selection: $pickedPhoto, matching: .images) {
								Label("Choose", systemImage: "photo")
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
							.disabled(item.remoteUrl == nil || isFetchingIcon)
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
			.toolbar {
				ToolbarItem(placement: .confirmationAction) {
					Button {
						presentationMode.wrappedValue.dismiss()
						persistenceController.save()
					}
					label: {
						Text("Save")
					}
				}
			}
			.onChange(of: pickedPhoto) { _, newItem in
				guard let newItem else { return }
				Task {
					if let data = try? await newItem.loadTransferable(type: Data.self),
					   let image = UIImage(data: data),
					   let square = image.square(200) {
						item.previewData = square.jpegData(compressionQuality: 0.85)
						PreviewCache.shared.invalidate(item: item)
					}
					pickedPhoto = nil
				}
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

	func fetchIcon() async {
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
