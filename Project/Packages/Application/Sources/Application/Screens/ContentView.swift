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
	/// Observed so that finishing the camouflage setup converts the site
	/// entries that were added before it, without waiting for a relaunch.
	@ObservedObject private var camouflage = CamouflageConfig.shared
	/// Whether at least one download is transferring right now. Only the
	/// derived flag is stored, so the per-tick progress updates in
	/// DownloadManager don't re-render the whole gallery.
	@State private var hasActiveDownload = false
	/// Downloads waiting to be imported, and the one being imported now.
	/// Files are imported one at a time: a burst of imports means a burst of
	/// Core Data saves, and those each re-lay out the whole grid.
	@State private var pendingImports: [PendingImport] = []
	@State private var currentImportID: UUID?
	/// Set while iOS is taking its app switcher snapshot or the app is about
	/// to leave the foreground. The vault fades out instead of being torn
	/// down, so any sheet it is presenting (file picker, photo picker…) keeps
	/// working through the round trip.
	@State private var hidingForSwitch = false

	/// When unlocked with the decoy passcode, show a completely data-free vault.
	private var duressMode: Bool { passcodeManager.duressMode }

	/// The passcode screen is only reachable through the hidden entry. With
	/// the disguise off it is the normal launch screen again.
	private var showsPasscode: Bool {
		appState.isLocked && (appState.showingPasscode || !settings.disguise)
	}

	var body: some View {
		ZStack {
			Color.black.ignoresSafeArea()

			// The game stays mounted for the whole session, underneath
			// everything else. Revealing it is free: no reload, no flash,
			// and the app switcher snapshot is already the game.
			if settings.disguise {
				MotaGameView(onUnlock: requestPasscode,
				             showsMarker: settings.showEntryMarker,
				             entry: settings.entryConfig)
					.ignoresSafeArea()
			}

			Group {
				if !passcodeManager.passcodeSet {
					SetPasscodeView { newCode, newLength in
						withAnimation {
							passcodeManager.passcodeLength = newLength
							passcodeManager.passcode = newCode
							appState.isLocked = false
						}
					}
				} else if showsPasscode {
					LockView(isLocked: $appState.isLocked,
					         title: settings.disguise ? Disguise.name : L("Private Vault"),
					         subtitle: settings.disguise ? L("Enter Passcode") : L("Enter your passcode"),
					         onCancel: settings.disguise ? { appState.showingPasscode = false } : nil)
						.transition(.opacity)
				} else if !appState.isLocked {
					vault
						.transition(.opacity)
				}
			}
			.opacity(hidingForSwitch ? 0 : 1)
			.allowsHitTesting(!hidingForSwitch)
		}
		.environmentObject(appState)
		.environmentObject(filter)
		.fullScreenCover(isPresented: $settings.editingEntry) {
			EntryEditorView(config: settings.entryConfig)
				.environmentObject(settings)
		}
		.onReceive(DownloadManager.finishPublisher, perform: handleDownloadFinished)
		.onReceive(DownloadManager.requestPublisher) { _ in
			guard !appState.isLocked, !passcodeManager.duressMode else { return }
			DownloadConfirmationPresenter.shared.show(context: persistenceController.context)
		}
		.onReceive(DownloadManager.rejectPublisher) { _ in
			DownloadConfirmationPresenter.shared.showDuplicate()
		}
		.onChange(of: scenePhase) { _, phase in
			handleScenePhase(phase)
		}
		.onChange(of: appState.isLocked) { _, locked in
			// Leaving the vault always returns to the disguise, never to the
			// passcode screen: whoever picks the phone up next sees the game.
			// Unlocking is the only transition that dismisses the passcode
			// screen — locking from the hidden entry has to keep it on screen.
			if !locked {
				appState.showingPasscode = false
			}
			// A download request can arrive while the lock screen is up. Show
			// the pending confirmation as soon as the vault is unlocked again.
			// The duress vault must stay data-free, so a pending request stays
			// hidden there until the vault is unlocked with the real passcode.
			if !locked, !passcodeManager.duressMode,
			   DownloadManager.shared.pendingRequest != nil {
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
		// Sites added before the preset picture and tap region were chosen are
		// converted as soon as the setup completes, and again once the store
		// finishes loading on a launch that starts with it already done.
		.onChange(of: camouflage.isReady) { _, _ in
			convertExistingSites()
		}
		.onChange(of: persistenceController.ready) { _, _ in
			convertExistingSites()
			// Disguised entries are pictures kept as thumbnails only; this
			// also strips contents that an earlier build stored on them.
			persistenceController.refreshCamouflageThumbnails()
		}
		// Replacing the preset picture while adjusting the setup repaints the
		// entries that are already disguised, so the gallery agrees with what
		// opening one of them shows.
		.onChange(of: camouflage.image) { _, _ in
			guard persistenceController.ready else { return }
			persistenceController.refreshCamouflageThumbnails()
		}
		.onAppear {
			convertExistingSites()
		}
	}

	/// Applies the disguise to site entries that still look like websites.
	/// Both halves have to be in place first: without the picture there is
	/// nothing to show, and without the region the address is unreachable.
	private func convertExistingSites() {
		guard persistenceController.ready, camouflage.isReady else { return }
		persistenceController.applyCamouflageToExistingWebsites()
	}

	private var vault: some View {
		NavigationView {
			Group {
				if duressMode {
					DuressGalleryView(isLocked: $appState.isLocked)
				} else {
					GalleryView(isLocked: $appState.isLocked)
				}
			}
		}
		.id(duressMode) // rebuild the whole stack when entering/leaving duress mode
		.navigationViewStyle(StackNavigationViewStyle())
	}

	/// Long press on the game's floor badge.
	private func requestPasscode() -> Bool {
		guard passcodeManager.passcodeSet else { return false }
		// `showsPasscode` also requires the vault to be locked, and the vault
		// stays unlocked for as long as the app is running. Without this the
		// press would register but nothing would ever appear.
		withAnimation {
			appState.isLocked = true
			appState.showingPasscode = true
		}
		return true
	}

	private func handleScenePhase(_ phase: ScenePhase) {
		switch phase {
		case .inactive:
			// iOS snapshots the app around now. The vault always hides: with
			// no sheet up the fade reveals the game underneath (or black when
			// the disguise is off), and any presented sheet keeps working
			// through the round trip. A presented sheet or full-screen cover,
			// though, lives in a layer above the faded view and shows its own
			// content — a Quick Look preview, an item editor — so only a
			// window above everything can hide that from the snapshot.
			if isPresentingSheet {
				PrivacyShield.shared.show()
			}
			hidingForSwitch = true
		case .background:
			PrivacyShield.shared.hide()
			hidingForSwitch = false
			appState.isLocked = true
			appState.showingPasscode = false
			passcodeManager.duressMode = false
			DownloadConfirmationPresenter.shared.dismiss()
			// The vault is locked now, so the decrypted copies that previews,
			// shares and the player needed are dead weight: they take up space
			// until iOS decides to reclaim tmp, which on a sideloaded
			// container can be never. Drop them here rather than relying on
			// every screen remembering to clean up after itself.
			DiskStore.purgePreviewFiles()
		case .active:
			PrivacyShield.shared.hide()
			hidingForSwitch = false
			if DownloadManager.shared.pendingRequest != nil,
			   !appState.isLocked,
			   !passcodeManager.duressMode {
				DownloadConfirmationPresenter.shared.show(context: persistenceController.context)
			}
			// Background transfers can finish while the app is
			// suspended; refresh before anything tries to read them.
			DownloadManager.shared.refreshFromSystem()
			DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
				DownloadManager.shared.redeliverPendingImports()
			}
		@unknown default:
			break
		}
		// The idle-timer flag is ignored (and reset) in the background,
		// so it has to be re-applied every time the scene activates.
		applyIdleTimer()
	}

	/// A system sheet (document picker, photo picker, share sheet) also makes
	/// the scene inactive. Those are handled together with the vault's own
	/// presentations: the vault always fades, and the PrivacyShield window
	/// covers whatever the presentation itself is showing.
	private var isPresentingSheet: Bool {
		guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
		      let root = scene.windows.first(where: \.isKeyWindow)?.rootViewController else { return false }
		var controller = root.presentedViewController
		while let next = controller?.presentedViewController {
			controller = next
		}
		return controller != nil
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
