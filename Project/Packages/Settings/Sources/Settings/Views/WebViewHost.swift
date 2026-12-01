//
//  WebViewHost.swift
//  PrivateVault
//
//  Hosts an existing `WKWebView` instance inside SwiftUI, attaching and
//  detaching it as needed. Adds a pull-to-refresh control on first attach.
//  Public so the standalone site pages (Application package) can reuse it.
//

import SwiftUI
import WebKit

public struct WebViewHost: UIViewRepresentable {
	let webView: WKWebView

	public init(webView: WKWebView) {
		self.webView = webView
	}

	public func makeCoordinator() -> Coordinator { Coordinator() }

	public func makeUIView(context: Context) -> UIView {
		let host = UIView()
		host.backgroundColor = .systemBackground
		context.coordinator.attach(webView, to: host)
		return host
	}

	public func updateUIView(_ uiView: UIView, context: Context) {
		context.coordinator.attach(webView, to: uiView)
	}

	public final class Coordinator: NSObject {
		weak var attached: WKWebView?

		func attach(_ webView: WKWebView, to host: UIView) {
			guard attached !== webView else { return }
			attached?.removeFromSuperview()
			if webView.scrollView.refreshControl == nil {
				let control = UIRefreshControl()
				control.addTarget(self, action: #selector(refresh(_:)), for: .valueChanged)
				webView.scrollView.refreshControl = control
			}
			webView.frame = host.bounds
			webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
			host.addSubview(webView)
			attached = webView
		}

		@objc func refresh(_ control: UIRefreshControl) {
			attached?.reload()
			DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
				control.endRefreshing()
			}
		}
	}
}
