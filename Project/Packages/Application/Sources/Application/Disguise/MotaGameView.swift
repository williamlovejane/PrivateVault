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

import SwiftUI
import UIKit
import WebKit

struct MotaGameView: UIViewRepresentable {
	/// Returns `true` when the passcode screen actually opened, so the page
	/// can report back whether the hidden entry was honoured.
	let onUnlock: () -> Bool
	/// Outlines the hidden entry while the gesture is being checked.
	let showsMarker: Bool

	func makeCoordinator() -> Coordinator {
		Coordinator(onUnlock: onUnlock, showsMarker: showsMarker)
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
		context.coordinator.applyMarker()
	}

	final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
		var onUnlock: () -> Bool
		var showsMarker: Bool
		weak var webView: WKWebView?

		let schemeHandler: MotaSchemeHandler
		let contentController = WKUserContentController()
		private let storage = MotaStorage()

		init(onUnlock: @escaping () -> Bool, showsMarker: Bool) {
			self.onUnlock = onUnlock
			self.showsMarker = showsMarker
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
			case "tick":
				tick()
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

		/// One of the three corner taps counted. A light tick confirms it
		/// without being audible or obvious.
		private func tick() {
			UIImpactFeedbackGenerator(style: .light).impactOccurred()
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

		/// The page decides where the entry is, so the marker is toggled from
		/// here rather than by rebuilding the web view.
		func applyMarker() {
			webView?.evaluateJavaScript("window.__motaMarker && window.__motaMarker(\(showsMarker ? "true" : "false"))",
			                            completionHandler: nil)
		}

		func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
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
