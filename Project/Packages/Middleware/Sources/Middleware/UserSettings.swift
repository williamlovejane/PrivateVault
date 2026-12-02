//
//  UserSettings.swift
//  PrivateVault
//
//  Created by Ian Manor on 20/02/21.
//

import Persistence
import SwiftUI

public enum AppMode: Int {
	case files = 0
	case browser = 1
}

/// How the gallery lays out folders and files.
public enum GalleryLayout: Int, CaseIterable, Identifiable {
	/// Square icon grid (the original layout).
	case grid = 0
	/// One row per item: icon on the left, full name on the right.
	case list = 1
	
	public var id: Int { rawValue }
	
	public var systemImageName: String {
		switch self {
		case .grid: return "square.grid.2x2"
		case .list: return "list.bullet"
		}
	}
}

public class UserSettings: ObservableObject {
	@Published public var maxAttempts = UserDefaults.standard.object(forKey: .maxAttempts) as? Int ?? 5 {
		didSet { UserDefaults.standard.set(maxAttempts, forKey: .maxAttempts) }
	}
	
	@Published public var biometrics = UserDefaults.standard.object(forKey: .biometrics) as? Bool ?? true {
		didSet { UserDefaults.standard.set(biometrics, forKey: .biometrics) }
	}
	
	@Published public var columns = UserDefaults.standard.object(forKey: .columns) as? Int ?? 3 {
		didSet { UserDefaults.standard.set(columns, forKey: .columns) }
	}

	/// Visual scale for thumbnails and folder icons. Grid column count and cell
	/// sizes are unaffected; only the icon drawn inside each cell is scaled.
	@Published public var iconSize = UserDefaults.standard.object(forKey: .iconSize) as? Double ?? 1.0 {
		didSet { UserDefaults.standard.set(iconSize, forKey: .iconSize) }
	}

	public static let iconSizeRange: ClosedRange<Double> = 0.5 ... 1.5
	
	/// Grid (square icons) or list (one row per item).
	@Published public var layout = GalleryLayout(rawValue: UserDefaults.standard.integer(forKey: .layout)) ?? .grid {
		didSet { UserDefaults.standard.set(layout.rawValue, forKey: .layout) }
	}
	
	@Published public var sort = SortMethod(rawValue: UserDefaults.standard.integer(forKey: .sort)) ?? .chronologicalDescending {
		didSet { UserDefaults.standard.set(sort.rawValue, forKey: .sort) }
	}
	
	@Published public var showDetails = UserDefaults.standard.bool(forKey: .showDetails) {
		didSet { UserDefaults.standard.set(showDetails, forKey: .showDetails) }
	}
	
	@Published public var sound = UserDefaults.standard.object(forKey: .sound) as? Bool ?? false {
		didSet { UserDefaults.standard.set(sound, forKey: .sound) }
	}
	
	@Published public var hapticFeedback = UserDefaults.standard.object(forKey: .hapticFeedback) as? Bool ?? true {
		didSet { UserDefaults.standard.set(hapticFeedback, forKey: .hapticFeedback) }
	}

	/// Keeps the screen from dimming and auto-locking while a download is
	/// running. Only honoured while the app is in the foreground; the value
	/// is restored as soon as every download has finished.
	@Published public var keepScreenAwake = UserDefaults.standard.object(forKey: .keepScreenAwake) as? Bool ?? true {
		didSet { UserDefaults.standard.set(keepScreenAwake, forKey: .keepScreenAwake) }
	}
	
	@Published public var appMode: AppMode = AppMode(rawValue: UserDefaults.standard.integer(forKey: .appMode)) ?? .files {
		didSet { UserDefaults.standard.set(appMode.rawValue, forKey: .appMode) }
	}

	/// Launch into a playable tower game instead of the passcode screen.
	/// On by default: the whole point is that opening the app looks like
	/// opening a game. Turning it off restores the plain lock-screen launch.
	@Published public var disguise = UserDefaults.standard.object(forKey: .disguise) as? Bool ?? true {
		didSet { UserDefaults.standard.set(disguise, forKey: .disguise) }
	}

	/// Draws a visible marker over the hidden entry so the press target can
	/// be checked against a running game. Off by default — the finished
	/// disguise should not have a red box on it. Hiding it does not disable
	/// the press; the gesture works the same either way.
	@Published public var showEntryMarker = UserDefaults.standard.object(forKey: .showEntryMarker) as? Bool ?? false {
		didSet { UserDefaults.standard.set(showEntryMarker, forKey: .showEntryMarker) }
	}

	/// Where the hidden entry lives and how long its two gestures take.
	@Published public var entryConfig = EntryConfig.load() {
		didSet { entryConfig.save() }
	}

	/// Set while the full-screen editor is open. Not persisted: the editor
	/// is a transient screen, not a preference.
	@Published public var editingEntry = false

	//	Ignored for now
	@Published public var contentMode: ContentMode = .fit
	
	public init(demo: Bool = false) {
		guard demo else { return }
		showDetails = true
		columns = 3
	}
}

private extension String {
	static let biometrics = "biometrics"
	static let maxAttempts = "maxAttempts"
	static let columns = "columns"
	static let iconSize = "iconSize"
	static let layout = "layout"
	static let sort = "sort"
	static let showDetails = "showDetails"
	static let sound = "sound"
	static let hapticFeedback = "hapticFeedback"
	static let keepScreenAwake = "keepScreenAwake"
	static let appMode = "appMode"
	static let disguise = "disguise"
	static let showEntryMarker = "showEntryMarker"
}
