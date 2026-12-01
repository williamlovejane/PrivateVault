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
	
	@Published public var appMode: AppMode = AppMode(rawValue: UserDefaults.standard.integer(forKey: .appMode)) ?? .files {
		didSet { UserDefaults.standard.set(appMode.rawValue, forKey: .appMode) }
	}
	
	@Published public var folderIconSize: IconSizePreference = IconSizePreference(rawValue: UserDefaults.standard.object(forKey: .folderIconSize) as? Int ?? 1) ?? .medium {
		didSet { UserDefaults.standard.set(folderIconSize.rawValue, forKey: .folderIconSize) }
	}
	
	@Published public var websiteIconSize: IconSizePreference = IconSizePreference(rawValue: UserDefaults.standard.object(forKey: .websiteIconSize) as? Int ?? 1) ?? .medium {
		didSet { UserDefaults.standard.set(websiteIconSize.rawValue, forKey: .websiteIconSize) }
	}
	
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
	static let sort = "sort"
	static let showDetails = "showDetails"
	static let sound = "sound"
	static let hapticFeedback = "hapticFeedback"
	static let appMode = "appMode"
	static let folderIconSize = "folderIconSize"
	static let websiteIconSize = "websiteIconSize"
}
