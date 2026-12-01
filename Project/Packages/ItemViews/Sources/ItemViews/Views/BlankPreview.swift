//
//  BlankPreview.swift
//  PrivateVault
//
//  Created by Emilio Peláez on 25/2/21.
//

import Persistence
import SwiftUI

public struct BlankPreview: View {
	let type: StoredItem.DataType
	
	public init(type: StoredItem.DataType) {
		self.type = type
	}
	
	public var body: some View {
		GeometryReader { proxy in
			let side = min(proxy.size.width, proxy.size.height)
			ZStack {
				Color(.secondarySystemBackground)
				// Scales with the cell so the placeholder matches the size of
				// real icons in both the grid and the list rows.
				Image(systemName: type.systemImageName)
					.font(.system(size: side * 0.36))
					.foregroundColor(Color(.secondaryLabel))
			}
		}
	}
}

struct GenericPreviewView_Previews: PreviewProvider {
	static var previews: some View {
		BlankPreview(type: .file)
			.padding()
			.previewLayout(.sizeThatFits)
	}
}
