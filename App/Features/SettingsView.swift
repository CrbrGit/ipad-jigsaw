import SwiftUI

struct SettingsView: View {
    @AppStorage(SettingKey.sounds) private var sounds = true
    @AppStorage(SettingKey.showTimer) private var showsTimer = true
    @AppStorage(SettingKey.table) private var table = TableStyle.slate

    var body: some View {
        NavigationStack {
            Form {
                Section("Playing") {
                    Toggle("Sounds", isOn: $sounds)
                    Toggle("Show Timer", isOn: $showsTimer)
                    Picker("Table", selection: $table) {
                        ForEach(TableStyle.allCases) { Text($0.title).tag($0) }
                    }
                }
                Section {
                    NavigationLink("Picture Credits") { CreditsView() }
                } footer: {
                    Text("No ads, no purchases, no tracking. This app never connects to the internet; your pictures and results stay on this iPad.")
                }
            }
            .navigationTitle("Settings")
        }
    }
}

struct CreditsView: View {
    var body: some View {
        List {
            ForEach(PictureCategory.allCases) { category in
                Section {
                    ForEach(Catalog.shared.pictures.filter { $0.category == category }) { picture in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(picture.localizedTitle).font(.headline)
                            Text(picture.author)
                            Text(picture.license).foregroundStyle(.secondary)
                            Text(picture.source.absoluteString).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                        }
                    }
                } header: { Text(category.title) }
            }
            Section {
                Text("NASA pictures are used under NASA's media guidelines. NASA does not endorse this app.")
            }
        }
        .navigationTitle("Picture Credits")
    }
}
