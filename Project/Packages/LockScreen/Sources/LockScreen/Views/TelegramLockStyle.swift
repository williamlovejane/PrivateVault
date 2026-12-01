//
//  TelegramLockStyle.swift
//  LockScreen
//
//  Telegram-like passcode screen visuals: blue wallpaper, frosted glass and
//  circular glass keys. Kept in the LockScreen package so both the unlock
//  screen and the passcode setup screen share the same look.
//

import SwiftUI

public enum TelegramLockTheme {
	public static let accent = Color(red: 0.20, green: 0.56, blue: 0.92)
	public static let deepBlue = Color(red: 0.06, green: 0.29, blue: 0.58)
	public static let danger = Color(red: 1.0, green: 0.31, blue: 0.30)

	public static func wallpaper(for scheme: ColorScheme) -> LinearGradient {
		switch scheme {
		case .dark:
			LinearGradient(colors: [
				Color(red: 0.08, green: 0.25, blue: 0.45),
				Color(red: 0.02, green: 0.09, blue: 0.19),
			], startPoint: .top, endPoint: .bottom)
		case .light:
			LinearGradient(colors: [
				Color(red: 0.26, green: 0.61, blue: 0.94),
				Color(red: 0.06, green: 0.30, blue: 0.60),
			], startPoint: .top, endPoint: .bottom)
		}
	}
}

public struct TelegramLockBackground: View {
	@Environment(\.colorScheme) private var colorScheme

	public init() {}

	public var body: some View {
		ZStack {
			TelegramLockTheme.wallpaper(for: colorScheme)

			Circle()
				.fill(Color.white.opacity(colorScheme == .dark ? 0.10 : 0.18))
				.frame(width: 320, height: 320)
				.blur(radius: 70)
				.offset(x: -130, y: -260)

			Circle()
				.fill(TelegramLockTheme.accent.opacity(0.75))
				.frame(width: 360, height: 360)
				.blur(radius: 90)
				.offset(x: 150, y: 300)

			// Keep the wallpaper crisp so the Liquid Glass controls above it
			// actually refract something. A full-screen material here used to
			// blur everything and make the glass look like a plain overlay.
			Color.black.opacity(colorScheme == .dark ? 0.12 : 0.04)
		}
		.ignoresSafeArea()
	}
}

public extension View {
	func telegramGlass<S: Shape>(_ tint: Color, in shape: S, border: Color = Color.white.opacity(0.22)) -> some View {
		self
			.background(.ultraThinMaterial, in: shape)
			.background(shape.fill(tint.opacity(0.16)))
			.overlay(shape.stroke(border, lineWidth: 1))
	}

	func telegramGlass(_ tint: Color) -> some View {
		telegramGlass(tint, in: Circle())
	}

	/// Transparent Liquid Glass on iOS 26+ (`glassEffect`); on earlier
	/// systems a clear material with a bright rim so it still reads as glass.
	@ViewBuilder
	func lockGlass<S: Shape>(_ tint: Color, in shape: S, interactive: Bool = true) -> some View {
		if #available(iOS 26.0, *) {
			let glass: Glass = interactive
				? .regular.tint(tint.opacity(0.32)).interactive()
				: .regular.tint(tint.opacity(0.32))
			self
				.glassEffect(glass, in: shape)
				.overlay(shape.stroke(Color.white.opacity(0.35), lineWidth: 1))
		} else {
			self
				.background(.ultraThinMaterial, in: shape)
				.background(shape.fill(tint.opacity(0.12)))
				.overlay(shape.stroke(Color.white.opacity(0.45), lineWidth: 1.2))
				.shadow(color: .black.opacity(0.16), radius: 8, x: 0, y: 4)
		}
	}
}

public struct TelegramLockHeader: View {
	let title: String
	let subtitle: String?

	public init(title: String, subtitle: String? = nil) {
		self.title = title
		self.subtitle = subtitle
	}

	public var body: some View {
		VStack(spacing: 12) {
			Image(systemName: "lock.fill")
				.font(.system(size: 30, weight: .semibold))
				.foregroundStyle(.white)
				.frame(width: 76, height: 76)
				.lockGlass(TelegramLockTheme.accent, in: Circle(), interactive: false)
				.shadow(color: .black.opacity(0.20), radius: 14, x: 0, y: 8)

			Text(title)
				.font(.title2.weight(.semibold))
				.foregroundStyle(.white)

			if let subtitle {
				Text(subtitle)
					.font(.subheadline)
					.foregroundStyle(.white.opacity(0.75))
					.multilineTextAlignment(.center)
			}
		}
	}
}
