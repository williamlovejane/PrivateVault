//
//  DecoyItem.swift
//  PrivateVault
//
//  A purely in-memory stand-in for a vault item, used only by the decoy
//  (duress-passcode) vault. It never touches Core Data, never copies file
//  data, and never writes to disk. All entries disappear when the app exits.
//
//  The point is plausibility: when someone forces you to unlock the app and
//  add a file, the decoy vault shows that file's real name and thumbnail and
//  can preview the original — but nothing is ever stored inside the vault,
//  and none of your real private contents are ever exposed.
//

import AVFoundation
import Foundation
import UIKit
import UniformTypeIdentifiers

struct DecoyItem: Identifiable {
	enum Kind: String {
		case folder
		case image
		case video
		case pdf
		case text
		case other
	}

	let id = UUID()
	let name: String
	let url: URL?
	let kind: Kind
	var thumbnail: UIImage?

	var isFolder: Bool { kind == .folder }

	var systemImageName: String {
		switch kind {
		case .folder: return "folder.fill"
		case .image: return "photo"
		case .video: return "video"
		case .pdf: return "doc.text"
		case .text: return "doc.plaintext"
		case .other: return "doc"
		}
	}

	static func folder(name: String) -> DecoyItem {
		DecoyItem(name: name, url: nil, kind: .folder, thumbnail: nil)
	}

	static func from(url: URL) -> DecoyItem {
		// Keep the security-scoped URL usable for the whole session so that
		// thumbnails and Quick Look previews keep working. The OS revokes the
		// access when the process exits — which is exactly when the decoy
		// vault's contents should vanish.
		_ = url.startAccessingSecurityScopedResource()

		let name = url.lastPathComponent
		let kind = Self.kind(for: url)

		return DecoyItem(
			name: name,
			url: url,
			kind: kind,
			thumbnail: Self.thumbnail(for: url, kind: kind)
		)
	}

	init(name: String, url: URL?, kind: Kind, thumbnail: UIImage?) {
		self.name = name
		self.url = url
		self.kind = kind
		self.thumbnail = thumbnail
	}

	private static func kind(for url: URL) -> Kind {
		guard let type = try? UTType(filenameExtension: url.pathExtension) else { return .other }
		if type.conforms(to: .image) { return .image }
		if type.conforms(to: .audiovisualContent) { return .video }
		if type.conforms(to: .pdf) { return .pdf }
		if type.conforms(to: .text) { return .text }
		return .other
	}

	private static func thumbnail(for url: URL, kind: Kind) -> UIImage? {
		switch kind {
		case .image:
			return UIImage(contentsOfFile: url.path)
		case .video:
			let asset = AVAsset(url: url)
			let generator = AVAssetImageGenerator(asset: asset)
			generator.appliesPreferredTrackTransform = true
			generator.maximumSize = CGSize(width: 400, height: 400)
			let time = CMTime(seconds: 0.1, preferredTimescale: 600)
			guard let cgImage = try? generator.copyCGImage(at: time, actualTime: nil) else { return nil }
			return UIImage(cgImage: cgImage)
		case .folder, .pdf, .text, .other:
			return nil
		}
	}
}
