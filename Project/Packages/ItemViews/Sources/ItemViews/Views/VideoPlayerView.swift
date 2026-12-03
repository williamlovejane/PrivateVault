//
//  VideoPlayerView.swift
//  PrivateVault
//
//  A full-screen video player with the gestures people expect from a photo
//  viewer: horizontal swipe = seek, vertical swipe on the right half =
//  brightness, downward swipe on the left half = drag the video down and
//  close it. It also follows device orientation (the app delegate opens
//  landscape while this view is presented).
//

import Shared
import AVFoundation
import Persistence
import SwiftUI
import UIKit

public struct VideoPlayerView: UIViewControllerRepresentable {
	public let store: DiskStore
	public let selection: QuickLookView.Selection

	public init(store: DiskStore, selection: QuickLookView.Selection) {
		self.store = store
		self.selection = selection
	}

	public func makeUIViewController(context: Context) -> VideoPlayerController {
		VideoPlayerController(store: store, selection: selection)
	}

	public func updateUIViewController(_ uiViewController: VideoPlayerController, context: Context) {}

	public static func dismantleUIViewController(
		_ uiViewController: VideoPlayerController,
		coordinator: ()
	) {
		uiViewController.cleanup()
	}
}

public final class VideoPlayerController: UIViewController, UIGestureRecognizerDelegate {
	private let store: DiskStore
	private let items: [StoredItem]
	private var currentIndex: Int
	private var currentTempURL: URL?

	private let player = AVPlayer()
	private let playerLayer = AVPlayerLayer()
	/// Everything the user sees lives in this container. It is the only view
	/// that gets transformed while dragging: the controller's own view is
	/// laid out by SwiftUI (it hosts this controller), and setting a
	/// transform on a view whose frame is managed from the outside makes
	/// UIKit re-derive its position from the transform — which showed up as
	/// the video "jumping back to the top" when the finger lifted.
	private let contentView = UIView()
	private var timeObserver: Any?
	private var endObserver: NSObjectProtocol?
	private var duration: Double = 0

	private let topBar = UIView()
	private let listButton = UIButton(type: .system)
	private let closeButton = UIButton(type: .system)
	private let bottomBar = UIView()
	private let playPauseButton = UIButton(type: .system)
	private let timeLabel = UILabel()
	private let durationLabel = UILabel()
	private let seekSlider = UISlider()

	private let hudView = UIView()
	private let hudIcon = UIImageView(image: UIImage(systemName: "clock"))
	private let hudLabel = UILabel()
	private var hudWorkItem: DispatchWorkItem?

	private let panRecognizer = UIPanGestureRecognizer()
	private let tapRecognizer = UITapGestureRecognizer()

	private enum GestureMode { case none, seek, dismiss, brightness }
	private var gestureMode: GestureMode = .none
	private var chromeHidden = false
	private var startTime: Double = 0
	/// Where the pan started, so the first movement can pick the gesture by
	/// region (left = close, right = brightness).
	private var gestureStart: CGPoint = .zero
	private var startBrightness: CGFloat = 0
	/// Horizontal translation and playback position captured when the seek
	/// gesture is actually recognized, so the distance needed to detect the
	/// swipe doesn't count as a jump.
	private var seekAnchorTranslation: CGFloat = 0
	private var seekAnchorTime: Double = 0
	private var lastSeekTarget: Double = 0

	public init(store: DiskStore, selection: QuickLookView.Selection) {
		self.store = store
		let videos = selection.items.filter { $0.dataType == .video }
		self.items = videos.isEmpty ? selection.items : videos
		let selected = selection.items.indices.contains(selection.selectedIndex)
			? selection.items[selection.selectedIndex]
			: nil
		self.currentIndex = selected.flatMap { item in
			videos.firstIndex(where: { $0 === item })
		} ?? 0
		super.init(nibName: nil, bundle: nil)
		modalPresentationStyle = .fullScreen
	}

	@available(*, unavailable)
	required init?(coder _: NSCoder) { fatalError("init(coder:) has not been implemented") }

	override public func viewDidLoad() {
		super.viewDidLoad()
		view.backgroundColor = .black

		try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
		try? AVAudioSession.sharedInstance().setActive(true)

		playerLayer.player = player
		playerLayer.videoGravity = .resizeAspect
		contentView.backgroundColor = .black
		view.addSubview(contentView)
		contentView.layer.addSublayer(playerLayer)

		setupChrome()
		setupGestures()

		timeObserver = player.addPeriodicTimeObserver(
			forInterval: CMTime(value: 1, timescale: 4),
			queue: .main
		) { [weak self] time in
			guard time.isValid else { return }
			self?.updateProgress(current: time.seconds)
		}
		loadCurrentItem()
	}

