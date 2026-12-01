//
//  GalleryGridFolder.swift
//  PrivateVault
//
//  Created by Elena Meneghini on 17/07/2021.
//

import ItemViews
import Middleware
import Persistence
import Shared
import SwiftUI

public struct GalleryGridFolderCell: View {
	enum Style {
		case compact
		case folder
	}

	@EnvironmentObject private var settings: UserSettings
	let folder: Folder
	let style: Style

	init(folder: Folder, style: Style) {
		self.folder = folder
		self.style = style
	}
	
	public var body: some View {
		switch style {
		case .compact:
			HStack(spacing: 8) {
				FolderIconView()
					.frame(height: 28)
				Text(folder.name ?? "Untitled Folder")
					.lineLimit(1)
					.font(.headline)
				Spacer()
			}
			.padding(8)
			.background(Color(.quaternarySystemFill))
			.clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
		case .folder:
			VStack(alignment: .leading, spacing: 0) {
				// The icon fills the whole square cell (same visual size as
				// file and website icons); the name is overlaid, centered on
				// it, only while details are hidden.
				Color.clear.aspectRatio(1, contentMode: .fill)
					.overlay(
						FolderIconView()
							.padding(GalleryIconMetrics.inset)
							.shadow(color: .black.opacity(0.15), radius: 6, y: 3)
							.scaleEffect(CGFloat(settings.iconSize))
					)
					.overlay {
						if !settings.showDetails {
							// Name centered horizontally, vertically positioned
							// in the lower third of the icon, in black.
							GeometryReader { proxy in
								Text(folder.name ?? L("Untitled Folder"))
									.font(.headline)
									.lineLimit(1)
									.minimumScaleFactor(0.7)
									.foregroundColor(Color(white: 0.18))
									.padding(.horizontal, 4)
									.position(x: proxy.size.width / 2,
									          y: proxy.size.height * 2 / 3)
							}
						}
					}
					.clipped()

				// Details mode: the name moves below the icon and uses the
				// same style as file cells, so folders and files line up.
				if settings.showDetails {
					Text(folder.name ?? L("Untitled Folder"))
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
}

struct GalleryGridFolder_Previews: PreviewProvider {
	static let preview = PreviewEnvironment()
	
	static var previews: some View {
		GalleryGridFolderCell(folder: preview.folder, style: .compact)
		GalleryGridFolderCell(folder: preview.folder, style: .folder)
	}
}
