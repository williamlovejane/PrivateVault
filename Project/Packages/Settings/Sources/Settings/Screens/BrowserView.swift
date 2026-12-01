//
//  BrowserView.swift
//  PrivateVault
//

import Shared
import SwiftUI
import WebKit

public struct BrowserView: View {
	@StateObject private var store = BrowserStore()
	private let onExit: () -> Void
	private let initialURL: URL?
	private let onInitialURLConsumed: () -> Void
	@State private var editingAddress = false
	@State private var addressDraft = ""
	@State private var showTabs = false
	@State private var showHistory = false
	@State private var showShare = false

	public init(onExit: @escaping () -> Void = {},
	            initialURL: URL? = nil,
	            onInitialURLConsumed: @escaping () -> Void = {}) {
		self.onExit = onExit
		self.initialURL = initialURL
		self.onInitialURLConsumed = onInitialURLConsumed
	}

	public var body: some View {
		ZStack(alignment: .top) {
			VStack(spacing: 0) {
				topBar
				// Visible progress so a slow page never looks like "nothing
				// happened". Thin bar, collapses when idle.
				if store.isLoading {
					ProgressView(value: store.progress)
						.progressViewStyle(.linear)
						.tint(.accentColor)
						.frame(height: 2)
						.transition(.opacity)
				}
				ZStack {
					WebViewHost(webView: store.currentWebView)
						.frame(maxWidth: .infinity, maxHeight: .infinity)
					// A failed navigation used to leave a silent white page.
					// Show an explicit, readable failure state with the exact
					// address and a reload button so the cause is never hidden.
					if let error = store.lastError {
						VStack(spacing: 14) {
							Image(systemName: "wifi.exclamationmark")
								.font(.system(size: 40))
								.foregroundColor(.secondary)
							Text(L("Page failed to load"))
								.font(.headline)
							Text(error)
								.font(.footnote)
								.foregroundColor(.secondary)
								.multilineTextAlignment(.center)
							if store.currentTab.urlString != "about:blank" {
								Text(store.currentTab.urlString)
									.font(.caption2)
									.foregroundColor(.secondary)
									.textSelection(.enabled)
									.multilineTextAlignment(.center)
							}
							Button {
								store.reloadOrStop()
							} label: {
								Label(L("Retry"), systemImage: "arrow.clockwise")
							}
							.buttonStyle(.borderedProminent)
						}
						.padding()
						.frame(maxWidth: .infinity, maxHeight: .infinity)
						.background(Color(.systemBackground))
					}
				}
				.frame(maxWidth: .infinity, maxHeight: .infinity)
				bottomBar
			}

			if editingAddress {
				AddressEditView(
					text: $addressDraft,
					history: store.history,
					cancel: { withAnimation { editingAddress = false } },
					submit: { value in
						store.load(value)
						withAnimation { editingAddress = false }
					}
				)
				.transition(.move(edge: .top).combined(with: .opacity))
				.zIndex(1)
			}
		}
		.onAppear {
			if let url = initialURL {
				store.openURL(url)
				onInitialURLConsumed()
			}
		}
		.sheet(isPresented: $showTabs) {
			TabGridSwitcherView(store: store)
		}
		.sheet(isPresented: $showHistory) {
			HistoryListView(store: store)
		}
		.sheet(isPresented: $showShare) {
			ShareSheet(items: shareItems)
		}
	}
	
	// MARK: - Chrome-like chrome
	
