//
//  SettingsView.swift
//  PrivateVault
//
//  Created by Ian Manor on 20/02/21.
//

import Shared
import Combine
import LocalAuthentication
import LockScreen
import Middleware
import PhotosUI
import SwiftUI
import UIKit
import UIToolKit

public struct SettingsView: View {
	@EnvironmentObject private var settings: UserSettings
	@EnvironmentObject private var passcodeManager: PasscodeManager
	@EnvironmentObject private var language: LanguageManager
	@Environment(\.dismiss) var dismiss

	/// Shared so the rows below disappear the moment a value is saved.
	@ObservedObject private var camouflage = CamouflageConfig.shared
	@State private var showCamouflagePicker = false
	@State private var pickedCamouflageImage: PhotosPickerItem?
	@State private var showHidePrompt = false
	/// Taps collected on the title so far, and when the last one landed.
	@State private var titleTaps = 0
	@State private var lastTitleTap = Date.distantPast

	let biometricsContext = LAContext()

	@State var resetPasscode: Bool = false
	@State var setDecoyPasscode: Bool = false
	@State var showDecoyConflict: Bool = false
	let version = "1.0"
	
	public init() {}
	
	var biometricSupported: Bool {
		biometricsContext.availableType != .none
	}

	var biometricTitle: String {
		switch biometricsContext.availableType {
		case .faceID: return "Face ID"
		case .touchID: return "Touch ID"
		case _: return ""
		}
	}

	public var body: some View {
		NavigationStack {
			Form {
				Section(header: Text(L("Security"))) {
					if biometricSupported {
						HStack {
							Text(L(biometricTitle))
							Spacer()
							Toggle("", isOn: $settings.biometrics)
						}
					}
					HStack {
						Stepper(value: $settings.maxAttempts, in: 1 ... 10) {
							HStack {
								Text(L("Attempt Limit"))
								Text("\(settings.maxAttempts)")
							}
						}
					}
					Button {
						resetPasscode = true
					} label: {
						HStack {
							Text(L("Reset Passcode"))
								.foregroundColor(.primary)
							Spacer()
							Image(systemName: "chevron.right")
								.font(.footnote.weight(.semibold))
								.foregroundColor(Color(.tertiaryLabel))
						}
					}
					if passcodeManager.decoyPasscodeSet {
						HStack {
							VStack(alignment: .leading, spacing: 2) {
								Text(L("Decoy Passcode"))
								Text(L("Unlocks an empty vault"))
									.font(.caption)
									.foregroundColor(.secondary)
							}
							Spacer()
							Button(L("Remove")) {
								passcodeManager.clearDecoyPasscode()
							}
							.foregroundColor(.red)
						}
					} else {
						Button {
							setDecoyPasscode = true
						} label: {
							HStack {
								Text(L("Set Decoy Passcode"))
									.foregroundColor(.primary)
								Spacer()
								Image(systemName: "chevron.right")
									.font(.footnote.weight(.semibold))
									.foregroundColor(Color(.tertiaryLabel))
							}
						}
					}
				}
				Section(header: Text(L("Disguise"))) {
					Toggle(isOn: $settings.disguise) {
						VStack(alignment: .leading, spacing: 2) {
							Text(L("Open as a game"))
							Text(L("Starts in a playable game. Hold the toolbar, then tap the bottom-left corner three times."))
								.font(.caption)
								.foregroundColor(.secondary)
						}
					}
					if settings.disguise {
						Button {
							settings.editingEntry = true
						} label: {
							HStack {
								Text(L("Customise entry"))
								Spacer()
								Image(systemName: "chevron.right")
									.font(.footnote.weight(.semibold))
									.foregroundColor(.secondary)
							}
						}
						Toggle(isOn: $settings.showEntryMarker) {
							VStack(alignment: .leading, spacing: 2) {
								Text(L("Show entry marker"))
								Text(L("Outlines where to press. The gesture works with the marker hidden too."))
									.font(.caption)
									.foregroundColor(.secondary)
							}
						}
					}
				}
				// The rows show until both halves are set, and again after the
				// settings title has been tapped ten times. Once both are set
				// the section takes itself away, so nothing advertises it.
				if camouflage.showsSettings {
					Section(header: Text(L("Website Camouflage")), footer: Text(L("Website entries whose address contains telegram are shown as the picture, and five quick taps inside the chosen area open the real site."))) {
						Button {
							showCamouflagePicker = true
						} label: {
							HStack {
								Label(L("Preset Picture"), systemImage: "photo")
									.foregroundColor(.primary)
								Spacer()
								Image(systemName: "chevron.right")
									.font(.footnote.weight(.semibold))
									.foregroundColor(Color(.tertiaryLabel))
							}
						}
						NavigationLink(destination: CamouflageRegionView(image: camouflage.image,
						                                                 initial: camouflage.region) { region in
							camouflage.save(region: region)
							askAboutHiding()
						}) {
							HStack {
								Label(L("Tap Area"), systemImage: "hand.tap")
								Spacer()
							}
						}
					}
					// Kept with the section (and away from the other alerts on
					// this screen) because it only ever fires from these rows.
					.alert(Text(L("Hide These Options?")), isPresented: $showHidePrompt) {
						Button(L("Hide"), role: .destructive) {
							camouflage.hide()
						}
						Button(L("Keep"), role: .cancel) {}
					} message: {
						Text(L("They can be brought back later if you need to change them."))
					}
				}
				Section(header: Text(L("General"))) {
					Picker(L("Language"), selection: $language.language) {
						ForEach(AppLanguage.allCases) { option in
							Text(L(option.title))
								.tag(option)
						}
					}
					Toggle(isOn: $settings.sound) {
						Text(L("Sound"))
					}
				Toggle(isOn: $settings.hapticFeedback) {
					Text(L("Haptic Feedback"))
				}
				Toggle(isOn: $settings.keepScreenAwake) {
					VStack(alignment: .leading, spacing: 2) {
						Text(L("Keep Screen Awake"))
						Text(L("Prevents the screen from locking while a download is running."))
							.font(.caption)
							.foregroundColor(.secondary)
					}
				}
				VStack(alignment: .leading, spacing: 6) {
					HStack {
						Text(L("Icon Size"))
						Spacer()
						Text("\(Int((settings.iconSize * 100).rounded()))%")
							.foregroundColor(.secondary)
					}
					Slider(value: $settings.iconSize,
					       in: UserSettings.iconSizeRange,
					       step: 0.05)
				}
				Picker(L("Layout"), selection: $settings.layout) {
					Text(L("Grid")).tag(GalleryLayout.grid)
					Text(L("List")).tag(GalleryLayout.list)
				}
				NavigationLink(destination: StorageInspectorView()) {
					HStack {
						Label(L("Storage & Files"), systemImage: "internaldrive")
						Spacer()
					}
				}
			}
				Section(header: Text(L("Legal"))) {
					NavigationLink(destination: AboutView()) {
						Text(L("About"))
					}
					NavigationLink(destination: SettingsLicenseView()) {
						Text(L("License"))
					}
					NavigationLink(destination: SettingsPrivacyView()) {
						Text(L("Privacy"))
					}
				}
			}
			.listStyle(InsetGroupedListStyle())
			.navigationBarTitleDisplayMode(.inline)
			.photosPicker(isPresented: $showCamouflagePicker, selection: $pickedCamouflageImage, matching: .images)
			.onChange(of: pickedCamouflageImage) { _, picked in
				guard let picked else { return }
				Task {
					let data = try? await picked.loadTransferable(type: Data.self)
					await MainActor.run {
						if let data, let image = UIImage(data: data) {
							camouflage.save(image: image)
						}
						pickedCamouflageImage = nil
						askAboutHiding()
					}
				}
			}
			.navigationDestination(isPresented: $resetPasscode) { resetView }
			.navigationDestination(isPresented: $setDecoyPasscode) { decoyView }
			.alert(Text(L("Decoy Can't Match Passcode")), isPresented: $showDecoyConflict) {
				Button(L("OK"), role: .cancel) {}
			} message: {
				Text(L("The decoy passcode must be different from your real passcode. Please choose another one."))
			}
			.toolbar {
				ToolbarItem(placement: .cancellationAction) {
					ModalDismissButton(dismiss)
				}
				// The title doubles as the way back to the camouflage rows.
				// Nothing marks it as tappable: ten quick taps bring them
				// back, anything less does nothing at all.
				ToolbarItem(placement: .principal) {
					Text(L("Settings"))
						.font(.headline)
						.contentShape(Rectangle())
						.padding(.horizontal, 8)
						.onTapGesture(perform: handleTitleTap)
				}
			}
		}
	}

