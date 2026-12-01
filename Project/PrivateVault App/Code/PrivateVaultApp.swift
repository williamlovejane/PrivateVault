//
//  PrivateVaultApp.swift
//  PrivateVault
//
//  Created by Emilio Peláez on 19/2/21.
//

import Application
import Middleware
import SwiftUI
import UIKit

@main
struct PrivateVaultApp: App {
	@UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

	init() {
		LanguageManager.install()
	}

	var body: some Scene {
		WindowGroup {
			Application()
		}
	}
}

final class AppDelegate: NSObject, UIApplicationDelegate {
	func application(
		_ application: UIApplication,
		supportedInterfaceOrientationsFor window: UIWindow?
	) -> UIInterfaceOrientationMask {
		VideoOrientationController.shared.supportedOrientations
	}
}
