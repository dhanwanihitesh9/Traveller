import UIKit
import ImageIO

/// Downsampling image cache shared by SwiftUI views and CarPlay list items.
actor ImageLoader {
    static let shared = ImageLoader()
    private let cache = NSCache<NSString, UIImage>()
    private var inFlight: [String: Task<UIImage?, Never>] = [:]

    init() { cache.countLimit = 300 }

    func image(_ url: URL, maxPixel: CGFloat = 1600) async -> UIImage? {
        let key = "\(url.absoluteString)#\(Int(maxPixel))" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        if let running = inFlight[key as String] { return await running.value }
        let task = Task<UIImage?, Never> {
            guard let (data, _) = try? await HTTP.session.data(from: url) else { return nil }
            let options = [kCGImageSourceShouldCache: false] as CFDictionary
            guard let source = CGImageSourceCreateWithData(data as CFData, options) else { return UIImage(data: data) }
            let thumbOptions = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            ] as CFDictionary
            guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions) else { return UIImage(data: data) }
            return UIImage(cgImage: cg)
        }
        inFlight[key as String] = task
        let image = await task.value
        inFlight[key as String] = nil
        if let image { cache.setObject(image, forKey: key) }
        return image
    }
}
