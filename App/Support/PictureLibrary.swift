import Foundation
import Observation

/// Fetches the picture list and pictures from the one server this app knows. The only file that uses the network.
nonisolated struct LibraryClient: Sendable {
    enum Failure: Error { case unreachable }

    let base: URL
    private let session: URLSession

    init(base: URL, configuration: URLSessionConfiguration = .ephemeral, patience: TimeInterval = 8) {
        self.base = base
        // Nothing is remembered between requests, and a server that does not answer is given up soon.
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.waitsForConnectivity = false
        configuration.timeoutIntervalForRequest = patience
        configuration.timeoutIntervalForResource = 60
        configuration.httpMaximumConnectionsPerHost = 4
        session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }

    /// The file, or nil when the server does not have it. Throws when the server cannot be used now.
    func file(_ path: String, version: String) async throws -> Data? {
        let url = base.appending(path: path).appending(queryItems: [URLQueryItem(name: "v", value: version)])
        guard let (data, response) = try? await session.data(from: url), let status = (response as? HTTPURLResponse)?.statusCode,
              status < 500 else { throw Failure.unreachable }
        return status == 200 ? data : nil
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? { nil }
    }
}

/// The files of the library on this device.
nonisolated struct LibraryFiles: Sendable {
    enum Kind: String, CaseIterable { case pictures, thumbs }

    static let standard = LibraryFiles(folder: LaunchOption.uiTesting.isSet
        ? URL.temporaryDirectory.appending(path: "ui-testing-library", directoryHint: .isDirectory)
        : URL.applicationSupportDirectory.appending(path: "Library", directoryHint: .isDirectory))
    let folder: URL

    private var list: URL { folder.appending(path: "catalog.json") }

    func url(_ kind: Kind, _ picture: CatalogPicture) -> URL { folder.appending(path: "\(kind.rawValue)/\(picture.id)-\(picture.version).jpg") }

    func has(_ kind: Kind, _ picture: CatalogPicture) -> Bool { FileManager.default.fileExists(atPath: url(kind, picture).path) }

    func prepare() throws {
        for kind in Kind.allCases {
            try FileManager.default.createDirectory(at: folder.appending(path: kind.rawValue), withIntermediateDirectories: true)
        }
        // Can be fetched again, so it does not belong in the iPad's backup.
        var folder = folder, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
    }

    func readList() -> [CatalogPicture] { (try? Data(contentsOf: list)).flatMap { try? LibraryList.decode($0) } ?? [] }

    func write(_ pictures: [CatalogPicture]) throws { try JSONEncoder().encode(LibraryList(format: 1, pictures: pictures)).write(to: list, options: .atomic) }

    func write(_ data: Data, _ kind: Kind, _ picture: CatalogPicture) throws { try data.write(to: url(kind, picture), options: .atomic) }

    /// Removes every file of a kind that is not named in `keep`.
    func clean(_ kind: Kind, keep: [CatalogPicture]) {
        let names = Set(keep.map { url(kind, $0).lastPathComponent }), place = folder.appending(path: kind.rawValue)
        for file in (try? FileManager.default.contentsOfDirectory(at: place, includingPropertiesForKeys: nil)) ?? [] where !names.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }
}

/// The list as library/prepare.py of the web version writes it.
nonisolated struct LibraryList: Codable {
    let format: Int
    let pictures: [CatalogPicture]

    private struct Loose<Value: Decodable>: Decodable {
        let value: Value?
        init(from decoder: any Decoder) throws { value = try? Value(from: decoder) }
    }
    private struct Loaded: Decodable {
        let format: Int
        let pictures: [Loose<CatalogPicture>]
    }

    /// Keeps the entries that are usable, whatever a server may send.
    static func decode(_ data: Data) throws -> [CatalogPicture] {
        let loaded = try JSONDecoder().decode(Loaded.self, from: data)
        guard loaded.format == 1 else { throw CocoaError(.coderInvalidValue) }
        var ids = Set<String>()
        return loaded.pictures.compactMap(\.value).filter { picture in
            picture.id.wholeMatch(of: /p-[0-9a-f]{16}/) != nil && picture.version.wholeMatch(of: /[0-9a-f]{10}/) != nil
                && ids.insert(picture.id).inserted
        }
    }
}

/// Pictures from the server: all small ones, and the large ones likely to be played next, are kept on the device.
/// When the server cannot be reached, everything here simply stays as it is.
@Observable
final class PictureLibrary {
    /// What decides which large pictures are kept.
    struct Needs {
        /// Pictures of puzzles in progress.
        var games: Set<String> = []
        /// Pictures of finished puzzles.
        var finished: Set<String> = []
        /// Today's picture and those of the coming days.
        var upcoming: [String] = []
        /// Opened lately.
        var recent: [String] = []
    }

    static let shared: PictureLibrary = {
        #if DEBUG
        if LaunchOption.uiTesting.isSet { SampleLibrary.make(in: .standard) }
        #endif
        return PictureLibrary(base: configuredBase, files: .standard)
    }()
    /// Up to this many pictures are all kept on the device.
    static let keepAll = 150