	private var topBar: some View {
		HStack(spacing: 8) {
			Button {
				onExit()
			} label: {
				Image(systemName: "folder.fill")
					.font(.title3)
			}
			Button {
				addressDraft = currentAddressInput
				withAnimation { editingAddress = true }
			} label: {
				HStack(spacing: 6) {
					Image(systemName: isSecure ? "lock.fill" : "globe")
						.font(.caption)
						.foregroundColor(.secondary)
					Text(displayedAddress)
						.font(.subheadline)
						.lineLimit(1)
						.foregroundColor(.primary)
					Spacer(minLength: 0)
				}
				.padding(.horizontal, 12)
				.padding(.vertical, 8)
				.background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
			}
			.buttonStyle(.plain)
			
			Button {
				store.reloadOrStop()
			} label: {
				Image(systemName: store.isLoading ? "xmark" : "arrow.clockwise")
					.font(.body)
			}
			.frame(width: 26)
			
			Button {
				openTabs()
			} label: {
				TabCountBadge(count: store.tabs.count)
			}
			
			Menu {
				Button {
					store.newTab()
				} label: {
					Label(L("New Tab"), systemImage: "plus")
				}
				Button {
					showShare = true
				} label: {
					Label(L("Share"), systemImage: "square.and.arrow.up")
				}
				Button {
					showHistory = true
				} label: {
					Label(L("History"), systemImage: "clock.arrow.circlepath")
				}
				if !store.history.isEmpty {
					Button(role: .destructive) {
						store.clearHistory()
					} label: {
						Label(L("Clear History"), systemImage: "trash")
					}
				}
				Divider()
				Button {
					onExit()
				} label: {
					Label(L("Back to Vault"), systemImage: "folder.fill")
				}
			} label: {
				Image(systemName: "ellipsis.circle")
					.font(.title3)
			}
		}
		.padding(.horizontal)
		.padding(.vertical, 6)
		.background(Color(.systemBackground))
	}
	
	private var bottomBar: some View {
		HStack {
			Button {
				store.currentWebView.goBack()
			} label: {
				Image(systemName: "chevron.left")
					.font(.title3.weight(.semibold))
			}
			.disabled(!store.canGoBack)
			Spacer()
			Button {
				store.currentWebView.goForward()
			} label: {
				Image(systemName: "chevron.right")
					.font(.title3.weight(.semibold))
			}
			.disabled(!store.canGoForward)
			Spacer()
			Button {
				showShare = true
			} label: {
				Image(systemName: "square.and.arrow.up")
					.font(.title3)
			}
			Spacer()
			Button {
				store.newTab()
			} label: {
				Image(systemName: "plus")
					.font(.title3)
			}
			Spacer()
			Button {
				openTabs()
			} label: {
				Image(systemName: "square.on.square")
					.font(.title3)
			}
		}
		.padding(.horizontal, 24)
		.padding(.vertical, 11)
		.background(Color(.systemBackground))
		.overlay(Divider(), alignment: .top)
	}
	
	private var shareItems: [Any] {
		guard let url = URL(string: store.currentTab.urlString), url.scheme != nil else { return [] }
		return [url]
	}
	
	private var displayedAddress: String {
		let value = store.currentTab.urlString
		guard value != "about:blank", let url = URL(string: value), let host = url.host else {
			return value == "about:blank" ? "Search or enter website name" : value
		}
		// Keep the port visible: LAN services usually live on a non-standard
		// port, and hiding it made the address look like a bare host.
		if let port = url.port { return "\(host):\(port)" }
		return host
	}
	
	private var currentAddressInput: String {
		let value = store.currentTab.urlString
		return value == "about:blank" ? "" : value
	}
	
	private var isSecure: Bool {
		guard let url = URL(string: store.currentTab.urlString) else { return false }
		return url.scheme?.lowercased() == "https"
	}
	
	private func openTabs() {
		store.captureSnapshots()
		showTabs = true
	}
}

private struct TabCountBadge: View {
	let count: Int
	
	var body: some View {
		ZStack {
			RoundedRectangle(cornerRadius: 4)
				.stroke(Color.accentColor, lineWidth: 1.5)
				.frame(width: 23, height: 23)
			Text("\(count)")
				.font(.system(size: 12, weight: .semibold))
				.foregroundColor(.accentColor)
		}
	}
}

// MARK: - Address editing

private struct AddressEditView: View {
	@Binding var text: String
	let history: [BrowserHistoryItem]
	let cancel: () -> Void
	let submit: (String) -> Void
	@FocusState private var focused: Bool
	
