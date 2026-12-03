//
//  MotaGameView.swift
//  Application
//
//  The disguise: a fully playable tower game standing in for the vault.
//
//  The web view is mounted for the whole app session, underneath whatever the
//  vault is showing. That is what makes switching in and out of the disguise
//  instant: revealing the game is just a matter of hiding the layer above it,
//  so there is never a white flash and the app switcher snapshot is already
//  the game.
//

import Middleware
import SwiftUI
import UIKit
import WebKit

struct MotaGameView: UIViewRepresentable {
	/// Returns `true` when the passcode screen actually opened, so the page
	/// can report back whether the hidden entry was honoured.
	let onUnlock: () -> Bool
	/// Outlines the hidden entry while the gesture is being checked.
	var showsMarker: Bool = false
	/// Geometry and timing of the hidden entry.
	var entry: EntryConfig = .standard
	/// False while the editor is framing the entry, so drags move the boxes
	/// instead of playing the game.
	var interactive: Bool = true
	/// Save slot. The editor uses its own, so a test game never overwrites
	/// the real one.
	var storageName: String = "player.sav.json"

	func makeCoordinator() -> Coordinator {
		Coordinator(onUnlock: onUnlock, showsMarker: showsMarker, entry: entry, storageName: storageName)
	}

	func makeUIView(context: Context) -> WKWebView {
		let configuration = WKWebViewConfiguration()
		configuration.userContentController = context.coordinator.contentController
		configuration.setURLSchemeHandler(context.coordinator.schemeHandler,
		                                  forURLScheme: MotaAssets.scheme)
		configuration.allowsInlineMediaPlayback = true
		configuration.mediaTypesRequiringUserActionForPlayback = []
		configuration.defaultWebpagePreferences.allowsContentJavaScript = true

		let webView = WKWebView(frame: .zero, configuration: configuration)
		webView.navigationDelegate = context.coordinator
		webView.isOpaque = false
		webView.backgroundColor = .black
		webView.scrollView.backgroundColor = .black
		webView.scrollView.bounces = false
		webView.scrollView.contentInsetAdjustmentBehavior = .never
		webView.allowsBackForwardNavigationGestures = false
		webView.scrollView.pinchGestureRecognizer?.isEnabled = false
		webView.isUserInteractionEnabled = interactive
		#if DEBUG
		webView.isInspectable = true
		#endif

		context.coordinator.webView = webView
		if let url = MotaAssets.indexURL {
			webView.load(URLRequest(url: url))
		}
		return webView
	}

	func updateUIView(_ webView: WKWebView, context: Context) {
		context.coordinator.onUnlock = onUnlock
		context.coordinator.showsMarker = showsMarker
		context.coordinator.entry = entry
		if webView.isUserInteractionEnabled != interactive {
			webView.isUserInteractionEnabled = interactive
		}
		// While the editor is framing the boxes the game cannot be touched,
		// so there is no reason to push a new config on every drag frame.
		if interactive { context.coordinator.applyEntry() }
		context.coordinator.applyMarker()
	}

	final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
		var onUnlock: () -> Bool
		var showsMarker: Bool
		var entry: EntryConfig
		let storageName: String
		weak var webView: WKWebView?
		private var lastEntryJSON: String?
		private var lastMarker: Bool?

		let schemeHandler: MotaSchemeHandler
		let contentController = WKUserContentController()
		private let storage: MotaStorage

		init(onUnlock: @escaping () -> Bool, showsMarker: Bool, entry: EntryConfig, storageName: String) {
			self.onUnlock = onUnlock
			self.showsMarker = showsMarker
			self.entry = entry
			self.storageName = storageName
			self.storage = MotaStorage(name: storageName)
			let root = MotaAssets.rootURL ?? URL(fileURLWithPath: NSTemporaryDirectory())
			self.schemeHandler = MotaSchemeHandler(root: root)
			super.init()
			installScripts()
		}

		private func installScripts() {
			let seed = WKUserScript(source: MotaScripts.seed(storage.seedJSON()),
			                        injectionTime: .atDocumentStart,
			                        forMainFrameOnly: true)
			let bridge = WKUserScript(source: MotaScripts.storage,
			                          injectionTime: .atDocumentStart,
			                          forMainFrameOnly: true)
			let gestures = WKUserScript(source: MotaScripts.gestures,
			                            injectionTime: .atDocumentEnd,
			                            forMainFrameOnly: true)
			[seed, bridge, gestures].forEach(contentController.addUserScript)
			contentController.add(self, name: "mota")
		}

		func userContentController(_ userContentController: WKUserContentController,
		                           didReceive message: WKScriptMessage) {
			guard let body = message.body as? [String: Any],
			      let type = body["t"] as? String else { return }
			switch type {
			case "set":
				storage.set(body["v"] as? String, for: body["k"] as? String)
			case "del":
				storage.remove(body["k"] as? String)
			case "clear":
				storage.clear()
			case "arm":
				arm()
			case "unlock":
				unlock()
			default:
				break
			}
		}

		/// Stage one of the hidden entry just completed. The haptic is the
		/// only feedback by design — nothing on screen changes, so a
		/// bystander sees the same game either way. Two pulses make it read
		/// as "armed" rather than as a stray buzz.
		private func arm() {
			let generator = UIImpactFeedbackGenerator(style: .heavy)
			generator.prepare()
			generator.impactOccurred()
			DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
				generator.impactOccurred(intensity: 0.55)
			}
		}

		/// Stage two completed: hand over to the passcode screen.
		private func unlock() {
			UIImpactFeedbackGenerator(style: .medium).impactOccurred()
			guard onUnlock() else { return }
			// Tell the page the tap was received, so the probe can show
			// whether a missing passcode screen is a gesture problem or a
			// state-machine problem.
			webView?.evaluateJavaScript("window.__motaAck && window.__motaAck()",
			                            completionHandler: nil)
		}

		func webView(_ webView: WKWebView,
		             decidePolicyFor navigationAction: WKNavigationAction,
		             decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
			// Only the two entry URLs are intercepted. The game itself is
			// served from the same scheme, so cancelling every `mota://`
			// navigation would blank the whole app.
			if let url = navigationAction.request.url, url.scheme == MotaAssets.scheme {
				switch url.host {
				case "arm":
					decisionHandler(.cancel)
					arm()
					return
				case "unlock":
					decisionHandler(.cancel)
					unlock()
					return
				default:
					break
				}
			}
			decisionHandler(.allow)
		}

		/// The page reads this on every gesture, so the editor can change the
		/// regions and timings without reloading the game.
		func applyEntry() {
			let json = entry.json
			guard json != lastEntryJSON else { return }
			lastEntryJSON = json
			webView?.evaluateJavaScript("window.__motaEntry = \(json);",
			                            completionHandler: nil)
		}

		/// The page decides where the entry is, so the marker is toggled from
		/// here rather than by rebuilding the web view.
		func applyMarker() {
			guard lastMarker != showsMarker else { return }
			lastMarker = showsMarker
			webView?.evaluateJavaScript("window.__motaMarker && window.__motaMarker(\(showsMarker ? "true" : "false"))",
			                            completionHandler: nil)
		}

		func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
			// A reload starts from a blank document: neither the entry
			// config nor the marker exists there any more, so the "already
			// applied" bookkeeping has to be dropped along with it.
			lastEntryJSON = nil
			lastMarker = nil
			applyEntry()
			applyMarker()
		}

		/// iOS can reclaim the web content process while the app sits in the
		/// background. Reload so the user never returns to a blank canvas.
		func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
			if let url = MotaAssets.indexURL {
				webView.load(URLRequest(url: url))
			}
		}
	}
}
