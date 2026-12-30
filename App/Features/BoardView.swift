import JigsawCore
import SpriteKit
import SwiftData
import SwiftUI

/// Prepares the pieces, then shows the board.
struct BoardLoader: View {
    let game: Game
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(SettingKey.table) private var table = TableStyle.slate
    @State private var model: BoardModel?
    @State private var failed = false

    var body: some View {
        ZStack {
            table.color.ignoresSafeArea()
            if let model {
                BoardView(model: model)
            } else if failed {
                ContentUnavailableView {
                    Label("This picture is no longer available", systemImage: "photo.badge.exclamationmark")
                } actions: {
                    Button("Close") { dismiss() }.buttonStyle(.glassProminent)
                }
            } else {
                ProgressView("Cutting the pieces…").controlSize(.large).tint(.white).foregroundStyle(.white)
            }
        }
        .task {
            guard model == nil else { return }
            guard let assets = await BoardAssets.make(for: game) else { failed = true; return }
            let model = BoardModel(game: game, assets: assets, table: table)
            model.reduceMotion = reduceMotion
            self.model = model
        }
    }
}

struct BoardView: View {
    @Bindable var model: BoardModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(SettingKey.showTimer) private var showsTimer = true
    @AppStorage(SettingKey.table) private var table = TableStyle.slate
    @AppStorage(SettingKey.sounds) private var sounds = true
    @State private var showsReference = false
    @State private var result: FinishSummary?
    @State private var saveFailed = false

    var body: some View {
        GeometryReader { proxy in
            let sides = controlsFitBeside(proxy.size)
            ZStack {
                SpriteView(scene: model.scene, preferredFramesPerSecond: 120, options: [.ignoresSiblingOrder, .shouldCullNonVisibleNodes])
                    .ignoresSafeArea()
                    .accessibilityElement()
                    .accessibilityLabel(Text("Puzzle table"))
                    .accessibilityValue(Text(model.progress, format: .percent.precision(.fractionLength(0))))
                    .accessibilityIdentifier("table")
                if result == nil {
                    VStack(spacing: 0) {
                        topBar(sides: sides)
                        Spacer(minLength: 0)
                        trayBar.padding(.bottom, BoardScene.trayHeight + 8)
                    }
                    .overlay(alignment: .bottom) {
                        if let note = trayNote {
                            Text(note).font(.callout).foregroundStyle(.white.opacity(0.85)).multilineTextAlignment(.center)
                                .padding(.horizontal, 24).frame(height: BoardScene.trayHeight).allowsHitTesting(false)
                                .accessibilityIdentifier("tray-note")
                        }
                    }
                    .opacity(model.isFinished ? 0 : 1)
                    .allowsHitTesting(!model.isFinished)
                    .animation(.easeOut(duration: 0.3), value: model.isFinished)
                    if showsReference, !model.isFinished { ReferencePicture(image: model.assets.picture, sides: sides) { showsReference = false } }
                }
                if let result {
                    FinishOverlay(summary: result, picture: model.assets.picture) { dismiss() }
                }
            }
            .onChange(of: BoardInsets(safe: proxy.safeAreaInsets, sides: sides), initial: true) { _, new in
                model.scene.insets = new.edges
            }
        }
        .persistentSystemOverlays(.hidden)
        .statusBarHidden()
        .onAppear(perform: connect)
        .onChange(of: table) { model.table = table }
        .onChange(of: scenePhase) { if scenePhase != .active { save(model.game) } }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled, !model.isFinished {
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled { model.tick(1) }
            }
        }
        .alert("Your progress could not be saved", isPresented: $saveFailed) {} message: {
            Text("Check that this iPad has free storage.")
        }
    }

    private func connect() {
        model.onChange = { save($0) }
        model.onFinish = { finish($0) }
        save(model.game)
        model.finishIfComplete()
    }

    private func save(_ game: Game) {
        guard !model.isFinished else { return }
        do { try Store(context: context).save(game) } catch { saveFailed = true }
    }

    private func finish(_ game: Game) {
        var isBest = false
        do { isBest = try Store(context: context).finish(game) } catch { saveFailed = true }
        withAnimation(.easeOut(duration: 0.4)) { result = FinishSummary(game: game, isBest: isBest, celebration: model.celebration) }
    }

    /// Whether the picture gets larger with the upper controls in columns beside it instead of in a row above.
    private func controlsFitBeside(_ size: CGSize) -> Bool {
        func scale(_ edges: UIEdgeInsets) -> CGFloat {
            min((size.width - edges.left - edges.right) / model.grid.width,
                (size.height - edges.top - BoardScene.trayHeight - BoardScene.trayButtonsHeight) / model.grid.height)
        }
        return scale(BoardInsets(safe: EdgeInsets(), sides: true).edges) > scale(BoardInsets(safe: EdgeInsets(), sides: false).edges)
    }

    /// Explains a tray that shows nothing.
    private var trayNote: LocalizedStringKey? {
        if model.trayCounts[model.selectedTray] == 0 {
            return model.selectedTray == 0 ? "No pieces left here."
                : "Drag pieces onto the “Tray \(model.selectedTray)” button to sort them, for example all the sky."
        }
        return model.edgesOnly && model.visibleTray.isEmpty ? "No edge pieces left here." : nil
    }

    private func topBar(sides: Bool) -> some View {
        let group = sides ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        return GlassEffectContainer(spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                group {
                    Button("Back to Puzzles", systemImage: "chevron.left") {
                        save(model.game)
                        dismiss()
                    }
                    .accessibilityIdentifier("close-board")
                    if showsTimer { ClockLabel(model: model, small: sides) }
                }
                Spacer()
                group {
                    Menu("Hint", systemImage: "lightbulb") {
                        Button("Show Where a Piece Goes", systemImage: "scope") { model.showHint() }
                        Button("Place a Piece for Me", systemImage: "wand.and.stars") { model.placeOnePiece() }
                    }
                    .accessibilityIdentifier("hint")
                    Button("Show Picture", systemImage: "photo") { withAnimation { showsReference.toggle() } }
                        .accessibilityAddTraits(showsReference ? .isSelected : [])
                    Menu("Table Options", systemImage: "slider.horizontal.3") {
                        Toggle("Faint Picture on the Table", systemImage: "square.on.square.dashed", isOn: $model.showsGhost)
                        Toggle("Sounds", systemImage: "speaker.wave.2", isOn: $sounds)
                        Toggle("Show Timer", systemImage: "clock", isOn: $showsTimer)
                        Picker(selection: $table) {
                            ForEach(TableStyle.allCases) { Text($0.title).tag($0) }
                        } label: { Label("Table", systemImage: "paintbrush") }
                        .pickerStyle(.menu)
                    }
                    Button("Fit to Screen", systemImage: "arrow.up.left.and.arrow.down.right") { model.scene.fitCamera(animated: true) }
                }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.glass)
            .controlSize(.large)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    private var trayBar: some View {
        ViewThatFits(in: .horizontal) {
            trayBar(words: true)
            trayBar(words: false)
        }
        .padding(.horizontal, 16)
    }

    private func trayBar(words: Bool) -> some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                ForEach(model.trayCounts.indices, id: \.self) { trayButton($0, words: words) }
                Spacer()
                Toggle(isOn: $model.edgesOnly) { Label("Edges Only", systemImage: "square.dashed") }
                    .toggleStyle(.button)
                    .accessibilityIdentifier("edges")
                Button { model.shuffleTray() } label: {
                    if words { Label("Shuffle", systemImage: "shuffle") } else { Image(systemName: "shuffle") }
                }
                .accessibilityLabel(Text("Shuffle Tray"))
            }
            .buttonStyle(.glass)
            .lineLimit(1)
        }
    }

    private func trayButton(_ index: Int, words: Bool) -> some View {
        let selected = model.selectedTray == index
        let count = model.trayCounts[index]
        return Button { model.selectedTray = index } label: {
            HStack(spacing: 6) {
                if words {
                    index == 0 ? Text("Pieces") : Text("Tray \(index)")
                } else {
                    Image(systemName: index == 0 ? "tray.full" : "\(index).circle")
                }
                Text(count, format: .number).monospacedDigit()
            }
            .fontWeight(selected ? .bold : .regular)
        }
        .tint(selected || model.highlightedTray == index ? Color.accentColor : nil)
        .scaleEffect(model.highlightedTray == index ? 1.25 : model.isDraggingSinglePiece ? 1.08 : 1)
        .animation(.snappy(duration: 0.2), value: model.highlightedTray)
        .animation(.snappy(duration: 0.2), value: model.isDraggingSinglePiece)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.trayButtonFrames[index] = $0 }
        .accessibilityLabel(index == 0 ? Text("Main tray") : Text("Sorting tray \(index)"))
        .accessibilityValue(Text("\(count) pieces"))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("tray-\(index)")
    }
}

