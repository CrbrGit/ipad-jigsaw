import JigsawCore
import SwiftData
import SwiftUI

struct PuzzlesView: View {
    @Environment(Navigator.self) private var navigator
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \SavedGame.updatedAt, order: .reverse) private var saved: [SavedGame]
    @Query private var finished: [FinishedPuzzle]
    @State private var category: PictureCategory?
    @State private var today = Today()
    @State private var daily: CatalogPicture?
    @AppStorage(SettingKey.hidesFinished) private var hidesFinished = false
    private let library = PictureLibrary.shared

    private func pictures(without done: Set<String>) -> [CatalogPicture] {
        // Read so that the page follows changes of the library.
        _ = library.revision
        return Catalog.shared.pictures.filter { (category == nil || $0.category == category) && !(hidesFinished && done.contains($0.id)) }
    }

    private var isEmpty: Bool {
        _ = library.revision
        return Catalog.shared.pictures.isEmpty
    }

    /// The known categories, then folders of the library with other names.
    private var categories: [PictureCategory] {
        _ = library.revision
        let more = Set(Catalog.shared.pictures.map(\.category)).subtracting(PictureCategory.known)
        return PictureCategory.known + more.sorted { a, b in
            a.name.isEmpty || b.name.isEmpty ? !a.name.isEmpty : a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    var body: some View {
        let done = Set(finished.map(\.pictureID))
        let progress = Dictionary(uniqueKeysWithValues: saved.map { ($0.pictureID, $0.progress) })
        let showsAway = Catalog.shared.pictures.count > PictureLibrary.keepAll
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if let daily { DailyBanner(picture: daily, isDone: done.contains(daily.id)) }
                    if !saved.isEmpty { continueRow }
                    if isEmpty { noPictures } else { categoryPicker }
                    if !done.isEmpty, !isEmpty {
                        Toggle("Hide finished puzzles", isOn: $hidesFinished).fixedSize().accessibilityIdentifier("hide-finished")
                    }
                    LazyVGrid(columns: pictureColumns, spacing: 24) {
                        ForEach(pictures(without: done)) { picture in
                            PictureCard(id: picture.id, title: picture.localizedTitle,
                                        progress: progress[picture.id], isFinished: done.contains(picture.id),
                                        isAway: showsAway && !library.isStored(picture.id)) {
                                navigator.setup = PictureRef(id: picture.id)
                            }
                            .accessibilityIdentifier("picture-\(picture.id)")
                        }
                    }
                }
                .padding(24)
            }
            .navigationTitle("Puzzles")
        }
        .onChange(of: scenePhase) {
            today = Today()
            if scenePhase == .active { plan() }
        }
        .onChange(of: today.dayNumber, initial: true) { plan() }
        .onChange(of: library.revision) {
            if let category, !categories.contains(category) { self.category = nil }
            plan()
        }
        .onChange(of: finished.count) { plan() }
        .onChange(of: saved.count) { plan() }
    }

    /// Chooses the picture of the day and brings the pictures on this iPad up to date, in the background.
    private func plan() {
        let done = Set(finished.map(\.pictureID))
        daily = today.picture(finished: done, stored: Set(Catalog.shared.pictures.map(\.id).filter(library.isStored)))
        let needs = PictureLibrary.Needs(games: Set(saved.map(\.pictureID)), finished: done, upcoming: Today.upcoming(), recent: RecentPictures.ids)
        Task(priority: .utility) { await library.update(needs) }
    }

    private var noPictures: some View {
        ContentUnavailableView {
            Label("No pictures yet", systemImage: "photo.on.rectangle")
        } description: {
            if library.isUsed {
                Text("The pictures come from this app's own server. Check the internet connection, then open the app again.")
            } else {
                Text("Make puzzles from your own pictures")
            }
        }
        .frame(maxWidth: .infinity, minHeight: 360)
        .accessibilityIdentifier("no-pictures")
    }

    private var continueRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Continue").font(.title2.bold())
            ScrollView(.horizontal) {
                HStack(spacing: 16) {
                    ForEach(saved) { item in
                        PictureCard(id: item.pictureID, title: PictureTitle.of(item.pictureID), progress: item.progress) {
                            if let game = item.game { navigator.playing = PlayRequest(game: game) }
                        }
                        .frame(width: 220)
                        .accessibilityIdentifier("continue-\(item.pictureID)")
                    }
                }
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }

    private var categoryPicker: some View {
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    chip(Text("All"), symbol: "square.grid.2x2", value: nil)
                    ForEach(categories) { chip($0.title, symbol: $0.symbol, value: $0) }
                }
                .padding(.vertical, 4)
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    @ViewBuilder
    private func chip(_ title: Text, symbol: String, value: PictureCategory?) -> some View {
        let button = Button { withAnimation { category = value } } label: {
            Label { title } icon: { Image(systemName: symbol) }.padding(.horizontal, 4)
        }
        if category == value {
            button.buttonStyle(.glassProminent).accessibilityAddTraits(.isSelected)
        } else {
            button.buttonStyle(.glass)
        }
    }
}

