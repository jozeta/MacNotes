import AppKit

/// What one note may show in images. More would take too long to read, and fill the memory.
struct ImageBudget {
    static let mostImages = 100
    static let mostPixels: CGFloat = 100_000_000

    private var images = mostImages
    private var pixels = mostPixels

    /// What is left beside the images that the text already shows.
    init(in storage: NSTextStorage) {
        storage.enumerateAttribute(.noteImage, in: NSRange(location: 0, length: storage.length)) { value, _, _ in
            guard let image = (value as? InlineImage)?.image else { return }
            images -= 1
            pixels -= Self.pixels(of: image)
        }
    }

    /// nil if it cannot be shown, or if there are too many. Also an image that is not there takes time to look for.
    mutating func next(_ load: () -> NSImage?) -> NSImage? {
        guard images > 0, pixels > 0 else { return nil }
        images -= 1
        guard let image = load(), Self.pixels(of: image) <= pixels else { return nil }
        pixels -= Self.pixels(of: image)
        return image
    }

    private static func pixels(of image: NSImage) -> CGFloat { image.size.width * image.size.height }
}
