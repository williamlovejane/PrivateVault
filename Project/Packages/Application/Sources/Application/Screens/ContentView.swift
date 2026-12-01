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
import Shared
import SwiftUI

struct ContentView: View {
	
	@StateObject private var appState = AppState()
	@StateObject private var filter = ItemFilter()
	@Environment(\.scenePhase) private var scenePhase
	@EnvironmentObject private var settings: UserSettings
	@EnvironmentObject private var passcodeManager: PasscodeManager
	@EnvironmentObject private var persistenceController: PersistenceManager

	/// When unlocked with the decoy passcode, show a completely data-free vault.
	private var duressMode: Bool { passcodeManager.duressMode }

	var body: some View {
		Group {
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
				Group {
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
				// SwiftUI can keep a stale root inside NavigationView when the
				// branch changes; keying on the mode guarantees the switch and
				// re-runs BrowserView.onAppear so the pending URL is consumed.
				.id(settings.appMode)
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
					DownloadConfirmationPresenter.shared.dismiss()
				} else if phase == .active,
				          DownloadManager.shared.pendingRequest != nil,
				          !appState.isLocked {
					DownloadConfirmationPresenter.shared.show(context: persistenceController.context)
				}
			}
			.environmentObject(appState)
			.environmentObject(filter)
		}
		}
		.onReceive(DownloadManager.finishPublisher, perform: handleDownloadFinished)
			.onReceive(DownloadManager.requestPublisher) { _ in
			guard !appState.isLocked else { return }
			DownloadConfirmationPresenter.shared.show(context: persistenceController.context)
		}
		.onReceive(DownloadManager.rejectPublisher) { _ in
			DownloadConfirmationPresenter.shared.showDuplicate()
		}
		.onChange(of: appState.isLocked) { _, locked in
			// A download request can arrive while the lock screen is up. Show
			// the pending confirmation as soon as the vault is unlocked again.
			if !locked, DownloadManager.shared.pendingRequest != nil {
				DownloadConfirmationPresenter.shared.show(context: persistenceController.context)
			}
		}
	}

	/// Completed web downloads are imported into the folder selected in the
	/// download list (or the vault root when no folder was chosen).
	private func handleDownloadFinished(_ note: Notification) {
		guard let id = note.userInfo?["id"] as? UUID,
		      let url = note.userInfo?["url"] as? URL else { return }
		let folderID = note.userInfo?["folderID"] as? String
		let folder = folderID.flatMap { folder(with: $0) }
		persistenceController.importDownload(at: url, folder: folder) { success in
			DownloadManager.shared.markImported(id: id, success: success)
		}
	}

	private func folder(with identifier: String) -> Folder? {
		guard let uri = URL(string: identifier),
		      let objectID = persistenceController.container.persistentStoreCoordinator
			.managedObjectID(forURIRepresentation: uri),
		      let object = try? persistenceController.context.existingObject(with: objectID)
		else { return nil }
		return object as? Folder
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
