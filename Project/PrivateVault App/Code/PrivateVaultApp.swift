//
//  PrivateVaultApp.swift
//  PrivateVault
//
//  Created by Emilio Peláez on 19/2/21.
//

import Application
import Middleware
import Shared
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
		didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
	) -> Bool {
		// Create the background download session early: pending delegate
		// events for it are dropped if no session with its delegate exists.
		_ = DownloadManager.shared
		return true
	}

	func application(
		_ application: UIApplication,
		handleEventsForBackgroundURLSession identifier: String,
		completionHandler: @escaping () -> Void
	) {
		guard identifier == DownloadManager.backgroundSessionIdentifier else {
			completionHandler()
			return
		}
		DownloadManager.shared.attachBackgroundSession(completionHandler: completionHandler)
	}

	func application(
		_ application: UIApplication,
		supportedInterfaceOrientationsFor window: UIWindow?
	) -> UIInterfaceOrientationMask {
		VideoOrientationController.shared.supportedOrientations
	}
}
