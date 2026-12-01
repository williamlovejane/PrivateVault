//
//  BrowserView.swift
//  PrivateVault
//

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
				WebViewHost(webView: store.currentWebView)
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
					Label("New Tab", systemImage: "plus")
				}
				Button {
					showShare = true
				} label: {
					Label("Share", systemImage: "square.and.arrow.up")
				}
				Button {
					showHistory = true
				} label: {
					Label("History", systemImage: "clock.arrow.circlepath")
				}
				if !store.history.isEmpty {
					Button(role: .destructive) {
						store.clearHistory()
					} label: {
						Label("Clear History", systemImage: "trash")
					}
				}
				Divider()
				Button {
					onExit()
				} label: {
					Label("Back to Vault", systemImage: "folder.fill")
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
				Button("Cancel") { cancel() }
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
						Label("Search \"\(text)\"", systemImage: "magnifyingglass")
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

// MARK: - Web view hosting

private struct WebViewHost: UIViewRepresentable {
	let webView: WKWebView
	
	func makeCoordinator() -> Coordinator { Coordinator() }
	
	func makeUIView(context: Context) -> UIView {
		let host = UIView()
		host.backgroundColor = .systemBackground
		context.coordinator.attach(webView, to: host)
		return host
	}
	
	func updateUIView(_ uiView: UIView, context: Context) {
		context.coordinator.attach(webView, to: uiView)
	}
	
	final class Coordinator: NSObject {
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
	@Published var canGoBack = false
	@Published var canGoForward = false
	
	private static let storageKey = "privateVault.browser.state.v1"
	private let defaults = UserDefaults.standard
	private var webViews: [UUID: WKWebView] = [:]
	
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
		if let existing = webViews[id] { return existing }
		
		let tab = tabs.first(where: { $0.id == id }) ?? currentTab
		let configuration = WKWebViewConfiguration()
		configuration.websiteDataStore = .default()
		configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
		
		let webView = WKWebView(frame: .zero, configuration: configuration)
		webView.allowsBackForwardNavigationGestures = true
		webView.allowsLinkPreview = true
		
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
		return webView
	}
	
	func load(_ input: String) {
		let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmed.isEmpty else { return }
		
		let url = Self.url(from: trimmed)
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

	/// Opens a URL from outside the browser. Prefers switching to a tab that
	/// already shows this site; otherwise reuses the current blank tab, and
	/// only opens a new tab as a last resort.
	func openURL(_ url: URL) {
		guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return }
		if let existing = tabs.first(where: { Self.normalizedURLString($0.urlString) == Self.normalizedURLString(url.absoluteString) }) {
			selectTab(id: existing.id)
			return
		}
		if currentTab.urlString == "about:blank" {
			load(url.absoluteString)
		} else {
			openInNewTab(url)
		}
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
		canGoBack = webView.canGoBack
		canGoForward = webView.canGoForward
	}
	
	func committed(url: URL?, title: String?, in webView: WKWebView, id: UUID) {
		updateTab(id: id, url: url, title: title, webView: webView, recordHistory: false)
	}
	
	func finished(url: URL?, title: String?, in webView: WKWebView, id: UUID, recordHistory: Bool) {
		updateTab(id: id, url: url, title: title, webView: webView, recordHistory: recordHistory)
	}
	
	func failed(in webView: WKWebView, id: UUID) {
		guard id == activeTabID else { return }
		isLoading = webView.isLoading
		canGoBack = webView.canGoBack
		canGoForward = webView.canGoForward
	}
	
	private func updateTab(id: UUID, url: URL?, title: String?, webView: WKWebView, recordHistory: Bool) {
		guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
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
	
	private static func url(from input: String) -> URL {
		if input == "about:blank" {
			return URL(string: input) ?? URL(string: "https://duckduckgo.com")!
		}
		if let url = URL(string: input), url.scheme != nil {
			return url
		}
		if input.contains(".") && !input.contains(" ") {
			return URL(string: "https://" + input) ?? searchURL(input)
		}
		return searchURL(input)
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
			_ = handleNewWindow(url)
		}
		return nil
	}
	
	@discardableResult
	private func handleNewWindow(_ url: URL) -> Bool {
		guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return false }
		let now = Date().timeIntervalSinceReferenceDate
		if lastHandledURL == url.absoluteString && now - lastHandledAt < 1.5 { return false }
		lastHandledURL = url.absoluteString
		lastHandledAt = now
		DispatchQueue.main.async { self.store?.openInNewTab(url) }
		return true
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
		DispatchQueue.main.async { self.store?.failed(in: webView, id: self.tabID) }
	}
	
	func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
		DispatchQueue.main.async { self.store?.failed(in: webView, id: self.tabID) }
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
			.navigationTitle("Tabs")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .navigationBarLeading) {
					Button("Done") { dismiss() }
				}
			}
			.safeAreaInset(edge: .bottom) {
				HStack(spacing: 30) {
					Button {
						store.newTab()
					} label: {
						Label("New Tab", systemImage: "plus")
					}
					Button("Done") { dismiss() }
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
					Text("No history yet")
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
								Label("Delete", systemImage: "trash")
							}
						}
					}
				}
			}
			.navigationTitle("History")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .navigationBarLeading) {
					Button("Done") { dismiss() }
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
