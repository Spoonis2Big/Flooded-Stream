import ImageIO
import SwiftUI
import UIKit

/// Like AsyncImage, but the picture is shrunk as it is decoded, away from the main thread. Providers send logos and
/// posters thousands of pixels wide; a screenful at full size takes hundreds of MB and makes scrolling stutter.
struct RemoteImage<Content: View, Placeholder: View>: View {
    var url: URL
    /// The longest side kept, in pixels.
    var maxPixels: CGFloat
    private var content: (Image) -> Content
    private var placeholder: () -> Placeholder

    @State private var loaded: Loaded?

    private struct Loaded {
        var url: URL
        var image: UIImage
    }

    init(url: URL, maxPixels: CGFloat, @ViewBuilder content: @escaping (Image) -> Content, @ViewBuilder placeholder: @escaping () -> Placeholder) {
        self.url = url
        self.maxPixels = maxPixels
        self.content = content
        self.placeholder = placeholder
    }

    var body: some View {
        // A picture seen a moment ago shows at once when its row scrolls back.
        let image = loaded?.url == url ? loaded?.image : ImageLoader.cached(url, maxPixels)
        ZStack {
            if let image { content(Image(uiImage: image)) } else { placeholder() }
        }
        .task(id: url) {
            guard loaded?.url != url else { return }
            if let image = await ImageLoader.load(url, maxPixels) {
                withAnimation(.easeOut(duration: 0.2)) { loaded = Loaded(url: url, image: image) }
            }
        }
    }
}

enum ImageLoader {
    /// Emptied by the system when memory runs short.
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 96 << 20
        return cache
    }()

    private static func key(_ url: URL, _ maxPixels: CGFloat) -> NSString { "\(Int(maxPixels)) \(url.absoluteString)" as NSString }

    static func cached(_ url: URL, _ maxPixels: CGFloat) -> UIImage? { cache.object(forKey: key(url, maxPixels)) }

    /// Nil when there is no picture at `url`. The download itself is kept by URLCache.
    static func load(_ url: URL, _ maxPixels: CGFloat) async -> UIImage? {
        if let image = cached(url, maxPixels) { return image }
        guard let (data, _) = try? await URLSession.shared.data(from: url), !Task.isCancelled,
              let image = shrink(data, maxPixels) else { return nil }
        let bytes = (image.cgImage?.bytesPerRow ?? 0) * (image.cgImage?.height ?? 0)
        cache.setObject(image, forKey: key(url, maxPixels), cost: bytes)
        return image
    }

    private static func shrink(_ data: Data, _ maxPixels: CGFloat) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
    }
}
