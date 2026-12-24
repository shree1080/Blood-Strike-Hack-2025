import AppKit
import CoreGraphics
import Foundation
import GlideCore
import ScreenCaptureKit

struct CapturedScreen: Sendable {
    var jpeg: Data
    var quartzBounds: CGRect
    var pixelSize: CGSize
}

enum ScreenCapture {
    static func captureMainDisplay(excludingBundleID: String?) async throws -> CapturedScreen {
        guard CGPreflightScreenCaptureAccess() else {
            throw GlideError.permission("Screen Recording permission is required so Geleya can see the screen.")
        }

        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) ?? content.displays.first else {
            throw GlideError.permission("No display is available to capture.")
        }

        let excluded = content.windows.filter { window in
            guard let excludingBundleID else { return false }
            return window.owningApplication?.bundleIdentifier == excludingBundleID
        }
        let filter = SCContentFilter(display: display, excludingWindows: excluded)
        let configuration = SCStreamConfiguration()
        let bounds = CGDisplayBounds(display.displayID)
        let scale = NSScreen.screens.first(where: { screen in
            (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == display.displayID
        })?.backingScaleFactor ?? 2
        configuration.width = max(2, Int(bounds.width * scale))
        configuration.height = max(2, Int(bounds.height * scale))
        configuration.showsCursor = true
        configuration.captureResolution = .best

        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        let jpeg = try jpegData(from: image, maxWidth: 1440)
        return CapturedScreen(
            jpeg: jpeg,
            quartzBounds: bounds,
            pixelSize: CGSize(width: image.width, height: image.height)
        )
    }

    private static func jpegData(from image: CGImage, maxWidth: CGFloat) throws -> Data {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        let scale = width > maxWidth ? maxWidth / width : 1
        let target = CGSize(width: max(1, width * scale), height: max(1, height * scale))

        let rep: NSBitmapImageRep
        if scale < 1 {
            guard let context = CGContext(
                data: nil,
                width: Int(target.width),
                height: Int(target.height),
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                throw GlideError.permission("Could not prepare the screenshot.")
            }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(origin: .zero, size: target))
            guard let scaled = context.makeImage() else {
                throw GlideError.permission("Could not scale the screenshot.")
            }
            rep = NSBitmapImageRep(cgImage: scaled)
        } else {
            rep = NSBitmapImageRep(cgImage: image)
        }

        guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.62]) else {
            throw GlideError.permission("Could not encode the screenshot.")
        }
        return data
    }
}