	var body: some View {
		VStack(spacing: 0) {
			HStack(spacing: 8) {
				Image(systemName: "magnifyingglass")
					.foregroundColor(.secondary)
				TextField("Search or enter website name", text: $text)
					.textInputAutocapitalization(.never)
					.keyboardType(.URL)
					.disableAutocorrection(true)
					.focused($focused)
					.onSubmit { submit(text) }
				if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
					Button {
						submit(text)
					} label: {
						Image(systemName: "arrow.right.circle.fill")
							.foregroundColor(.accentColor)
					}
				}
				Button(L("Cancel")) { cancel() }
					.foregroundColor(.accentColor)
			}
			.padding()
			.background(Color(.systemBackground))
			
			Divider()
			
			List {
				if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
					if !history.isEmpty {
						Section("Recently Visited") {
							ForEach(Array(history.prefix(8))) { item in
								historyRow(item)
							}
						}
					}
				} else {
					Button {
						submit(text)
					} label: {
						Label(String(format: L("Search \"%@\""), text), systemImage: "magnifyingglass")
					}
					if !suggestions.isEmpty {
						Section("History") {
							ForEach(suggestions) { item in
								historyRow(item)
							}
						}
					}
				}
			}
			.listStyle(.insetGrouped)
		}
		.background(Color(.systemBackground).ignoresSafeArea())
		.onAppear { focused = true }
	}
	
	private var suggestions: [BrowserHistoryItem] {
		let query = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
		guard !query.isEmpty else { return [] }
		return Array(history.filter {
			$0.title.lowercased().contains(query) || $0.urlString.lowercased().contains(query)
		}.prefix(8))
	}
	
	private func historyRow(_ item: BrowserHistoryItem) -> some View {
		Button {
			submit(item.urlString)
		} label: {
			HStack(spacing: 10) {
				Image(systemName: "clock.arrow.circlepath")
					.foregroundColor(.secondary)
				VStack(alignment: .leading, spacing: 2) {
					Text(item.title).lineLimit(1)
					Text(item.urlString)
						.font(.caption)
						.foregroundColor(.secondary)
						.lineLimit(1)
				}
			}
		}
	}
}

// MARK: - Persistence model

private struct BrowserTab: Codable, Identifiable {
	let id: UUID
	var urlString: String
	var title: String
	
	init(id: UUID = UUID(), urlString: String = "about:blank", title: String = "New Tab") {
		self.id = id
		self.urlString = urlString
		self.title = title
	}
}

private struct BrowserHistoryItem: Codable, Identifiable {
	let id: UUID
	let urlString: String
	var title: String
	var date: Date
	
	init(id: UUID = UUID(), urlString: String, title: String, date: Date = Date()) {
		self.id = id
		self.urlString = urlString
		self.title = title
		self.date = date
	}
}

private struct BrowserPersistedState: Codable {
	var tabs: [BrowserTab]
	var activeTabID: UUID
	var history: [BrowserHistoryItem]
}

// MARK: - Store

private final class BrowserStore: ObservableObject {
	@Published private(set) var tabs: [BrowserTab]
	@Published private(set) var activeTabID: UUID
	@Published private(set) var history: [BrowserHistoryItem]
	@Published private(set) var snapshots: [UUID: UIImage] = [:]
	@Published var isLoading = false
	@Published var progress: Double = 0
	@Published var canGoBack = false
	@Published var canGoForward = false
	@Published var lastError: String?
	
	private static let storageKey = "privateVault.browser.state.v1"
	private let defaults = UserDefaults.standard
	private var webViews: [UUID: WKWebView] = [:]
	/// `WKWebView.navigationDelegate` / `uiDelegate` are **weak**, so a locally
	/// created delegate would be deallocated as soon as `webView(for:)` returns
	/// and every callback (didStart/didFinish/didFail/HTTP status) would be
	/// silently dropped. That was why the browser looked completely
	/// unresponsive and never showed an error. Keep them alive here.
	private var delegates: [UUID: BrowserWebViewDelegate] = [:]
	private var progressObservations: [UUID: NSKeyValueObservation] = [:]
	
