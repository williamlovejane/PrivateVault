//
//  EntryEditorView.swift
//  Application
//
//  Full-screen editor for the hidden entry: the game runs underneath, the two
//  regions are drawn on top, and the timings are set from a small card. The
//  point of framing here rather than typing numbers is that the toolbar and
//  the menu move around with the device — the only reliable way to place a
//  press target is to look at it.
//

import Foundation
import Middleware
import Shared
import SwiftUI

struct EntryEditorView: View {
	@EnvironmentObject private var settings: UserSettings
	@Environment(\.dismiss) private var dismiss

	@State private var draft: EntryConfig
	@State private var playing = false
	@State private var triggered = false
	@State private var sizing = CGSize.zero

	init(config: EntryConfig) {
		_draft = State(initialValue: config)
	}

	var body: some View {
		ZStack {
			Color.black.ignoresSafeArea()

			// The game and the boxes share one coordinate space: the web
			// view's viewport is the full screen, and so are the regions.
			GeometryReader { geo in
				ZStack {
					MotaGameView(onUnlock: { fire() },
					             showsMarker: false,
					             entry: draft,
					             interactive: playing,
					             storageName: "preview.sav.json")
						.ignoresSafeArea()

					if playing {
						EmptyView()
					} else {
						Color.black.opacity(0.22)
							.allowsHitTesting(false)
						EntryRegionBox(title: L("Hold"),
						               color: .red,
						               region: holdRegion,
						               size: geo.size)
						EntryRegionBox(title: L("Tap"),
						               color: .orange,
						               region: tapRegion,
						               size: geo.size)
					}
				}
				.onAppear { prepare(for: geo.size) }
				.onChange(of: geo.size) { _, size in prepare(for: size) }
			}
			.ignoresSafeArea()

			VStack(spacing: 10) {
				topBar
				if playing {
					playBar
				} else {
					controls
				}
				Spacer()
			}
			.padding(.horizontal, 14)
			.padding(.top, 6)
		}
		.preferredColorScheme(.dark)
	}

	// MARK: - Pieces

	private var topBar: some View {
		HStack {
			Button(L("Cancel")) { dismiss() }
				.font(.subheadline)
			Spacer()
			Text(L("Customise entry"))
				.font(.subheadline.weight(.semibold))
			Spacer()
			Button(L("Done")) { save() }
				.font(.subheadline.weight(.semibold))
		}
		.padding(.horizontal, 14)
		.padding(.vertical, 10)
		.background(.ultraThinMaterial,
		            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
	}

	private var controls: some View {
		VStack(alignment: .leading, spacing: 12) {
			Text(L("Drag a box to move it, drag the dot to resize."))
				.font(.caption)
				.foregroundColor(.secondary)

			sliderRow(L("Hold duration"),
			          value: $draft.holdSeconds,
			          range: EntryConfig.holdRange)
			sliderRow(L("Tap interval"),
			          value: $draft.tapGapSeconds,
			          range: EntryConfig.gapRange)

			HStack {
				Text(L("Taps needed"))
					.font(.subheadline)
				Spacer()
				Stepper("\(draft.tapsNeeded)",
				        value: $draft.tapsNeeded,
				        in: EntryConfig.tapsRange)
					.fixedSize()
			}

			HStack(spacing: 12) {
				Button {
					draft = EntryConfig.standard.resolved(for: sizing)
				} label: {
					Text(L("Reset"))
						.font(.subheadline)
				}
				Spacer()
				Button {
					draft = draft.resolved(for: sizing)
					playing = true
				} label: {
					Label(L("Try it"), systemImage: "play.fill")
						.font(.subheadline.weight(.semibold))
				}
				.buttonStyle(.borderedProminent)
			}
		}
		.padding(14)
		.background(.ultraThinMaterial,
		            in: RoundedRectangle(cornerRadius: 16, style: .continuous))
	}

	private var playBar: some View {
		HStack(spacing: 12) {
			Button {
				playing = false
			} label: {
				Label(L("Back to editing"), systemImage: "slider.horizontal.3")
					.font(.subheadline.weight(.semibold))
			}
			Spacer()
			Text(triggered ? L("Gesture fired") : L("Hold, then tap the corner"))
				.font(.caption)
				.foregroundColor(triggered ? .green : .secondary)
		}
		.padding(.horizontal, 14)
		.padding(.vertical, 10)
		.background(.ultraThinMaterial,
		            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
	}

	private func sliderRow(_ title: String,
	                       value: Binding<Double>,
	                       range: ClosedRange<Double>) -> some View {
		VStack(alignment: .leading, spacing: 2) {
			HStack {
				Text(title)
					.font(.subheadline)
				Spacer()
				Text(String(format: "%.1f s", value.wrappedValue))
					.font(.subheadline.monospacedDigit())
					.foregroundColor(.secondary)
			}
			Slider(value: value, in: range, step: 0.1)
		}
	}

	// MARK: - State

	/// Regions are normalised, so the draft only needs filling in once the
	/// real viewport size is known.
	private func prepare(for size: CGSize) {
		guard size.width > 0, size.height > 0 else { return }
		sizing = size
		if draft.holdRegion == nil || draft.tapRegion == nil {
			draft = draft.resolved(for: size)
		}
	}

	/// The gesture completed. The editor does not open the passcode — it just
	/// confirms that the sequence the user just framed actually fires.
	private func fire() -> Bool {
		triggered = true
		DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
			triggered = false
		}
		return false
	}

	private func save() {
		settings.entryConfig = draft.resolved(for: sizing)
		dismiss()
	}

	private var holdRegion: Binding<EntryRegion> {
		Binding(get: { draft.holdRegion ?? EntryConfig.standard.filledRegions(for: sizing).hold },
		        set: { draft.holdRegion = $0.clamped() })
	}

	private var tapRegion: Binding<EntryRegion> {
		Binding(get: { draft.tapRegion ?? EntryConfig.standard.filledRegions(for: sizing).tap },
		        set: { draft.tapRegion = $0.clamped() })
	}
}

/// A movable, resizable rectangle drawn over the game.
private struct EntryRegionBox: View {
	let title: String
	let color: Color
	@Binding var region: EntryRegion
	let size: CGSize

