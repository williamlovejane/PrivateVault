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
	@State var code = ""
	@State var attempts = 0
	@State var codeState: CodeState = .undefined
	@State var incorrectAnimation = false
	@State var showExitConfirm = false
	
	public init(isLocked: Binding<Bool>) {
		self._isLocked = isLocked
	}
	
	var maxDigits: Int { passcodeManager.passcode.count }
	var codeIsFullyEntered: Bool { code.count == maxDigits }
	var codeIsCorrect: Bool { code == passcodeManager.passcode }
	var codeIsDecoy: Bool { passcodeManager.decoyPasscodeSet && code == passcodeManager.decoyPasscode }
	var remainingAttempts: Int {
		if lockoutManager.isLockedOut { return 0 }
		return settings.maxAttempts - attempts
	}

	public var body: some View {
		ZStack {
			TelegramLockBackground()
			VStack(spacing: 26) {
				TelegramLockHeader(title: "Private Vault", subtitle: "Enter your passcode")
				AttemptsRemainingView(attemptsRemaining: remainingAttempts, unlockDate: lockoutManager.unlockDate)
					.opacity(attempts > 0 || lockoutManager.isLockedOut ? 1.0 : 0.0)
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
				attempts = 0
				code = ""
				codeState = .undefined
			}
		}
		.overlay(alignment: .topTrailing) {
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
			.padding(20)
		}
		.alert(Text(L("Exit App?")), isPresented: $showExitConfirm) {
			Button(L("Exit"), role: .destructive) { exitApp() }
			Button(L("Cancel"), role: .cancel) {}
		} message: {
			Text(L("The app will close. Your vault stays locked — you'll need to enter the passcode again next time."))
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
		guard !code.isEmpty else {
			return
		}
		code.removeLast()
		codeState = .undefined
	}

	func allowEntry() {
		passcodeManager.duressMode = false
		finishEntry()
	}

	/// Enter with the decoy passcode — shows an empty vault.
	func allowEntryDuress() {
		passcodeManager.duressMode = true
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
		attempts += 1
		codeState = .incorrect
		incorrectAnimation.toggle()
		if settings.sound { SoundEffect.failure.play() }
		if attempts == settings.maxAttempts {
			lockoutManager.lockout()
		} else {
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
