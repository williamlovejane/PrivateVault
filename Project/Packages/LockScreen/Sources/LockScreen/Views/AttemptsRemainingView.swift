//
//  AttemptsRemaining.swift
//  PrivateVault
//
//  Created by Daniel Behar on 2/20/21.
//

import Shared
import SharedUI
import SwiftUI

public struct AttemptsRemainingView: View {
	let attemptsRemaining: Int
	let unlockDate: Date?
	
	public init(attemptsRemaining: Int, unlockDate: Date?) {
		self.attemptsRemaining = attemptsRemaining
		self.unlockDate = unlockDate
	}
	
	public var body: some View {
		Group {
			if let unlockDate = unlockDate {
				HStack(spacing: 3) {
					Text(L("Try again in"))
					Text(unlockDate.addingTimeInterval(1), style: .relative)
				}
			} else {
				switch attemptsRemaining {
				case 0: Text(L("No Attempts Remaining"))
				case 1: Text(L("1 Attempt Remaining"))
				case _: Text(String(format: L("%lld Attempts Remaining"), attemptsRemaining))
				}
			}
		}
		.font(.subheadline.weight(.semibold))
		.foregroundColor(.white)
		.padding(.horizontal, 14)
		.padding(.vertical, 8)
		.lockGlass(TelegramLockTheme.danger, in: Capsule(style: .continuous), interactive: false)
	}
}

struct AttemptsRemainingView_Previews: PreviewProvider {
	static var previews: some View {
		AttemptsRemainingView(attemptsRemaining: 4, unlockDate: nil)
			.padding()
			.previewLayout(.sizeThatFits)
		
		AttemptsRemainingView(attemptsRemaining: 1, unlockDate: nil)
			.padding()
			.previewLayout(.sizeThatFits)
		
		AttemptsRemainingView(attemptsRemaining: 0, unlockDate: nil)
			.padding()
			.previewLayout(.sizeThatFits)
		
		AttemptsRemainingView(attemptsRemaining: 4, unlockDate: Date().addingTimeInterval(100))
			.padding()
			.previewLayout(.sizeThatFits)
	}
}
