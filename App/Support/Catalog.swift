import Foundation
import SwiftUI
import Synchronization

/// One of the app's own categories, or a folder of the server's library under its own name.
nonisolated struct PictureCategory: Hashable, Identifiable, Codable {
    let name: String
    var id: String { name }

    static let nature = Self(name: "nature"), animals = Self(name: "animals"), cities = Self(name: "cities")
    static let art = Self(name: "art"), space = Self(name: "space"), food = Self(name: "food")
    static let known = [nature, animals, cities, art, space, food]

    init(name: String) { self.name = name }
    init(from decoder: any Decoder) throws { name = String(try decoder.singleValueContainer().decode(String.self).prefix(40)) }
    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(name)
    }

    var title: Text {
        switch self {
        case .nature: Text("Nature")
        case .animals: Text("Animals")
        case .cities: Text("Cities")
        case .art: Text("Art")
        case .space: Text("Space")
        case .food: Text("Food")
        default: name.isEmpty ? Text("Other") : Text(verbatim: name)
        }
    }

    var symbol: String {
        switch self {
        case .nature: "leaf"
        case .animals: "bird"
        case .cities: "building.2"
        case .art: "paintpalette"
        case .space: "moon.stars"
        case .food: "fork.knife"
        default: "folder"
        }
    }
}

nonisolated struct CatalogPicture: Codable, Identifiable, Hashable {
    let id: String
    /// Name in the app itself. Pictures from the server have a version instead.
    var file: String?
    var version: String?
    let category: PictureCategory
    let title: [String: String]
    var author: String?
    var source: String?
    var license: String?
    /// No longer offered, but still needed for a puzzle in progress or a result.
    var gone: Bool?

    var isFromLibrary: Bool { version != nil }
    var leaving: Self {
        var copy = self
        copy.gone = true
        return copy
    }

    /// In the language the app is running in, else English.
    var localizedTitle: String {
        let language = Bundle.main.preferredLocalizations.first.map { String($0.prefix(2)) } ?? "en"
        return title[language] ?? title["en"] ?? String(localized: "Picture")
    }
}

nonisolated struct Catalog {
    /// Everything to choose from.
    let pictures: [CatalogPicture]
    /// Also those no longer offered.
    let all: [CatalogPicture]
    private let byID: [String: CatalogPicture]

    private init(_ all: [CatalogPicture]) {
        self.all = all
        pictures = all.filter { $0.gone != true }
        byID = Dictionary(all.map { ($0.id, $0) }) { first, _ in first }
    }

    private struct File: Decodable { let pictures: [CatalogPicture] }

    private static let bundled: [CatalogPicture] = {
        guard let url = Bundle.main.url(forResource: "catalog", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data) else {
            assertionFailure("catalog.json is missing or damaged")
            return []
        }
        return file.pictures
    }()

    private static let current = Mutex(Catalog(bundled))
    static var shared: Catalog { current.withLock { $0 } }

    /// Replaces the pictures from the server.
    static func offer(_ library: [CatalogPicture]) {
        let catalog = Catalog(library + bundled)
        current.withLock { $0 = catalog }
    }

    func picture(_ id: String) -> CatalogPicture? { byID[id] }
}
