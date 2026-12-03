//
//  ItemPreview.swift
//  PrivateVault
//
//  Created by Emilio Peláez on 25/2/21.
//

import Persistence
import SwiftUI

/// Shared icon metrics so every icon type (file, website, folder) occupies the
/// exact same square area inside a gallery cell.
public enum GalleryIconMetrics {
	/// Inset between the icon and its square cell.
	public static let inset: CGFloat = 2
}

public struct ItemPreview: View {
	let item: StoredItem
	
	public init(item: StoredItem) {
		self.item = item
	}
	
	public var body: some View {
		if let image = PreviewCache.shared.cachedImage(for: item) {
			if item.isCamouflaged {
				// Disguised entries look like any other photo in the vault:
				// full picture, no icon badge, no website framing.
				image
					.resizable()
					.aspectRatio(contentMode: .fit)
			} else {
				switch item.dataType {
				case .file:
					FilePreview(image: image)
				case .image:
					image
						.resizable()
						.aspectRatio(contentMode: .fit)
				case .video:
					VideoIconPreview(image: image)
				case .url:
					URLIconPreview(image: image)
				}
			}
		} else {
			BlankPreview(type: item.dataType)
		}
	}
}

struct ItemPreview_Previews: PreviewProvider {
	static var previews: some View {
		ItemPreview(item: PreviewEnvironment().item)
	}
}
