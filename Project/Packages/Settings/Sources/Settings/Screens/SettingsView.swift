//
//  SettingsView.swift
//  PrivateVault
//
//  Created by Ian Manor on 20/02/21.
//

import LocalAuthentication
import LockScreen
import Middleware
import SwiftUI
import UIToolKit

public struct SettingsView: View {
	@EnvironmentObject private var settings: UserSettings
	@EnvironmentObject private var passcodeManager: PasscodeManager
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
				Section(header: Text("Security")) {
					if biometricSupported {
						HStack {
							Text(biometricTitle)
							Spacer()
							Toggle("", isOn: $settings.biometrics)
						}
					}
					HStack {
						Stepper(value: $settings.maxAttempts, in: 1 ... 10) {
							HStack {
								Text("Attempt Limit")
								Text("\(settings.maxAttempts)")
							}
						}
					}
					Button {
						resetPasscode = true
					} label: {
						HStack {
							Text("Reset Passcode")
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
								Text("Decoy Passcode")
								Text("Unlocks an empty vault")
									.font(.caption)
									.foregroundColor(.secondary)
							}
							Spacer()
							Button("Remove") {
								passcodeManager.clearDecoyPasscode()
							}
							.foregroundColor(.red)
						}
					} else {
						Button {
							setDecoyPasscode = true
						} label: {
							HStack {
								Text("Set Decoy Passcode")
									.foregroundColor(.primary)
								Spacer()
								Image(systemName: "chevron.right")
									.font(.footnote.weight(.semibold))
									.foregroundColor(Color(.tertiaryLabel))
							}
						}
					}
				}
				Section(header: Text("General")) {
					Toggle(isOn: $settings.sound) {
						Text("Sound")
					}
				Toggle(isOn: $settings.hapticFeedback) {
					Text("Haptic Feedback")
				}
				Picker("Folder Icon Size", selection: $settings.folderIconSize) {
					ForEach(IconSizePreference.allCases) { Text($0.label).tag($0) }
				}
				Picker("Website Icon Size", selection: $settings.websiteIconSize) {
					ForEach(IconSizePreference.allCases) { Text($0.label).tag($0) }
				}
				Button {
					dismiss()
					settings.appMode = .browser
				} label: {
						HStack {
							Label("Web Browser", systemImage: "globe")
							Spacer()
						}
					}
					NavigationLink(destination: StorageInspectorView()) {
						HStack {
							Label("Storage & Files", systemImage: "internaldrive")
							Spacer()
						}
					}
				}
				Section(header: Text("iCloud")) {
					CloudSyncStatusRow()
				}
				Section(header: Text("Legal")) {
					NavigationLink(destination: AboutView()) {
						Text("About")
					}
					NavigationLink(destination: SettingsLicenseView()) {
						Text("License")
					}
					NavigationLink(destination: SettingsPrivacyView()) {
						Text("Privacy")
					}
				}
			}
			.listStyle(InsetGroupedListStyle())
			.navigationTitle("Settings")
			.navigationDestination(isPresented: $resetPasscode) { resetView }
			.navigationDestination(isPresented: $setDecoyPasscode) { decoyView }
			.alert("Decoy Can't Match Passcode", isPresented: $showDecoyConflict) {
				Button("OK", role: .cancel) {}
			} message: {
				Text("The decoy passcode must be different from your real passcode. Please choose another one.")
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
		}
		.navigationBarTitle(Text("Reset"), displayMode: .inline)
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
		}
		.navigationBarTitle(Text("Decoy Passcode"), displayMode: .inline)
	}

	var footer: some View {
		HStack {
			Spacer()
			Text("Version \(version)")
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
	}
}