	@State private var moveOrigin: EntryRegion?
	@State private var resizeOrigin: EntryRegion?

	var body: some View {
		let rect = region.rect(in: size)
		ZStack(alignment: .bottomTrailing) {
			RoundedRectangle(cornerRadius: 10, style: .continuous)
				.fill(color.opacity(0.16))
				.overlay {
					RoundedRectangle(cornerRadius: 10, style: .continuous)
						.strokeBorder(color, style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
				}
				.overlay(alignment: .topLeading) {
					Text(title)
						.font(.caption2.weight(.bold))
						.foregroundColor(.white)
						.padding(.horizontal, 8)
						.padding(.vertical, 3)
						.background(Capsule().fill(color))
						.padding(6)
				}
				.contentShape(Rectangle())
				.gesture(moveGesture)

			ZStack {
				Circle().fill(color).frame(width: 28, height: 28)
				Circle().strokeBorder(Color.white.opacity(0.9), lineWidth: 2)
					.frame(width: 28, height: 28)
				Image(systemName: "arrow.up.left.and.arrow.down.right")
					.font(.system(size: 11, weight: .bold))
					.foregroundColor(.white)
			}
			.offset(x: 14, y: 14)
			.gesture(resizeGesture)
		}
		.frame(width: max(rect.width, 1), height: max(rect.height, 1))
		.position(x: rect.midX, y: rect.midY)
	}

	private var moveGesture: some Gesture {
		DragGesture(minimumDistance: 1)
			.onChanged { value in
				if moveOrigin == nil { moveOrigin = region }
				guard let origin = moveOrigin, size.width > 0, size.height > 0 else { return }
				var next = origin
				next.x = origin.x + Double(value.translation.width) / Double(size.width)
				next.y = origin.y + Double(value.translation.height) / Double(size.height)
				next.x = min(max(0, next.x), 1 - origin.width)
				next.y = min(max(0, next.y), 1 - origin.height)
				region = next
			}
			.onEnded { _ in moveOrigin = nil }
	}

	private var resizeGesture: some Gesture {
		DragGesture(minimumDistance: 1)
			.onChanged { value in
				if resizeOrigin == nil { resizeOrigin = region }
				guard let origin = resizeOrigin, size.width > 0, size.height > 0 else { return }
				var next = origin
				next.width = origin.width + Double(value.translation.width) / Double(size.width)
				next.height = origin.height + Double(value.translation.height) / Double(size.height)
				next.width = min(max(EntryRegion.minimum, next.width), 1 - origin.x)
				next.height = min(max(EntryRegion.minimum, next.height), 1 - origin.y)
				region = next
			}
			.onEnded { _ in resizeOrigin = nil }
	}
}