	/// Counts taps on the title. A pause longer than `revealTapGap` starts
	/// the count over, so stray taps spread over a session never add up.
	func handleTitleTap() {
		let now = Date()
		if now.timeIntervalSince(lastTitleTap) > CamouflageConfig.revealTapGap {
			titleTaps = 0
		}
		titleTaps += 1
		lastTitleTap = now

		guard titleTaps >= CamouflageConfig.revealTapsNeeded else { return }
		titleTaps = 0
		lastTitleTap = .distantPast
		camouflage.reveal()
	}

	/// Offers to put the rows away again after a save.
	///
	/// Only when the rows were brought back by the title taps: the first
	/// setup hides them on its own, and asking then would only be noise.
	private func askAboutHiding() {
		guard camouflage.isRevealed else { return }
		// A beat later: the region editor is still being popped at this point,
		// and an alert raised mid-transition never appears.
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
			guard camouflage.isRevealed else { return }
			showHidePrompt = true
		}
	}

	var resetView: some View {
		SetPasscodeView { newCode, newLength in
			// A decoy passcode must match the real passcode's length. If the real
			// passcode changes length or value, drop the old decoy to avoid conflicts.
			if passcodeManager.decoyPasscodeSet && (newLength != passcodeManager.passcodeLength || newCode == passcodeManager.decoyPasscode) {
				passcodeManager.clearDecoyPasscode()
			}
			passcodeManager.passcodeLength = newLength
			passcodeManager.passcode = newCode
			resetPasscode = false
		} onCancel: {
			resetPasscode = false
		}
		.navigationBarTitle(Text(L("Reset")), displayMode: .inline)
	}

	var decoyView: some View {
		SetPasscodeView(codeLength: passcodeManager.passcodeLength,
		                title: "Create Decoy Passcode",
		                fixedLength: true) { newCode, _ in
			guard newCode != passcodeManager.passcode else {
				setDecoyPasscode = false
				showDecoyConflict = true
				return
			}
			passcodeManager.decoyPasscode = newCode
			setDecoyPasscode = false
		} onCancel: {
			setDecoyPasscode = false
		}
		.navigationBarTitle(Text(L("Decoy Passcode")), displayMode: .inline)
	}

	var footer: some View {
		HStack {
			Spacer()
			Text(String(format: L("Version %@"), version))
				.font(.footnote)
				.foregroundColor(Color(.secondaryLabel))
			Spacer()
		}
	}

	func requestBiometric() {
		let context = LAContext()
		var error: NSError?

		if context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) {
		} else {
			return
		}
	}
}

struct SettingsView_Previews: PreviewProvider {
	static var previews: some View {
		SettingsView()
			.environmentObject(UserSettings())
			.environmentObject(PasscodeManager())
			.environmentObject(LanguageManager.shared)
	}
}
