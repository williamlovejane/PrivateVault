//
//  BrowserView.swift
//  PrivateVault
//

import SwiftUI
import WebKit

public struct BrowserView: View {
	@StateObject private var store = BrowserStore()
	@Environment(\.dismiss) private var dismiss
	@State private var address = ""
	@State private var showTabs = false
	@State private var showHistory = false
	
	public init() {}
	
	public var body: some View {
		NavigationStack {
			VStack(spacing: 0) {
				addressBar
				WebViewHost(webView: store.currentWebView)
			}
			.navigationTitle("Browser")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .navigationBarLeading) {
					Button("Done") { dismiss() }
				}
				ToolbarItemGroup(placement: .navigationBarTrailing) {
					Button {
						store.currentWebView.goBack()
					} label: {
						Image(systemName: "chevron.left")
					}
					.disabled(!store.canGoBack)
					Button {
						store.currentWebView.goForward()
					} label: {
						Image(systemName: "chevron.right")
					}
					.disabled(!store.canGoForward)
					Button {
						store.reloadOrStop()
					} label: {
						Image(systemName: store.isLoading ? "xmark" : "arrow.clockwise")
					}
					Menu {
						Button {
							store.newTab()
						} label: {
							Label("New Tab", systemImage: "plus")
						}
						Button {
							showTabs = true
						} label: {
							Label("Tabs (\(store.tabs.count))", systemImage: "square.on.square")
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
					} label: {
						Image(systemName: "ellipsis.circle")
					}
				}
			}
			.sheet(isPresented: $showTabs) {
				TabListView(store: store)
			}
			.sheet(isPresented: $showHistory) {
				HistoryListView(store: store)
			}
			.onAppear { syncAddress() }
			.onChange(of: store.activeTabID) { _, _ in syncAddress() }
			.onChange(of: store.currentTab.urlString) { _, _ in syncAddress() }
		}
	}
	
	private var addressBar: some View {
		HStack(spacing: 8) {
			Image(systemName: "magnifyingglass")
				.foregroundColor(.secondary)
			TextField("Search or enter URL", text: $address)
				.textInputAutocapitalization(.never)
				.keyboardType(.URL)
				.disableAutocorrection(true)
				.onSubmit { commitAddress() }
			if store.isLoading {
				ProgressView()
					.frame(width: 18, height: 18)
			} else {
				Button { commitAddress() } label: {
					Image(systemName: "arrow.right.circle.fill")
						.foregroundColor(.accentColor)
				}
			}
		}
		.padding(.horizontal, 12)
		.padding(.vertical, 9)
		.background(Color(.secondarySystemBackground))
		.clipShape(RoundedRectangle(cornerRadius: 10))
		.padding(.horizontal)
		.padding(.bottom, 6)
	}
	
	private func commitAddress() {
		store.load(address)
		syncAddress()
	}
	
	private func syncAddress() {
		let value = store.currentTab.urlString
		address = value == "about:blank" ? "" : value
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
	
	final class Coordinator {
		weak var attached: WKWebView?
		
		func attach(_ webView: WKWebView, to host: UIView) {
			guard attached !== webView else { return }
			attached?.removeFromSuperview()
			webView.frame = host.bounds
			webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
			host.addSubview(webView)
			attached = webView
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

// MARK: - Navigation delegate

private final class BrowserWebViewDelegate: NSObject, WKNavigationDelegate {
	weak var store: BrowserStore?
	var tabID = UUID()
	var suppressHistoryOnce = false
	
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

// MARK: - Tab and history lists

private struct TabListView: View {
	@ObservedObject var store: BrowserStore
	@Environment(\.dismiss) private var dismiss
	
	var body: some View {
		NavigationStack {
			List {
				ForEach(store.tabs) { tab in
					Button {
						store.selectTab(id: tab.id)
						dismiss()
					} label: {
						HStack(alignment: .top, spacing: 10) {
							Image(systemName: "doc.text")
								.foregroundColor(.secondary)
							VStack(alignment: .leading, spacing: 2) {
								Text(tab.title)
									.font(.headline)
									.lineLimit(1)
								Text(tab.urlString)
									.font(.caption)
									.foregroundColor(.secondary)
									.lineLimit(1)
							}
						}
					}
					.swipeActions(edge: .trailing, allowsFullSwipe: true) {
						Button(role: .destructive) {
							store.closeTab(id: tab.id)
						} label: {
							Label("Close", systemImage: "trash")
						}
					}
				}
			}
			.navigationTitle("Tabs")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .navigationBarLeading) {
					Button("Done") { dismiss() }
				}
				ToolbarItem(placement: .navigationBarTrailing) {
					Button {
						store.newTab()
					} label: {
						Image(systemName: "plus")
					}
				}
			}
		}
	}
}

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
