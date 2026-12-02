//
//  SettingsView.swift
//  PrivateVault
//
//  Created by Ian Manor on 20/02/21.
//

import Shared
import LocalAuthentication
import LockScreen
import Middleware
import SwiftUI
import UIToolKit

public struct SettingsView: View {
	@EnvironmentObject private var settings: UserSettings
	@EnvironmentObject private var passcodeManager: PasscodeManager
	@EnvironmentObject private var language: LanguageManager
	@Environment(\.dismiss) var dismiss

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
				Button {
					dismiss()
					settings.appMode = .browser
				} label: {
						HStack {
							Label(L("Web Browser"), systemImage: "globe")
							Spacer()
						}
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
			.navigationTitle(L("Settings"))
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
			}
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
