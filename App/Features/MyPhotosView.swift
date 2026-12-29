import PhotosUI
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct MyPhotosView: View {
    @Environment(Navigator.self) private var navigator
    @Environment(\.modelContext) private var context
    @Query(sort: \ImportedPicture.addedAt, order: .reverse) private var pictures: [ImportedPicture]
    @Query private var saved: [SavedGame]
    @Query private var finished: [FinishedPuzzle]
    @State private var photo: PhotosPickerItem?
    @State private var choosesFile = false
    @State private var cropping: CropRequest?
    @State private var isLoading = false
    @State private var importFailed = false
    @State private var deleting: ImportedPicture?
    @State private var isTargeted = false

    var body: some View {
        let done = Set(finished.map(\.pictureID))
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: pictureColumns, spacing: 24) {
                    ForEach(pictures) { picture in
                        PictureCard(id: picture.id, title: picture.addedAt.formatted(date: .abbreviated, time: .omitted),
                                    progress: saved.first { $0.pictureID == picture.id }?.progress,
                                    isFinished: done.contains(picture.id)) {
                            navigator.setup = PictureRef(id: picture.id)
                        }
                        .contextMenu {
                            Button("Delete", systemImage: "trash", role: .destructive) { deleting = picture }
                        }
                        .accessibilityAction(named: Text("Delete")) { deleting = picture }
                        .accessibilityIdentifier("my-picture")
                    }
                }
                .padding(24)
            }
            .overlay {
                if pictures.isEmpty {
                    ContentUnavailableView {
                        Label("Make puzzles from your own pictures", systemImage: "photo.badge.plus")
                    } description: {
                        Text("Choose a photo or a file, or drop a picture here. It stays on this iPad.")
                    } actions: {
                        HStack {
                            PhotosPicker("Choose Photo", selection: $photo, matching: .images).buttonStyle(.glassProminent)
                            Button("Choose File") { choosesFile = true }.buttonStyle(.glass)
                        }
                        .controlSize(.large)
                    }
                }
            }
            .overlay { if isLoading { ProgressView().controlSize(.large) } }
            .overlay {
                if isTargeted { RoundedRectangle(cornerRadius: 24).strokeBorder(.tint, lineWidth: 4).padding(8) }
            }
            .navigationTitle("My Photos")
            .toolbar {
                PhotosPicker(selection: $photo, matching: .images) { Label("Choose Photo", systemImage: "photo.badge.plus") }
                Button("Choose File", systemImage: "folder") { choosesFile = true }
            }
        }
        .dropDestination(for: Data.self) { items, _ in
            guard let data = items.first else { return false }
            prepare { data }
            return true
        } isTargeted: { isTargeted = $0 }
        .onChange(of: photo) {
            guard let item = photo else { return }
            photo = nil
            prepare { try await item.loadTransferable(type: Data.self) }
        }
        .fileImporter(isPresented: $choosesFile, allowedContentTypes: [.image]) { result in
            guard let url = try? result.get() else { return }
            prepare {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                return try Data(contentsOf: url)
            }
        }
        .sheet(item: $cropping) { request in
            CropView(image: request.image) { cropped in
                do {
                    navigator.setup = PictureRef(id: try Store(context: context).addPicture(cropped))
                } catch { importFailed = true }
            }
        }
        .alert("This picture could not be opened", isPresented: $importFailed) {}
        .confirmationDialog("Delete this picture?", isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } },
                            titleVisibility: .visible, presenting: deleting) { picture in
            Button("Delete Picture", role: .destructive) { try? Store(context: context).deletePicture(picture) }
        } message: { _ in
            Text("Its puzzle in progress and finished results are removed too. The original photo is not touched.")
        }
    }

    private func prepare(_ load: @escaping () async throws -> Data?) {
        isLoading = true
        Task {
            defer { isLoading = false }
            guard let data = try? await load(),
                  let image = await Task.detached(operation: { PictureFiles.decode(data: data) }).value,
                  min(image.width, image.height) >= 200 else {
                importFailed = true
                return
            }
            cropping = CropRequest(image: image)
        }
    }
}

struct CropRequest: Identifiable {
    let id = UUID()
    let image: CGImage
}
