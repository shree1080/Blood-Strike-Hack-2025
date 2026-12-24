import AppKit
import CoreGraphics
import Foundation

public enum ScreenshotPNG {
    public static let mimeType = "image/png"
    private static let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]

    public static func isPNG(_ data: Data) -> Bool {
        data.count >= signature.count && data.starts(with: signature)
    }

    public static func encode(_ image: CGImage, maxWidth: CGFloat = 1280) throws -> Data {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        let scale = width > maxWidth ? maxWidth / width : 1
        let target = CGSize(width: max(1, width * scale), height: max(1, height * scale))

        let rendered: CGImage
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
            rendered = scaled
        } else {
            rendered = image
        }

        let rep = NSBitmapImageRep(cgImage: rendered)
        guard let data = rep.representation(using: .png, properties: [:]), isPNG(data) else {
            throw GlideError.permission("Could not encode the screenshot as PNG.")
        }
        return data
    }
}
