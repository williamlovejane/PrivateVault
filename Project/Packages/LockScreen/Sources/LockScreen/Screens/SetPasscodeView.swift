//
//  SetPasscodeView.swift
//  PrivateVault
//
//  Created by Emilio Peláez on 21/2/21.
//

import Shared
import SharedUI
import SwiftUI

public struct SetPasscodeView: View {
	enum CodeState {
		case undefined
		case match
		case mismatch
	}
	
	@State var code: String = ""
	@State var enteredCode: String = ""
	@State var codeLengthIndex: Int = 0
	@State var codeLength: Int = 4
	@State var codeState: CodeState = .undefined
	@State var waitingForAnimation = false
	@State var showMismatchAlert = false
	
	let newCode: (String, Int) -> Void
	let title: String
	let fixedLength: Bool
	public let cancelAction: (() -> Void)?

	public init(code: String = "", codeLength: Int = 4, title: String = "Create your Passcode", fixedLength: Bool = false, newCode: @escaping (String, Int) -> Void, onCancel: (() -> Void)? = nil) {
		self._code = State(initialValue: code)
		self._codeLength = State(initialValue: codeLength)
		self.title = title
		self.fixedLength = fixedLength
		self.newCode = newCode
		self.cancelAction = onCancel
	}
	
	public var body: some View {
		ZStack {
			TelegramLockBackground()
			VStack(spacing: 24) {
				TelegramLockHeader(
					title: enteredCode.isEmpty ? title : "Confirm your Passcode",
					subtitle: enteredCode.isEmpty
						? "Create a passcode to protect your files"
						: "Re-enter the same passcode"
				)
				.id(enteredCode.isEmpty)
				.transition(.opacity.combined(with: .asymmetric(insertion: .move(edge: .leading), removal: .move(edge: .trailing))))

				if !fixedLength {
					Picker(selection: $codeLengthIndex, label: Text("")) {
						Text(L("4 Digits")).tag(0)
						Text(L("6 Digits")).tag(1)
					}
					.pickerStyle(SegmentedPickerStyle())
					.tint(TelegramLockTheme.accent)
					.opacity(enteredCode.isEmpty ? 1 : 0)
				}

				InputDisplay(input: $code, codeLength: codeLength, textColor: textColor, displayColor: displayColor)
				KeypadView(input: input, delete: delete) { Spacer() }
					.disabled(waitingForAnimation)

			Label(L("This password cannot be recovered, always keep a copy of your files elsewhere"), systemImage: "exclamationmark.triangle.fill")
				.font(.footnote)
				.foregroundColor(.white)
				.fixedSize(horizontal: false, vertical: true)
				.padding(12)
				.lockGlass(TelegramLockTheme.danger, in: RoundedRectangle(cornerRadius: 14, style: .continuous), interactive: false)
			}
			.frame(maxWidth: 320)
			.scaledForSmallScreen(cutoff: 667, scale: 0.9)
			.scaledForSmallScreen(cutoff: 640, scale: 0.8)
		}
		.overlay(alignment: .topLeading) {
			if let cancelAction {
				Button(action: cancelAction) {
				Image(systemName: "xmark")
					.font(.subheadline.weight(.semibold))
					.foregroundStyle(.white)
					.frame(width: 38, height: 38)
					.lockGlass(Color.white.opacity(0.25), in: Circle(), interactive: false)
				}
				.padding(20)
			}
		}
		.alert(isPresented: $showMismatchAlert) {
			Alert(title: Text(L("Try Again!")),
			      message: Text(L("Make sure your passcodes match.")),
			      dismissButton: .default(Text(L("Ok!"))))
		}
		.onChange(of: codeLengthIndex) { _, index in
			withAnimation {
				codeLength = [4, 6][index]
				code = String(code.prefix(max(0, codeLength - 1)))
			}
		}
	}
	
	var textColor: Color {
		switch codeState {
		case .match: return .green
		case .mismatch: return .red
		case _: return .white
		}
	}

	var displayColor: Color? {
		switch codeState {
		case .match: return .green
		case .mismatch: return .red
		case _: return nil
		}
	}
	
	func input(_ string: String) {
		guard code.count < codeLength else { return }
		code.append(string)
		guard code.count == codeLength else {
			withAnimation {
				codeState = .undefined
			}
			return
		}
		if enteredCode.isEmpty {
			waitingForAnimation = true
			DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
				withAnimation {
					waitingForAnimation = false
					enteredCode = code
					code = ""
				}
			}
		} else if enteredCode == code {
			withAnimation {
				codeState = .match
			}
			waitingForAnimation = true
			DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
				waitingForAnimation = false
				newCode(code, codeLength)
			}
		} else {
			showMismatchAlert = true
			withAnimation {
				enteredCode = ""
				code = ""
				codeState = .mismatch
			}
		}
	}
	
	func delete() {
		guard !code.isEmpty else { return }
		code.removeLast()
		withAnimation {
			codeState = .undefined
		}
	}
}

struct SetPasscodeView_Previews: PreviewProvider {
	static var previews: some View {
		SetPasscodeView(code: "01") { _, _ in }
		SetPasscodeView(code: "012", codeLength: 6) { _, _ in }
	}
}
