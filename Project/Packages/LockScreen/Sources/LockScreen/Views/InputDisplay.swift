//
//  InputDisplay.swift
//  PrivateVault
//
//  Created by Emilio Peláez on 20/2/21.
//

import SharedUI
import SwiftUI

public struct InputDisplay: View {
	@Binding var input: String
	let codeLength: Int
	let textColor: Color
	let displayColor: Color?
	
	public init(input: Binding<String>, codeLength: Int, textColor: Color, displayColor: Color?) {
		self._input = input
		self.codeLength = codeLength
		self.textColor = textColor
		self.displayColor = displayColor
	}
	
	public var body: some View {
		let dotColor = displayColor ?? textColor
		return HStack(spacing: 14) {
			ForEach(0 ..< codeLength, id: \.self) { index in
				let filled = index < input.count
				Circle()
					.fill(filled ? dotColor : Color.clear)
					.overlay(
						Circle()
							.stroke(dotColor.opacity(filled ? 0 : 0.65), lineWidth: 1.5)
					)
					.frame(width: 14, height: 14)
					.scaleEffect(filled ? 1.0 : 0.9)
					.animation(.spring(response: 0.2, dampingFraction: 0.7), value: input.count)
			}
		}
		.padding(.horizontal, 22)
		.padding(.vertical, 16)
		.lockGlass(dotColor, in: Capsule(style: .continuous), interactive: false)
		.shadow(color: .black.opacity(0.12), radius: 8, x: 0, y: 4)
	}
}

struct InputDisplay_Previews: PreviewProvider {
	static var previews: some View {
		InputDisplay(input: .constant("X"), codeLength: 4, textColor: .primary, displayColor: nil)
			.previewLayout(.sizeThatFits)

		InputDisplay(input: .constant("XX"), codeLength: 6, textColor: .primary, displayColor: nil)
			.previewLayout(.sizeThatFits)
	}
}
