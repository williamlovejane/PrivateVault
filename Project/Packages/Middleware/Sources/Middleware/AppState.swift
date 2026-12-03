//
//  AppState.swift
//  PrivateVault
//
//  Created by Elena Meneghini on 24/09/2021.
//

import Combine
import Foundation
import Persistence
import Shared

public class AppState: ObservableObject {
	@Published public var isLocked = !demoSkipPasscode

	/// Whether the passcode screen is on top of the disguise. The app can be
	/// locked while the game is on screen (the normal state), and only the
	/// hidden entry turns this on.
	@Published public var showingPasscode = false

	@Published public var currentFolder: Folder?

	public init() {}
}
