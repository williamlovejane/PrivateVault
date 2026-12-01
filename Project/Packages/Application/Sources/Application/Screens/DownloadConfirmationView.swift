//
//  DownloadConfirmationView.swift
//  PrivateVault
//
//  Centered confirmation shown when a web page requests a download. Hosted in
//  its own window so it also covers the chrome-less site page, which is
//  presented as a fullScreenCover.
//

import CoreData
import FolderEditor
import Persistence
import Shared
import SwiftUI
import UIKit

@MainActor
public final class DownloadConfirmationPresenter {
	public static let shared = DownloadConfirmationPresenter()

	private var hostingController: UIHostingController<AnyView>?
	private var alertController: UIAlertController?
	private var window: UIWindow?

	public func show(context: NSManagedObjectContext) {
		guard hostingController == nil,
		      window == nil,
		      DownloadManager.shared.pendingRequest != nil else { return }
		let view = AnyView(DownloadConfirmationView()
			.environment(\.managedObjectContext, context))
		let hosting = UIHostingController(rootView: view)
		hosting.view.backgroundColor = .clear
		hosting.modalPresentationStyle = .overFullScreen
		hosting.modalTransitionStyle = .crossDissolve

		// Present from the topmost controller so the dialog covers the
		// chrome-less site page (itself a fullScreenCover) reliably.
		if let presenter = Self.topViewController() {
			presenter.present(hosting, animated: true)
			if hosting.presentingViewController != nil {
				hostingController = hosting
			} else {
				// Defensive fallback: use a UIKit alert, which is guaranteed to
				// appear above a fullScreenCover. Folder selection is skipped
				// in this path, so the task uses the current default folder.
				let request = DownloadManager.shared.pendingRequest
				let alert = UIAlertController(title: L("Download File"),
				                              message: request?.fileName ?? request?.url.lastPathComponent,
				                              preferredStyle: .alert)
				alert.addAction(UIAlertAction(title: L("Cancel"), style: .cancel) { _ in
					DownloadManager.shared.cancelPending()
				})
				alert.addAction(UIAlertAction(title: L("Download"), style: .default) { _ in
					DownloadManager.shared.confirmPending()
				})
				presenter.present(alert, animated: true)
				alertController = alert
			}
			return
		}

		// Last-resort path when no key window can be found.
		let scene = UIApplication.shared.connectedScenes
			.compactMap { $0 as? UIWindowScene }
			.first { $0.activationState == .foregroundActive }
			?? UIApplication.shared.connectedScenes
			.compactMap { $0 as? UIWindowScene }
			.first
		let fallbackWindow: UIWindow
		if let scene {
			fallbackWindow = UIWindow(windowScene: scene)
		} else {
			fallbackWindow = UIWindow(frame: UIScreen.main.bounds)
		}
		fallbackWindow.windowLevel = .alert
		fallbackWindow.backgroundColor = .clear
		fallbackWindow.rootViewController = hosting
		fallbackWindow.makeKeyAndVisible()
		window = fallbackWindow
	}

	public func showDuplicate() {
		guard hostingController == nil, alertController == nil, window == nil,
		      let presenter = Self.topViewController() else { return }
		let alert = UIAlertController(title: L("Download"),
		                              message: L("This download is already in the queue."),
		                              preferredStyle: .alert)
		alert.addAction(UIAlertAction(title: L("OK"), style: .default))
		presenter.present(alert, animated: true)
		alertController = alert
	}

	public func dismiss() {
		if let hostingController {
			hostingController.dismiss(animated: false)
			self.hostingController = nil
		}
		if let alertController {
			alertController.dismiss(animated: false)
			self.alertController = nil
		}
		window?.isHidden = true
		window = nil
	}

	private static func topViewController() -> UIViewController? {
		let scene = UIApplication.shared.connectedScenes
			.compactMap { $0 as? UIWindowScene }
			.first { $0.activationState == .foregroundActive }
			?? UIApplication.shared.connectedScenes
			.compactMap { $0 as? UIWindowScene }
			.first
		guard let scene else { return nil }
		let window = scene.windows.first { $0.isKeyWindow } ?? scene.windows.first
		var controller = window?.rootViewController
		while let presented = controller?.presentedViewController {
			controller = presented
		}
		return controller
	}
}

