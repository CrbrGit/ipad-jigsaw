import SwiftUI

struct Milestone: Identifiable {
    let id: String
    let title: LocalizedStringResource
    let symbol: String
    let isReached: Bool
}

/// Computed from the finished puzzles on this device; nothing extra is recorded.
struct Statistics {
    let puzzles: Int
    let pieces: Int
    let seconds: Double
    let milestones: [Milestone]

    init(_ finished: [FinishedPuzzle]) {
        puzzles = finished.count
        pieces = finished.reduce(0) { $0 + $1.pieceCount }
        seconds = finished.reduce(0) { $0 + $1.seconds }
        // Real piece counts differ slightly from the size chosen, hence the lower thresholds.
        milestones = [
            Milestone(id: "first", title: "First puzzle", symbol: "1.circle.fill", isReached: puzzles >= 1),
            Milestone(id: "ten", title: "10 puzzles", symbol: "10.circle.fill", isReached: puzzles >= 10),
            Milestone(id: "fifty", title: "50 puzzles", symbol: "50.circle.fill", isReached: puzzles >= 50),
            Milestone(id: "thousand", title: "1,000 pieces placed", symbol: "puzzlepiece.fill", isReached: pieces >= 1_000),
            Milestone(id: "tenThousand", title: "10,000 pieces placed", symbol: "puzzlepiece.extension.fill", isReached: pieces >= 10_000),
            Milestone(id: "large", title: "A 500-piece puzzle", symbol: "mountain.2.fill",
                      isReached: finished.contains { $0.pieceCount >= 450 }),
            Milestone(id: "noHints", title: "100 pieces without a hint", symbol: "brain.head.profile.fill",
                      isReached: finished.contains { $0.pieceCount >= 90 && $0.hints == 0 }),
            Milestone(id: "rotated", title: "A puzzle with rotated pieces", symbol: "arrow.trianglehead.clockwise.rotate.90",
                      isReached: finished.contains(where: \.rotates)),
        ]
    }
}

struct StatisticsPanel: View {
    let statistics: Statistics

    var body: some View {
        if statistics.puzzles > 0 {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 36) {
                    figure(statistics.puzzles.formatted(), "Puzzles finished")
                    figure(statistics.pieces.formatted(), "Pieces placed")
                    figure(Duration.seconds(statistics.seconds).formatted(.units(allowed: [.hours, .minutes], width: .narrow)), "Time played")
                }
                Text("Milestones").font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), alignment: .leading)], alignment: .leading, spacing: 12) {
                    ForEach(statistics.milestones) { milestone in
                        Label { Text(milestone.title) } icon: {
                            Image(systemName: milestone.symbol).foregroundStyle(milestone.isReached ? .orange : .secondary)
                        }
                        .opacity(milestone.isReached ? 1 : 0.45)
                        .accessibilityValue(milestone.isReached ? Text("Reached") : Text("Not reached yet"))
                    }
                }
                .font(.subheadline)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 20))
        }
    }

    private func figure(_ value: String, _ label: LocalizedStringResource) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title.bold()).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
