//
//  CamouflageImageView.swift
//  Application
//
//  What a disguised website entry looks like: a photo on a black background,
//  with nothing on screen to suggest it is a site. The only way through is
//  five quick taps inside the region chosen in settings; anything else is
//  just a photo viewer — including pinch and double-tap, which work here
//  exactly as they do on every other picture in the vault.
//

import Middleware
import Persistence
import Shared
import SwiftUI

struct CamouflageImageView: View {
	let item: StoredItem
	/// Called once the tap sequence completes. The gallery closes this screen
	/// and opens the real address.
	let onReveal: (URL) -> Void

	@Environment(\.dismiss) private var dismiss
	@State private var image: UIImage?
	@State private var taps = 0
	@State private var lastTap = Date.distantPast

	var body: some View {
		GeometryReader { geo in
			ZStack {
				Color.black
				if let image {
					ZoomingImageView(image: image,
					                 onTap: handleTap,
					                 skipsDoubleTap: isInSecretSpot)
						.frame(width: geo.size.width, height: geo.size.height)
				}
			}
		}
		.ignoresSafeArea()
		.overlay(alignment: .topTrailing) {
			Button {
				dismiss()
			} label: {
				Image(systemName: "xmark")
					.font(.system(size: 13, weight: .bold))
					.foregroundColor(.white)
					.frame(width: 32, height: 32)
					.background(Circle().fill(Color.black.opacity(0.35)))
			}
			.padding(.top, 8)
			.padding(.trailing, 14)
		}
		.onAppear(perform: loadImage)
	}

	private func loadImage() {
		if let cached = CamouflageConfig.shared.image {
			image = cached
			return
		}
		if let data = item.previewData {
			image = UIImage(data: data)
		}
	}

	// MARK: - Tap sequence

	/// Whether a point (as fractions of the picture) sits on the hidden
	/// spot. The viewer asks before zooming on a double tap: five quick taps
	/// look like four double taps to the system, and letting the zoom win
	/// meant the site never opened.
	private func isInSecretSpot(_ point: CGPoint) -> Bool {
		CamouflageConfig.shared.region?.contains(normalised: point) ?? false
	}

	/// Taps count only inside the configured spot on the picture. A tap
	/// anywhere else, or a pause longer than the allowed gap, starts over —
	/// which is what "five taps in a row" means to the person doing it.
	///
	/// The point arrives as fractions of the picture, so it stays correct
	/// while the picture is zoomed or panned.
	private func handleTap(_ point: CGPoint) {
		guard let region = CamouflageConfig.shared.region,
		      let url = item.remoteUrl,
		      region.contains(normalised: point) else {
			reset()
			return
		}

		let now = Date()
		if now.timeIntervalSince(lastTap) > CamouflageConfig.tapGap {
			taps = 0
		}
		taps += 1
		lastTap = now
		// Deliberately silent: no haptic, no sound, nothing that would hint at
		// the spot being anything more than part of the picture.
		guard taps >= CamouflageConfig.tapsNeeded else { return }
		taps = 0
		lastTap = .distantPast
		onReveal(url)
	}

	private func reset() {
		taps = 0
		lastTap = .distantPast
	}
}
