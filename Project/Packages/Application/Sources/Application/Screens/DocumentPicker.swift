//
//  DocumentPicker.swift
//  PrivateVault
//
//  UIKit-backed document picker.
//
//  SwiftUI's `.fileImporter` has a long-standing bug on real iPhones: the
//  picker presents fine, but tapping "Open" neither dismisses the sheet nor
//  invokes the completion handler. It works in the simulator and on iPad,
//  which is why this only showed up on device. `UIDocumentPickerViewController`
//  does not have this problem, so we wrap it here and present it through a
//  regular SwiftUI sheet.
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct DocumentPicker: UIViewControllerRepresentable {
	let allowedContentTypes: [UTType]
	let allowsMultipleSelection: Bool
	let onPick: ([URL]) -> Void
	let onCancel: () -> Void

	func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
		// asCopy: false keeps the original security-scoped URLs, matching the
		// behaviour of the previous SwiftUI `.fileImporter`. receiveURLs()
		// already calls startAccessingSecurityScopedResource() on them.
		let picker = UIDocumentPickerViewController(forOpeningContentTypes: allowedContentTypes, asCopy: false)
		picker.allowsMultipleSelection = allowsMultipleSelection
		picker.delegate = context.coordinator
		return picker
	}

	func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

	func makeCoordinator() -> Coordinator {
		Coordinator(onPick: onPick, onCancel: onCancel)
	}

	final class Coordinator: NSObject, UIDocumentPickerDelegate {
		let onPick: ([URL]) -> Void
		let onCancel: () -> Void

		init(onPick: @escaping ([URL]) -> Void, onCancel: @escaping () -> Void) {
			self.onPick = onPick
			self.onCancel = onCancel
		}

		func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
			onPick(urls)
		}

		func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
			onCancel()
		}
	}
}
