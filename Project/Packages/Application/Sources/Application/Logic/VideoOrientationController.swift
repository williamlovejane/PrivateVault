//
//  VideoOrientationController.swift
//  PrivateVault
//
//  Keeps the vault grid portrait-only but lets the full-screen video player
//  follow the device orientation. The app delegate reads `supportedOrientations`
//  for every window, so the mask flips while a video is presented.
//

import Combine
import Foundation
import Persistence
import UIKit

public final class VideoOrientationController: ObservableObject {
	public static let shared = VideoOrientationController()

	@Published public private(set) var allowsLandscape = false

	public var supportedOrientations: UIInterfaceOrientationMask {
		allowsLandscape ? [.portrait, .landscapeLeft, .landscapeRight] : .portrait
	}

	private init() {
		NotificationCenter.default.addObserver(
			self,
			selector: #selector(playerDidAppear),
			name: .privateVaultVideoPlayerDidAppear,
			object: nil
		)
		NotificationCenter.default.addObserver(
			self,
			selector: #selector(playerDidDisappear),
			name: .privateVaultVideoPlayerDidDisappear,
			object: nil
		)
	}

	@objc private func playerDidAppear() { setAllowsLandscape(true) }
	@objc private func playerDidDisappear() { setAllowsLandscape(false) }

	private func setAllowsLandscape(_ value: Bool) {
		guard allowsLandscape != value else { return }
		allowsLandscape = value
		DispatchQueue.main.async {
			UIViewController.attemptRotationToDeviceOrientation()
		}
	}
}
