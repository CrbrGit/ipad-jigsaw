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
    @State private var showsReference = false
    @State private var result: FinishSummary?
    @State private var saveFailed = false

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                SpriteView(scene: model.scene, preferredFramesPerSecond: 120, options: [.ignoresSiblingOrder, .shouldCullNonVisibleNodes])
                    .ignoresSafeArea()
                    .accessibilityElement()
                    .accessibilityLabel(Text("Puzzle table"))
                    .accessibilityValue(Text(model.progress, format: .percent.precision(.fractionLength(0))))
                    .accessibilityIdentifier("table")
                if result == nil {
                    VStack(spacing: 0) {
                        topBar
                        Spacer(minLength: 0)
                        trayBar.padding(.bottom, BoardScene.trayHeight + 8)
                    }
                    .opacity(model.isFinished ? 0 : 1)
                    .allowsHitTesting(!model.isFinished)
                    .animation(.easeOut(duration: 0.3), value: model.isFinished)
                    if showsReference, !model.isFinished { ReferencePicture(image: model.assets.picture) { showsReference = false } }
                }
                if let result {
                    FinishOverlay(summary: result, picture: model.assets.picture) { dismiss() }
                }
            }
            .onChange(of: proxy.safeAreaInsets, initial: true) { _, insets in
                model.scene.insets = UIEdgeInsets(top: insets.top + 68, left: 0, bottom: insets.bottom, right: 0)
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
        withAnimation(.easeOut(duration: 0.4)) { result = FinishSummary(game: game, isBest: isBest) }
    }

    private var topBar: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 12) {
                Button("Back to Puzzles", systemImage: "chevron.left") {
                    save(model.game)
                    dismiss()
                }
                .accessibilityIdentifier("close-board")
                if showsTimer { ClockLabel(model: model) }
                Spacer()
                Menu("Hint", systemImage: "lightbulb") {
                    Button("Show Where a Piece Goes", systemImage: "scope") { model.showHint() }
                    Button("Place a Piece for Me", systemImage: "wand.and.stars") { model.placeOnePiece() }
                }
                .accessibilityIdentifier("hint")
                Button("Show Picture", systemImage: "photo") { withAnimation { showsReference.toggle() } }
                    .accessibilityAddTraits(showsReference ? .isSelected : [])
                Menu("Table Options", systemImage: "slider.horizontal.3") {
                    Toggle("Faint Picture on the Table", systemImage: "square.on.square.dashed", isOn: $model.showsGhost)
                    Toggle("Show Timer", systemImage: "clock", isOn: $showsTimer)
                    Picker(selection: $table) {
                        ForEach(TableStyle.allCases) { Text($0.title).tag($0) }
                    } label: { Label("Table", systemImage: "paintbrush") }
                    .pickerStyle(.menu)
                }
                Button("Fit to Screen", systemImage: "arrow.up.left.and.arrow.down.right") { model.scene.fitCamera(animated: true) }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.glass)
            .controlSize(.large)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    private var trayBar: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                ForEach(model.trayCounts.indices, id: \.self, content: trayButton)
                Spacer()
                Toggle(isOn: $model.edgesOnly) { Label("Edges Only", systemImage: "square.dashed") }
                    .toggleStyle(.button)
                    .accessibilityIdentifier("edges")
                Button("Shuffle Tray", systemImage: "shuffle") { model.shuffleTray() }.labelStyle(.iconOnly)
            }
            .buttonStyle(.glass)
        }
        .padding(.horizontal, 16)
    }

    private func trayButton(_ index: Int) -> some View {
        let selected = model.selectedTray == index
        let count = model.trayCounts[index]
        return Button { model.selectedTray = index } label: {
            HStack(spacing: 6) {
                Image(systemName: index == 0 ? "tray.full" : "\(index).circle")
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

/// A view of its own, so that a tick redraws only the clock and not the menus next to it.
private struct ClockLabel: View {
    let model: BoardModel

    var body: some View {
        Text(TimeText.clock(model.elapsedSeconds)).monospacedDigit().font(.headline)
            .padding(.horizontal, 16).frame(height: 44).glassEffect()
            .accessibilityLabel(Text("Time played"))
            .accessibilityValue(Text(TimeText.clock(model.elapsedSeconds)))
    }
}

/// The finished picture in a small window that can be dragged and enlarged.
private struct ReferencePicture: View {
    let image: CGImage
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
            .padding(.top, 76).padding(.trailing, 16)
            .transition(.scale(scale: 0.5, anchor: .topTrailing).combined(with: .opacity))
    }
}
