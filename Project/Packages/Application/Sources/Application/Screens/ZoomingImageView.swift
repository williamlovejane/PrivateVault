//
//  ZoomingImageView.swift
//  Application
//
//  A picture that can be pinched and double-tapped.
//
//  Every other picture in the vault opens in Quick Look, which is a
//  `UIScrollView` under the hood, so zooming, bouncing and the double-tap
//  jump feel the same everywhere. The disguised site entry is the one
//  picture that is not really a picture, and a photo that refused to zoom
//  would be the single detail that gives it away — this wraps the same
//  `UIScrollView` behaviour in a plain view, with a tap callback that
//  reports where on the picture the finger landed.
//

import SwiftUI
import UIKit

struct ZoomingImageView: UIViewRepresentable {
	/// The picture on screen.
	let image: UIImage
	/// Single tap, with the point as fractions of the picture (0…1, origin
	/// top-left). Taps on the black letterbox around the picture are not
	/// reported at all.
	let onTap: (CGPoint) -> Void
	/// Where a double tap must not zoom, in the same fractions. Return true
	/// to keep the double tap out of the way and let both taps through as
	/// ordinary taps.
	let skipsDoubleTap: (CGPoint) -> Bool

	func makeUIView(context: Context) -> ZoomingImageScrollView {
		let view = ZoomingImageScrollView()
		view.onTap = onTap
		view.skipsDoubleTap = skipsDoubleTap
		view.display(image)
		return view
	}

	func updateUIView(_ view: ZoomingImageScrollView, context: Context) {
		view.onTap = onTap
		view.skipsDoubleTap = skipsDoubleTap
		view.display(image)
	}
}

final class ZoomingImageScrollView: UIScrollView, UIScrollViewDelegate {
	var onTap: ((CGPoint) -> Void)?
	var skipsDoubleTap: ((CGPoint) -> Bool)?

	private let imageView = UIImageView()
	private var fittedSize = CGSize.zero
	/// Own delegate rather than the scroll view itself: `UIScrollView` already
	/// answers these calls for its own pan and pinch gestures, and overriding
	/// them is a good way to break zooming.
	private let doubleTapGuard = DoubleTapGuard()

	private static let maximumZoom: CGFloat = 6
	private static let doubleTapZoom: CGFloat = 2.5

	init() {
		super.init(frame: .zero)
		delegate = self
		backgroundColor = .clear
		showsVerticalScrollIndicator = false
		showsHorizontalScrollIndicator = false
		contentInsetAdjustmentBehavior = .never
		bouncesZoom = true
		clipsToBounds = true
		decelerationRate = .fast

		imageView.contentMode = .scaleAspectFit
		addSubview(imageView)

		let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
		doubleTap.numberOfTapsRequired = 2
		doubleTapGuard.owner = self
		doubleTap.delegate = doubleTapGuard
		addGestureRecognizer(doubleTap)

		let singleTap = UITapGestureRecognizer(target: self, action: #selector(handleSingleTap(_:)))
		// No `require(toFail:)` on purpose.
		//
		// Waiting for the double tap to fail delays every tap by the
		// double-tap timeout, and a quick pair then collapses into a single
		// report — which made the hidden sequence swallow taps and feel like
		// it needed far more than five. Taps are reported as they land
		// instead; the double tap is refused where it would get in the way
		// (`DoubleTapGuard`), so it never competes with them.
		addGestureRecognizer(singleTap)
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	/// Keeps double-tap zoom away from the hidden spot.
	///
	/// Five taps in a row are four double taps as far as the system is
	/// concerned: without this the sequence was swallowed by the zoom and the
	/// site never opened. Elsewhere on the picture the double tap still
	/// zooms exactly like it does on every other photo.
	func shouldSkipDoubleTap(at point: CGPoint) -> Bool {
		guard fittedSize.width > 0, fittedSize.height > 0,
		      imageView.bounds.contains(point) else { return false }
		let normalised = CGPoint(x: point.x / fittedSize.width, y: point.y / fittedSize.height)
		return skipsDoubleTap?(normalised) ?? false
	}

	/// Point in the picture's own coordinates, for the guard below.
	func pointInPicture(_ recogniser: UIGestureRecognizer) -> CGPoint {
		recogniser.location(in: imageView)
	}

	func display(_ image: UIImage) {
		guard imageView.image !== image else { return }
		imageView.image = image
		fittedSize = .zero
		setNeedsLayout()
	}

	override func layoutSubviews() {
		super.layoutSubviews()
		guard let image = imageView.image, bounds.width > 0, bounds.height > 0 else { return }

		let fitted = Self.fittedSize(for: image.size, in: bounds.size)
		// Only when the picture or the screen changed: any other pass must
		// keep the zoom the person set.
		if fitted != fittedSize {
			fittedSize = fitted
			zoomScale = 1
			imageView.frame = CGRect(origin: .zero, size: fitted)
			contentSize = fitted
			minimumZoomScale = 1
			maximumZoomScale = Self.maximumZoom
		}
		centreContent()
	}

	func viewForZooming(in scrollView: UIScrollView) -> UIView? {
		imageView
	}

	func scrollViewDidZoom(_ scrollView: UIScrollView) {
		centreContent()
	}

	/// Keeps the picture in the middle once it is smaller than the screen,
	/// so a zoomed-out photo sits centred instead of pinned to a corner.
	private func centreContent() {
		let horizontal = max((bounds.width - contentSize.width) / 2, 0)
		let vertical = max((bounds.height - contentSize.height) / 2, 0)
		contentInset = UIEdgeInsets(top: vertical, left: horizontal, bottom: vertical, right: horizontal)
	}

	@objc private func handleSingleTap(_ recogniser: UITapGestureRecognizer) {
		let point = recogniser.location(in: imageView)
		guard fittedSize.width > 0, fittedSize.height > 0, imageView.bounds.contains(point) else { return }
		onTap?(CGPoint(x: point.x / fittedSize.width, y: point.y / fittedSize.height))
	}

	@objc private func handleDoubleTap(_ recogniser: UITapGestureRecognizer) {
		if zoomScale > minimumZoomScale + 0.01 {
			setZoomScale(minimumZoomScale, animated: true)
			return
		}
		let point = recogniser.location(in: imageView)
		let width = bounds.width / Self.doubleTapZoom
		let height = bounds.height / Self.doubleTapZoom
		zoom(to: CGRect(x: point.x - width / 2,
		                y: point.y - height / 2,
		                width: width,
		                height: height),
		     animated: true)
	}

	/// Largest size that fits the picture inside `container` without
	/// distorting it, which is what `scaledToFit` did before.
	static func fittedSize(for imageSize: CGSize, in container: CGSize) -> CGSize {
		guard imageSize.width > 0, imageSize.height > 0 else { return .zero }
		let scale = min(container.width / imageSize.width, container.height / imageSize.height)
		return CGSize(width: (imageSize.width * scale).rounded(),
		              height: (imageSize.height * scale).rounded())
	}
}

/// Refuses a double tap that starts on the hidden spot, so the taps reach
/// the viewer one by one instead of being read as a zoom.
private final class DoubleTapGuard: NSObject, UIGestureRecognizerDelegate {
	weak var owner: ZoomingImageScrollView?

	func gestureRecognizerShouldBegin(_ recogniser: UIGestureRecognizer) -> Bool {
		guard let owner else { return true }
		return !owner.shouldSkipDoubleTap(at: owner.pointInPicture(recogniser))
	}
}
