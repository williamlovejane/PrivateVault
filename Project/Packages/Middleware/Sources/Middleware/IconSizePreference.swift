//
//  IconSizePreference.swift
//  PrivateVault
//

import Foundation

/// User-selectable size for home-screen folder and website icons.
public enum IconSizePreference: Int, CaseIterable, Identifiable {
	case small = 0
	case medium = 1
	case large = 2
	
	public var id: Int { rawValue }
	
	public var label: String {
		switch self {
		case .small: return "Small"
		case .medium: return "Medium"
		case .large: return "Large"
		}
	}
}
