//
//  VideoIconPreview.swift
//  PrivateVault
//
//  Created by Emilio Peláez on 25/2/21.
//

import SwiftUI

public struct VideoIconPreview: View {
	let image: Image
	
	public init(image: Image) {
		self.image = image
	}
	
	public var body: some View {
		GeometryReader { proxy in
			let side = min(proxy.size.width, proxy.size.height)
			ZStack {
				image
					.resizable()
					.aspectRatio(contentMode: .fill)
					.frame(width: proxy.size.width, height: proxy.size.height)
					.clipped()
				// Proportional play badge: large in the grid, hidden in the
				// small list rows where it would just be noise.
				if side >= 54 {
					Image(systemName: "play.fill")
						.font(.system(size: side * 0.13, weight: .medium))
						.foregroundColor(.white)
						.frame(width: side * 0.26, height: side * 0.26)
						.background(Color(white: 0, opacity: 0.5))
						.clipShape(Circle())
				}
			}
		}
	}
}

struct VideoPreview_Previews: PreviewProvider {
	static var previews: some View {
		VideoIconPreview(image: Image("file1"))
			.previewLayout(.fixed(width: 200, height: 200))
		
		VideoIconPreview(image: Image("file1"))
			.previewLayout(.fixed(width: 200, height: 200))
			.colorScheme(.dark)
	}
}
