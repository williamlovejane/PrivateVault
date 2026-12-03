//
//  QuickLookView.swift
//  PrivateVault
//
//  Created by Ian Manor on 19/02/21.
//

import Persistence
import QuickLook
import SwiftUI

public struct QuickLookView: UIViewControllerRepresentable {
	public struct Selection {
		public let items: [StoredItem]
		public let selectedIndex: Int

		public var selectedItemIsVideo: Bool {
			guard items.indices.contains(selectedIndex) else { return false }
			return items[selectedIndex].dataType == .video
		}

		public init(items: [StoredItem], selectedIndex: Int) {
			self.items = items
			self.selectedIndex = selectedIndex
		}
	}
	
	let store: DiskStore
	let selection: Selection
	
	public init(store: DiskStore, selection: Selection) {
		self.store = store
		self.selection = selection
	}
	
	public func makeUIViewController(context _: Context) -> UINavigationController {
		let previewController = Controller(store: store, selection: selection)
		let action = UIAction { [weak previewController] _ in
			previewController?.dismiss(animated: true)
		}
		previewController.navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: action)
		return UINavigationController(rootViewController: previewController)
	}
	
	public func updateUIViewController(_: UINavigationController, context _: Context) {}
	
	public static func dismantleUIViewController(_ uiViewController: UINavigationController, coordinator _: ()) {
		// Release the temporary files only when the whole Quick Look view is
		// torn down. QLPreviewController pushes its own internal "list" screen
		// onto this navigation stack; clearing files in viewDidDisappear made
		// that list lose its URLs, pop straight back, and restart the video.
		if let controller = uiViewController.viewControllers.first as? Controller {
			controller.releaseTemporaryFiles()
		}
		// If we don't remove from the navigation controller this view controller doesn't get released
		uiViewController.viewControllers = []
	}
	
	class Controller: QLPreviewController, QLPreviewControllerDataSource, QLPreviewControllerDelegate {
		
		class PreviewItem: NSObject, QLPreviewItem {
			let index: Int
			let storedItem: StoredItem
			var diskItem: DiskStore.Item?
			/// True while the file is being written out.
			var isLoading = false

			/// Only handed to Quick Look once the file really exists.
			///
			/// The path can be worked out before that, but pointing Quick
			/// Look at a file that is not on disk yet shows the system's
			/// "cannot preview" page — and that page then sticks around for
			/// the rest of the session, which is why pictures appeared broken
			/// at random while swiping quickly.
			var previewItemURL: URL? { diskItem?.url }
			var previewItemTitle: String? { storedItem.name }

			init(index: Int, item: StoredItem) {
				self.index = index
				self.storedItem = item
			}
		}
		
		let store: DiskStore
		let items: [PreviewItem]
		
		private let initialIndex: Int
		private var observer: Any?

		/// How many pictures either side of the visible one to get ready in
		/// advance. A swipe therefore lands on a file that is already on
		/// disk instead of an empty page.
		private let prefetchRadius = 2
		
		init(store: DiskStore, selection: QuickLookView.Selection) {
			self.store = store
			self.items = selection.items
				.enumerated()
				.map { PreviewItem(index: $0, item: $1) }
			self.initialIndex = selection.selectedIndex
			super.init(nibName: nil, bundle: nil)
			
			self.observer = observe(\.currentPreviewItemIndex, options: [.old, .new]) { [weak self] _, change in
				guard let newValue = change.newValue else { return }
				self?.currentPreviewItemIndexDidChange(newValue)
			}
		}
		
		@available(*, unavailable)
		required init?(coder _: NSCoder) {
			fatalError("init(coder:) has not been implemented")
		}
		
		override func viewDidLoad() {
			super.viewDidLoad()
			delegate = self
			dataSource = self
			currentPreviewItemIndex = initialIndex
			prepare(around: initialIndex)
		}
		
		func releaseTemporaryFiles() {
			items.map(\.storedItem).forEach(store.remove)
		}
		
		func numberOfPreviewItems(in _: QLPreviewController) -> Int { items.count }
		
		func previewController(_: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
			items[index]
		}
		
		private func currentPreviewItemIndexDidChange(_ index: Int) {
			guard items.indices.contains(index) else { return }
			prepare(around: index)
		}

		private func prepare(around index: Int) {
			for offset in -prefetchRadius ... prefetchRadius {
				let target = index + offset
				guard items.indices.contains(target) else { continue }
				load(items[target])
			}
		}
		
		private func load(_ item: PreviewItem) {
			// Once per item: every extra `add` bumps a reference count that
			// `releaseTemporaryFiles` only decrements once, which would leave
			// copies of the pictures behind in the temporary folder.
			guard item.diskItem == nil, !item.isLoading else { return }
			item.isLoading = true
			store.add(item.storedItem) { [weak self] result in
				item.isLoading = false
				guard case let .success(diskItem) = result else { return }
				item.diskItem = diskItem
				guard let self, item.index == self.currentPreviewItemIndex else { return }
				// The page was built before the file existed; rebuild it now
				// that there is something to show.
				self.refreshCurrentPreviewItem()
			}
		}
	}
}