    private static var configuredBase: URL? {
        // Tests never talk to the real server. A build without an address stays offline for good.
        guard !LaunchOption.uiTesting.isSet, let text = Bundle.main.object(forInfoDictionaryKey: "LibraryURL") as? String,
              let url = URL(string: text), url.scheme == "https", url.host() != nil else { return nil }
        return url
    }

    /// Changes with the list of pictures.
    private(set) var revision = 0
    /// Ids of the pictures whose large version is on the device.
    private(set) var stored: Set<String> = []
    var isUsed: Bool { client != nil }

    @ObservationIgnored private let client: LibraryClient?
    @ObservationIgnored private let files: LibraryFiles
    @ObservationIgnored private var looked: Date?
    @ObservationIgnored private var updating = false
    @ObservationIgnored private var next: Needs?

    init(base: URL?, files: LibraryFiles, client: LibraryClient? = nil) {
        self.files = files
        self.client = client ?? base.map { LibraryClient(base: $0) }
        Catalog.offer(files.readList())
        findStored()
    }

    private var pictures: [CatalogPicture] { Catalog.shared.all }

    private func findStored() { stored = Set(pictures.filter { files.has(.pictures, $0) }.map(\.id)) }

    /// Whether a picture can be played now, without the server.
    func isStored(_ id: String) -> Bool { stored.contains(id) }

    /// Looks for new pictures at most once an hour, then loads and removes files as needed.
    func update(_ needs: Needs) async {
        guard let client else { return }
        next = needs
        guard !updating else { return }
        updating = true
        defer { updating = false }
        while let needs = next {
            next = nil
            guard (try? files.prepare()) != nil else { return }
            if looked.map({ $0.timeIntervalSinceNow < -3600 }) ?? true {
                guard await refresh(client, needs) else { return }
                looked = .now
            }
            guard await synchronize(client, needs) else { return }
        }
    }

    /// Takes over the server's list. False when the server cannot be used now.
    private func refresh(_ client: LibraryClient, _ needs: Needs) async -> Bool {
        guard let data = try? await client.file("catalog.json", version: "\(Int(Date.now.timeIntervalSince1970))"),
              let fresh = try? LibraryList.decode(data) else { return false }
        let ids = Set(fresh.map(\.id)), used = needs.games.union(needs.finished), before = pictures
        let list = fresh + before.filter { !ids.contains($0.id) && used.contains($0.id) }.map(\.leaving)
        if list != before {
            Catalog.offer(list)
            try? files.write(list)
            findStored()
            revision += 1
        }
        return true
    }

    private func synchronize(_ client: LibraryClient, _ needs: Needs) async -> Bool {
        let all = pictures, offered = all.filter { $0.gone != true }, gone = all.filter { $0.gone == true }
        var wanted = offered
        if offered.count > Self.keepAll {
            var seen = Set<String>()
            let byID = Dictionary(uniqueKeysWithValues: offered.map { ($0.id, $0) })
            wanted = (Array(needs.games) + needs.upcoming + needs.recent).filter { seen.insert($0).inserted }.compactMap { byID[$0] }
        }
        let files = files, keep = wanted + gone
        await Task.detached(priority: .utility) {
            files.clean(.pictures, keep: keep)
            files.clean(.thumbs, keep: all)
        }.value
        findStored()
        guard await fetch(client, .pictures, wanted) else { return false }
        return await fetch(client, .thumbs, offered)
    }

    /// Four at a time. False as soon as the server fails or nothing can be stored.
    private func fetch(_ client: LibraryClient, _ kind: LibraryFiles.Kind, _ pictures: [CatalogPicture]) async -> Bool {
        let files = files
        let missing = await Task.detached(priority: .utility) { pictures.filter { !files.has(kind, $0) } }.value
        return await withTaskGroup(of: (String, Bool?).self) { group in
            var rest = missing.makeIterator(), works = true
            func addNext() {
                guard works, let picture = rest.next() else { return }
                group.addTask(priority: .utility) { (picture.id, await Self.fetch(client, files, kind, picture)) }
            }
            for _ in 0..<4 { addNext() }
            while let (id, result) = await group.next() {
                if result == nil { works = false }
                if result == true, kind == .pictures { stored.insert(id) }
                addNext()
            }
            return works
        }
    }

    /// True when stored, false when the server lacks it, nil when going on makes no sense.
    private nonisolated static func fetch(_ client: LibraryClient, _ files: LibraryFiles, _ kind: LibraryFiles.Kind, _ picture: CatalogPicture) async -> Bool? {
        do {
            guard let data = try await client.file("\(kind.rawValue)/\(picture.id).jpg", version: picture.version) else { return false }
            // Not a picture, such as the error page of something in between.
            guard data.starts(with: [0xFF, 0xD8]), PictureFiles.decode(data: data, maxPixels: 16) != nil else { return false }
            try files.write(data, kind, picture)
            return true
        } catch { return nil }
    }

    /// Loads one file the player is waiting for. Returns whether it is on the device now.
    func ensure(_ id: String, _ kind: LibraryFiles.Kind = .pictures) async -> Bool {
        guard let picture = Catalog.shared.picture(id) else { return false }
        if files.has(kind, picture) { return true }
        guard let client, picture.gone != true, (try? files.prepare()) != nil,
              await Self.fetch(client, files, kind, picture) == true else { return false }
        if kind == .pictures { stored.insert(id) }
        return true
    }
}
