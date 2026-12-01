//
//  GalleryGridCell.swift
//  PrivateVault
//
//  Created by Emilio Peláez on 20/2/21.
//

import Shared
import ItemViews
import Middleware
import Persistence
import SwiftUI

public struct GalleryGridCell: View {
	enum Selection {
		case disabled
		case unselected
		case selected
	}
	
	@ObservedObject var item: StoredItem
	@EnvironmentObject private var settings: UserSettings

	let selection: Selection

	init(item: StoredItem, selection: Selection) {
		self.item = item
		self.selection = selection
	}
	
	public var body: some View {
		VStack(alignment: .leading, spacing: 0) {
			ZStack(alignment: .topTrailing) {
			Color.clear.aspectRatio(1, contentMode: .fill)
				.overlay(
					ItemPreview(item: item)
						.padding(GalleryIconMetrics.inset)
						.scaleEffect(CGFloat(settings.iconSize))
				)
				.clipped()
				ItemSelectionView(selected: selection == .selected)
					.padding(6)
					.opacity(selection == .disabled ? 0 : 1)
			}
			if settings.showDetails {
				// Details mode shows the name only — date and tags were removed.
				// Folders use the exact same text style so both line up.
				Text(item.name ?? L("Untitled"))
					.font(.headline)
					.lineLimit(1)
					.foregroundColor(.primary)
					.multilineTextAlignment(.center)
					.frame(maxWidth: .infinity, alignment: .center)
					.padding([.horizontal, .bottom], 5)
			}
		}
		.background(Color(.systemBackground))
	}
}

struct GalleryGridCell_Previews: PreviewProvider {
	static let preview = PreviewEnvironment()
	
	static var previews: some View {
		GalleryGridCell(item: preview.item, selection: .disabled)
			.previewLayout(.fixed(width: 200, height: 300))
			.environmentObject(UserSettings())
		
		GalleryGridCell(item: preview.item, selection: .disabled)
			.previewLayout(.fixed(width: 200, height: 200))
			.environmentObject(UserSettings())
	}
}
