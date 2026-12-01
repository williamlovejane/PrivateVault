//
//  FolderIconView.swift
//  PrivateVault
//
//  Shared 3D folder icon used everywhere folders are represented in the
//  gallery grid and folder pickers. Falls back to the old SF Symbol folder
//  if the bundled asset is missing.
//

import SwiftUI
import UIKit

public enum FolderIcon {
	public static let image: UIImage? = {
		guard let url = Bundle.module.url(forResource: "FolderIcon3D", withExtension: "png") else {
			return nil
		}
		return UIImage(contentsOfFile: url.path)
	}()
}

public struct FolderIconView: View {
	public init() {}

	public var body: some View {
		if let image = FolderIcon.image {
			Image(uiImage: image)
				.resizable()
				.scaledToFit()
		} else {
			Image(systemName: "folder.fill")
				.folderStyle()
		}
	}
}

struct FolderIconView_Previews: PreviewProvider {
	static var previews: some View {
		FolderIconView()
			.frame(width: 100)
			.previewLayout(.sizeThatFits)
	}
}
