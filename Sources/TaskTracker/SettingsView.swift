import AppKit
import SwiftUI
import TaskTrackerCore
import UniformTypeIdentifiers

enum SettingsTab: Hashable { case account, sources, general }

struct SettingsView: View {
    @Environment(TaskStore.self) private var store

    var body: some View {
        @Bindable var store = store
        TabView(selection: $store.settingsTab) {
            AccountSettings().tabItem { Label("Akun", systemImage: "person.crop.circle") }.tag(SettingsTab.account)
            SourcesSettings().tabItem { Label("Sheet & Output", systemImage: "tablecells") }.tag(SettingsTab.sources)
            GeneralSettings().tabItem { Label("Umum", systemImage: "gearshape") }.tag(SettingsTab.general)
        }
        .frame(width: 560, height: 460)
        .tint(Theme.todo)
    }
}

struct AccountSettings: View {
    @Environment(TaskStore.self) private var store
    @StateObject private var importing = Local(false)

    var body: some View {
        Form {
            Section("Google") {
                LabeledContent("Status") {
                    HStack(spacing: 6) {
                        Circle().fill(store.isConnected ? .green : .gray).frame(width: 8, height: 8)
                        Text(store.isConnected ? "Tersambung" : "Belum terhubung")
                    }
                }
                LabeledContent("OAuth client") {
                    Text(store.hasClient ? "Tersimpan di Keychain" : "Belum ada")
                }
                HStack {
                    Button("Impor OAuth JSON…") { importing.value = true }
                    Button(store.isConnected ? "Hubungkan ulang" : "Hubungkan") {
                        Task { await store.connect() }
                    }
                    .disabled(!store.hasClient || store.isSigningIn)
                    if store.isSigningIn { ProgressView().controlSize(.small) }
                    Spacer()
                    if store.isConnected {
                        Button("Putuskan", role: .destructive) { Task { await store.disconnect() } }
                    }
                }
            }
            Section {
                Text("Buat OAuth client tipe **Desktop app** di Google Cloud Console, aktifkan Google Sheets API dan Google Drive API, lalu unduh JSON-nya dan impor di sini. Isinya disimpan di macOS Keychain, bukan di folder proyek. Setelah impor, file JSON boleh dihapus.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            StatusBanner()
        }
        .formStyle(.grouped)
        .fileImporter(isPresented: $importing.value, allowedContentTypes: [.json]) { result in
            if case .success(let url) = result { Task { await store.importClient(from: url) } }
        }
    }
}

@MainActor
final class SourcesModel: ObservableObject {
    @Published var newLink = ""
    @Published var loading = false
    @Published var draft: SheetSource?
    @Published var availableTabs: [String] = []
    @Published var error: String?
}

struct SourcesSettings: View {
    @Environment(TaskStore.self) private var store
    @StateObject private var model = SourcesModel()
    @StateObject private var removing = Local<SheetSource?>(nil)

    var body: some View {
        Form {
            Section("Sheet terdaftar") {
                if store.config.sources.isEmpty {
                    Text("Belum ada. Tambahkan lewat kolom di bawah.").foregroundStyle(.secondary)
                }
                ForEach(store.config.sources) { source in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(source.name).fontWeight(.medium)
                            Text(source.allTabs ? "Semua tab tugas" : source.tabs.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                            Text(source.outputParentFolderId.map { "Output: \($0)" } ?? "Tanpa folder output")
                                .font(.caption2).foregroundStyle(.tertiary)
                        }
                        Spacer()
                        Button("Ubah") { Task { await edit(source) } }
                        Button(role: .destructive) { removing.value = source } label: {
                            Label("Hapus \(source.name)", systemImage: "trash").labelStyle(.iconOnly)
                        }
                        .buttonStyle(.borderless)
                        .help("Hapus dari daftar")
                    }
                }
            }

            Section("Tambah Sheet") {
                HStack {
                    TextField("Link Google Sheet", text: $model.newLink)
                    Button("Lanjut") { Task { await load(model.newLink, existing: nil) } }
                        .disabled(model.newLink.isEmpty || model.loading || !store.isConnected)
                    if model.loading { ProgressView().controlSize(.small) }
                }
                if !store.isConnected {
                    Text("Hubungkan akun Google dulu.").font(.caption).foregroundStyle(.secondary)
                }
                if let err = model.error { Text(err).font(.caption).foregroundStyle(.red) }
            }

            if let draft = model.draft {
                // Not Binding($model.draft): it traps when a control reads it after Simpan or Batal clears the draft.
                let binding = Binding(get: { model.draft ?? draft }, set: { if model.draft != nil { model.draft = $0 } })
                Section("Atur: \(binding.wrappedValue.name)") {
                    TextField("Nama", text: binding.name)
                    TextField("Folder output Drive (opsional)", text: Binding(
                        get: { binding.wrappedValue.outputParentFolderId ?? "" },
                        set: { binding.wrappedValue.outputParentFolderId = Fmt.driveFolderId(from: $0) ?? ($0.isEmpty ? nil : $0) }
                    ))
                    Text("Boleh dikosongkan dan diisi nanti. Kalau diisi, Start otomatis membuat folder untuk tiap tugas.").font(.caption).foregroundStyle(.secondary)
                    Toggle("Baca semua tab otomatis", isOn: binding.allTabs)
                    Text("Tab baru ikut terbaca. Tab tersembunyi, log, dan kalender dilewati.")
                        .font(.caption).foregroundStyle(.secondary)
                    if !binding.wrappedValue.allTabs { ScrollView {
                        VStack(alignment: .leading) {
                            ForEach(model.availableTabs, id: \.self) { tab in
                                Toggle(tab, isOn: Binding(
                                    get: { binding.wrappedValue.tabs.contains(tab) },
                                    set: { on in
                                        if on { binding.wrappedValue.tabs.append(tab) } else { binding.wrappedValue.tabs.removeAll { $0 == tab } }
                                    }
                                ))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(height: 140) }
                    HStack {
                        Button("Batal") { model.draft = nil }
                        Spacer()
                        Button("Simpan") {
                            if let d = model.draft { store.upsertSource(d) }
                            model.draft = nil
                            model.newLink = ""
                        }
                        .keyboardShortcut(.defaultAction)
                        .disabled(!binding.wrappedValue.allTabs && binding.wrappedValue.tabs.isEmpty)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(
            "Hapus \(removing.value?.name ?? "Sheet") dari daftar?",
            isPresented: Binding(get: { removing.value != nil }, set: { if !$0 { removing.value = nil } }),
            presenting: removing.value
        ) { source in
            Button("Hapus", role: .destructive) { store.removeSource(source) }
        } message: { _ in
            Text("Tugasnya hilang dari app ini. Google Sheet-nya tidak berubah.")
        }
    }

    private func edit(_ source: SheetSource) async {
        await load(source.spreadsheetId, existing: source)
    }

    private func load(_ input: String, existing: SheetSource?) async {
        model.loading = true
        model.error = nil
        defer { model.loading = false }
        do {
            let (id, info) = try await store.fetchSpreadsheet(input)
            model.availableTabs = info.tabs
            model.draft = existing ?? store.config.sources.first { $0.spreadsheetId == id }
                ?? SheetSource(spreadsheetId: id, name: info.title)
        } catch {
            model.error = error.localizedDescription
        }
    }
}

struct GeneralSettings: View {
    @Environment(TaskStore.self) private var store
    @StateObject private var choosingLog = Local(false)

    var body: some View {
        @Bindable var store = store
        Form {
            Section("Tugas") {
                TextField("Nama editor di kolom Editor", text: $store.config.editorName)
                Stepper("Refresh tiap \(store.config.refreshMinutes) menit", value: $store.config.refreshMinutes, in: 1...60)
            }
            Section("Log Obsidian") {
                TextField("Path file log", text: $store.config.obsidianLogPath)
                HStack {
                    Button("Pilih file…") { choosingLog.value = true }
                    Spacer()
                    let exists = FileManager.default.fileExists(atPath: ObsidianLog.expand(store.config.obsidianLogPath).deletingLastPathComponent().path)
                    if !store.config.obsidianLogPath.isEmpty {
                        Text(exists ? "Folder ditemukan" : "Folder belum ada di Mac ini")
                            .font(.caption).foregroundStyle(exists ? .green : .orange)
                    }
                }
                Text("Tugas yang selesai (Approved) dicatat ke tabel: Nama Tugas, Waktu Pengerjaan, Link, Editorial Plan. Kosongkan kalau tidak dipakai.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Widget") {
                Toggle("Widget selalu di atas jendela lain", isOn: $store.config.widgetOnTop)
            }
        }
        .formStyle(.grouped)
        .fileImporter(isPresented: $choosingLog.value, allowedContentTypes: [UTType(filenameExtension: "md") ?? .plainText, .plainText]) { result in
            if case .success(let url) = result { store.config.obsidianLogPath = url.path }
        }
    }
}
