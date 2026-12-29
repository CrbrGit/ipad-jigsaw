import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Finds and decodes pictures, whether bundled or imported. Imported ones have ids starting with "my-".
nonisolated enum PictureFiles {
    static let maxPixels = 3000

    static var importedFolder: URL { URL.applicationSupportDirectory.appending(path: "Pictures", directoryHint: .isDirectory) }

    static func isImported(_ id: String) -> Bool { id.hasPrefix("my-") }

    static func url(for id: String) -> URL? {
        if isImported(id) { return importedFolder.appending(path: "\(id).heic") }
        guard let file = Catalog.shared.picture(id)?.file else { return nil }
        return Bundle.main.resourceURL?.appending(path: "pictures/\(file)")
    }

    /// Decodes at a reduced size without loading the full picture first. Applies the camera orientation.
    static func decode(_ source: CGImageSource, maxPixels: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ] as CFDictionary)
    }

    static func load(_ id: String, maxPixels: Int = maxPixels) -> CGImage? {
        guard let url = url(for: id), let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return decode(source, maxPixels: maxPixels)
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

    func cached(_ id: String, pixels: Int) -> CGImage? { cache.object(forKey: "\(id)@\(pixels)" as NSString) }

    func image(_ id: String, pixels: Int) async -> CGImage? {
        if let hit = cached(id, pixels: pixels) { return hit }
        let image = await Task.detached(priority: .userInitiated) { PictureFiles.load(id, maxPixels: pixels) }.value
        if let image { cache.setObject(image, forKey: "\(id)@\(pixels)" as NSString) }
        return image
    }

    func forget(_ id: String) { cache.removeAllObjects() }
}