	init() {
		if let data = defaults.data(forKey: Self.storageKey),
		   let saved = try? JSONDecoder().decode(BrowserPersistedState.self, from: data),
		   !saved.tabs.isEmpty {
			tabs = saved.tabs
			activeTabID = saved.tabs.contains(where: { $0.id == saved.activeTabID }) ? saved.activeTabID : saved.tabs[0].id
			history = saved.history
		} else {
			let tab = BrowserTab()
			tabs = [tab]
			activeTabID = tab.id
			history = []
		}
	}
	
	var currentTab: BrowserTab {
		tabs.first(where: { $0.id == activeTabID }) ?? tabs[0]
	}
	
	var currentWebView: WKWebView {
		webView(for: currentTab.id)
	}
	
	func webView(for id: UUID) -> WKWebView {
		// Only reuse a web view whose delegate is still alive; otherwise its
		// callbacks are dead and the page would appear frozen.
		if let existing = webViews[id], delegates[id] != nil { return existing }
		
		let tab = tabs.first(where: { $0.id == id }) ?? currentTab
		let configuration = WKWebViewConfiguration()
		configuration.websiteDataStore = .default()
		configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
		
		let webView = WKWebView(frame: .zero, configuration: configuration)
		webView.allowsBackForwardNavigationGestures = true
		webView.allowsLinkPreview = true
		WebViewDownloadBridge.install(on: webView)
		
		let delegate = BrowserWebViewDelegate()
		delegate.store = self
		delegate.tabID = id
		webView.navigationDelegate = delegate
		webView.uiDelegate = delegate
		
		if tab.urlString != "about:blank", let url = URL(string: tab.urlString) {
			delegate.suppressHistoryOnce = true
			webView.load(URLRequest(url: url))
		}
		
		webViews[id] = webView
		delegates[id] = delegate
		progressObservations[id] = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] view, _ in
			guard let self = self else { return }
			DispatchQueue.main.async {
				guard self.activeTabID == id else { return }
				self.progress = view.estimatedProgress
			}
		}
		return webView
	}
	
	func load(_ input: String) {
		let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmed.isEmpty else { return }
		
		guard let url = Self.url(from: trimmed) else {
			lastError = String(format: L("Unsupported address: %@"), trimmed)
			isLoading = false
			progress = 0
			return
		}
		lastError = nil
		let id = activeTabID
		if let index = tabs.firstIndex(where: { $0.id == id }) {
			tabs[index].urlString = url.absoluteString
			tabs[index].title = Self.displayTitle(nil, url: url)
		}
		
		let webView = webView(for: id)
		if let delegate = webView.navigationDelegate as? BrowserWebViewDelegate {
			delegate.suppressHistoryOnce = false
		}
		webView.load(URLRequest(url: url))
		save()
	}
	
	/// Links with `target="_blank"` or `window.open` are opened as a new tab,
	/// matching how Chrome behaves instead of silently dropping the navigation.
	func openInNewTab(_ url: URL) {
		guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return }
		let tab = BrowserTab(urlString: url.absoluteString, title: Self.displayTitle(nil, url: url))
		tabs.append(tab)
		activeTabID = tab.id
		isLoading = false
		canGoBack = false
		canGoForward = false
		save()
	}

	/// Opens a URL from outside the browser. Always performs an explicit load:
	/// a matching tab restored from a previous session may hold a failed/blank
	/// web view, so merely selecting it would leave the user staring at an
	/// empty page with no feedback.
	func openURL(_ url: URL) {
		guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
			lastError = "Unsupported URL: \(url.absoluteString)"
			return
		}
		lastError = nil
		if let existing = tabs.first(where: { Self.normalizedURLString($0.urlString) == Self.normalizedURLString(url.absoluteString) }) {
			selectTab(id: existing.id)
		}
		load(url.absoluteString)
	}

	/// Normalizes a URL string for comparison: lowercase scheme/host, drop the
	/// trailing slash on the path and ignore fragments.
	static func normalizedURLString(_ string: String) -> String {
		guard var components = URLComponents(string: string) else { return string }
		components.scheme = components.scheme?.lowercased()
		components.host = components.host?.lowercased()
		if components.path.count > 1, components.path.hasSuffix("/") {
			components.path = String(components.path.dropLast())
		}
		components.fragment = nil
		return components.url?.absoluteString ?? string
	}
	
	func reloadOrStop() {
		let webView = currentWebView
		if isLoading {
			webView.stopLoading()
		} else {
			webView.reload()
		}
	}
	
	func newTab() {
		let tab = BrowserTab()
		tabs.append(tab)
		activeTabID = tab.id
		isLoading = false
		canGoBack = false
		canGoForward = false
		save()
	}
	
	func closeTab(id: UUID) {
		if tabs.count <= 1 {
			let tab = BrowserTab()
			tabs = [tab]
			activeTabID = tab.id
		} else {
			guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
			tabs.remove(at: index)
			if activeTabID == id {
				activeTabID = tabs[min(index, tabs.count - 1)].id
			}
		}
		
		webViews[id]?.removeFromSuperview()
		webViews[id] = nil
		delegates[id] = nil
		snapshots[id] = nil
		if activeTabID == id {
			isLoading = false
			canGoBack = false
			canGoForward = false
		}
		save()
	}
	
	func selectTab(id: UUID) {
		guard tabs.contains(where: { $0.id == id }) else { return }
		activeTabID = id
		let webView = webView(for: id)
		isLoading = webView.isLoading
		canGoBack = webView.canGoBack
		canGoForward = webView.canGoForward
		save()
	}
	
	func clearHistory() {
		history.removeAll()
		save()
	}
	
	func removeHistory(id: UUID) {
		history.removeAll { $0.id == id }
		save()
	}
	
	func captureSnapshots() {
		for (id, webView) in webViews {
			webView.takeSnapshot(with: nil) { image, _ in
				guard let image = image else { return }
				DispatchQueue.main.async { self.snapshots[id] = image }
			}
		}
	}
	
	func beganLoading(in webView: WKWebView, id: UUID) {
		guard id == activeTabID else { return }
		isLoading = true
		progress = 0
		canGoBack = webView.canGoBack
		canGoForward = webView.canGoForward
	}
	
	func committed(url: URL?, title: String?, in webView: WKWebView, id: UUID) {
		updateTab(id: id, url: url, title: title, webView: webView, recordHistory: false)
	}
	
	func finished(url: URL?, title: String?, in webView: WKWebView, id: UUID, recordHistory: Bool) {
		updateTab(id: id, url: url, title: title, webView: webView, recordHistory: recordHistory)
		if id == activeTabID {
			isLoading = false
			progress = 1
		}
	}
	
	func failed(in webView: WKWebView, id: UUID, error: String? = nil) {
		guard id == activeTabID else { return }
		isLoading = false
		progress = 0
		lastError = error
		canGoBack = webView.canGoBack
		canGoForward = webView.canGoForward
	}
	
	private func updateTab(id: UUID, url: URL?, title: String?, webView: WKWebView, recordHistory: Bool) {
		guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
		// Do NOT clear lastError here. didCommit/didFinish fire on every
		// navigation, including ones that returned HTTP 401/404; clearing the
		// error here made failure messages vanish before the user could read
		// them. Errors are cleared when a new load starts (see load()).
		if let url = url, url.absoluteString != "about:blank" {
			tabs[index].urlString = url.absoluteString
		}
		let resolvedTitle = Self.displayTitle(title, url: url ?? URL(string: tabs[index].urlString))
		if !resolvedTitle.isEmpty {
			tabs[index].title = resolvedTitle
		}
		if id == activeTabID {
			isLoading = webView.isLoading
			canGoBack = webView.canGoBack
			canGoForward = webView.canGoForward
		}
		if recordHistory {
			addHistory(url: url ?? URL(string: tabs[index].urlString), title: resolvedTitle)
		}
		save()
	}
	
	private func addHistory(url: URL?, title: String?) {
		guard let url = url, url.absoluteString != "about:blank" else { return }
		let urlString = url.absoluteString
		let resolvedTitle = Self.displayTitle(title, url: url)
		if history.first?.urlString == urlString {
			history[0].date = Date()
			history[0].title = resolvedTitle
		} else {
			history.insert(BrowserHistoryItem(urlString: urlString, title: resolvedTitle), at: 0)
			if history.count > 100 {
				history = Array(history.prefix(100))
			}
		}
	}
	
	private func save() {
		let state = BrowserPersistedState(tabs: tabs, activeTabID: activeTabID, history: history)
		guard let data = try? JSONEncoder().encode(state) else { return }
		defaults.set(data, forKey: Self.storageKey)
	}
	
	private static func displayTitle(_ title: String?, url: URL?) -> String {
		if let title = title, !title.isEmpty { return title }
		if let host = url?.host, !host.isEmpty { return host }
		return "New Tab"
	}
	
	/// Turns whatever the user typed into a loadable web URL.
	///
	/// Foundation cannot be trusted here: `URL(string: "192.168.1.10:8080")`
	/// returns nil, and `URL(string: "localhost:8080")` yields scheme
	/// `localhost` — feeding either to WKWebView produces no callback at all,
	/// which looks exactly like "tapping does nothing". Local servers are also
	/// plain HTTP far more often than HTTPS, so blanket-prefixing `https://`
	/// silently broke LAN addresses (NAS, router, dev servers).
	private static func url(from input: String) -> URL? {
		let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmed.isEmpty else { return nil }
		if trimmed == "about:blank" { return URL(string: "about:blank") }

		if let url = URL(string: trimmed), let scheme = url.scheme?.lowercased() {
			if ["http", "https"].contains(scheme), url.host != nil {
				return url
			}
			// Reject genuinely different schemes (mailto:, tel:, ftp:) instead
			// of silently rewriting them into something meaningless.
			let looksLikeHost = scheme.contains(".") || Int(scheme) != nil || scheme == "localhost"
			if !["http", "https"].contains(scheme), !looksLikeHost {
				return nil
			}
		}

		// Bare host[:port][/path][?query].
		if !trimmed.contains(" ") {
			let scheme = preferredScheme(for: trimmed)
			if let url = URL(string: "\(scheme)://\(trimmed)"), url.host != nil {
				return url
			}
		}

		return searchURL(trimmed)
	}

	/// Local/private hosts and non-standard ports are assumed to be plain HTTP,
	/// which is the norm for NAS, routers and self-hosted services.
	private static func preferredScheme(for input: String) -> String {
		let hostPart = input.split(separator: "/", maxSplits: 1).first.map(String.init) ?? input
		let comps = hostPart.split(separator: ":", maxSplits: 1)
		let host = (comps.first.map(String.init) ?? "").lowercased()
		let port = comps.count > 1 ? Int(comps[1]) : nil

		if host == "localhost" || !host.contains(".") { return "http" }
		let octets = host.split(separator: ".").compactMap { Int($0) }
		if octets.count == 4 {
			switch (octets[0], octets[1]) {
			case (10, _), (127, _), (192, 168):
				return "http"
			case (172, let second) where (16 ... 31).contains(second):
				return "http"
			default:
				break
			}
		}
		if let port = port, port != 80, port != 443 { return "http" }
		return "https"
	}
	
	private static func searchURL(_ query: String) -> URL {
		let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
		return URL(string: "https://duckduckgo.com/?q=\(encoded)") ?? URL(string: "https://duckduckgo.com")!
	}
}

