import AppKit

/// What one note may show in images. More would take too long to read, and fill the memory.
@MainActor
struct ImageBudget {
    static let mostImages = 100
    static let mostPixels: CGFloat = 100_000_000
    /// Of an image that comes after those that use half of the pixels. All the images that are allowed fit in the other half.
    private static let fewPixels = mostPixels / 2 / CGFloat(mostImages)

    private var images = mostImages
    private var pixels = mostPixels
    /// Used higher up in the note. The first images are the sharp ones, also when only one line is styled again.
    private var pixelsBefore: CGFloat = 0

    /// What is left beside the images that the text already shows, for images from a position on.
    init(in storage: NSTextStorage, from position: Int) {
        storage.enumerateAttribute(.noteImage, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard let image = (value as? InlineImage)?.image else { return }
            images -= 1
            pixels -= Self.pixels(of: image)
            if range.location < position { pixelsBefore += Self.pixels(of: image) }
        }
    }

    /// If the images that may still come fit beside one of this size.
    private func canBeSharp(_ size: CGFloat) -> Bool {
        size <= Self.fewPixels || pixelsBefore + size <= Self.mostPixels / 2 && pixels - size >= CGFloat(images) * Self.fewPixels
    }

    /// nil if it cannot be shown, or if there are too many. Also an image that is not there takes time to look for.
    /// `load` is told which sizes may be sharp, and gives a less sharp image for the others.
    mutating func next(_ load: ((CGFloat) -> Bool) -> NSImage?) -> NSImage? {
        guard images > 0 else { return nil }
        images -= 1
        guard let image = load(canBeSharp), Self.pixels(of: image) <= pixels else { return nil }
        pixels -= Self.pixels(of: image)
        pixelsBefore += Self.pixels(of: image)
        return image
    }

    /// As large on the note, but with fewer pixels.
    static func lessSharp(_ image: NSImage) -> NSImage? {
        let scale = (fewPixels / pixels(of: image)).squareRoot(), size = image.size
        let width = max(1, Int(size.width * scale)), height = max(1, Int(size.height * scale))
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
            let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: width, height: height))
        NSGraphicsContext.restoreGraphicsState()
        bitmap.size = size
        let smaller = NSImage(size: size)
        smaller.addRepresentation(bitmap)
        return smaller
    }

    static func pixels(of image: NSImage) -> CGFloat {
        guard let bitmap = image.representations.first, bitmap.pixelsWide > 0 else { return image.size.width * image.size.height }
        return CGFloat(bitmap.pixelsWide) * CGFloat(bitmap.pixelsHigh)
    }
}
