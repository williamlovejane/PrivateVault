//
//  LanguageManager.swift
//  PrivateVault
//
//  App-level language selection. SwiftUI resolves LocalizedStringKey through
//  Bundle.main, so we install a small Bundle subclass that redirects lookups
//  to the selected .lproj inside this package's resource bundle.
//

import Foundation
import Shared
import SwiftUI

public enum AppLanguage: String, CaseIterable, Identifiable {
	case system
	case english
	case chinese

	public var id: String { rawValue }

	public var title: String {
		switch self {
		case .system: return "System"
		case .english: return "English"
		case .chinese: return "简体中文"
		}
	}
}

public final class LanguageManager: ObservableObject {
	public static let shared = LanguageManager()

	@Published public var language: AppLanguage {
		didSet {
			UserDefaults.standard.set(language.rawValue, forKey: "appLanguage")
			refresh()
		}
	}

	/// Bumped whenever the effective language changes so root views can rebuild.
	@Published public private(set) var revision = 0

	private static var installed = false

	private init() {
		let stored = UserDefaults.standard.string(forKey: "appLanguage") ?? AppLanguage.system.rawValue
		language = AppLanguage(rawValue: stored) ?? .system
	}

	/// Call once at app launch, before any view is rendered.
	public static func install() {
		guard !installed else { return }
		installed = true
		// Direct call sites (L("...")) are the primary mechanism; the bundle
		// override remains as a fallback for literal strings that were not
		// converted, e.g. interpolated LocalizedStringKey values.
		localizedStringHook = { shared.localized($0) }
		object_setClass(Bundle.main, LocalizedBundle.self)
		_ = shared
	}

	public var effectiveLanguage: String {
		switch language {
		case .system:
			let preferred = Locale.preferredLanguages.first ?? "en"
			return preferred.lowercased().hasPrefix("zh") ? "zh-Hans" : "en"
		case .english: return "en"
		case .chinese: return "zh-Hans"
		}
	}

	public var locale: Locale { Locale(identifier: effectiveLanguage) }

	public func localized(_ key: String) -> String {
		guard effectiveLanguage == "zh-Hans" else { return key }
		return Self.chineseStrings[key] ?? key
	}

	/// Load the compiled Localizable.strings directly. This avoids relying on
	/// Bundle.localizedString(_:), which SwiftUI does not always route through
	/// Bundle.main on newer iOS versions.
	private static let chineseStrings: [String: String] = {
		guard let path = Bundle.module.path(forResource: "Localizable",
		                                    ofType: "strings",
		                                    inDirectory: "zh-Hans.lproj"),
		      let text = try? String(contentsOfFile: path, encoding: .utf8)
		else { return [:] }
		return parseStrings(text)
	}()

	/// SwiftPM copies .strings files verbatim (old-style text format), which
	/// NSDictionary(contentsOfFile:) cannot read. Parse the key/value pairs.
	private static func parseStrings(_ text: String) -> [String: String] {
		let chars = Array(text)
		var index = 0
		var result: [String: String] = [:]

		func skipWhitespace() {
			while index < chars.count, chars[index].isWhitespace { index += 1 }
		}

		func readQuoted() -> String? {
			guard index < chars.count, chars[index] == "\"" else { return nil }
			index += 1
			var value = ""
			while index < chars.count {
				let character = chars[index]
				if character == "\\", index + 1 < chars.count {
					let next = chars[index + 1]
					switch next {
					case "n": value.append("\n")
					case "r": value.append("\r")
					case "t": value.append("\t")
					case "\"": value.append("\"")
					case "\\": value.append("\\")
					default: value.append(next)
					}
					index += 2
					continue
				}
				if character == "\"" {
					index += 1
					return value
				}
				value.append(character)
				index += 1
			}
			return nil
		}

		while index < chars.count {
			skipWhitespace()
			if index + 1 < chars.count, chars[index] == "/", chars[index + 1] == "*" {
				index += 2
				while index + 1 < chars.count, !(chars[index] == "*" && chars[index + 1] == "/") {
					index += 1
				}
				index = min(index + 2, chars.count)
				continue
			}
			guard let key = readQuoted() else {
				index += 1
				continue
			}
			skipWhitespace()
			guard index < chars.count, chars[index] == "=" else { continue }
			index += 1
			skipWhitespace()
			guard let value = readQuoted() else { continue }
			result[key] = value
		}
		return result
	}

	fileprivate static func bundle(for language: String) -> Bundle? {
		let resourceBundle: Bundle = .module
		guard let path = resourceBundle.path(forResource: language, ofType: "lproj") else { return nil }
		return Bundle(path: path)
	}

	fileprivate func refresh() {
		UserDefaults.standard.set([effectiveLanguage], forKey: "AppleLanguages")
		revision += 1
	}
}

private final class LocalizedBundle: Bundle {
	override func localizedString(forKey key: String, value: String?, table tableName: String?) -> String {
		if let override = LanguageManager.bundle(for: LanguageManager.shared.effectiveLanguage), override !== self {
			return override.localizedString(forKey: key, value: value, table: tableName)
		}
		return super.localizedString(forKey: key, value: value, table: tableName)
	}
}
