//
//  FileTypePickerView.swift
//  PrivateVault
//
//  Created by Daniel Behar on 2/19/21.
//

import Middleware
import Shared
import SharedUI
import SwiftUI

public struct FileTypePickerView: View {
	public enum FileType: CaseIterable, Identifiable {
		case camera
		case album
		case document
		case scan
		case clipboard
		case website
		case folder

		var systemName: String {
			switch self {
			case .camera: return "camera"
			case .album: return "photo.on.rectangle"
			case .document: return "folder"
			case .scan: return "doc.text.viewfinder"
			case .clipboard: return "doc.on.clipboard"
			case .website: return "link"
			case .folder: return "folder.badge.plus"
			}
		}

		var name: String {
			switch self {
			case .camera: return "Camera"
			case .album: return "Album"
			case .document: return "Document"
			case .scan: return "Document Scan"
			case .clipboard: return "Clipboard"
			case .website: return "Website"
			case .folder: return "Folder"
			}
		}

		public var id: Int { FileType.allCases.firstIndex(of: self) ?? 0 }
	}

	public enum ExpandDirection {
		case up
		case down
	}

	@EnvironmentObject var settings: UserSettings
	@State var isExpanded: Bool = demoImport
	let height: CGFloat = 60
	let margin: CGFloat = 5
	/// When the button sits at the top of the screen the options must expand
	/// downward instead of upward.
	let expandDirection: ExpandDirection
	var action: (FileType) -> Void

	public init(isExpanded: Bool = demoImport, expandDirection: ExpandDirection = .up, action: @escaping (FileType) -> Void) {
		self._isExpanded = State(initialValue: isExpanded)
		self.expandDirection = expandDirection
		self.action = action
	}

	public var body: some View {
		if expandDirection == .up {
			standardView
				.tintedGlass(.blue, in: RoundedRectangle(cornerRadius: 30, style: .circular), fallbackShadow: true)
		} else {
			VStack(spacing: 0) {
				addButton
				if isExpanded {
					options
				}
			}
			.tintedGlass(.blue, in: RoundedRectangle(cornerRadius: 30, style: .circular), fallbackShadow: true)
		}
	}

	var standardView: some View {
		VStack {
			if isExpanded {
				options
			}
			addButton
		}
	}

	var options: some View {
		VStack(spacing: margin) {
			ForEach(FileType.allCases) {
				OptionIcon(fileType: $0, height: height - margin * 2, action: pickerButtonAction)
			}
		}
		.padding(.vertical, margin)
		.transition(.scale(scale: .ulpOfOne, anchor: expandDirection == .up ? .bottom : .top))
	}

	var addButton: some View {
		Button(action: addButtonAction) {
			Image(systemName: "plus")
				.font(.system(size: height / 2))
				.frame(width: height, height: height)
				.foregroundColor(.white)
				.rotationEffect(.degrees(isExpanded ? 225 : 0))
		}
	}
	
	func addButtonAction() {
		withAnimation {
			isExpanded.toggle()
		}
		guard settings.sound else { return }
		if isExpanded {
			SoundEffect.openLong.play()
		} else {
			SoundEffect.closeLong.play()
		}
	}
	
	func pickerButtonAction(_ type: FileType) {
		withAnimation {
			isExpanded = false
		}
		action(type)
		guard settings.sound else { return }
		SoundEffect.open.play()
	}
}

extension FileTypePickerView {
	struct OptionIcon: View {
		let fileType: FileType
		let height: CGFloat
		let action: (FileType) -> Void

		var body: some View {
			Button {
				action(fileType)
			} label: {
				if #available(iOS 26.0, *) {
					icon
						.foregroundStyle(Color.primary)
						.glassEffect(.regular.interactive(), in: Circle())
				} else {
					icon
						.background(Circle().fill(Color.white))
						.foregroundColor(.blue)
				}
			}
		}
		
		var icon: some View {
			Image(systemName: fileType.systemName)
				.font(.system(size: height / 2))
				.frame(width: height, height: height)
		}
	}
}

struct FileTypePickerView_Previews: PreviewProvider {
	static var previews: some View {
		FileTypePickerView(isExpanded: true) { _ in }
			.padding()
			.previewLayout(.sizeThatFits)
			.environmentObject(UserSettings())
		FileTypePickerView { _ in }
			.padding()
			.previewLayout(.sizeThatFits)
			.environmentObject(UserSettings())
	}
}
