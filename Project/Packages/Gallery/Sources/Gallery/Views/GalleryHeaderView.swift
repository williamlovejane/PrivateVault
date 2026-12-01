//
//  GalleryHeaderView.swift
//  PrivateVault
//
//  Created by Emilio Peláez on 12/10/21.
//

import FolderEditor
import Middleware
import SharedUI
import SwiftUI

public struct GalleryHeaderView: View {
	/// Whether the search bar is shown instead of the folder breadcrumb.
	/// The toggle lives on the bottom bar, not in this header.
	@Binding var isSearching: Bool
	@Binding var text: String
	var placeholder: String?
	var leadingInset: CGFloat = 0

	public init(isSearching: Binding<Bool>, text: Binding<String>, placeholder: String? = nil, leadingInset: CGFloat = 0) {
		self._isSearching = isSearching
		self._text = text
		self.placeholder = placeholder
		self.leadingInset = leadingInset
	}

	public var body: some View {
		ZStack {
			SearchBarView(text: $text, placeholder: placeholder)
				.opacity(0)
				.disabled(true)
			if isSearching {
				SearchBarView(text: $text, placeholder: placeholder)
					.transition(.asymmetric(insertion: .move(edge: .trailing),
					                        removal: .move(edge: .leading))
							.combined(with: .opacity)
							.animation(.linear))
			} else {
				FolderNavigationView()
					.transition(.asymmetric(insertion: .move(edge: .leading),
					                        removal: .move(edge: .trailing))
							.combined(with: .opacity)
							.animation(.linear))
			}
		}
		.padding(.leading, leadingInset)
		.padding(.horizontal, 16)
		.padding(.vertical, 8)
	}
}

struct GalleryHeaderView_Previews: PreviewProvider {
	static var previews: some View {
		GalleryHeaderView(isSearching: .constant(false), text: .constant("Hello"))
			.environmentObject(AppState())
			.previewLayout(.sizeThatFits)

		GalleryHeaderView(isSearching: .constant(true), text: .constant("Hello"))
			.environmentObject(AppState())
			.previewLayout(.sizeThatFits)
	}
}