	override public func viewDidAppear(_ animated: Bool) {
		super.viewDidAppear(animated)
		NotificationCenter.default.post(name: .privateVaultVideoPlayerDidAppear, object: nil)
		UIViewController.attemptRotationToDeviceOrientation()
	}

	override public func viewDidLayoutSubviews() {
		super.viewDidLayoutSubviews()
		// `frame` is undefined while a transform is applied, so drop the
		// drag transform for the duration of the layout and put it back.
		let savedTransform = contentView.transform
		contentView.transform = .identity
		contentView.frame = view.bounds
		contentView.transform = savedTransform
		playerLayer.frame = contentView.bounds

		let top = view.safeAreaInsets.top
		let bottom = view.safeAreaInsets.bottom
		let barHeight: CGFloat = 48
		topBar.frame = CGRect(x: 0, y: top, width: view.bounds.width, height: barHeight)
		bottomBar.frame = CGRect(
			x: 0,
			y: view.bounds.height - bottom - barHeight,
			width: view.bounds.width,
			height: barHeight
		)
		listButton.frame = CGRect(x: 12, y: 6, width: 90, height: 36)
		closeButton.frame = CGRect(x: view.bounds.width - 48, y: 6, width: 36, height: 36)
		playPauseButton.frame = CGRect(x: 8, y: 6, width: 36, height: 36)
		timeLabel.frame = CGRect(x: 50, y: 6, width: 56, height: 36)
		durationLabel.frame = CGRect(x: view.bounds.width - 64, y: 6, width: 56, height: 36)
		seekSlider.frame = CGRect(
			x: 112,
			y: 8,
			width: max(view.bounds.width - 184, 40),
			height: 32
		)
		hudView.bounds = CGRect(x: 0, y: 0, width: 150, height: 96)
		hudView.center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
	}

	// MARK: - UI

