//
//  CamouflageRegionView.swift
//  Settings
//
//  Picks the spot on the camouflage picture where five quick taps open the
//  real address. Dragging is the only sensible way to place it: the picture
//  is what the user will actually be tapping, not a grid of numbers.
//
//  A drag that starts inside the box moves it; one that starts anywhere else
//  on the picture draws a new one. Both stay inside the picture, so the
//  saved region always lands on pixels that are on screen.
//

import Middleware
import Shared
import SwiftUI

struct CamouflageRegionView: View {
	let image: UIImage?
	/// The region already in use, if any, so it can be nudged instead of
	/// redrawn from scratch every time the setup is reopened.
	let initial: CamouflageRegion?
	let onSave: (CamouflageRegion) -> Void

	@Environment(\.dismiss) private var dismiss
	@State private var draft: CamouflageRegion?
	/// Live rectangle while a drag is in flight, in points of the picture as
	/// it is drawn on screen.
	@State private var liveRect: CGRect?
	/// What the current drag is doing, decided by where it started.
	@State private var dragMode: DragMode?
	/// The box as it was when a move began, so the drag follows the finger
	/// from that fixed origin instead of accumulating rounding errors.
	@State private var moveOrigin: CGRect?

	private enum DragMode {
		case draw, move
	}

	init(image: UIImage?, initial: CamouflageRegion? = nil, onSave: @escaping (CamouflageRegion) -> Void) {
		self.image = image
		self.initial = initial
		self.onSave = onSave
		_draft = State(initialValue: initial)
	}

	var body: some View {
		GeometryReader { geo in
			let frame = Self.fittedRect(for: image?.size ?? .zero, in: geo.size)
			let selection = liveRect ?? draft?.rect(in: frame.size)

			ZStack {
				Color(.systemBackground).ignoresSafeArea()

				if let image {
					Image(uiImage: image)
						.resizable()
						.scaledToFit()
						.frame(width: geo.size.width, height: geo.size.height)

					// Only the picture itself takes drags, so a region can never
					// be drawn outside the part that will be on screen. The
					// gesture sits on the fixed-size layer and is positioned
					// afterwards: attached the other way round it would report
					// the whole screen's coordinates and every box would land
					// offset by the letterbox margin.
					Color.clear
						.frame(width: frame.width, height: frame.height)
						.contentShape(Rectangle())
						.gesture(regionGesture(in: frame.size))
						.position(x: frame.midX, y: frame.midY)

					if let selection {
						RoundedRectangle(cornerRadius: 6, style: .continuous)
							.fill(Color.orange.opacity(0.18))
							.overlay {
								RoundedRectangle(cornerRadius: 6, style: .continuous)
									.strokeBorder(Color.orange,
									              style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
							}
							.frame(width: max(selection.width, 1), height: max(selection.height, 1))
							.position(x: frame.minX + selection.midX, y: frame.minY + selection.midY)
							.allowsHitTesting(false)
					}

					VStack {
						Spacer()
						Text(L("Drag a box over the picture. Drag inside it to move it. Five quick taps inside it open the site."))
							.font(.caption)
							.foregroundColor(.secondary)
							.multilineTextAlignment(.center)
							.padding(.horizontal, 24)
							.padding(.bottom, 24)
					}
					// The hint must not eat drags meant for the picture's
					// lower edge.
					.allowsHitTesting(false)
				} else {
					VStack(spacing: 10) {
						Image(systemName: "photo")
							.font(.largeTitle)
							.foregroundColor(.secondary)
						Text(L("Choose the preset picture first."))
							.font(.subheadline)
							.foregroundColor(.secondary)
					}
					.padding(24)
				}
			}
		}
		.navigationTitle(L("Tap Area"))
		.navigationBarTitleDisplayMode(.inline)
		.toolbar {
			ToolbarItem(placement: .confirmationAction) {
				Button(L("Save")) {
					guard let draft else { return }
					onSave(draft)
					dismiss()
				}
				.disabled(draft == nil)
			}
		}
	}

	/// The gesture's coordinates are already local to the picture, because it
	/// lives on the fixed-size layer; everything below works in those points
	/// and converts to fractions only when saving.
	private func regionGesture(in size: CGSize) -> some Gesture {
		DragGesture(minimumDistance: 0)
			.onChanged { value in
				guard size.width > 0, size.height > 0 else { return }
				if dragMode == nil {
					// A move has to be picked up where the box actually is,
					// with a little slack so a finger doesn't have to hit the
					// edge exactly.
					if let existing = draft?.rect(in: size),
					   existing.insetBy(dx: -10, dy: -10).contains(value.startLocation) {
						dragMode = .move
						moveOrigin = existing
					} else {
						dragMode = .draw
					}
				}
				switch dragMode {
				case .move:
					guard let origin = moveOrigin else { return }
					liveRect = moved(origin, by: value.translation, in: size)
				case .draw, .none:
					liveRect = CGRect(x: min(value.startLocation.x, value.location.x),
					                  y: min(value.startLocation.y, value.location.y),
					                  width: abs(value.location.x - value.startLocation.x),
					                  height: abs(value.location.y - value.startLocation.y))
						.intersection(CGRect(origin: .zero, size: size))
				}
			}
			.onEnded { _ in
				let mode = dragMode
				dragMode = nil
				moveOrigin = nil
				defer { liveRect = nil }
				guard let rect = liveRect else { return }
				// A tap without a drag is not a box; a move keeps whatever the
				// drag left, even when it ends up tiny.
				if mode == .draw, rect.width <= 4 || rect.height <= 4 { return }
				draft = CamouflageRegion.around(rect, in: size)
			}
	}

	/// Slides `rect` by the drag translation, stopping at the picture edges.
	private func moved(_ rect: CGRect, by translation: CGSize, in size: CGSize) -> CGRect {
		let x = min(max(0, rect.minX + translation.width), max(0, size.width - rect.width))
		let y = min(max(0, rect.minY + translation.height), max(0, size.height - rect.height))
		return CGRect(x: x, y: y, width: rect.width, height: rect.height)
	}

	/// Same letterboxed rect the picture is drawn in, so a region saved here
	/// lands on the same pixels when the entry is opened later.
	static func fittedRect(for imageSize: CGSize, in container: CGSize) -> CGRect {
		guard imageSize.width > 0, imageSize.height > 0,
		      container.width > 0, container.height > 0 else { return .zero }
		let scale = min(container.width / imageSize.width, container.height / imageSize.height)
		let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
		return CGRect(x: (container.width - size.width) / 2,
		              y: (container.height - size.height) / 2,
		              width: size.width,
		              height: size.height)
	}
}
