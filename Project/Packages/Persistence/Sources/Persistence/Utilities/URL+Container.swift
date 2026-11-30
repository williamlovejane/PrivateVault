//
//  URL+Container.swift
//  PrivateVault
//
//  Created by Emilio Peláez on 15/3/21.
//

import Foundation

public extension URL {
	static var container: URL {
		if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.emiliopelaez.Private-Vault") {
			return url
		}
		// Local/sideloaded builds have no App Group entitlement. Fall back to the
		// app's own Documents directory instead of crashing at launch.
		let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
		try? FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
		return documents
	}
}
