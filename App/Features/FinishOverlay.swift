import JigsawCore
import SwiftUI

struct FinishSummary {
    let pictureID: String
    let pieces: Int
    let seconds: Double
    let hints: Int
    let isBest: Bool
    let message: LocalizedStringResource

    private static let messages: [LocalizedStringResource] = [
        "Beautifully done!", "What a picture!", "Every piece in its place!", "Congratulations!",
        "A masterpiece, piece by piece.", "You have a sharp eye!", "Puzzle complete. Well played!",
        "That last piece felt good, didn't it?", "Patience pays off!", "Picture perfect!",
    ]

    init(game: Game, isBest: Bool) {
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

    var body: some View {
        VStack(spacing: 18) {
            Text(summary.message).font(.largeTitle.bold()).multilineTextAlignment(.center)
                .accessibilityFocused($titleFocused)
                .accessibilityIdentifier("finish-message")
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
        .frame(maxWidth: 480)
        .glassEffect(.regular, in: .rect(cornerRadius: 32))
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .onAppear { titleFocused = true }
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
