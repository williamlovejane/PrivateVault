//
//  EmptyFolderView.swift
//  PrivateVault
//
//  Created by Emilio Peláez on 17/10/21.
//

import Shared
import ItemViews
import SwiftUI

public struct EmptyFolderView: View {
	public init() {}
	
	public var body: some View {
		VStack(spacing: 30) {
			FolderIconView()
				.frame(height: 110)
			VStack(spacing: 15) {
				Text(L("Your folder is empty!"))
					.font(.title2)
					.multilineTextAlignment(.center)
				Text(L("Add some files by holding over an existing item or folder and tap \"Move\""))
					.multilineTextAlignment(.center)
			}
		}
		.frame(maxWidth: 300)
		.padding(.bottom, 100)
	}
}

struct EmptyFolderView_Previews: PreviewProvider {
	static var previews: some View {
		EmptyFolderView()
	}
}
