import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Finds and decodes pictures, whether from the server or imported. Imported ones have ids starting with "my-".
nonisolated enum PictureFiles {
    static let maxPixels = 3000

    static var importedFolder: URL { URL.applicationSupportDirectory.appending(path: "Pictures", directoryHint: .isDirectory) }

    static func isImported(_ id: String) -> Bool { id.hasPrefix("my-") }

    static func url(for id: String) -> URL? {
        if isImported(id) { return importedFolder.appending(path: "\(id).heic") }
        return Catalog.shared.picture(id).map { LibraryFiles.standard.url(.pictures, $0) }
    }

    private static let decoder = DispatchQueue(label: "pictures", qos: .userInitiated)

    /// Runs `work`, which decodes pictures, one after the other on a thread of its own. The system's HEIC decoder may wait
    /// for the few threads that Swift's tasks share, so when tasks decode on all of them, everything stands still for good.
    static func decoding<Result: Sendable>(_ work: @escaping @Sendable () -> Result) async -> Result {
        await withCheckedContinuation { done in decoder.async { done.resume(returning: work()) } }
    }

    /// Decodes at a reduced size without loading the full picture first. Applies the camera orientation.
    static func decode(_ source: CGImageSource, maxPixels: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ] as CFDictionary).flatMap(plain)
    }

    /// The same picture as plain pixels. Otherwise it may still be undecoded, and would be decoded by whoever draws it first.
    private static func plain(_ image: CGImage) -> CGImage? {
        let own = image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil }
        guard let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: own ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        context.setBlendMode(.copy)
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context.makeImage()
    }

    static func load(_ id: String, maxPixels: Int = maxPixels) -> CGImage? {
        guard let url = url(for: id), let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return decode(source, maxPixels: maxPixels)
    }

    /// For lists. Uses the small file of a picture from the server where that is enough, or all there is.
    static func loadSmall(_ id: String, maxPixels: Int) -> CGImage? {
        guard let picture = Catalog.shared.picture(id) else { return load(id, maxPixels: maxPixels) }
        let small = LibraryFiles.standard.url(.thumbs, picture), large = LibraryFiles.standard.url(.pictures, picture)
        for url in maxPixels > 700 ? [large, small] : [small, large] {
            if let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = decode(source, maxPixels: maxPixels) { return image }
        }
        return nil
    }

    static func decode(data: Data, maxPixels: Int = maxPixels) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return decode(source, maxPixels: maxPixels)
    }

    /// Stores an imported picture without any of its original metadata, such as location.
    static func saveImported(_ image: CGImage, id: String) throws {
        try FileManager.default.createDirectory(at: importedFolder, withIntermediateDirectories: true)
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.heic.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        try (data as Data).write(to: importedFolder.appending(path: "\(id).heic"), options: .atomic)
    }

    static func deleteImported(_ id: String) {
        guard isImported(id), let url = url(for: id) else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

/// Small versions for lists, decoded off the main thread and kept in memory while there is room.
@MainActor
final class Thumbnails {
    static let shared = Thumbnails()
    private let cache = NSCache<NSString, CGImage>()

    /// Like `image`, but for lists: may be a smaller version, and one missing on the device is fetched.
    func small(_ id: String, pixels: Int) async -> CGImage? {
        if let hit = cachedSmall(id, pixels: pixels) { return hit }
        let load = { await PictureFiles.decoding { PictureFiles.loadSmall(id, maxPixels: pixels) } }
        var image = await load()
        if image == nil {
            // Only what stays in view is fetched, so that scrolling past thousands fetches few.
            try? await Task.sleep(for: .milliseconds(200))
            if !Task.isCancelled, await PictureLibrary.shared.ensure(id, .thumbs) { image = await load() }
        }
        // Something smaller than wished is not remembered, since the large version may arrive.
        if let image, max(image.width, image.height) * 5 >= min(pixels, 700) * 4, pixels <= 700 || image.width > 700 {
            cache.setObject(image, forKey: "small \(id)@\(pixels)" as NSString)
        }
        return image
    }

    func cachedSmall(_ id: String, pixels: Int) -> CGImage? { cache.object(forKey: "small \(id)@\(pixels)" as NSString) }

    func cached(_ id: String, pixels: Int) -> CGImage? { cache.object(forKey: "\(id)@\(pixels)" as NSString) }

    func image(_ id: String, pixels: Int) async -> CGImage? {
        if let hit = cached(id, pixels: pixels) { return hit }
        let image = await PictureFiles.decoding { PictureFiles.load(id, maxPixels: pixels) }
        if let image { cache.setObject(image, forKey: "\(id)@\(pixels)" as NSString) }
        return image
    }

    func forget(_ id: String) { cache.removeAllObjects() }
}
