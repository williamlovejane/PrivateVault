//
//  LockView.swift
//  PrivateVault
//
//  Created by Emilio Peláez on 20/2/21.
//

import Shared
import Middleware
import SharedUI
import SwiftUI
import UIToolKit

public struct LockView: View {
	enum CodeState {
		case undefined
		case correct
		case incorrect
	}

	@EnvironmentObject private var settings: UserSettings
	@EnvironmentObject private var passcodeManager: PasscodeManager
	@ObservedObject var lockoutManager = LockoutManager()
	@Binding var isLocked: Bool
	/// Shown instead of "Private Vault" when the app is disguised as a game.
	let title: String
	let subtitle: String?
	/// Leaving the passcode screen without unlocking. Only provided when the
	/// screen was reached from the disguise, which also switches the wording
	/// that would otherwise give the vault away.
	let onCancel: (() -> Void)?
	@State var code = ""
	@State var codeState: CodeState = .undefined
	@State var incorrectAnimation = false
	@State var showExitConfirm = false
	@State private var idleWork: DispatchWorkItem?
	
	public init(isLocked: Binding<Bool>,
	            title: String = "Private Vault",
	            subtitle: String? = "Enter your passcode",
	            onCancel: (() -> Void)? = nil) {
		self._isLocked = isLocked
		self.title = title
		self.subtitle = subtitle
		self.onCancel = onCancel
	}
	
	var maxDigits: Int { passcodeManager.passcode.count }
	var codeIsFullyEntered: Bool { code.count == maxDigits }
	var codeIsCorrect: Bool { code == passcodeManager.passcode }
	var codeIsDecoy: Bool { passcodeManager.decoyPasscodeSet && code == passcodeManager.decoyPasscode }
	/// Reached from the game, so nothing on this screen may mention a vault.
	var isDiscreet: Bool { onCancel != nil }
	var remainingAttempts: Int {
		if lockoutManager.isLockedOut { return 0 }
		return settings.maxAttempts - lockoutManager.wrongAttempts
	}

	public var body: some View {
		ZStack {
			TelegramLockBackground()
			VStack(spacing: 26) {
				TelegramLockHeader(title: title, subtitle: subtitle)
				AttemptsRemainingView(attemptsRemaining: remainingAttempts, unlockDate: lockoutManager.unlockDate)
					.opacity(lockoutManager.wrongAttempts > 0 || lockoutManager.isLockedOut ? 1.0 : 0.0)
				InputDisplay(input: $code, codeLength: passcodeManager.passcodeLength, textColor: textColor, displayColor: displayColor)
					.shake(incorrectAnimation, distance: 10, count: 4)
				KeypadView(input: input, delete: delete) {
					BiometricAuthenticationButton {
						allowEntry()
					}
				}
				.lockedOut(lockoutManager.isLockedOut)
			}
			.frame(maxWidth: 320)
			.scaledForSmallScreen(cutoff: 640, scale: 0.9)
			.onChange(of: lockoutManager.isLockedOut) { _, value in
				guard !value else { return }
				lockoutManager.resetAttempts()
				code = ""
				codeState = .undefined
			}
		}
		.overlay(alignment: .top) {
			HStack {
				if let onCancel {
					Button(action: onCancel) {
						HStack(spacing: 6) {
							Image(systemName: "chevron.left")
							Text(L("Back"))
						}
						.font(.subheadline.weight(.semibold))
						.foregroundStyle(.white)
						.padding(.horizontal, 16)
						.padding(.vertical, 9)
						.lockGlass(TelegramLockTheme.accent, in: Capsule(), interactive: false)
					}
				}
				Spacer()
				Button {
					showExitConfirm = true
				} label: {
					HStack(spacing: 6) {
						Image(systemName: "power")
						Text(L("Exit"))
					}
					.font(.subheadline.weight(.semibold))
					.foregroundStyle(.white)
					.padding(.horizontal, 16)
					.padding(.vertical, 9)
					.lockGlass(TelegramLockTheme.danger, in: Capsule(), interactive: false)
				}
			}
			.padding(20)
		}
		.onAppear { scheduleIdleReturn() }
		.onDisappear { idleWork?.cancel() }
		.alert(Text(L("Exit App?")), isPresented: $showExitConfirm) {
			Button(L("Exit"), role: .destructive) { exitApp() }
			Button(L("Cancel"), role: .cancel) {}
		} message: {
			if isDiscreet {
				Text(L("The app will close. You'll need to enter the passcode again next time."))
			} else {
				Text(L("The app will close. Your vault stays locked — you'll need to enter the passcode again next time."))
			}
		}
		.onShake {
			withAnimation { settings.biometrics = true }
		}
	}

	/// Terminates the process. This is a sideloaded/LiveContainer build, so the
	/// normal App Store restrictions on programmatic exit don't apply.
	func exitApp() {
		exit(0)
	}

	var textColor: Color {
		switch codeState {
		case .correct: return .green
		case .incorrect: return .red
		case _ where remainingAttempts == 0: return .red
		case _: return .white
		}
	}

	var displayColor: Color? {
		switch codeState {
		case .correct: return .green
		case .incorrect: return .red
		case _ where remainingAttempts == 0: return .red
		case _: return nil
		}
	}

	func input(_ string: String) {
		scheduleIdleReturn()
		guard !codeIsFullyEntered else { return }
		code.append(string)

		if codeIsFullyEntered {
			withAnimation {
				if codeIsCorrect {
					allowEntry()
				} else if codeIsDecoy {
					allowEntryDuress()
				} else {
					rejectEntry()
				}
			}
			return
		}

		codeState = .undefined
	}

	func delete() {
		scheduleIdleReturn()
		guard !code.isEmpty else {
			return
		}
		code.removeLast()
		codeState = .undefined
	}

	/// A passcode screen reached from the disguise must not stay on display
	/// for a bystander. A minute without a key press drops back to the game.
	private func scheduleIdleReturn() {
		guard onCancel != nil else { return }
		idleWork?.cancel()
		let work = DispatchWorkItem { [onCancel] in onCancel?() }
		idleWork = work
		DispatchQueue.main.asyncAfter(deadline: .now() + 60, execute: work)
	}

	func allowEntry() {
		passcodeManager.duressMode = false
		lockoutManager.resetAttempts()
		finishEntry()
	}

	/// Enter with the decoy passcode — shows an empty vault.
	func allowEntryDuress() {
		passcodeManager.duressMode = true
		lockoutManager.resetAttempts()
		finishEntry()
	}

	private func finishEntry() {
		codeState = .correct
		code = Array(repeating: "●", count: passcodeManager.passcodeLength).joined()
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
			withAnimation {
				isLocked = false
				if settings.sound { SoundEffect.success.play() }
			}
		}
	}
	
	func rejectEntry() {
		codeState = .incorrect
		incorrectAnimation.toggle()
		if settings.sound { SoundEffect.failure.play() }
		// The counter lives in LockoutManager (keychain-backed), so leaving
		// the lock screen between tries cannot reset it.
		lockoutManager.registerFailure(maxAttempts: settings.maxAttempts)
		if !lockoutManager.isLockedOut {
			code = ""
		}
	}
}

struct LockView_Previews: PreviewProvider {
	static var previews: some View {
		LockView(isLocked: .constant(true))
			.environmentObject(UserSettings())
			.environmentObject(PasscodeManager())
	}
}