public struct DownloadConfirmationView: View {
	@ObservedObject private var downloads = DownloadManager.shared
	@Environment(\.managedObjectContext) private var context
	@State private var showFolderList = false

	@FetchRequest(
		sortDescriptors: [NSSortDescriptor(keyPath: \Folder.name, ascending: true)],
		predicate: NSPredicate(format: "parent == nil"),
		animation: .default
	) private var folders: FetchedResults<Folder>

	public init() {}

	public var body: some View {
		GeometryReader { geometry in
			ZStack {
				Color.black.opacity(0.45)
					.ignoresSafeArea()
					.onTapGesture { cancel() }

				VStack(spacing: 16) {
					Image(systemName: "arrow.down.circle")
						.font(.system(size: 34, weight: .semibold))
						.foregroundColor(.accentColor)

					Text(L("Download File"))
						.font(.headline)

					if let request = downloads.pendingRequest {
						Text(request.fileName ?? request.url.lastPathComponent)
							.font(.subheadline)
							.foregroundColor(.secondary)
							.lineLimit(2)
							.multilineTextAlignment(.center)

						Button {
							withAnimation { showFolderList.toggle() }
						} label: {
							HStack {
								Label(destinationName(request.folderIdentifier), systemImage: "folder")
								Spacer()
								Image(systemName: "chevron.up.chevron.down")
									.font(.footnote)
									.foregroundColor(.secondary)
							}
							.padding(12)
							.background(Color(.secondarySystemBackground))
							.cornerRadius(10)
						}
						.buttonStyle(.plain)

						if showFolderList {
							ScrollView {
								LazyVStack(alignment: .leading, spacing: 4) {
									folderRow(name: L("Vault Root"), identifier: nil)
									ForEach(Array(folders), id: \.identifier) { folder in
										folderTree(folder, indent: 1)
									}
								}
							}
							.frame(maxHeight: 220)
						}

						HStack(spacing: 16) {
							Button(role: .cancel) { cancel() } label: {
								Text(L("Cancel")).frame(maxWidth: .infinity)
							}
							.buttonStyle(.bordered)

							Button { confirm() } label: {
								Text(L("Download")).frame(maxWidth: .infinity)
							}
							.buttonStyle(.borderedProminent)
						}
					}
				}
				.padding(20)
				.frame(maxWidth: min(420, geometry.size.width * 0.9))
				.background(Color(.systemBackground))
				.cornerRadius(18)
				.shadow(radius: 20)
				// Keep clear safe margins on every side; never stick to edges.
				.padding(.horizontal, geometry.size.width * 0.05)
				.padding(.vertical, geometry.size.height * 0.08)
			}
			.frame(width: geometry.size.width, height: geometry.size.height)
		}
		.background(Color.clear)
	}

	private func folderTree(_ folder: Folder, indent: Int) -> AnyView {
		AnyView(
			VStack(alignment: .leading, spacing: 4) {
				folderRow(name: folder.name ?? L("Untitled Folder"),
				          identifier: folder.identifier,
				          indent: indent)
				ForEach(Array(folder.children ?? []), id: \.identifier) { child in
					folderTree(child, indent: indent + 1)
				}
			}
		)
	}

	private func folderRow(name: String, identifier: String?, indent: Int = 0) -> some View {
		Button {
			downloads.setPendingFolder(identifier)
			withAnimation { showFolderList = false }
		} label: {
			HStack {
				Image(systemName: "folder")
				Text(name)
					.lineLimit(1)
				Spacer()
				if downloads.pendingRequest?.folderIdentifier == identifier {
					Image(systemName: "checkmark")
						.foregroundColor(.accentColor)
				}
			}
			.padding(.vertical, 8)
			.padding(.leading, CGFloat(indent) * 16)
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
	}

	private func destinationName(_ identifier: String?) -> String {
		guard let identifier else { return L("Vault Root") }
		let request = NSFetchRequest<Folder>(entityName: "Folder")
		let folders = (try? context.fetch(request)) ?? []
		return folders.first { $0.identifier == identifier }?.name ?? L("Vault Root")
	}

	private func confirm() {
		downloads.confirmPending()
		DownloadConfirmationPresenter.shared.dismiss()
	}

	private func cancel() {
		downloads.cancelPending()
		DownloadConfirmationPresenter.shared.dismiss()
	}
}