// MARK: - Navigation / UI delegate

private final class BrowserWebViewDelegate: NSObject, WKNavigationDelegate, WKUIDelegate {
	weak var store: BrowserStore?
	var tabID = UUID()
	var suppressHistoryOnce = false
	
	/// Guards against a single link being reported by both the navigation
	/// policy and the window-creation delegate.
	private var lastHandledURL: String?
	private var lastHandledAt: TimeInterval = 0
	
	func webView(_ webView: WKWebView,
	             createWebViewWithConfiguration configuration: WKWebViewConfiguration,
	             for navigationAction: WKNavigationAction,
	             windowFeatures: WKWindowFeatures) -> WKWebView? {
		if let url = navigationAction.request.url {
			_ = handleNewWindow(url, pageURL: webView.url)
		}
		return nil
	}
	
	@discardableResult
	private func handleNewWindow(_ url: URL, pageURL: URL? = nil) -> Bool {
		guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return false }
		if WebViewDownloadBridge.isDownloadURL(url) {
			let downloadURL = WebViewDownloadBridge.authorizedURL(url, basedOn: pageURL)
			DispatchQueue.main.async {
				DownloadManager.shared.requestDownload(url: downloadURL)
			}
			return true
		}
		let now = Date().timeIntervalSinceReferenceDate
		if lastHandledURL == url.absoluteString && now - lastHandledAt < 1.5 { return false }
		lastHandledURL = url.absoluteString
		lastHandledAt = now
		DispatchQueue.main.async { self.store?.openInNewTab(url) }
		return true
	}
	
	/// Redundant fallback for pages where the injected click bridge is not
	/// available: catch navigation requests to download endpoints up front.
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

	/// Hand attachment responses to the app-owned download manager instead of
	/// letting WKWebView try to render or discard them.
	func webView(_ webView: WKWebView,
	             decidePolicyFor navigationResponse: WKNavigationResponse,
	             decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
		if let http = navigationResponse.response as? HTTPURLResponse,
		   http.statusCode >= 400 {
			let message = String(format: L("HTTP %lld failed"), http.statusCode)
			DispatchQueue.main.async { self.store?.lastError = message }
		}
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

	func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
		DispatchQueue.main.async { self.store?.beganLoading(in: webView, id: self.tabID) }
	}
	
	func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
		DispatchQueue.main.async {
			self.store?.committed(url: webView.url, title: webView.title, in: webView, id: self.tabID)
		}
	}
	
	func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
		let record = !suppressHistoryOnce
		suppressHistoryOnce = false
		DispatchQueue.main.async {
			self.store?.finished(url: webView.url, title: webView.title, in: webView, id: self.tabID, recordHistory: record)
		}
	}
	
	func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
		report(error, in: webView)
	}
	
	func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
		report(error, in: webView)
	}
	
	private func report(_ error: Error, in webView: WKWebView) {
		let nsError = error as NSError
		// -999 (NSURLErrorCancelled) is produced whenever a newer navigation
		// supersedes this one; it is not a user-facing failure.
		guard nsError.code != NSURLErrorCancelled else { return }
		let message = "\(nsError.localizedDescription) (NSURLError \(nsError.code))"
		DispatchQueue.main.async { self.store?.failed(in: webView, id: self.tabID, error: message) }
	}
}

