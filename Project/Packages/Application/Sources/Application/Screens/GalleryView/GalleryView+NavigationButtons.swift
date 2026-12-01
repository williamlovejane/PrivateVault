//
//  GalleryView+NavigationButtons.swift
//  PrivateVault
//
//  Created by Emilio Peláez on 27/2/21.
//

import Shared
import Persistence
import SwiftUI

extension GalleryView {
	/// Top bar: the app name on the leading side as plain text (no glass
	/// button background — on iOS 26 toolbar items get a circular glass
	/// capsule that clips the text). Trailing: settings gear, downloads,
	/// search and the browsing-configuration `...` menu. In multiple
	/// selection mode the menu is replaced by a "Done" button.
	@ToolbarContentBuilder
	var leadingButtons: some ToolbarContent {
		if #available(iOS 26.0, *) {
			ToolbarItem(placement: .navigationBarLeading) {
				titleText
			}
			.sharedBackgroundVisibility(.hidden)
		} else {
			ToolbarItem(placement: .navigationBarLeading) {
				titleText
			}
		}
	}

	private var titleText: some View {
		Text(L("Vault"))
			.font(.title2.weight(.bold))
			.foregroundColor(.accentColor)
			.lineLimit(1)
			.fixedSize(horizontal: true, vertical: false)
	}

	/// Shows or hides the search field in place of the breadcrumb row.
	private var searchButton: some View {
		Button {
			withAnimation { isSearching.toggle() }
		} label: {
			Image(systemName: isSearching ? "chevron.forward.square" : "magnifyingglass")
		}
	}

	var trailingButtons: some ToolbarContent {
		ToolbarItemGroup(placement: .navigationBarTrailing) {
			Button {
				currentSheet = .settings
			} label: {
				Image(systemName: "gearshape")
			}
			Button {
				currentSheet = .downloads
			} label: {
				Image(systemName: "arrow.down.circle")
			}
			// Search sits immediately to the left of the configuration menu.
			searchButton
			if multipleSelection {
				Button {
					withAnimation {
						selectedItems = []
						multipleSelection = false
					}
				}
				label: {
					Text(L("Done"))
				}
			} else {
				configMenu
			}
		}
	}
}
