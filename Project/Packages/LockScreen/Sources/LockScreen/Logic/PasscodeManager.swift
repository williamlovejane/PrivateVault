//
//  PasscodeManager.swift
//  PrivateVault
//
//  Created by Emilio Peláez on 11/3/21.
//

import KeychainAccess
import SwiftUI

public class PasscodeManager: ObservableObject {
	
	private let keychain = Keychain().synchronizable(true)
	
	@Published
	public var passcodeSet: Bool = false

	/// The decoy (duress) passcode. Entering it unlocks an empty vault.
	/// Stored in the Keychain, same length as the real passcode. Empty = not set.
	public var decoyPasscode: String {
		didSet {
			keychain[decoyPasscodeKey] = decoyPasscode
			updateDecoyPasscodeSet()
		}
	}

	/// True while the app is unlocked via the decoy passcode (empty vault).
	@Published
	public var duressMode: Bool = false

	@Published
	public var decoyPasscodeSet: Bool = false
	
	private let passcodeKey = "passcode"
	private let passcodeLengthKey = "passcodeLength"
	private let decoyPasscodeKey = "decoyPasscode"
	public init(demo: Bool = false) {
		if demo {
			self.passcode = "000000"
			self.passcodeLength = 6
			self.decoyPasscode = ""
		} else {
			self.passcode = keychain[passcodeKey] ?? ""
			self.passcodeLength = keychain[data: passcodeLengthKey]?.withUnsafeBytes { $0.load(as: Int.self) } ?? 6
			self.decoyPasscode = keychain[decoyPasscodeKey] ?? ""
		}
		updatePasscodeSet()
		updateDecoyPasscodeSet()
	}
	
	public var passcode: String {
		didSet {
			keychain[passcodeKey] = passcode
			updatePasscodeSet()
		}
	}
	
	public var passcodeLength: Int {
		didSet {
			withUnsafeBytes(of: passcodeLength) { keychain[data: passcodeLengthKey] = Data($0) }
			updatePasscodeSet()
		}
	}
	
	private func updatePasscodeSet() {
		passcodeSet = passcode.count == passcodeLength
	}

	private func updateDecoyPasscodeSet() {
		decoyPasscodeSet = !decoyPasscode.isEmpty && decoyPasscode.count == passcodeLength && decoyPasscode != passcode
	}

	/// Remove the decoy passcode.
	public func clearDecoyPasscode() {
		decoyPasscode = ""
		duressMode = false
	}
	
}
