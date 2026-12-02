//
//  EntryConfig.swift
//  Middleware
//
//  Geometry and timing of the hidden entry, as configured by the user.
//
//  The game page falls back to sensible values when a region is missing, so
//  `nil` here means "let the game decide". The editor fills the regions in so
//  it has something to draw, and whatever it saves becomes explicit.
//

import CoreGraphics
import Foundation

/// A rectangle in screen space, stored as fractions of the viewport so it
/// survives rotation, split view and any device size.
public struct EntryRegion: Codable, Equatable {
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

	/// Smallest allowed box, as a fraction of the shorter viewport edge.
	public static let minimum: Double = 0.05

	/// Keeps the box inside the screen and no smaller than `minimum`.
	public func clamped() -> EntryRegion {
		var region = self
		region.x = min(max(0, region.x), 1 - EntryRegion.minimum)
		region.y = min(max(0, region.y), 1 - EntryRegion.minimum)
		region.width = min(max(EntryRegion.minimum, region.width), 1 - region.x)
		region.height = min(max(EntryRegion.minimum, region.height), 1 - region.y)
		return region
	}

	public func rect(in size: CGSize) -> CGRect {
		CGRect(x: x * size.width,
		       y: y * size.height,
		       width: width * size.width,
		       height: height * size.height)
	}

	public static func around(_ rect: CGRect, in size: CGSize) -> EntryRegion {
		guard size.width > 0, size.height > 0 else { return EntryRegion(x: 0, y: 0, width: 0.2, height: 0.1) }
		return EntryRegion(x: Double(rect.minX / size.width),
		                   y: Double(rect.minY / size.height),
		                   width: Double(rect.width / size.width),
		                   height: Double(rect.height / size.height)).clamped()
	}
}

public struct EntryConfig: Codable, Equatable {
	/// How long the strip has to be held before the entry is armed.
	public var holdSeconds: Double
	/// Longest allowed pause between two taps of the sequence.
	public var tapGapSeconds: Double
	/// How many taps complete the sequence.
	public var tapsNeeded: Int
	/// Where to hold. `nil` keeps the built-in spot: the middle of the
	/// bottom toolbar, measured from the running game.
	public var holdRegion: EntryRegion?
	/// Where to tap. `nil` keeps the built-in bottom-left corner.
	public var tapRegion: EntryRegion?

	public init(holdSeconds: Double = 2.5,
	            tapGapSeconds: Double = 0.9,
	            tapsNeeded: Int = 3,
	            holdRegion: EntryRegion? = nil,
	            tapRegion: EntryRegion? = nil) {
		self.holdSeconds = holdSeconds
		self.tapGapSeconds = tapGapSeconds
		self.tapsNeeded = tapsNeeded
		self.holdRegion = holdRegion
		self.tapRegion = tapRegion
	}

	public static let standard = EntryConfig()

	public static let holdRange: ClosedRange<Double> = 1 ... 6
	public static let gapRange: ClosedRange<Double> = 0.3 ... 2
	public static let tapsRange: ClosedRange<Int> = 2 ... 5

	/// The regions the game would use when nothing has been configured, so
	/// the editor can start from the same place the entry already lives.
	public func filledRegions(for size: CGSize) -> (hold: EntryRegion, tap: EntryRegion) {
		let width = max(size.width, 1)
		let height = max(size.height, 1)

		let boxWidth = min(120, max(80, (width * 0.18).rounded()))
		let boxHeight = min(86, max(58, (width * 0.14).rounded()))
		let centreY = height * 0.73
		let hold = EntryRegion(x: Double((width - boxWidth) / 2) / width,
		                       y: Double(centreY - boxHeight / 2) / height,
		                       width: Double(boxWidth) / width,
		                       height: Double(boxHeight) / height).clamped()

		let tapWidth = min(width * 0.36, 220)
		let tap = EntryRegion(x: 0,
		                      y: 0.80,
		                      width: Double(tapWidth) / width,
		                      height: 0.20).clamped()
		return (hold, tap)
	}

	/// Same values with both regions made explicit.
	public func resolved(for size: CGSize) -> EntryConfig {
		let defaults = filledRegions(for: size)
		var config = self
		config.holdRegion = (holdRegion ?? defaults.hold).clamped()
		config.tapRegion = (tapRegion ?? defaults.tap).clamped()
		config.holdSeconds = min(max(EntryConfig.holdRange.lowerBound, holdSeconds), EntryConfig.holdRange.upperBound)
		config.tapGapSeconds = min(max(EntryConfig.gapRange.lowerBound, tapGapSeconds), EntryConfig.gapRange.upperBound)
		config.tapsNeeded = min(max(EntryConfig.tapsRange.lowerBound, tapsNeeded), EntryConfig.tapsRange.upperBound)
		return config
	}

	/// The page reads this as `window.__motaEntry`.
	public var json: String {
		let encoder = JSONEncoder()
		guard let data = try? encoder.encode(self),
		      let text = String(data: data, encoding: .utf8) else { return "null" }
		return text
	}

	// MARK: - Storage

	private static let key = "entryConfig"

	public static func load() -> EntryConfig {
		guard let text = UserDefaults.standard.string(forKey: key),
		      let data = text.data(using: .utf8),
		      let config = try? JSONDecoder().decode(EntryConfig.self, from: data) else {
			return .standard
		}
		return config
	}

	public func save() {
		guard let data = try? JSONEncoder().encode(self),
		      let text = String(data: data, encoding: .utf8) else { return }
		UserDefaults.standard.set(text, forKey: EntryConfig.key)
	}
}
