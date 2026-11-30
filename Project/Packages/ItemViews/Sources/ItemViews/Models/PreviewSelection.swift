//
//  PreviewSelection.swift
//  PrivateVault
//
//  Created by Emilio Peláez on 12/3/21.
//

import Foundation
import Persistence

public enum PreviewSelection: Identifiable {
	// Must be stable: fullScreenCover(item:) uses `id` to decide which sheet is
	// presented. A fresh UUID on every access made SwiftUI treat any body
	// refresh as a new selection, dismissing the current preview (and its
	// internal item list) and immediately presenting it again.
	public var id: String {
		switch self {
		case let .url(url):
			return "url:\(url.absoluteString)"
		case let .quickLook(selection):
			let selected = selection.items.indices.contains(selection.selectedIndex)
				? selection.items[selection.selectedIndex]
				: nil
			return "quicklook:\(selected?.id ?? "none"):\(selection.items.count)"
		}
	}
	
	case url(URL)
	case quickLook(QuickLookView.Selection)
	
	public init?(item: StoredItem, list: [StoredItem]) {
		if item.dataType == .url, let url = item.remoteUrl {
			self = .url(url)
		} else if item.dataType != .url {
			var itemIndex = list.firstIndex(of: item) ?? 0
			var newList: [StoredItem] = []
			list.enumerated().forEach { index, element in
				if element.dataType == .url {
					if itemIndex >= index {
						itemIndex -= 1
					}
				} else {
					newList.append(element)
				}
			}
			self = .quickLook(.init(items: newList, selectedIndex: itemIndex))
		} else {
			return nil
		}
	}
}
