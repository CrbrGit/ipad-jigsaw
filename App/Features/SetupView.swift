import JigsawCore
import SwiftData
import SwiftUI

/// Chooses the difficulty, with the cut drawn over the picture.
struct SetupView: View {
    let picture: PictureRef

    static let sizes = [12, 24, 48, 100, 200, 300, 500]

    @Environment(Navigator.self) private var navigator
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @AppStorage(SettingKey.pieceCount) private var pieceCount = 48
    @AppStorage(SettingKey.cutStyle) private var style = CutStyle.classic
    @AppStorage(SettingKey.rotates) private var rotates = false
    @State private var image: CGImage?
    @State private var unavailable = false
    @State private var seed = UInt32.random(in: .min ... .max)
    @State private var confirmsRestart = false

    private var saved: SavedGame? { Store(context: context).savedGame(for: picture.id) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    preview
                    VStack(alignment: .leading, spacing: 20) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("Number of pieces").font(.headline)
                                Spacer()
                                if let bestTime {
                                    Label("Your best time: \(TimeText.clock(bestTime))", systemImage: "stopwatch")
                                        .font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                            sizePicker
                        }
                        Picker("Cut", selection: $style) {
                            Text("Classic cut").tag(CutStyle.classic)
                            Text("Irregular cut").tag(CutStyle.irregular)
                        }
                        .pickerStyle(.segmented)
                        Toggle(isOn: $rotates) {
                            Text("Rotated pieces")
                            Text("Pieces start turned. Tap one to turn it.")
                        }
                        if let credited = Catalog.shared.picture(picture.id), credited.author ?? credited.license ?? credited.source != nil {
                            DisclosureGroup("About this picture") {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text([credited.author, credited.license].compactMap(\.self).joined(separator: " · "))
                                    if let source = credited.source { Text(source).textSelection(.enabled) }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("about")
                        }
                    }
                }
                .padding(24)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .safeAreaBar(edge: .bottom) { buttons }
            .navigationTitle(PictureTitle.of(picture.id))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .task {
            if picture.daily { seed = Daily.seed(day: Today().dayNumber) }
            image = await Thumbnails.shared.image(picture.id, pixels: 1600)
            if image == nil, await PictureLibrary.shared.ensure(picture.id) { image = await Thumbnails.shared.image(picture.id, pixels: 1600) }
            if image == nil { unavailable = true } else { RecentPictures.add(picture.id) }
        }
    }

    private var preview: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1).resizable()
                CutPreview(cut: Cut(grid: grid(for: image), style: style, seed: seed))
            } else {
                Thumbnail(id: picture.id)
                if unavailable {
                    Text("This picture is not on this iPad yet. Try again later, or choose another one.")
                        .font(.headline).multilineTextAlignment(.center)
                        .padding(16).background(.regularMaterial, in: .rect(cornerRadius: 14)).padding(16)
                        .accessibilityIdentifier("unavailable")
                } else {
                    ProgressView().controlSize(.large)
                }
            }
        }
        .aspectRatio(aspect, contentMode: .fit)
        .clipShape(.rect(cornerRadius: 10))
        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
        .frame(maxHeight: 240)
        .accessibilityHidden(!unavailable)
    }

    private var sizePicker: some View {
        HStack(spacing: 8) {
            ForEach(Self.sizes, id: \.self) { size in
                Button { pieceCount = size } label: {
                    Text(size, format: .number).font(.headline).monospacedDigit()
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(pieceCount == size ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: .rect(cornerRadius: 12))
                        .foregroundStyle(pieceCount == size ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("\(size) pieces"))
                .accessibilityAddTraits(pieceCount == size ? .isSelected : [])
                .accessibilityIdentifier("size-\(size)")
            }
        }
    }

    private var buttons: some View {
        HStack(spacing: 14) {
            if let saved {
                Button {
                    if let game = saved.game { open(game) }
                } label: {
                    Text("Continue (\(saved.progress.formatted(.percent.precision(.fractionLength(0)))))")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                Button { confirmsRestart = true } label: { Text("New Puzzle").frame(maxWidth: .infinity) }
                    .buttonStyle(.glass)
                    .confirmationDialog("Start over?", isPresented: $confirmsRestart, titleVisibility: .visible) {
                        Button("Start New Puzzle", role: .destructive, action: start)
                    } message: {
                        Text("Your puzzle in progress with this picture will be replaced.")
                    }
            } else {
                Button(action: start) { Text("Start").frame(maxWidth: .infinity) }
                    .buttonStyle(.glassProminent)
                    .accessibilityIdentifier("start")
            }
        }
        .controlSize(.extraLarge)
        .disabled(image == nil)
        .frame(maxWidth: 520)
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
    }

    private var aspect: Double { image.map { Double($0.width) / Double($0.height) } ?? 4 / 3 }

    private func grid(for image: CGImage) -> PuzzleGrid { PuzzleGrid(pieceCount: pieceCount, aspect: aspect) }

    private var bestTime: Double? {
        guard let image else { return nil }
        let count = grid(for: image).pieceCount
        return Store(context: context).results(for: picture.id)
            .filter { $0.pieceCount == count && $0.rotates == rotates }.map(\.seconds).min()
    }

    private func start() {
        guard let image else { return }
        var game = Game(picture: picture.id, grid: grid(for: image), style: style, seed: seed, rotates: rotates)
        if LaunchOption.nearlyDone.isSet {
            while game.locked.count < game.grid.pieceCount - 3, let hint = game.nextHint() { game.placeAtHome(hint.piece) }
        }
        open(game)
    }

    private func open(_ game: Game) {
        dismiss()
        navigator.playing = PlayRequest(game: game)
    }
}

/// The outlines of all pieces.
private struct CutPreview: View {
    let cut: Cut

    var body: some View {
        Canvas { context, size in
            let scale = size.width / cut.grid.width
            var path = Path()
            for outline in cut.outlines {
                path.move(to: CGPoint(x: outline.start.x, y: outline.start.y))
                for curve in outline.curves {
                    path.addCurve(to: CGPoint(x: curve.end.x, y: curve.end.y),
                                  control1: CGPoint(x: curve.control1.x, y: curve.control1.y),
                                  control2: CGPoint(x: curve.control2.x, y: curve.control2.y))
                }
            }
            let scaled = path.applying(CGAffineTransform(scaleX: scale, y: scale))
            context.stroke(scaled, with: .color(.black.opacity(0.45)), lineWidth: 1.6)
            context.stroke(scaled, with: .color(.white.opacity(0.7)), lineWidth: 0.7)
        }
    }
}