// MARK: - Tab grid

private struct TabGridSwitcherView: View {
	@ObservedObject var store: BrowserStore
	@Environment(\.dismiss) private var dismiss
	private let columns = [GridItem(.adaptive(minimum: 150), spacing: 14)]
	
	var body: some View {
		NavigationStack {
			ScrollView {
				LazyVGrid(columns: columns, spacing: 14) {
					ForEach(store.tabs) { tab in
						TabCard(
							tab: tab,
							image: store.snapshots[tab.id]
						) {
							store.selectTab(id: tab.id)
							dismiss()
						} onClose: {
							store.closeTab(id: tab.id)
						}
					}
				}
				.padding()
			}
			.background(Color(.systemGroupedBackground))
			.navigationTitle(L("Tabs"))
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .navigationBarLeading) {
					Button(L("Done")) { dismiss() }
				}
			}
			.safeAreaInset(edge: .bottom) {
				HStack(spacing: 30) {
					Button {
						store.newTab()
					} label: {
						Label(L("New Tab"), systemImage: "plus")
					}
					Button(L("Done")) { dismiss() }
						.fontWeight(.semibold)
				}
				.padding()
				.frame(maxWidth: .infinity)
				.background(.regularMaterial)
			}
		}
	}
}

private struct TabCard: View {
	let tab: BrowserTab
	let image: UIImage?
	let onSelect: () -> Void
	let onClose: () -> Void
	
