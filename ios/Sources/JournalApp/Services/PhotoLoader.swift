import ImageIO
import UIKit

/// Reads photos at the size they are shown in. A photo in full size takes about fifty megabytes of memory.
enum PhotoLoader {
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 60_000_000
        return cache
    }()

    private static func key(_ url: URL, _ maxPixels: Int) -> NSString { "\(url.lastPathComponent)|\(maxPixels)" as NSString }

    static func cached(_ url: URL, maxPixels: Int) -> UIImage? { cache.object(forKey: key(url, maxPixels)) }

    static func load(_ url: URL, maxPixels: Int) async -> UIImage? {
        if let known = cached(url, maxPixels: maxPixels) { return known }
        return await Task.detached(priority: .userInitiated) {
            guard let image = read(url, maxPixels: maxPixels) else { return nil }
            cache.setObject(image, forKey: key(url, maxPixels), cost: Int(image.size.width * image.size.height) * 4)
            return image
        }.value
    }

    static func read(_ url: URL, maxPixels: Int) -> UIImage? {
        CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { read($0, maxPixels: maxPixels) }
    }

    /// The photo as it is kept in the journal: not too large, upright, and without the place it was taken at.
    static func compress(_ data: Data, maxPixels: Int = 1600) async -> Data? {
        await Task.detached(priority: .userInitiated) {
            CGImageSourceCreateWithData(data as CFData, nil).flatMap { read($0, maxPixels: maxPixels) }?.jpegData(compressionQuality: 0.8)
        }.value
    }

    private static func read(_ source: CGImageSource, maxPixels: Int) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
    }
}
