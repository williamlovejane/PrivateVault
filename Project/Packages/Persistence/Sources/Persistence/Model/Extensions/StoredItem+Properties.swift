//
//  StoredItem+Properties.swift
//  PrivateVault
//
//  Created by Emilio Peláez on 20/2/21.
//

import SwiftUI
import UIKit

public extension StoredItem {
	func generatePreview() -> Image? {
		guard let data = previewData, let image = UIImage(data: data) else { return nil }
		// A disguised site is shown as the preset picture, so it keeps its own
		// framing instead of being normalised like a website icon.
		guard !isCamouflaged else { return Image(uiImage: image) }
		switch dataType {
		case .url:
			// Website icons are normalized on the fly: older entries were saved
			// with transparent margins or as wide banners, which made them look
			// smaller than folder and file icons in the grid.
			let normalized = image.trimmingTransparentEdges().squareFilling(200) ?? image
			return Image(uiImage: normalized)
		default:
			return Image(uiImage: image)
		}
	}
	
	var searchText: String {
		let tags = self.tags as? Set<Tag>
		let tagSearch = tags?.compactMap(\.name).joined(separator: " ")
		return [tagSearch, name].compactMap { $0 }.joined(separator: " ")
	}
	
	var tagsText: String {
		guard let tags = self.tags as? Set<Tag>, !tags.isEmpty else {
			return "No Tags"
		}
		return tags.map(\.name).compactMap { $0 }.sorted().joined(separator: ", ")
	}
}
