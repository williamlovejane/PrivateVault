//
//  GalleryView+Alerts.swift
//  PrivateVault
//
//  Created by Emilio Peláez on 27/2/21.
//

import Shared
import Persistence
import SwiftUI

extension GalleryView {
	func alert(currentAlert: AlertItem) -> Alert {
		switch currentAlert {
		case .showPermissionAlert:
			return Alert(title: Text(L("Camera Access")),
			             message: Text(L("PrivateVault doesn't have access to use your camera, please update your privacy settings.")),
			             primaryButton: .default(Text(L("Settings"))) {
			             	URL(string: UIApplication.openSettingsURLString).map { UIApplication.shared.open($0) }
			             },
			             secondaryButton: .cancel())
		case let .deleteItemConfirmation(item):
			return Alert(title: Text(L("Delete File")),
			             message: Text(L("Are you sure you want to delete this item? This action can't be undone.")),
			             primaryButton: .destructive(Text(L("Delete"))) { delete(item) },
			             secondaryButton: .cancel())
		case let .deleteItemsConfirmation(items):
			return Alert(title: Text(L("Delete Files")),
			             message: Text(String(format: L("Are you sure you want to delete %lld item? This action can't be undone."), items.count)),
			             primaryButton: .destructive(Text(L("Delete"))) { delete(items) },
			             secondaryButton: .cancel())
		case .emptyClipboard:
			return Alert(title: Text(L("Empty Clipboard")),
			             message: Text(L("There are no items in your clipboard.")),
			             dismissButton: .default(Text(L("Ok"))))
		case let .persistenceError(string):
			return Alert(title: Text(L("Unable to Save Changes")),
			             message: Text(string),
			             dismissButton: .default(Text(L("Ok"))))
		case let .persistenceFatalError(string):
			return Alert(title: Text(L("Fatal Error")),
			             message: Text(L("Unable to load database, the app might function correctly.\n") + string),
			             dismissButton: .default(Text(L("Ok"))))
		case let .importErrors(errors):
			return Alert(title: errors.count == 1 ? Text(L("Error During Import")) : Text(String(format: L("%lld Errors During Import"), errors.count)),
			             message: Text(errors.displayMessage),
			             dismissButton: .default(Text(L("Ok"))))
		case .largeFileWarning:
			return Alert(title: Text(L(PersistenceManager.largeFileWarningTitle)),
			             message: Text(L(PersistenceManager.largeFileWarningMessage)),
			             dismissButton: .default(Text(L("Ok"))))
		case let .deleteFolderConfirmation(folder):
			return Alert(title: Text(L("Delete Folder")),
			             message: Text(L("Are you sure you want to delete this folder? This action can't be undone.")),
			             primaryButton: .destructive(Text(L("Delete"))) { deleteFolder(folder) },
			             secondaryButton: .cancel())
		}
	}
	
	func showLargeFileWarningIfNeeded() {
		guard persistenceController.importedLargeFile, currentAlert == nil, !persistenceController.creatingFiles else { return }
		persistenceController.flushLargeFileWarning()
		currentAlert = .largeFileWarning
	}
}
