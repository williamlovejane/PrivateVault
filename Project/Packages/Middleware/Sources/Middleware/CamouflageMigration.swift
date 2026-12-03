//
//  CamouflageMigration.swift
//  Middleware
//
//  Turns website entries that already existed when the preset picture and
//  tap region were chosen into disguised photos.
//
//  The camouflage is applied when an entry is added, so sites saved before
//  the setup was finished kept their address and title in the gallery — the
//  one place the setup itself would leave a trace. This pass closes that gap.
//

import CoreData
import Foundation
import Persistence

public extension PersistenceManager {
	/// Rewrites existing matching site entries exactly the way `AddURLView`
	/// does for new ones: photo-style name, the preset picture as thumbnail,
	/// `isCamouflaged` set, and the real address kept untouched in `remoteUrl`.
	///
	/// Safe to call repeatedly: entries already converted are skipped, so a
	/// launch, a settings change and a manual call can all run it. Doing
	/// nothing (setup incomplete or store still loading) simply returns 0.
	///
	/// - Returns: the number of entries converted.
	@discardableResult
	func applyCamouflageToExistingWebsites() -> Int {
		let config = CamouflageConfig.shared
		guard config.isReady else { return 0 }
		let request = StoredItem.fetchRequest()
		request.predicate = NSPredicate(format: "dataTypeValue == %d", StoredItem.DataType.url.rawValue)
		guard let sites = try? context.fetch(request) else { return 0 }

		let thumbnail = config.thumbnailData
		var converted: [StoredItem] = []
		for item in sites {
			guard !item.isCamouflaged, let url = item.remoteUrl,
			      CamouflageConfig.matches(url) else { continue }
			item.isCamouflaged = true
			item.name = CamouflageConfig.decoyName()
			if let thumbnail {
				item.previewData = thumbnail
				// List mode prints a size under every file name; a photo with
				// a blank line there would be the one row that looks odd.
				item.size = Int64(thumbnail.count)
			}
			converted.append(item)
		}
		guard !converted.isEmpty else { return 0 }
		save()
		// Thumbnails of the old icons are cached by id, so they have to be
		// dropped or the gallery would keep painting the website icon.
		for item in converted {
			PreviewCache.shared.invalidate(item: item)
		}
		return converted.count
	}

	/// Repaints the entries that are already disguised with the current
	/// preset picture, and makes sure they hold no contents.
	///
	/// Each entry carries its own small copy of the picture, so replacing the
	/// preset later would otherwise leave the gallery showing the old one
	/// while the entry itself opens the new one.
	///
	/// A disguised entry is deliberately not a real file: with no contents it
	/// stays out of the swipe-through viewer (where the picture would open as
	/// a plain photo, with no way to reach the site behind it) and out of the
	/// duplicate scan, which would otherwise treat all of them as copies of
	/// each other. A build that briefly stored the picture here is cleaned up
	/// by this pass.
	///
	/// - Returns: the number of entries updated.
	@discardableResult
	func refreshCamouflageThumbnails() -> Int {
		guard let thumbnail = CamouflageConfig.shared.thumbnailData else { return 0 }
		let request = StoredItem.fetchRequest()
		request.predicate = NSPredicate(format: "dataTypeValue == %d", StoredItem.DataType.url.rawValue)
		guard let sites = try? context.fetch(request) else { return 0 }
		let targets = sites.filter(\.isCamouflaged)
		guard !targets.isEmpty else { return 0 }
		var updated = 0
		for item in targets {
			guard item.previewData != thumbnail || item.data != nil
				|| item.fileExtension != nil || item.contentHash != nil else { continue }
			item.previewData = thumbnail
			item.size = Int64(thumbnail.count)
			item.data = nil
			item.fileExtension = nil
			item.contentHash = nil
			PreviewCache.shared.invalidate(item: item)
			updated += 1
		}
		guard updated > 0 else { return 0 }
		save()
		return updated
	}
}
