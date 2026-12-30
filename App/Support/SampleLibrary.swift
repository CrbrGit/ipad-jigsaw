#if DEBUG
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A few drawn pictures for the automated tests, which never talk to the real server. Not part of a release.
nonisolated enum SampleLibrary {
    static func make(in files: LibraryFiles) {
        do {
            try? FileManager.default.removeItem(at: files.folder)
            try files.prepare()
            var pictures: [CatalogPicture] = []
            for (n, category) in (PictureCategory.known + PictureCategory.known).enumerated() {
                let picture = CatalogPicture(id: "p-" + String(repeating: "0", count: 14) + String(n + 10), version: "0123456789", category: category,
                                             title: ["en": "Sample \(n + 1)", "fr": "Exemple \(n + 1)"], author: "Drawn by the app", license: "CC0")
                for (kind, width) in [(LibraryFiles.Kind.pictures, 1800), (.thumbs, 600)] {
                    guard let data = jpeg(drawing(n, width: width, height: width * 2 / 3)) else { throw CocoaError(.fileWriteUnknown) }
                    try files.write(data, kind, picture)
                }
                pictures.append(picture)
            }
            try files.write(pictures)
        } catch {
            assertionFailure("No sample pictures: \(error)")
        }
    }

    static func jpeg(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// Coloured circles, so that every piece looks different.
    static func drawing(_ n: Int, width: Int, height: Int) -> CGImage {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        for i in 0..<60 {
            let part = { (step: Int) in CGFloat((i * step + n * 37) % 100) / 100 }
            context.setFillColor(CGColor(red: part(31), green: part(47), blue: part(73), alpha: 1))
            let size = CGFloat(width) * (i == 0 ? 3 : 0.1 + part(17) * 0.2)
            context.fillEllipse(in: CGRect(x: part(61) * CGFloat(width) - size / 2, y: part(29) * CGFloat(height) - size / 2, width: size, height: size))
        }
        return context.makeImage()!
    }
}
#endif
