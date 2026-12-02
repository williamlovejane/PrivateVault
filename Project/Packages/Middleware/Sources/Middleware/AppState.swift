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

	/// URL to open in the embedded browser when switching to browser mode
	/// (e.g. tapping a website item in the gallery).
	@Published public var pendingBrowserURL: URL?

	/// Most recent website item opened as a standalone page. Keeping this
	/// separate from the sheet state matters: the user closes the full-screen
	/// site page first, which clears `openSite`, before tapping the browser
	/// button — so the browser must not depend on the sheet still being open.
	@Published public var lastSiteURL: URL?

	public init() {}
}
