//
//  VideoPlayerNotifications.swift
//  PrivateVault
//
//  Shared notification names so ItemViews (player) and Application
//  (orientation mask) can coordinate without depending on each other.
//

import Foundation

public extension Notification.Name {
	static let privateVaultVideoPlayerDidAppear = Notification.Name("PrivateVaultVideoPlayerDidAppear")
	static let privateVaultVideoPlayerDidDisappear = Notification.Name("PrivateVaultVideoPlayerDidDisappear")
}
