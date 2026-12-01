//
//  ContentView.swift
//  PrivateVault
//
//  Created by Emilio Peláez on 19/2/21.
//

import LockScreen
import Middleware
import Persistence
import Settings
import SwiftUI

struct ContentView: View {
	
	@StateObject private var appState = AppState()
	@StateObject private var filter = ItemFilter()
	@Environment(\.scenePhase) private var scenePhase
	@EnvironmentObject private var settings: UserSettings
	@EnvironmentObject private var passcodeManager: PasscodeManager

	/// When unlocked with the decoy passcode, show a completely data-free vault.
	private var duressMode: Bool { passcodeManager.duressMode }

	var body: some View {
		if !passcodeManager.passcodeSet {
			SetPasscodeView { newCode, newLength in
				withAnimation {
					passcodeManager.passcodeLength = newLength
					passcodeManager.passcode = newCode
					appState.isLocked = false
				}
			}
			.transition(.asymmetric(insertion: .move(edge: .leading), removal: .move(edge: .trailing)))
		} else {
			NavigationView {
				if duressMode {
					DuressGalleryView(isLocked: $appState.isLocked)
				} else if settings.appMode == .browser {
					BrowserView(onExit: { settings.appMode = .files },
					            initialURL: appState.pendingBrowserURL,
					            onInitialURLConsumed: { appState.pendingBrowserURL = nil })
						.navigationBarHidden(true)
				} else {
					GalleryView(isLocked: $appState.isLocked)
				}
			}
			.id(duressMode) // rebuild the whole stack when entering/leaving duress mode
			.navigationViewStyle(StackNavigationViewStyle())
			.transition(.asymmetric(insertion: .move(edge: .leading), removal: .move(edge: .trailing)))
			.overlay(
				Group {
					if appState.isLocked {
						LockView(isLocked: $appState.isLocked)
							.transition(.asymmetric(insertion: .opacity, removal: .move(edge: .bottom)))
					}
				}
			)
			.onChange(of: scenePhase) { _, phase in
				// Only lock when the app actually goes to the background. Presenting
				// a system sheet (file importer, photo picker, camera…) briefly makes
				// the scene .inactive; locking there dismisses the sheet and bounces
				// back to the passcode screen.
				if phase == .background {
					appState.isLocked = true
				}
			}
			.environmentObject(appState)
			.environmentObject(filter)
		}
	}
}

struct ContentView_Previews: PreviewProvider {
	static let preview = PreviewEnvironment()
	
	static var previews: some View {
		ContentView()
			.environment(\.managedObjectContext, preview.context)
			.environmentObject(preview.controller)
			.environmentObject(UserSettings())
			.environmentObject(PasscodeManager())
			.environmentObject(AppState())
	}
}
