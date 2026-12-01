//
//  Localization.swift
//  Shared
//
//  Lightweight bridge so every package can translate user-facing strings
//  without depending on Middleware (which itself depends on Shared).
//

import Foundation

/// Installed by LanguageManager at launch. Keeping the hook here avoids a
/// circular package dependency.
public var localizedStringHook: ((String) -> String)?

/// Translate a literal UI string into the selected app language.
/// Returns the original key if no translation is available.
public func L(_ key: String) -> String {
	localizedStringHook?(key) ?? key
}
