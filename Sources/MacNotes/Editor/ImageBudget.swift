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
    func canBeSharp(_ size: CGFloat) -> Bool {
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

    /// Keeps a place for an image that is loaded later. Whether there was one.
    mutating func keepPlace() -> Bool {
        guard images > 0 else { return false }
        images -= 1
        return true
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

/// One for each place, like `InlineImage`.
final class WaitingImage: NSObject {
    let path: String

    init(path: String) { self.path = path }
}

// MARK: Images that take long

extension NoteTextView {
    func addImage(_ path: String, _ range: NSRange, to storage: NSTextStorage, _ budget: inout ImageBudget) {
        if imagesMustWait(path, budget.canBeSharp) {
            if budget.keepPlace() { storage.addAttribute(.waitingImage, value: WaitingImage(path: path), range: range) }
        } else if let image = budget.next({ loadImage(path, $0) }) {
            storage.addAttribute(.noteImage, value: InlineImage(image: image, label: "Image"), range: range)
            return
        }
        storage.addAttribute(.foregroundColor, value: paper.fadedTextColor(0.5), range: range)
    }

    private var firstWaitingImage: (image: WaitingImage, range: NSRange)? {
        guard let storage = textStorage else { return nil }
        var result: (WaitingImage, NSRange)?
        storage.enumerateAttribute(.waitingImage, in: NSRange(location: 0, length: storage.length)) { value, range, stop in
            guard let image = value as? WaitingImage else { return }
            result = (image, range)
            stop.pointee = true
        }
        return result
    }

    var hasWaitingImages: Bool { firstWaitingImage != nil }

    /// From the top, as many as there is time for now. The rest of the text is not touched.
    func loadWaitingImages() {
        while let (waiting, range) = firstWaitingImage, let storage = textStorage {
            var budget = ImageBudget(in: storage, from: range.location)
            guard !imagesMustWait(waiting.path, budget.canBeSharp) else { break }
            storage.beginEditing()
            storage.removeAttribute(.waitingImage, range: range)
            addImage(waiting.path, range, to: storage, &budget)
            storage.endEditing()
        }
        needsDisplay = true
    }
}
