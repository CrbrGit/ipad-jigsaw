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

    private var pictures: [CatalogPicture] {
        Catalog.shared.pictures.filter { category == nil || $0.category == category }
    }

    var body: some View {
        let done = Set(finished.map(\.pictureID))
        let progress = Dictionary(uniqueKeysWithValues: saved.map { ($0.pictureID, $0.progress) })
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if let daily { DailyBanner(picture: daily, isDone: done.contains(daily.id)) }
                    if !saved.isEmpty { continueRow }
                    categoryPicker
                    LazyVGrid(columns: pictureColumns, spacing: 24) {
                        ForEach(pictures) { picture in
                            PictureCard(id: picture.id, title: picture.localizedTitle,
                                        progress: progress[picture.id], isFinished: done.contains(picture.id)) {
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
        .onChange(of: scenePhase) { today = Today() }
        .onChange(of: today.dayNumber, initial: true) { daily = today.picture(finished: Set(finished.map(\.pictureID))) }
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
                    chip("All", symbol: "square.grid.2x2", value: nil)
                    ForEach(PictureCategory.allCases) { chip($0.title, symbol: $0.symbol, value: $0) }
                }
                .padding(.vertical, 4)
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    @ViewBuilder
    private func chip(_ title: LocalizedStringResource, symbol: String, value: PictureCategory?) -> some View {
        let button = Button { withAnimation { category = value } } label: {
            Label { Text(title) } icon: { Image(systemName: symbol) }.padding(.horizontal, 4)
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

    /// The picture of this day. The first call of a day chooses it.
    func picture(finished: Set<String>, defaults: UserDefaults = .standard) -> CatalogPicture? {
        let pictures = Catalog.shared.pictures
        let last = defaults.data(forKey: SettingKey.daily).flatMap { try? JSONDecoder().decode(DailyChoice.self, from: $0) }
        let choice = DailyChoice.next(after: last, day: dayNumber, pictures: pictures.map(\.id), finished: finished, seed: .random(in: .min ... .max))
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
