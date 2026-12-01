//
//  WebsiteIconFetcher.swift
//  PrivateVault
//

import Foundation
import LinkPresentation
import UIKit

/// Fetches a website's title and icon image data.
/// Tries rich link metadata first (og:image / site icon), then falls back to
/// the well-known apple-touch-icon and favicon paths.
public enum WebsiteIconFetcher {
	public struct Result {
		public let title: String?
		public let iconData: Data?
		
		public init(title: String?, iconData: Data?) {
			self.title = title
			self.iconData = iconData
		}
	}
	
	public static func fetch(for url: URL, iconSide: CGFloat = 200) async -> Result {
		let (title, metadataImage) = await fetchMetadata(for: url)
		let image: UIImage?
		if let metadataImage = metadataImage {
			image = metadataImage
		} else {
			image = await fetchFavicon(for: url)
		}
		let data = image?.square(iconSide)?.jpegData(compressionQuality: 0.85)
		return Result(title: title, iconData: data)
	}
	
	private static func fetchMetadata(for url: URL) async -> (String?, UIImage?) {
		await withCheckedContinuation { continuation in
			let provider = LPMetadataProvider()
			provider.startFetchingMetadata(for: url) { metadata, _ in
				let title = metadata?.title
				guard let imageProvider = metadata?.imageProvider else {
					continuation.resume(returning: (title, nil))
					return
				}
				imageProvider.loadObject(ofClass: UIImage.self) { object, _ in
					continuation.resume(returning: (title, object as? UIImage))
				}
			}
		}
	}
	
	private static func fetchFavicon(for url: URL) async -> UIImage? {
		guard let host = url.host else { return nil }
		let candidates = [
			"https://\(host)/apple-touch-icon.png",
			"https://\(host)/favicon.ico",
		]
		for string in candidates {
			guard let candidate = URL(string: string) else { continue }
			guard let (data, response) = try? await URLSession.shared.data(from: candidate),
			      (response as? HTTPURLResponse)?.statusCode == 200,
			      let image = UIImage(data: data) else { continue }
			return image
		}
		return nil
	}
}