/// Space the controls take at the edges of the board.
private struct BoardInsets: Equatable {
    var safe: EdgeInsets
    var sides: Bool

    var edges: UIEdgeInsets {
        let side: CGFloat = sides ? 80 : 14
        return UIEdgeInsets(top: safe.top + (sides ? 12 : 68), left: safe.leading + side, bottom: safe.bottom, right: safe.trailing + side)
    }
}

/// A view of its own, so that a tick redraws only the clock and not the menus next to it.
private struct ClockLabel: View {
    let model: BoardModel
    let small: Bool

    var body: some View {
        Text(TimeText.clock(model.elapsedSeconds)).monospacedDigit().font(small ? .footnote.bold() : .headline).lineLimit(1).minimumScaleFactor(0.6)
            .padding(.horizontal, small ? 4 : 16).frame(width: small ? 52 : nil, height: 44).glassEffect()
            .accessibilityLabel(Text("Time played"))
            .accessibilityValue(Text(TimeText.clock(model.elapsedSeconds)))
    }
}

/// The finished picture in a small window that can be dragged and enlarged.
private struct ReferencePicture: View {
    let image: CGImage
    let sides: Bool
    let close: () -> Void
    @State private var offset = CGSize.zero
    @GestureState private var dragging = CGSize.zero
    @State private var isLarge = false

    var body: some View {
        Image(image, scale: 1, label: Text("Finished picture")).resizable().scaledToFit()
            .clipShape(.rect(cornerRadius: 12))
            .frame(maxWidth: isLarge ? 620 : 260, maxHeight: isLarge ? 520 : 240)
            .shadow(radius: 12)
            .overlay(alignment: .topTrailing) {
                Button("Hide Picture", systemImage: "xmark", action: close)
                    .labelStyle(.iconOnly).buttonStyle(.glass).padding(8)
            }
            .onTapGesture { withAnimation(.snappy) { isLarge.toggle() } }
            .offset(x: offset.width + dragging.width, y: offset.height + dragging.height)
            .gesture(DragGesture(coordinateSpace: .global)
                .updating($dragging) { value, state, _ in state = value.translation }
                .onEnded { offset.width += $0.translation.width; offset.height += $0.translation.height })
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .padding(.top, sides ? 14 : 76).padding(.trailing, sides ? 84 : 16)
            .transition(.scale(scale: 0.5, anchor: .topTrailing).combined(with: .opacity))
    }
}
