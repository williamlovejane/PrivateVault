//
//  WebViewDownloadBridge.swift
//  Shared
//
//  In-page download interception for WKWebView. iOS WKWebView silently ignores
//  clicks on <a download> links and never calls the navigation delegates for
//  them, so a small capture-phase script forwards those clicks to the app's
//  DownloadManager with the current page's auth token attached.
//

import Foundation
import WebKit

public enum WebViewDownloadBridge {
	public static let messageName = "pvDownload"

	/// Captured in the capture phase so the page cannot swallow the click.
	/// Ordinary media playback links (`/media/...`) are left untouched.
	private static let script: String = """
	(function () {
	  function isDownloadLink(a) {
	    if (!a || a.tagName !== 'A') return false;
	    if (a.hasAttribute && a.hasAttribute('download')) return true;
	    var href = a.getAttribute('href') || '';
	    return /\\/download\\//i.test(href);
	  }
	  document.addEventListener('click', function (e) {
	    var node = e.target;
	    while (node && node.tagName !== 'A') { node = node.parentElement; }
	    if (!isDownloadLink(node)) return;
	    var href = node.href;
	    if (!href || /^(javascript:|blob:|data:)/i.test(href)) return;
	    e.preventDefault();
	    e.stopPropagation();
	    try { window.webkit.messageHandlers.pvDownload.postMessage(href); } catch (err) {}
	  }, true);
	})();
	"""

	/// Installs the bridge on a web view. Safe to call repeatedly.
	public static func install(on webView: WKWebView) {
		let controller = webView.configuration.userContentController
		controller.removeScriptMessageHandler(forName: messageName)
		let handler = DownloadMessageHandler()
		handler.webView = webView
		controller.add(handler, name: messageName)

		guard !controller.userScripts.contains(where: { $0.source == script }) else { return }
		let userScript = WKUserScript(source: script,
		                              injectionTime: .atDocumentStart,
		                              forMainFrameOnly: false)
		controller.addUserScript(userScript)
	}

	/// Fallback detection for URLs that look like download endpoints. Used by
	/// navigation-action delegates in case the injected click bridge is not
	/// available on a page.
	public static func isDownloadURL(_ url: URL) -> Bool {
		let path = url.path.lowercased()
		if path.contains("/download/") { return true }
		let name = url.lastPathComponent.lowercased()
		return DownloadDetector.downloadableExtensionSet.contains((name as NSString).pathExtension.lowercased())
	}

	/// Adds the site's URL token (read from the page URL) to the download URL,
	/// so the app-owned URLSession can authenticate without WKWebView cookies.
	public static func authorizedURL(_ url: URL, basedOn pageURL: URL?) -> URL {
		guard let pageURL,
		      let pageComponents = URLComponents(url: pageURL, resolvingAgainstBaseURL: false),
		      let token = pageComponents.queryItems?.first(where: { $0.name == "token" })?.value,
		      !token.isEmpty,
		      var target = URLComponents(url: url, resolvingAgainstBaseURL: false)
		else { return url }
		var items = target.queryItems ?? []
		guard !items.contains(where: { $0.name == "token" }) else { return url }
		items.append(URLQueryItem(name: "token", value: token))
		target.queryItems = items
		return target.url ?? url
	}
}

public final class DownloadMessageHandler: NSObject, WKScriptMessageHandler {
	weak var webView: WKWebView?

	public func userContentController(_ userContentController: WKUserContentController,
	                                  didReceive message: WKScriptMessage) {
		guard let href = message.body as? String,
		      let pageURL = webView?.url,
		      let url = URL(string: href, relativeTo: pageURL)?.absoluteURL
		else { return }
		let downloadURL = WebViewDownloadBridge.authorizedURL(url, basedOn: pageURL)
		// WKWebView and URLSession use separate cookie stores. Copy the site's
		// session cookies so token-less pages can still authenticate downloads.
		guard let webView = self.webView else {
			DispatchQueue.main.async { DownloadManager.shared.requestDownload(url: downloadURL) }
			return
		}
		webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
			DispatchQueue.main.async {
				let storage = HTTPCookieStorage.shared
				for cookie in cookies where cookie.domain.contains(pageURL.host ?? "") {
					storage.setCookie(cookie)
				}
				DownloadManager.shared.requestDownload(url: downloadURL)
			}
		}
	}
}
