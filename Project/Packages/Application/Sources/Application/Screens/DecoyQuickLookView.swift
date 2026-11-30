//
//  DecoyQuickLookView.swift
//  PrivateVault
//
//  Quick Look wrapper for the decoy vault. Unlike the real QuickLookView,
//  this previews the ORIGINAL security-scoped URLs directly — no DiskStore,
//  no StoredItem, no copy into the app. Used only by the duress vault.
//

import QuickLook
import SwiftUI

struct DecoyQuickLookView: UIViewControllerRepresentable {
	let items: [DecoyItem]
	let selectedIndex: Int
	let onDismiss: () -> Void

	func makeUIViewController(context: Context) -> UINavigationController {
		let controller = Controller(items: items, selectedIndex: selectedIndex)
		let dismiss = UIAction { [weak controller] _ in
			controller?.dismiss(animated: true)
		}
		controller.navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: dismiss)
		controller.onDismiss = onDismiss
		return UINavigationController(rootViewController: controller)
	}

	func updateUIViewController(_ uiViewController: UINavigationController, context: Context) {}

	static func dismantleUIViewController(_ uiViewController: UINavigationController, coordinator: ()) {
		uiViewController.viewControllers = []
	}

	final class Controller: QLPreviewController, QLPreviewControllerDataSource, QLPreviewControllerDelegate {
		final class PreviewItem: NSObject, QLPreviewItem {
			let url: URL
			let title: String
			var previewItemURL: URL? { url }
			var previewItemTitle: String? { title }

			init(url: URL, title: String) {
				self.url = url
				self.title = title
			}
		}

		let previewItems: [PreviewItem]
		let initialIndex: Int
		var onDismiss: (() -> Void)?

		init(items: [DecoyItem], selectedIndex: Int) {
			self.previewItems = items.compactMap { item in
				guard let url = item.url else { return nil }
				return PreviewItem(url: url, title: item.name)
			}
			self.initialIndex = selectedIndex
			super.init(nibName: nil, bundle: nil)
		}

		@available(*, unavailable)
		required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

		override func viewDidLoad() {
			super.viewDidLoad()
			dataSource = self
			delegate = self
			if initialIndex < previewItems.count {
				currentPreviewItemIndex = initialIndex
			}
		}

		override func viewDidDisappear(_ animated: Bool) {
			super.viewDidDisappear(animated)
			onDismiss?()
		}

		func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
			previewItems.count
		}

		func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
			previewItems[index]
		}
	}
}
