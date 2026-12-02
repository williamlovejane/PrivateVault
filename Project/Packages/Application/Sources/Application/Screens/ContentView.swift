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
import UIKit

struct ContentView: View {
	
	@StateObject private var appState = AppState()
	@StateObject private var filter = ItemFilter()
	@Environment(\.scenePhase) private var scenePhase
	@EnvironmentObject private var settings: UserSettings
	@EnvironmentObject private var passcodeManager: PasscodeManager
	@EnvironmentObject private var persistenceController: PersistenceManager
	/// Whether at least one download is transferring right now. Only the
	/// derived flag is stored, so the per-tick progress updates in
	/// DownloadManager don't re-render the whole gallery.
	@State private var hasActiveDownload = false
	/// Downloads waiting to be imported, and the one being imported now.
	/// Files are imported one at a time: a burst of imports means a burst of
	/// Core Data saves, and those each re-lay out the whole grid.
	@State private var pendingImports: [PendingImport] = []
	@State private var currentImportID: UUID?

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
				if phase == .active {
					// Background transfers can finish while the app is
					// suspended; refresh before anything tries to read them.
					DownloadManager.shared.refreshFromSystem()
					DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
						DownloadManager.shared.redeliverPendingImports()
					}
				}
				// The idle-timer flag is ignored (and reset) in the background,
				// so it has to be re-applied every time the scene activates.
				applyIdleTimer()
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
			applyIdleTimer()
		}
		.onReceive(DownloadManager.shared.$tasks
			.map { tasks in tasks.contains { $0.state == .downloading } }
			.removeDuplicates()) { active in
			hasActiveDownload = active
			applyIdleTimer()
		}
		.onChange(of: settings.keepScreenAwake) { _, _ in
			applyIdleTimer()
		}
		.onAppear {
			applyIdleTimer()
			// A background transfer can finish while no UI is observing the
			// notification. Wait for the first frame before starting, so the
			// gallery is on screen and responsive when imports begin.
			DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
				DownloadManager.shared.redeliverPendingImports()
			}
		}
		.onDisappear {
			// Never leave the screen pinned on after this screen goes away.
			UIApplication.shared.isIdleTimerDisabled = false
		}
	}

	/// Keeps the display awake only while it is genuinely useful: a download
	/// is running, the user asked for it, the app is in the foreground and
	/// the vault isn't sitting behind the lock screen.
	private func applyIdleTimer() {
		let keepAwake = settings.keepScreenAwake
			&& hasActiveDownload
			&& scenePhase == .active
			&& !appState.isLocked
		if UIApplication.shared.isIdleTimerDisabled != keepAwake {
			UIApplication.shared.isIdleTimerDisabled = keepAwake
		}
	}

	/// Completed web downloads are imported into the folder selected in the
	/// download list (or the vault root when no folder was chosen).
	private func handleDownloadFinished(_ note: Notification) {
		guard let id = note.userInfo?["id"] as? UUID,
		      let url = note.userInfo?["url"] as? URL else { return }
		// The same completion can arrive from the delegate and from the
		// gallery-appears sweep; keep only one entry per task.
		guard currentImportID != id,
		      !pendingImports.contains(where: { $0.id == id }) else { return }
		pendingImports.append(PendingImport(id: id,
		                                    url: url,
		                                    folderID: note.userInfo?["folderID"] as? String))
		drainImportQueue()
	}

	/// Imports one file at a time, pausing briefly between them so SwiftUI
	/// can lay out the new item before the next Core Data save arrives.
	private func drainImportQueue() {
		guard currentImportID == nil, !pendingImports.isEmpty else { return }
		let item = pendingImports.removeFirst()
		currentImportID = item.id
		let folder = item.folderID.flatMap { folder(with: $0) }
		persistenceController.importDownload(at: item.url, folder: folder) { success in
			DownloadManager.shared.markImported(id: item.id, success: success)
			currentImportID = nil
			DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
				drainImportQueue()
			}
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

/// A finished download waiting for its turn in the import queue.
private struct PendingImport: Identifiable {
	let id: UUID
	let url: URL
	let folderID: String?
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