/// The current day in the user's calendar.
struct Today {
    let dayNumber: Int

    init(date: Date = .now, timeZone: TimeZone = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        dayNumber = Daily.dayNumber(year: parts.year ?? 2001, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    /// Days for which the pictures are chosen, and kept on the device, in advance.
    private static let ahead = 50

    private static func last(_ defaults: UserDefaults) -> DailyChoice? {
        defaults.data(forKey: SettingKey.daily).flatMap { try? JSONDecoder().decode(DailyChoice.self, from: $0) }
    }

    /// Ids of the picture chosen last and those planned after it.
    static func upcoming(defaults: UserDefaults = .standard) -> [String] { last(defaults).map { [$0.picture] + $0.queue } ?? [] }

    /// The picture of this day, or nil while there are no pictures. The first call of a day chooses it, if possible from `stored`.
    func picture(finished: Set<String>, stored: Set<String>, defaults: UserDefaults = .standard) -> CatalogPicture? {
        let pictures = Catalog.shared.pictures, last = Self.last(defaults)
        guard !pictures.isEmpty else { return nil }
        let choice = DailyChoice.plan(after: last, day: dayNumber, pictures: pictures.map(\.id), finished: finished, stored: stored,
                                      length: Self.ahead, seed: .random(in: .min ... .max))
        if choice != last { defaults.set(try? JSONEncoder().encode(choice), forKey: SettingKey.daily) }
        return pictures.first { $0.id == choice?.picture }
    }
}

private struct DailyBanner: View {
    let picture: CatalogPicture
    let isDone: Bool
    @Environment(Navigator.self) private var navigator

    var body: some View {
        Button { navigator.setup = PictureRef(id: picture.id, daily: true) } label: {
            Thumbnail(id: picture.id, pixels: 1600)
                .frame(height: 260)
                .overlay {
                    LinearGradient(colors: [.black.opacity(0.65), .clear], startPoint: .bottomLeading, endPoint: .center)
                }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Puzzle of the Day").font(.headline).foregroundStyle(.white.opacity(0.85))
                        Text(picture.localizedTitle).font(.largeTitle.bold()).foregroundStyle(.white).lineLimit(2)
                        Text(Date.now, format: .dateTime.weekday(.wide).day().month(.wide))
                            .font(.subheadline).foregroundStyle(.white.opacity(0.85))
                    }
                    .padding(24)
                }
                .overlay(alignment: .topTrailing) {
                    if isDone {
                        Label("Finished", systemImage: "checkmark").font(.subheadline.bold())
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .glassEffect(.regular.tint(.green.opacity(0.6)))
                            .padding(18)
                    }
                }
                .clipShape(.rect(cornerRadius: 24))
                // Clipping alone leaves the hidden part of the picture touchable, over what comes below.
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .hoverEffect(.lift)
        .accessibilityIdentifier("daily")
    }
}
