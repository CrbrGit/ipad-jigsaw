import SwiftUI

struct SettingsView: View {
    @AppStorage(SettingKey.sounds) private var sounds = true
    @AppStorage(SettingKey.animations) private var animations = true
    @AppStorage(SettingKey.showTimer) private var showsTimer = true
    @AppStorage(SettingKey.table) private var table = TableStyle.slate

    private let library = PictureLibrary.shared

    private var pictureStatus: LocalizedStringResource {
        _ = library.revision
        let all = Catalog.shared.pictures, here = all.filter { library.isStored($0.id) }.count
        return here == all.count ? "All \(all.count) pictures are on this iPad." : "\(here) of \(all.count) pictures are on this iPad, the others load when you open them."
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Playing") {
                    Toggle("Sounds", isOn: $sounds)
                    Toggle("Animations", isOn: $animations)
                    Toggle("Show Timer", isOn: $showsTimer)
                    Picker("Table", selection: $table) {
                        ForEach(TableStyle.allCases) { Text($0.title).tag($0) }
                    }
                }
                if library.isUsed, !Catalog.shared.pictures.isEmpty {
                    Section("Pictures") { Text(pictureStatus) }
                }
                Section {
                    Text("Author, source and licence of a picture are shown before its puzzle starts, under “About this picture”.")
                    Text("NASA pictures are used under NASA's media guidelines. NASA does not endorse this app.")
                } header: {
                    Text("Picture Credits")
                } footer: {
                    if library.isUsed {
                        Text("No ads, no purchases, no tracking. This app only connects to GitHub, to fetch pictures; your pictures and results stay on this iPad.")
                    } else {
                        Text("No ads, no purchases, no tracking. This app never connects to the internet; your pictures and results stay on this iPad.")
                    }
                }
            }
            .navigationTitle("Settings")
        }
    }
}