	var body: some View {
		VStack(spacing: 0) {
			HStack(spacing: 4) {
				Text(tab.title)
					.font(.caption)
					.lineLimit(1)
				Spacer(minLength: 0)
				Button { onClose() } label: {
					Image(systemName: "xmark")
						.font(.caption2.weight(.bold))
						.frame(width: 28, height: 28)
						.background(Color(.tertiarySystemFill), in: Circle())
						.contentShape(Rectangle())
				}
				.buttonStyle(.plain)
			}
			.padding(.horizontal, 8)
			.padding(.vertical, 4)
			.background(Color(.secondarySystemBackground))

			// Selection is triggered only from the preview area, so the header
			// close button keeps full priority over taps.
			ZStack {
				if let image = image {
					Image(uiImage: image)
						.resizable()
						.scaledToFill()
				} else {
					Image(systemName: "globe")
						.font(.largeTitle)
						.foregroundColor(.secondary)
				}
			}
			.frame(height: 130)
			.clipped()
			.contentShape(Rectangle())
			.onTapGesture(perform: onSelect)

			Text(displayURL)
				.font(.caption2)
				.foregroundColor(.secondary)
				.lineLimit(1)
				.frame(maxWidth: .infinity, alignment: .leading)
				.padding(.horizontal, 8)
				.padding(.vertical, 6)
				.contentShape(Rectangle())
				.onTapGesture(perform: onSelect)
		}
		.background(Color(.systemBackground))
		.clipShape(RoundedRectangle(cornerRadius: 10))
		.shadow(color: .black.opacity(0.12), radius: 4, y: 2)
	}
	
