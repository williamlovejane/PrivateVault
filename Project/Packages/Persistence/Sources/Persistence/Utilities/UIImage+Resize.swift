//
//  UIImage+Resize.swift
//  PrivateVault
//
//  Created by Emilio Peláez on 20/2/21.
//

import CGMath
import UIKit

public extension UIImage {
	func resized(toFit size: CGSize) -> UIImage? {
		let newSize = CGSize(aspectRatio: self.size.aspectRatio, maxSize: size)
		UIGraphicsBeginImageContextWithOptions(newSize, false, 0)
		defer {
			UIGraphicsEndImageContext()
		}
		draw(in: CGRect(origin: .zero, size: newSize))
		guard let image = UIGraphicsGetImageFromCurrentImageContext() else {
			assertionFailure("Unable to get image from context")
			return nil
		}
		return image
	}
	
	func square(_ side: CGFloat) -> UIImage? {
		let size = CGSize(side: side)
		UIGraphicsBeginImageContextWithOptions(size, false, 0)
		defer {
			UIGraphicsEndImageContext()
		}
		
		let rect: CGRect
		if self.size.width > self.size.height {
			let scale = self.size.height / side
			let newSize = self.size / scale
			rect = CGRect(origin: CGPoint(x: (side - newSize.width) / 2, y: 0), size: newSize)
		} else {
			let scale = self.size.width / side
			let newSize = self.size / scale
			rect = CGRect(origin: CGPoint(x: 0, y: (side - newSize.height) / 2), size: newSize)
		}
		
		draw(in: rect)
		guard let image = UIGraphicsGetImageFromCurrentImageContext() else {
			assertionFailure("Unable to get image from context")
			return nil
		}
		return image
	}

	/// Square icon data that keeps the alpha channel, so transparent PNG icons
	/// show the view background instead of being flattened onto white/black.
	///
	/// Fetched website icons are frequently either wide banners (`og:image`) or
	/// logos stored with a large transparent margin. Both were rendered much
	/// smaller than a folder icon once fitted into a square cell, so icons are
	/// trimmed and then used to *fill* the square. That way every icon covers
	/// the exact same area in the grid.
	public func squarePNGData(_ side: CGFloat = 200) -> Data? {
		squareIconData(side)?.pngData()
	}
	
	/// Trimmed, square-filled image used as an icon.
	public func squareIconData(_ side: CGFloat = 200) -> UIImage? {
		trimmingTransparentEdges().squareFilling(side)
	}
	
	/// Removes fully transparent outer rows/columns. Images without an alpha
	/// channel (or without margins) are returned unchanged.
	public func trimmingTransparentEdges(alphaThreshold: UInt8 = 12) -> UIImage {
		guard let cgImage = cgImage else { return self }
		let width = cgImage.width
		let height = cgImage.height
		guard width > 2, height > 2 else { return self }
		
		let bytesPerPixel = 4
		let bytesPerRow = width * bytesPerPixel
		var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)
		guard let context = CGContext(data: &pixels,
		                              width: width,
		                              height: height,
		                              bitsPerComponent: 8,
		                              bytesPerRow: bytesPerRow,
		                              space: CGColorSpaceCreateDeviceRGB(),
		                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
			return self
		}
		context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
		
		var minX = width
		var minY = height
		var maxX = -1
		var maxY = -1
		for y in 0 ..< height {
			let row = y * bytesPerRow
			for x in 0 ..< width {
				guard pixels[row + x * bytesPerPixel + 3] > alphaThreshold else { continue }
				if x < minX { minX = x }
				if x > maxX { maxX = x }
				if y < minY { minY = y }
				if y > maxY { maxY = y }
			}
		}
		
		guard maxX >= minX, maxY >= minY else { return self }
		// Nothing to trim.
		guard minX > 0 || minY > 0 || maxX < width - 1 || maxY < height - 1 else { return self }
		
		let rect = CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
		guard let cropped = cgImage.cropping(to: rect) else { return self }
		return UIImage(cgImage: cropped, scale: scale, orientation: imageOrientation)
	}
	
	/// Draws the image so it fills a square canvas completely (aspect fill,
	/// centered), keeping the alpha channel intact.
	public func squareFilling(_ side: CGFloat) -> UIImage? {
		guard size.width > 0, size.height > 0 else { return nil }
		UIGraphicsBeginImageContextWithOptions(CGSize(side: side), false, 0)
		defer { UIGraphicsEndImageContext() }
		let ratio = max(side / size.width, side / size.height)
		let newSize = CGSize(width: size.width * ratio, height: size.height * ratio)
		draw(in: CGRect(x: (side - newSize.width) / 2,
		                y: (side - newSize.height) / 2,
		                width: newSize.width,
		                height: newSize.height))
		return UIGraphicsGetImageFromCurrentImageContext()
	}
}

public extension UIImage {
	
	func fixOrientation() -> UIImage {
		if imageOrientation == .up {
			return self
		}
		
		guard let cgImage = cgImage, let colorSpace = cgImage.colorSpace else {
			return self
		}
		
		// We need to calculate the proper transformation to make the image upright.
		// We do it in 2 steps: Rotate if Left/Right/Down, and then flip if Mirrored.
		var transform = CGAffineTransform.identity
		
		if imageOrientation == .down || imageOrientation == .downMirrored {
			transform = transform.translatedBy(x: size.width, y: size.height)
			transform = transform.rotated(by: CGFloat(Double.pi))
		}
		
		if imageOrientation == .left || imageOrientation == .leftMirrored {
			transform = transform.translatedBy(x: size.width, y: 0)
			transform = transform.rotated(by: CGFloat(Double.pi / 2.0))
		}
		
		if imageOrientation == .right || imageOrientation == .rightMirrored {
			transform = transform.translatedBy(x: 0, y: size.height)
			transform = transform.rotated(by: CGFloat(-Double.pi / 2.0))
		}
		
		if imageOrientation == .upMirrored || imageOrientation == .downMirrored {
			transform = transform.translatedBy(x: size.width, y: 0)
			transform = transform.scaledBy(x: -1, y: 1)
		}
		
		if imageOrientation == .leftMirrored || imageOrientation == .rightMirrored {
			transform = transform.translatedBy(x: size.height, y: 0)
			transform = transform.scaledBy(x: -1, y: 1)
		}
		
		// Now we draw the underlying CGImage into a new context, applying the transform
		// calculated above.
		guard let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height),
		                          bitsPerComponent: cgImage.bitsPerComponent, bytesPerRow: 0,
		                          space: colorSpace,
		                          bitmapInfo: cgImage.bitmapInfo.rawValue)
		else {
			return self
		}
		
		ctx.concatenate(transform)
		
		if [.left, .leftMirrored, .right, .rightMirrored].contains(imageOrientation) {
			ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: size.height, height: size.width))
		} else {
			ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: size.width, height: size.height))
		}
		
		guard let resultImage = ctx.makeImage() else { return self }
		
		return UIImage(cgImage: resultImage)
	}
}
