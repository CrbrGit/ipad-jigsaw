import SwiftData
import SwiftUI

struct FinishedView: View {
    @Query(sort: \FinishedPuzzle.finishedAt, order: .reverse) private var finished: [FinishedPuzzle]
    @State private var selected: FinishedPuzzle?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    StatisticsPanel(statistics: Statistics(finished))
                    LazyVGrid(columns: pictureColumns, spacing: 24) {
                        ForEach(finished) { item in
                            Button { selected = item } label: { FinishedCard(item: item) }
                                .buttonStyle(.plain)
                                .hoverEffect(.lift)
                                .accessibilityIdentifier("finished-\(item.pictureID)")
                        }
                    }
                }
                .padding(24)
            }
            .overlay {
                if finished.isEmpty {
                    ContentUnavailableView("No finished puzzles yet", systemImage: "puzzlepiece.extension",
                                           description: Text("Every puzzle you complete is kept here."))
                }
            }
            .navigationTitle("Finished")
        }
        .sheet(item: $selected) { FinishedDetail(item: $0) }
    }
}

private struct FinishedCard: View {
    let item: FinishedPuzzle

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Thumbnail(id: item.pictureID)
                .aspectRatio(4 / 3, contentMode: .fit)
                .clipShape(.rect(cornerRadius: 16))
            Text(PictureTitle.of(item.pictureID)).font(.subheadline.weight(.medium)).lineLimit(1)
            HStack {
                Text("\(item.pieceCount) pieces")
                Text(TimeText.clock(item.seconds))
                Spacer()
                Text(item.finishedAt, format: .dateTime.day().month())
            }
            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

private struct FinishedDetail: View {
    let item: FinishedPuzzle
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(Navigator.self) private var navigator
    @State private var image: CGImage?
    @State private var confirmsDelete = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                if let image {
                    Image(image, scale: 1, label: Text(PictureTitle.of(item.pictureID))).resizable().scaledToFit()
                        .clipShape(.rect(cornerRadius: 10)).shadow(radius: 10)
                } else {
                    ProgressView().frame(maxHeight: .infinity)
                }
                Form {
                    LabeledContent("Finished", value: item.finishedAt.formatted(date: .long, time: .shortened))
                    LabeledContent("Pieces", value: item.pieceCount.formatted())
                    LabeledContent("Time", value: TimeText.clock(item.seconds))
                    LabeledContent("Hints", value: item.hints.formatted())
                    LabeledContent("Rotated pieces") { Text(item.rotates ? "Yes" : "No") }
                }
                .frame(height: 290)
            }
            .padding()
            .navigationTitle(PictureTitle.of(item.pictureID))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } }
                ToolbarItemGroup(placement: .primaryAction) {
                    if let image { SharePictureButton(id: item.pictureID, picture: image) }
                    Button("Delete", systemImage: "trash", role: .destructive) { confirmsDelete = true }
                        .confirmationDialog("Remove this result?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                            Button("Remove", role: .destructive) {
                                context.delete(item)
                                try? context.save()
                                dismiss()
                            }
                        }
                    Button("Play Again", systemImage: "arrow.counterclockwise") {
                        dismiss()
                        navigator.setup = PictureRef(id: item.pictureID)
                    }
                }
            }
        }
        .task {
            // The small version at once; the large one when it is on this iPad or can be fetched.
            image = await Thumbnails.shared.small(item.pictureID, pixels: 700)
            _ = await PictureLibrary.shared.ensure(item.pictureID)
            if let large = await Thumbnails.shared.image(item.pictureID, pixels: 2000) { image = large }
        }
    }
}
