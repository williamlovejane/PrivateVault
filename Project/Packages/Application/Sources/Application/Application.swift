//
//  Application.swift
//  Application
//
//  Created by Emilio Peláez on 4/10/26.
//

import LockScreen
import Middleware
import Persistence
import Shared
import SwiftUI
import UIToolKit

public struct Application: View {
	@StateObject private var passcodeManager = PasscodeManager(demo: demoContent)
	@StateObject private var settings = UserSettings(demo: demoContent)
	@StateObject private var diskStore = DiskStore()
	@ObservedObject private var language = LanguageManager.shared
	
	public init() {}
	
	public var body: some View {
		ContentView()
			.id(language.revision)
			.environmentObject(passcodeManager)
			.environmentObject(diskStore)
			.environmentObject(settings)
			.environmentObject(language)
			.environment(\.locale, language.locale)
			.persistence(demoContent ? .screenshots : .main)
			.if(demoOverrideDarkMode) { $0.colorScheme(.dark) }
			.onShakeController()
	}
}
