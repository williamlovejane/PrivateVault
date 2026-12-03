//
//  PrivacyShield.swift
//  Application
//
//  Full-screen cover shown while the scene is inactive with a presented
//  sheet or cover up. SwiftUI presentations (page sheets, full-screen
//  covers, system pickers) live in layers above the faded vault content,
//  so fading the vault alone cannot hide what is inside them — a window
//  above everything is the only thing that does.
//
//  The shield is transient by design: shown on deactivate, removed on
//  activate. The presented sheet underneath is untouched and keeps
//  working through the round trip.
//

import UIKit

@MainActor
final class PrivacyShield {
	static let shared = PrivacyShield()

	private var window: UIWindow?

	/// True while the cover is up.
	var isActive: Bool { window != nil }

	func show() {
		guard window == nil else { return }
		let scenes = UIApplication.shared.connectedScenes
			.compactMap { $0 as? UIWindowScene }
		guard let scene = scenes.first(where: { $0.activationState != .background }) ?? scenes.first else { return }
		let shield = UIWindow(windowScene: scene)
		shield.windowLevel = .alert + 1_000
		shield.backgroundColor = .black
		shield.rootViewController = UIViewController()
		shield.rootViewController?.view.backgroundColor = .black
		shield.makeKeyAndVisible()
		window = shield
	}

	func hide() {
		window?.isHidden = true
		window = nil
	}
}
