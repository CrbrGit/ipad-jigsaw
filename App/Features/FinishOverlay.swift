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
    let done: () -> Void
    @AccessibilityFocusState private var titleFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var arrived = false

    var body: some View {
        VStack(spacing: 18) {
            Text(verbatim: summary.celebration.symbol).font(.system(size: 76))
                .scaleEffect(arrived || reduceMotion ? 1 : 0.1)
                .rotationEffect(.degrees(arrived || reduceMotion ? 0 : -40))
                .animation(.bouncy(duration: 0.9, extraBounce: 0.25).delay(0.25), value: arrived)
                .padding(.vertical, -8)
                .accessibilityHidden(true)
            Text(summary.message).font(.system(.largeTitle, design: .rounded, weight: .heavy)).multilineTextAlignment(.center)
                .accessibilityFocused($titleFocused)
                .accessibilityIdentifier("finish-message")
            Text(summary.detail).font(.title3).multilineTextAlignment(.center)
            if summary.isBest {
                Label("New personal best!", systemImage: "star.fill").font(.headline).foregroundStyle(.yellow)
            }
            HStack(spacing: 28) {
                figure(Text(TimeText.clock(summary.seconds)), "Time")
                figure(Text(summary.pieces, format: .number), "Pieces")
                figure(Text(summary.hints, format: .number), "Hints")
            }
            HStack(spacing: 12) {
                SharePictureButton(id: summary.pictureID, picture: picture).buttonStyle(.glass)
                Button("Done", action: done).buttonStyle(.glassProminent).accessibilityIdentifier("done")
            }
            .controlSize(.large)
        }
        .padding(28)
        .frame(maxWidth: 520)
        .glassEffect(.regular, in: .rect(cornerRadius: 32))
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .onAppear {
            titleFocused = true
            arrived = true
        }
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
