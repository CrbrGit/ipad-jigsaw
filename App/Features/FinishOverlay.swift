import JigsawCore
import SwiftUI

struct FinishSummary {
    let pictureID: String
    let pieces: Int
    let seconds: Double
    let hints: Int
    let isBest: Bool
    let message: LocalizedStringResource
    let celebration: Celebration

    /// Praise for what was special about this puzzle.
    var detail: LocalizedStringResource {
        if hints == 0, pieces >= 90 { return "\(pieces) pieces without a single hint. Impressive!" }
        if pieces >= 180 { return "All \(pieces) pieces! That takes real patience." }
        return "You put all \(pieces) pieces in their place."
    }

    private static let messages: [LocalizedStringResource] = [
        "Beautifully done!", "What a picture!", "Every piece in its place!", "Congratulations!",
        "A masterpiece, piece by piece.", "You have a sharp eye!", "Puzzle complete. Well played!",
        "That last piece felt good, didn't it?", "Patience pays off!", "Picture perfect!",
        "Bravo!", "You did it!", "Magnificent!", "Simply wonderful!",
    ]

    init(game: Game, isBest: Bool, celebration: Celebration) {
        self.celebration = celebration
        pictureID = game.picture
        pieces = game.grid.pieceCount
        seconds = game.elapsedSeconds
        hints = game.hintsUsed
        self.isBest = isBest
        message = Self.messages.randomElement() ?? "Congratulations!"
    }
}

struct FinishOverlay: View {
    let summary: FinishSummary
    let picture: CGImage
    /// Told the height this message covers at the bottom.
    let makeRoom: (CGFloat) -> Void
    let done: () -> Void
    @AccessibilityFocusState private var titleFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var arrived = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 26) { symbol; praise; figures; buttons }
            VStack(spacing: 14) {
                HStack(spacing: 20) { symbol; praise }
                HStack(spacing: 26) { figures; buttons }
            }
        }
        .padding(.horizontal, 26).padding(.vertical, 16)
        .glassEffect(.regular, in: .rect(cornerRadius: 30))
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { makeRoom($0 + 24) }
        .padding(.horizontal, 14).padding(.bottom, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .onAppear {
            titleFocused = true
            arrived = true
        }
    }

    private var symbol: some View {
        Text(verbatim: summary.celebration.symbol).font(.system(size: 54))
            .scaleEffect(arrived || reduceMotion ? 1 : 0.1)
            .rotationEffect(.degrees(arrived || reduceMotion ? 0 : -40))
            .animation(.bouncy(duration: 0.9, extraBounce: 0.25).delay(0.25), value: arrived)
            .accessibilityHidden(true)
    }

    private var praise: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(summary.message).font(.system(.title, design: .rounded, weight: .heavy))
                .accessibilityFocused($titleFocused)
                .accessibilityIdentifier("finish-message")
            Text(summary.detail).font(.body)
            if summary.isBest {
                Label("New personal best!", systemImage: "star.fill").font(.headline).foregroundStyle(.yellow)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(idealWidth: 340, maxWidth: 380, alignment: .leading)
    }

    private var figures: some View {
        HStack(spacing: 20) {
            figure(Text(TimeText.clock(summary.seconds)), "Time")
            figure(Text(summary.pieces, format: .number), "Pieces")
            figure(Text(summary.hints, format: .number), "Hints")
        }
        .fixedSize()
    }

    private var buttons: some View {
        HStack(spacing: 12) {
            SharePictureButton(id: summary.pictureID, picture: picture).buttonStyle(.glass)
            Button("Done", action: done).buttonStyle(.glassProminent).accessibilityIdentifier("done")
        }
        .controlSize(.large)
        .fixedSize()
    }

    private func figure(_ value: Text, _ label: LocalizedStringResource) -> some View {
        VStack(spacing: 2) {
            value.font(.title2.bold()).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Hands the picture to the system share sheet. The app itself sends nothing.
struct SharePictureButton: View {
    let id: String
    let picture: CGImage

    var body: some View {
        let image = Image(decorative: picture, scale: 1)
        ShareLink(item: image, preview: SharePreview(PictureTitle.of(id), image: image)) {
            Label("Share", systemImage: "square.and.arrow.up")
        }
    }
}
