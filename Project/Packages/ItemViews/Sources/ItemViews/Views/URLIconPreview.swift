//
//  URLIconPreview.swift
//  PrivateVault
//
//  Created by Emilio Peláez on 18/3/21.
//

import SwiftUI

public struct URLIconPreview: View {
	let image: Image
	
	public init(image: Image) {
		self.image = image
	}
	
	public var body: some View {
		GeometryReader { proxy in
			let side = min(proxy.size.width, proxy.size.height)
			ZStack(alignment: .bottomLeading) {
				// Transparent PNG icons show the same background as the gallery
				// cell instead of being composited onto white.
				Color(.systemBackground)
				// Website icons always cover the whole square area so they look
				// the same size as file and folder icons.
				image
					.resizable()
					.aspectRatio(contentMode: .fill)
					.frame(width: proxy.size.width, height: proxy.size.height)
					.clipped()
				// The link badge is sized relative to the icon so it stays
				// proportionate in both the grid and the (small) list rows.
				if side >= 60 {
					Image(systemName: "link")
						.font(.system(size: side * 0.11, weight: .bold))
						.foregroundColor(.primary)
						.frame(width: side * 0.24, height: side * 0.24)
						.background(Color(.systemBackground))
						.clipShape(Circle())
						.padding(side * 0.03)
				}
			}
		}
	}
}

struct URLIconPreview_Previews: PreviewProvider {
	static var previews: some View {
		URLIconPreview(image: Image("file1"))
			.previewLayout(.fixed(width: 200, height: 200))
		
		URLIconPreview(image: Image("file1"))
			.previewLayout(.fixed(width: 200, height: 200))
			.colorScheme(.dark)
	}
}
