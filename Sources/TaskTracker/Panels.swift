import AppKit
import SwiftUI
import TaskTrackerCore

struct ConnectionHeader: View {
    @Environment(TaskStore.self) private var store

    var body: some View {
        HStack(spacing: 6) {
            Text("Task Tracker").font(.headline)
            if store.isConnected {
                Circle().fill(.green).frame(width: 7, height: 7).help("Tersambung ke Google")
            } else {
                Text("Belum terhubung").font(.caption).foregroundStyle(.secondary)
                Button(store.hasClient ? "Hubungkan ulang" : "Pengaturan…") {
                    if store.hasClient {
                        Task { await store.connect() }
                    } else {
                        SettingsOpener.open()
                    }
                }
                .controlSize(.small)
                .disabled(store.isSigningIn)
            }
            Spacer()
            if store.isRefreshing {
                ProgressView().controlSize(.small)
            } else {
                Button { Task { await store.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless)
                    .help("Refresh")
            }
        }
    }
}

enum SettingsOpener {
    @MainActor static func open() {
        AppWindows.closeMenuBarPanel()
        NSApp.activate()
        _ = NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
    }
}

struct ErrorBanner: View {
    @Environment(TaskStore.self) private var store

    var body: some View {
        if let msg = store.errorMessage {
            HStack(alignment: .top) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(msg).font(.caption).textSelection(.enabled)
                Spacer()
                Button { store.errorMessage = nil } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
            }
            .padding(8)
            .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 7))
        }
    }
}

struct MainPanel: View {
    @Environment(TaskStore.self) private var store

    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 10) {
            ConnectionHeader()
            ErrorBanner()

            if store.config.sources.isEmpty {
                ContentUnavailableView {
                    Label("Belum ada Sheet", systemImage: "tablecells")
                } description: {
                    Text("Tambahkan Google Sheet dan pilih tab di Pengaturan.")
                } actions: {
                    Button("Buka Pengaturan") { SettingsOpener.open() }
                }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        if store.activeTasks.isEmpty {
                            Text(store.isConnected ? "Tidak ada tugas aktif untuk \(store.config.editorName)." : "Hubungkan akun Google untuk memuat tugas.")
                                .font(.callout).foregroundStyle(.secondary).padding(.vertical, 20)
                        }
                        ForEach(store.activeTasks) { TaskCard(task: $0) }

                        if !store.finishedTasks.isEmpty {
                            DisclosureGroup(isExpanded: $store.config.showFinished) {
                                LazyVStack(spacing: 8) {
                                    ForEach(store.finishedTasks) { TaskCard(task: $0) }
                                }
                                .padding(.top, 6)
                            } label: {
                                Text("Selesai (\(store.finishedTasks.count))").font(.subheadline.weight(.semibold))
                            }
                            .padding(.top, 6)
                        }
                    }
                    .padding(.bottom, 8)
                }
            }

            if let last = store.lastRefresh {
                Text("Diperbarui \(last.formatted(date: .omitted, time: .shortened))")
                    .font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .padding(12)
        .frame(minWidth: 300, minHeight: 260)
    }
}

struct MenuBarView: View {
    @Environment(TaskStore.self) private var store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ConnectionHeader()
            ErrorBanner()

            let active = store.activeTasks
            if active.isEmpty {
                Text("Tidak ada tugas aktif.").font(.callout).foregroundStyle(.secondary)
            } else {
                ForEach(active.prefix(7)) { task in
                    HStack(spacing: 6) {
                        Text(task.title).font(.system(size: 12)).lineLimit(1)
                        Spacer()
                        if let e = store.elapsedText(task) {
                            Text(e).font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary)
                        }
                        PhaseBadge(phase: task.phase)
                    }
                }
                if active.count > 7 {
                    Text("+\(active.count - 7) lainnya").font(.caption).foregroundStyle(.secondary)
                }
            }

            Divider()
            Button("Buka panel utama") {
                AppWindows.closeMenuBarPanel()
                openWindow(id: "main")
                NSApp.activate()
            }
            Button("Tampilkan widget desktop") {
                AppWindows.closeMenuBarPanel()
                openWindow(id: "widget")
            }
            Button("Pengaturan…") { SettingsOpener.open() }
            Divider()
            Button("Keluar") { NSApp.terminate(nil) }
        }
        .buttonStyle(.borderless)
        .padding(12)
        .frame(width: 320)
    }
}

struct DesktopWidgetView: View {
    @Environment(TaskStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Text("Task Tracker").font(.system(size: 12, weight: .bold))
                if store.isConnected { Circle().fill(.green).frame(width: 6, height: 6) }
                Spacer()
                Text("\(store.activeTasks.count) aktif").font(.system(size: 10)).foregroundStyle(.secondary)
            }
            ForEach(store.activeTasks.prefix(6)) { task in
                VStack(alignment: .leading, spacing: 2) {
                    Text(task.title).font(.system(size: 11, weight: .medium)).lineLimit(1).textSelection(.enabled)
                    HStack(spacing: 6) {
                        PhaseBadge(phase: task.phase)
                        if let e = store.elapsedText(task) {
                            Text(e).font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary)
                        }
                        if let url = store.state(task).outputURL.flatMap(URL.init(string:)) {
                            Link(destination: url) { DriveGlyph(linked: true) }
                        }
                        Spacer()
                    }
                }
            }
            if store.activeTasks.isEmpty {
                Text("Tidak ada tugas aktif.").font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(width: 260)
        .background(.ultraThinMaterial)
    }
}