	private var displayURL: String {
		guard let url = URL(string: tab.urlString), let host = url.host else { return tab.urlString }
		return host
	}
}

// MARK: - History

private struct HistoryListView: View {
	@ObservedObject var store: BrowserStore
	@Environment(\.dismiss) private var dismiss
	
	var body: some View {
		NavigationStack {
			List {
				if store.history.isEmpty {
					Text(L("No history yet"))
						.foregroundColor(.secondary)
				} else {
					ForEach(store.history) { item in
						Button {
							store.load(item.urlString)
							dismiss()
						} label: {
							VStack(alignment: .leading, spacing: 2) {
								Text(item.title)
									.font(.headline)
									.lineLimit(1)
								Text(item.urlString)
									.font(.caption)
									.foregroundColor(.secondary)
									.lineLimit(1)
								Text(item.date, style: .date)
									.font(.caption2)
									.foregroundColor(.secondary)
							}
						}
						.swipeActions(edge: .trailing, allowsFullSwipe: true) {
							Button(role: .destructive) {
								store.removeHistory(id: item.id)
							} label: {
								Label(L("Delete"), systemImage: "trash")
							}
						}
					}
				}
			}
			.navigationTitle(L("History"))
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .navigationBarLeading) {
					Button(L("Done")) { dismiss() }
				}
			}
		}
	}
}

// MARK: - Share

private struct ShareSheet: UIViewControllerRepresentable {
	let items: [Any]
	
	func makeUIViewController(context: Context) -> UIActivityViewController {
		UIActivityViewController(activityItems: items, applicationActivities: nil)
	}
	
	func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
