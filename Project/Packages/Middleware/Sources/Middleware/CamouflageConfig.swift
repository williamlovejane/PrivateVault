//
//  CamouflageConfig.swift
//  Middleware
//
//  Settings for the website camouflage: a picture that certain site entries
//  are displayed as, plus the spot on that picture where five quick taps open
//  the real address.
//
//  Both the picture and the region can only be chosen once. Their settings
//  rows disappear for good after the first save, so the configuration screen
//  never hints at what an entry used to be.
//

import CoreGraphics
import Foundation
import Persistence
import UIKit

/// The hidden tap target, stored as fractions of the picture so it stays in
/// the same place no matter how the image is scaled on screen.
public struct CamouflageRegion: Codable, Equatable {
	public var x: Double
	public var y: Double
	public var width: Double
	public var height: Double

	public init(x: Double, y: Double, width: Double, height: Double) {
		self.x = x
		self.y = y
		self.width = width
		self.height = height
	}

	/// Smallest allowed box, as a fraction of the picture.
	public static let minimum: Double = 0.04

	public func clamped() -> CamouflageRegion {
		var region = self
		region.x = min(max(0, region.x), 1 - CamouflageRegion.minimum)
		region.y = min(max(0, region.y), 1 - CamouflageRegion.minimum)
		region.width = min(max(CamouflageRegion.minimum, region.width), 1 - region.x)
		region.height = min(max(CamouflageRegion.minimum, region.height), 1 - region.y)
		return region
	}

	public func rect(in size: CGSize) -> CGRect {
		CGRect(x: x * size.width,
		       y: y * size.height,
		       width: width * size.width,
		       height: height * size.height)
	}

	public static func around(_ rect: CGRect, in size: CGSize) -> CamouflageRegion {
		guard size.width > 0, size.height > 0 else {
			return CamouflageRegion(x: 0.4, y: 0.4, width: 0.2, height: 0.2)
		}
		return CamouflageRegion(x: Double(rect.minX / size.width),
		                        y: Double(rect.minY / size.height),
		                        width: Double(rect.width / size.width),
		                        height: Double(rect.height / size.height)).clamped()
	}

	public func contains(_ point: CGPoint, in size: CGSize) -> Bool {
		rect(in: size).contains(point)
	}

	/// Same test with the point already expressed as fractions of the
	/// picture, which is what the tap handler inside the viewer reports.
	public func contains(normalised point: CGPoint) -> Bool {
		rect(in: CGSize(width: 1, height: 1)).contains(point)
	}
}

public final class CamouflageConfig: ObservableObject {
	public static let shared = CamouflageConfig()

	/// Taps inside the region that open the real address.
	public static let tapsNeeded = 5
	/// Longest pause allowed between two taps of the same sequence.
	public static let tapGap: TimeInterval = 0.6

	/// The chosen picture. Loaded once; it is also what the region editor
	/// draws, so screens that only need the region still get the image.
	@Published public private(set) var image: UIImage?
	@Published public private(set) var region: CamouflageRegion?

	/// Permanent: set the first time the value is saved and never cleared,
	/// which is what keeps the settings rows from coming back.
	@Published public private(set) var imageWasSet: Bool
	@Published public private(set) var regionWasSet: Bool

	/// True once both halves exist, i.e. new matching entries can be
	/// disguised. A missing file (fresh install, cleared container) keeps the
	/// feature off instead of producing entries with no picture.
	public var isReady: Bool { image != nil && region != nil }

	/// How the rows come back for a later adjustment: ten quick taps on the
	/// settings title. Nothing is written to disk and nothing on screen
	/// advertises the gesture, so laying eyes on the settings list tells a
	/// snooper nothing about what an entry used to be.
	public static let revealTapsNeeded = 10
	/// Longest pause allowed between two of those taps.
	public static let revealTapGap: TimeInterval = 1.2

	/// Set by the taps, cleared after a save or when the app restarts. Not
	/// persisted on purpose: an adjustment is one visit, not a state.
	@Published public private(set) var isRevealed = false

	/// Whether the settings screen should offer the camouflage rows.
	///
	/// Always before the first setup, and again while the title has been
	/// tapped — which is what lets the picture or the tap area be redone
	/// without the rows staying visible for good.
	public var showsSettings: Bool {
		!(imageWasSet && regionWasSet) || isRevealed
	}

	/// Brings the rows back after the title taps.
	public func reveal() {
		guard !isRevealed else { return }
		isRevealed = true
	}

	/// Puts the rows away again.
	public func hide() {
		guard isRevealed else { return }
		isRevealed = false
	}

