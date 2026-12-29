import Foundation

nonisolated enum PictureCategory: String, Codable, CaseIterable, Identifiable {
    case nature, animals, cities, art, space, food
    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .nature: "Nature"
        case .animals: "Animals"
        case .cities: "Cities"
        case .art: "Art"
        case .space: "Space"
        case .food: "Food"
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
        }
    }
}

nonisolated struct CatalogPicture: Codable, Identifiable, Hashable {
    let id: String
    let file: String
    let category: PictureCategory
    let title: [String: String]
    let author: String
    let source: URL
    let license: String

    /// In the language the app is running in, else English.
    var localizedTitle: String {
        let language = Bundle.main.preferredLocalizations.first.map { String($0.prefix(2)) } ?? "en"
        return title[language] ?? title["en"] ?? id
    }
}

nonisolated struct Catalog: Codable {
    let pictures: [CatalogPicture]

    static let shared: Catalog = {
        guard let url = Bundle.main.url(forResource: "catalog", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let catalog = try? JSONDecoder().decode(Catalog.self, from: data) else {
            assertionFailure("catalog.json is missing or damaged")
            return Catalog(pictures: [])
        }
        return catalog
    }()

    func picture(_ id: String) -> CatalogPicture? { pictures.first { $0.id == id } }
}