	private func setupChrome() {
		topBar.backgroundColor = UIColor.black.withAlphaComponent(0.45)
		bottomBar.backgroundColor = UIColor.black.withAlphaComponent(0.45)
		contentView.addSubview(topBar)
		contentView.addSubview(bottomBar)
		listButton.setTitle("List", for: .normal)
		listButton.setImage(UIImage(systemName: "list.bullet"), for: .normal)
		listButton.tintColor = .white
		listButton.addTarget(self, action: #selector(showList), for: .touchUpInside)
		topBar.addSubview(listButton)

		closeButton.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
		closeButton.tintColor = .white
		closeButton.addTarget(self, action: #selector(close), for: .touchUpInside)
		topBar.addSubview(closeButton)

		playPauseButton.setImage(UIImage(systemName: "pause.circle.fill"), for: .normal)
		playPauseButton.tintColor = .white
		playPauseButton.addTarget(self, action: #selector(togglePlayPause), for: .touchUpInside)
		bottomBar.addSubview(playPauseButton)

		timeLabel.textColor = .white
		timeLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
		timeLabel.textAlignment = .center
		bottomBar.addSubview(timeLabel)

		durationLabel.textColor = .white.withAlphaComponent(0.75)
		durationLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
		durationLabel.textAlignment = .center
		bottomBar.addSubview(durationLabel)

		seekSlider.minimumValue = 0
		seekSlider.maximumValue = 1
		seekSlider.value = 0
		seekSlider.tintColor = .white
		seekSlider.addTarget(self, action: #selector(sliderChanged), for: .valueChanged)
		bottomBar.addSubview(seekSlider)

		hudView.backgroundColor = UIColor.black.withAlphaComponent(0.7)
		hudView.layer.cornerRadius = 14
		hudView.alpha = 0
		hudView.isUserInteractionEnabled = false
		hudIcon.tintColor = .white
		hudIcon.contentMode = .scaleAspectFit
		hudIcon.frame = CGRect(x: 55, y: 14, width: 40, height: 32)
		hudView.addSubview(hudIcon)
		hudLabel.textColor = .white
		hudLabel.font = .systemFont(ofSize: 13, weight: .semibold)
		hudLabel.textAlignment = .center
		hudLabel.frame = CGRect(x: 0, y: 54, width: 150, height: 24)
		hudView.addSubview(hudLabel)
		contentView.addSubview(hudView)
	}

	private func setupGestures() {
		panRecognizer.addTarget(self, action: #selector(handlePan(_:)))
		panRecognizer.delegate = self
		view.addGestureRecognizer(panRecognizer)

		tapRecognizer.addTarget(self, action: #selector(toggleChrome))
		tapRecognizer.require(toFail: panRecognizer)
		view.addGestureRecognizer(tapRecognizer)
	}

	public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
		guard gestureRecognizer === panRecognizer else { return true }
		let point = panRecognizer.location(in: view)
		return !topBar.frame.contains(point) && !bottomBar.frame.contains(point)
	}

	// MARK: - Playback

	private func loadCurrentItem() {
		guard items.indices.contains(currentIndex) else { return }
		let item = items[currentIndex]
		// Read the Core Data attribute on the main queue, then write the file in
		// the background. Managing our own temp file avoids DiskStore's shared
		// reference counting, which could delete the file while switching items.
		let data = item.data
		let fileExtension = item.fileExtension ?? "mp4"
		let fallbackURL = try? store.url(for: item)

		DispatchQueue.global(qos: .userInitiated).async { [weak self] in
			let url: URL?
			if let data, !data.isEmpty {
				// Inside the store's own folder, so the whole lot can be
				// emptied in one go — a locked vault should not leave
				// playable copies of its videos lying around.
				let folder = DiskStore.previewDirectory.appendingPathComponent("Player", isDirectory: true)
				try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
				let candidate = folder
					.appendingPathComponent(UUID().uuidString)
					.appendingPathExtension(fileExtension)
				do {
					try data.write(to: candidate)
					url = candidate
				} catch {
					url = nil
				}
			} else {
				url = nil
			}

			DispatchQueue.main.async {
				guard let self = self else {
					if let url, url != fallbackURL { try? FileManager.default.removeItem(at: url) }
					return
				}
				guard self.items.indices.contains(self.currentIndex),
				      self.items[self.currentIndex] === item else {
					if let url, url != fallbackURL { try? FileManager.default.removeItem(at: url) }
					return
				}

				let playableURL: URL?
				if let url {
					playableURL = url
				} else if let fallbackURL,
				          FileManager.default.fileExists(atPath: fallbackURL.path) {
					playableURL = fallbackURL
				} else {
					playableURL = nil
				}

				guard let playableURL else {
					self.showHUD(systemImage: "exclamationmark.triangle.fill", text: "Video unavailable")
					return
				}

				let previous = self.currentTempURL
				self.currentTempURL = playableURL
				self.play(url: playableURL)
				if let previous, previous != playableURL {
					try? FileManager.default.removeItem(at: previous)
				}
			}
		}
	}

	private func play(url: URL) {
		if let observer = endObserver {
			NotificationCenter.default.removeObserver(observer)
			endObserver = nil
		}
		let playerItem = AVPlayerItem(url: url)
		endObserver = NotificationCenter.default.addObserver(
			forName: .AVPlayerItemDidPlayToEndTime,
			object: playerItem,
			queue: .main
		) { [weak self] _ in
			self?.player.seek(to: .zero)
			self?.player.pause()
			self?.updatePlayPauseButton()
		}
		player.replaceCurrentItem(with: playerItem)
		player.play()
		updatePlayPauseButton()
	}

	private func selectItem(at index: Int) {
		guard items.indices.contains(index), index != currentIndex else { return }
		currentIndex = index
		player.pause()
		loadCurrentItem()
	}

	private func updatePlayPauseButton() {
		let name = player.rate > 0 ? "pause.circle.fill" : "play.circle.fill"
		playPauseButton.setImage(UIImage(systemName: name), for: .normal)
	}

	private func updateProgress(current: Double) {
		if let time = player.currentItem?.duration, time.isValid, !time.isIndefinite {
			duration = time.seconds
		}
		guard current.isFinite else { return }
		timeLabel.text = formatTime(current)
		durationLabel.text = formatTime(duration)
		if duration > 0, !seekSlider.isTracking {
			seekSlider.value = Float(min(max(current / duration, 0), 1))
		}
	}

	private func formatTime(_ seconds: Double) -> String {
		guard seconds.isFinite, seconds >= 0 else { return "0:00" }
		let total = Int(seconds)
		return String(format: "%d:%02d", total / 60, total % 60)
	}

	// MARK: - Actions

	@objc private func close() {
		dismiss(animated: true)
	}

	@objc private func togglePlayPause() {
		if player.rate > 0 { player.pause() } else { player.play() }
		updatePlayPauseButton()
	}

	@objc private func sliderChanged() {
		guard duration > 0 else { return }
		let target = duration * Double(seekSlider.value)
		player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
		showHUD(systemImage: "clock", text: "\(formatTime(target)) / \(formatTime(duration))")
	}

	@objc private func toggleChrome() {
		chromeHidden.toggle()
		UIView.animate(withDuration: 0.2) {
			self.topBar.alpha = self.chromeHidden ? 0 : 1
			self.bottomBar.alpha = self.chromeHidden ? 0 : 1
		}
	}

	@objc private func showList() {
		let entries = items.map { item -> VideoPlaylistEntry in
			let base = (item.name ?? "")
				.trimmingCharacters(in: .whitespacesAndNewlines)
			let ext = item.fileExtension ?? ""
			let title: String
			if base.isEmpty || base.caseInsensitiveCompare("data") == .orderedSame {
				title = ext.isEmpty ? "Video" : "Video.\(ext)"
			} else {
				title = ext.isEmpty ? base : "\(base).\(ext)"
			}
			let thumbnail = item.previewData.flatMap { UIImage(data: $0) }
			return VideoPlaylistEntry(title: title, image: thumbnail)
		}
		let view = VideoPlaylistView(
			entries: entries,
			selected: currentIndex,
			onSelect: { [weak self] index in
				guard let self = self else { return }
				self.dismiss(animated: true) { self.selectItem(at: index) }
			},
			onDismiss: { [weak self] in
				self?.dismiss(animated: true)
			}
		)
		let hosting = UIHostingController(rootView: view)
		hosting.modalPresentationStyle = .fullScreen
		present(hosting, animated: true)
	}

	// MARK: - Gestures

	@objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
		let translation = recognizer.translation(in: view)
		let velocity = recognizer.velocity(in: view)

		switch recognizer.state {
		case .began:
			gestureMode = .none
			gestureStart = recognizer.location(in: view)
			startTime = player.currentTime().seconds
			lastSeekTarget = startTime.isFinite ? startTime : 0
			startBrightness = UIScreen.main.brightness

		case .changed:
			if gestureMode == .none {
				if abs(translation.x) > 24 && abs(translation.x) > abs(translation.y) {
					gestureMode = .seek
					// Re-anchor at the moment the swipe is recognized: the 24pt
					// needed to tell a seek from a vertical gesture must not
					// immediately skip several seconds.
					let current = player.currentTime().seconds
					seekAnchorTime = current.isFinite ? current : startTime
					seekAnchorTranslation = translation.x
					lastSeekTarget = seekAnchorTime
				} else if abs(translation.y) > 16 && abs(translation.y) > abs(translation.x) {
					// Right half adjusts brightness in both directions; the
					// left half is free, so it closes the player on a downward
					// drag instead of the removed volume gesture.
					if gestureStart.x > view.bounds.midX {
						gestureMode = .brightness
					} else if translation.y > 0 {
						gestureMode = .dismiss
					} else {
						return
					}
				} else {
					return
				}
			}

			switch gestureMode {
			case .seek:
				guard duration > 0, seekAnchorTime.isFinite else { return }
				let delta = Double(translation.x - seekAnchorTranslation)
				let target = min(max((seekAnchorTime + delta * seekSecondsPerPoint).rounded(), 0), duration)
				// Steps are whole seconds, so tiny finger movements don't flood
				// the player with useless seeks.
				guard abs(target - lastSeekTarget) >= 1 else { return }
				lastSeekTarget = target
				player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
				showHUD(systemImage: "clock", text: "\(formatTime(target)) / \(formatTime(duration))")

			case .brightness:
				let value = min(max(startBrightness - translation.y / view.bounds.height, 0), 1)
				UIScreen.main.brightness = value
				showHUD(systemImage: "sun.max.fill", text: "\(Int(value * 100))%")

			case .dismiss:
				updateDismissDrag(translation: translation)

			case .none:
				break
			}

		case .ended, .cancelled:
			let finishedMode = gestureMode
			gestureMode = .none
			switch finishedMode {
			case .seek, .brightness:
				// The HUD sits in the middle of the screen, so it must not keep
				// covering the video after the finger lifts.
				hideHUD()
			case .dismiss:
				let shouldClose = translation.y > 140 || velocity.y > 900
				if shouldClose {
					finishDismissDrag(velocity: velocity)
				} else {
					cancelDismissDrag()
				}
			case .none:
				break
			}

		@unknown default:
			break
		}
	}

	/// Follows the finger while the video is dragged down: the content
	/// slides down, shrinks slightly and gets rounded corners.
	private func updateDismissDrag(translation: CGPoint) {
		let offset = max(translation.y, 0)
		let progress = min(offset / 320, 1)
		let scale = 1 - progress * 0.06
		contentView.transform = CGAffineTransform(translationX: 0, y: offset)
			.scaledBy(x: scale, y: scale)
		contentView.layer.cornerRadius = 26 * progress
		contentView.layer.masksToBounds = true
		contentView.alpha = 1 - progress * 0.25
	}

	private func cancelDismissDrag() {
		UIView.animate(withDuration: 0.32,
		               delay: 0,
		               usingSpringWithDamping: 0.86,
		               initialSpringVelocity: 0.5) {
			self.contentView.transform = .identity
			self.contentView.alpha = 1
			self.contentView.layer.cornerRadius = 0
		} completion: { _ in
			self.contentView.layer.masksToBounds = false
		}
	}

	/// Closes the player without a full-screen drop. Moving the content a
	/// whole screen height looked like a brand new video sliding in from
	/// the top; instead the card keeps drifting a short distance in the
	/// direction of the swipe while it dissolves.
	private func finishDismissDrag(velocity: CGPoint) {
		let current = max(contentView.transform.ty, 0)
		let extra: CGFloat = 90
		let speed = max(abs(velocity.y), 200)
		let duration = min(max(Double(extra / speed) * 1.8, 0.18), 0.28)
		UIView.animate(withDuration: duration,
		               delay: 0,
		               options: [.curveEaseOut]) {
			self.contentView.transform = CGAffineTransform(translationX: 0, y: current + extra)
				.scaledBy(x: 0.92, y: 0.92)
			self.contentView.alpha = 0
		} completion: { _ in
			self.dismiss(animated: false)
		}
	}

	/// Seconds moved per point of horizontal drag. Long videos scale up so a
	/// full swipe still covers a useful span, but the value is capped so the
	/// smallest movement is always roughly a one-second nudge instead of a
	/// ten-second jump.
	private var seekSecondsPerPoint: Double {
		guard duration > 0, view.bounds.width > 0 else { return 1 }
		let proportional = duration / Double(view.bounds.width) / 8
		return min(max(proportional, 0.2), 1.0)
	}

	private func showHUD(systemImage: String, text: String) {
		hudIcon.image = UIImage(systemName: systemImage)
		hudLabel.text = text
		hudView.alpha = 1
		hudWorkItem?.cancel()
		let work = DispatchWorkItem { [weak self] in
			UIView.animate(withDuration: 0.25) { self?.hudView.alpha = 0 }
		}
		hudWorkItem = work
		DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
	}

	/// Fades the HUD out right away instead of waiting for the usual timeout.
	private func hideHUD() {
		hudWorkItem?.cancel()
		hudWorkItem = nil
		guard hudView.alpha > 0 else { return }
		UIView.animate(withDuration: 0.15) {
			self.hudView.alpha = 0
		}
	}

	// MARK: - Teardown

	public func cleanup() {
		NotificationCenter.default.post(name: .privateVaultVideoPlayerDidDisappear, object: nil)
		if let observer = timeObserver {
			player.removeTimeObserver(observer)
			timeObserver = nil
		}
		if let observer = endObserver {
			NotificationCenter.default.removeObserver(observer)
			endObserver = nil
		}
		player.pause()
		if let url = currentTempURL {
			try? FileManager.default.removeItem(at: url)
			currentTempURL = nil
		}
	}
}

private struct VideoPlaylistEntry {
	let title: String
	let image: UIImage?
}

private struct VideoPlaylistView: View {
	let entries: [VideoPlaylistEntry]
	let selected: Int
	let onSelect: (Int) -> Void
	let onDismiss: () -> Void

	var body: some View {
		NavigationView {
			List(entries.indices, id: \.self) { index in
				Button {
					onSelect(index)
				} label: {
					HStack(spacing: 12) {
						Group {
							if let image = entries[index].image {
								Image(uiImage: image)
									.resizable()
									.aspectRatio(contentMode: .fill)
							} else {
								Image(systemName: "video.fill")
									.foregroundColor(.secondary)
									.font(.title3)
							}
						}
						.frame(width: 68, height: 44)
						.clipped()
						.cornerRadius(5)

						VStack(alignment: .leading, spacing: 2) {
							Text(entries[index].title)
								.lineLimit(1)
							if index == selected {
								Text(L("Now Playing"))
									.font(.caption)
									.foregroundColor(.blue)
							}
						}
						Spacer(minLength: 4)
						if index == selected {
							Image(systemName: "checkmark.circle.fill")
								.foregroundColor(.blue)
						}
					}
					.padding(.vertical, 2)
				}
			}
			.navigationTitle(L("Videos"))
			.navigationBarItems(trailing: Button { onDismiss() } label: {
				Label(L("Done"), systemImage: "chevron.down")
			})
		}
		.navigationViewStyle(.stack)
	}
}