	private enum Key {
		static let region = "camouflageRegion"
		static let imageWasSet = "camouflageImageWasSet"
		static let regionWasSet = "camouflageRegionWasSet"
	}

	/// Internal so the entry geometry can live here too instead of sitting
	/// in the vault root under a name that gives the hidden entry away.
	static var supportDirectory: URL {
		URL.container.appendingPathComponent("Camouflage", isDirectory: true)
	}

	static func ensureSupportDirectory() {
		let fileManager = FileManager.default
		guard !fileManager.fileExists(atPath: supportDirectory.path) else { return }
		try? fileManager.createDirectory(at: supportDirectory, withIntermediateDirectories: true)
	}

	private static var imageURL: URL {
		supportDirectory.appendingPathComponent("image.jpg")
	}

	/// The region lives in the container too, for the same reason the entry
	/// geometry does: the prefs can be emptied while the container survives
	/// (moving the app between private and shared inside LiveContainer), and
	/// a lost region would silently turn the feature off.
	private static var regionURL: URL {
		supportDirectory.appendingPathComponent("region.json")
	}

	private static func write(_ region: CamouflageRegion) {
		ensureSupportDirectory()
		guard let data = try? JSONEncoder().encode(region) else { return }
		try? data.write(to: regionURL, options: .atomic)
	}

	public init() {
		let storedImage: UIImage?
		if let data = try? Data(contentsOf: Self.imageURL) {
			storedImage = UIImage(data: data)
		} else {
			storedImage = nil
		}

		// A picture on disk is proof it was set; the flag is only a fallback
		// for a container that lost the file.
		let wasImageSet = storedImage != nil || UserDefaults.standard.bool(forKey: Key.imageWasSet)

		var storedRegion: CamouflageRegion?
		if let data = try? Data(contentsOf: Self.regionURL),
		   let value = try? JSONDecoder().decode(CamouflageRegion.self, from: data) {
			storedRegion = value
		} else if let text = UserDefaults.standard.string(forKey: Key.region),
		          let data = text.data(using: .utf8),
		          let value = try? JSONDecoder().decode(CamouflageRegion.self, from: data) {
			// Prefs-era value: adopt it into the container once.
			storedRegion = value
			Self.write(value)
		}

		image = storedImage
		imageWasSet = wasImageSet
		region = storedRegion
		regionWasSet = storedRegion != nil || UserDefaults.standard.bool(forKey: Key.regionWasSet)
	}

	// MARK: - Saving

	public func save(image source: UIImage) {
		let resized = source.resized(maxDimension: 2400)
		guard let data = resized.jpegData(compressionQuality: 0.9) else { return }
		Self.ensureSupportDirectory()
		guard (try? data.write(to: Self.imageURL, options: .atomic)) != nil else { return }
		image = UIImage(data: data) ?? resized
		imageWasSet = true
		UserDefaults.standard.set(true, forKey: Key.imageWasSet)
	}

	public func save(region: CamouflageRegion) {
		let value = region.clamped()
		Self.write(value)
		UserDefaults.standard.set(true, forKey: Key.regionWasSet)
		self.region = value
		regionWasSet = true
	}

	/// Downscaled copy stored on the entry itself, so the gallery never has to
	/// decode the full picture for a thumbnail.
	public var thumbnailData: Data? {
		image?.resized(maxDimension: 1000).jpegData(compressionQuality: 0.82)
	}

	// MARK: - Matching

	/// Addresses that get the picture treatment: anything whose host mentions
	/// telegram, plus its short domains.
	public static func matches(_ url: URL) -> Bool {
		guard let host = url.host?.lowercased() else { return false }
		if host.contains("telegram") { return true }
		let shortDomains = ["t.me", "telegram.me", "telegram.dog", "telegra.ph"]
		return shortDomains.contains { host == $0 || host.hasSuffix("." + $0) }
	}

	/// A photo-style name for the disguised entry. The real address stays in
	/// `remoteUrl`; only the label the gallery shows is replaced.
	public static func decoyName() -> String {
		"IMG_" + String(Int.random(in: 1000 ... 9999)) + ".JPG"
	}
}

private extension UIImage {
	/// Scales the picture down so its longer edge is at most `maxDimension`.
	/// Never scales up: a small picture is left alone.
	func resized(maxDimension: CGFloat) -> UIImage {
		let longest = max(size.width, size.height)
		guard longest > maxDimension, longest > 0 else { return self }
		let scale = maxDimension / longest
		let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
		let format = UIGraphicsImageRendererFormat.default()
		format.scale = 1
		let renderer = UIGraphicsImageRenderer(size: target, format: format)
		return renderer.image { _ in
			draw(in: CGRect(origin: .zero, size: target))
		}
	}
}
