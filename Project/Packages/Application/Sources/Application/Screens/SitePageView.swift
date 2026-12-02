//
//  SitePageView.swift
//  PrivateVault
//
//  Standalone website page opened from a website file in the gallery.
//  Each site gets its own chrome-less page (no navigation/address bar and
//  no tab bar); reopening the same site reuses the already-loaded page.
//  Pull down inside the page to refresh. The home button closes the page
//  and returns to the gallery; the button next to it reloads the page.
//

import Settings
import Shared
import SharedUI
import SwiftUI
import WebKit

/// Identifiable wrapper so a website URL can drive a `fullScreenCover`.
public struct OpenSite: Identifiable {
	public let id = UUID()
	public let url: URL

	public init(url: URL) {
		self.url = url
	}
}

/// Cache of standalone website pages for the lifetime of the gallery.
/// Pages are keyed by normalized URL so the same site file always reuses
/// the same `WKWebView` and keeps its state.
@MainActor
public final class SitePageStore: ObservableObject {
	private var pages: [String: WKWebView] = [:]
	private var delegates: [String: SiteDownloadDelegate] = [:]

	public init() {}

	public func page(for url: URL) -> WKWebView {
		let key = Self.key(for: url)
		if let existing = pages[key] {
			return existing
		}

		let configuration = WKWebViewConfiguration()
		configuration.websiteDataStore = .default()
		let webView = WKWebView(frame: .zero, configuration: configuration)
		webView.allowsBackForwardNavigationGestures = true
		webView.allowsLinkPreview = true
		WebViewDownloadBridge.install(on: webView)
		let delegate = SiteDownloadDelegate()
		webView.navigationDelegate = delegate
		delegates[key] = delegate
		webView.load(URLRequest(url: url))
		pages[key] = webView
		return webView
	}

	/// Normalizes a URL for page identity: lowercase scheme/host, drop the
	/// trailing slash on the path and ignore fragments, so the same site
	/// always maps to the same page.
	public static func key(for url: URL) -> String {
		guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
			return url.absoluteString
		}
		components.scheme = components.scheme?.lowercased()
		components.host = components.host?.lowercased()
		if components.path.count > 1, components.path.hasSuffix("/") {
			components.path = String(components.path.dropLast())
		}
		components.fragment = nil
		return components.url?.absoluteString ?? url.absoluteString
	}
}

/// Chrome-less fullscreen website page with a home button to close it.
public struct SitePageView: View {
	@ObservedObject var store: SitePageStore
	let url: URL
	let onClose: () -> Void

	public init(store: SitePageStore, url: URL, onClose: @escaping () -> Void) {
		self.store = store
		self.url = url
		self.onClose = onClose
	}

	public var body: some View {
		ZStack(alignment: .bottomLeading) {
			// Respects the safe area so the page content starts below the
			// Dynamic Island instead of running underneath it.
			WebViewHost(webView: store.page(for: url))
			HStack(spacing: 12) {
				ColorButton(color: .teal, imageName: "house.fill") {
					onClose()
				}
				ColorButton(color: .blue, imageName: "arrow.clockwise") {
					reloadPage()
				}
			}
			.padding(.leading, 16)
			.padding(.bottom, 10)
		}
		.background(Color(.systemBackground).ignoresSafeArea())
	}

	/// Reloads the page in place. A page whose first load failed has no
	/// current URL yet, so `reload()` would do nothing — fall back to the
	/// original address in that case.
	private func reloadPage() {
		let webView = store.page(for: url)
		if webView.url != nil {
			webView.reload()
		} else {
			webView.load(URLRequest(url: url))
		}
	}
}

/// Route downloads triggered inside a standalone site page to the app-wide
/// download manager. Kept alive by SitePageStore.delegates.
final class SiteDownloadDelegate: NSObject, WKNavigationDelegate {
	/// Redundant fallback in case the injected click bridge is unavailable.
	func webView(_ webView: WKWebView,
	             decidePolicyFor navigationAction: WKNavigationAction,
	             decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
		if let url = navigationAction.request.url,
		   WebViewDownloadBridge.isDownloadURL(url) {
			let downloadURL = WebViewDownloadBridge.authorizedURL(url, basedOn: webView.url)
			DispatchQueue.main.async {
				DownloadManager.shared.requestDownload(url: downloadURL)
			}
			decisionHandler(.cancel)
			return
		}
		decisionHandler(.allow)
	}

	func webView(_ webView: WKWebView,
	             decidePolicyFor navigationResponse: WKNavigationResponse,
	             decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
		if let download = DownloadDetector.download(from: navigationResponse.response) {
			let url = WebViewDownloadBridge.authorizedURL(download.0, basedOn: webView.url)
			DispatchQueue.main.async {
				DownloadManager.shared.requestDownload(url: url, fileName: download.1)
			}
			decisionHandler(.cancel)
			return
		}
		decisionHandler(.allow)
	}
}
