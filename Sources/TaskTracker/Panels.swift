import AppKit
import SwiftUI
import TaskTrackerCore

// MARK: Main panel

struct MainPanel: View {
    @Environment(TaskStore.self) private var store
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                StatusBanner()
                if store.needsSetup { SetupGuide() } else { content }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Theme.canvas)
        .toolbar {
            ToolbarItem { Spacer() } // the title is hidden, so push the buttons to the trailing edge
            ToolbarItemGroup(placement: .primaryAction) {
                if store.isRefreshing {
                    ProgressView().controlSize(.small).accessibilityLabel("Memuat tugas")
                } else {
                    Button { Task { await store.refresh() } } label: { Label("Muat ulang", systemImage: "arrow.clockwise") }
                        .help(refreshHelp)
                        .keyboardShortcut("r")
                        .disabled(!store.isConnected)
                }
                Button { SettingsOpener.open(openSettings) } label: { Label("Pengaturan", systemImage: "gearshape") }
                    .help("Pengaturan")
            }
        }
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .frame(minWidth: 320, minHeight: 280)
    }

    private var refreshHelp: String {
        store.lastRefresh.map { "Muat ulang. Terakhir \($0.formatted(date: .omitted, time: .shortened))" } ?? "Muat ulang"
    }

    @ViewBuilder private var content: some View {
        if store.isFirstLoad {
            ProgressView("Memuat tugas…").frame(maxWidth: .infinity).padding(.vertical, 64)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(store.activeTasks.isEmpty ? "Semua beres" : "\(store.activeTasks.count) tugas")
                        .font(.system(size: 28, weight: .bold))
                        .contentTransition(.numericText())
                    UrgencyLabel().font(.title3)
                }
                if store.activeTasks.isEmpty {
                    Text("Tugas baru untuk \(store.config.editorName) muncul di sini setelah Sheet diperbarui.")
                        .foregroundStyle(.secondary)
                } else {
                    TaskTimeline(tasks: store.activeTasks, focusedKey: store.focusedTask?.key, onSelect: focus)
                }
            }
            taskList(store.activeTasks)
            finished
        }
    }

    @ViewBuilder private func taskList(_ tasks: [SheetTask]) -> some View {
        LazyVStack(spacing: 4) {
            ForEach(tasks) { task in
                if task.key == store.focusedTask?.key {
                    TaskCard(task: task)
                } else {
                    Button { focus(task) } label: { CompactTaskRow(task: task).padding(.horizontal, 12).padding(.vertical, 8) }
                        .buttonStyle(HoverButtonStyle())
                        .help("Tampilkan detail")
                }
            }
        }
    }

    @ViewBuilder private var finished: some View {
        @Bindable var store = store
        if !store.finishedTasks.isEmpty {
            DisclosureGroup(isExpanded: $store.config.showFinished) {
                taskList(store.finishedTasks).padding(.top, 8)
            } label: {
                Text("\(store.finishedTasks.count) selesai").foregroundStyle(.secondary)
            }
        }
    }

    private func focus(_ task: SheetTask) {
        withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .snappy(duration: 0.25)) {
            store.focusedTaskKey = task.key
        }
    }
}

// MARK: Menu bar

struct MenuBarView: View {
    @Environment(TaskStore.self) private var store
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @ObservedObject private var controls = MenuBarControls.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            notices
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if store.needsSetup { SetupGuide() } else { groups }
                }
                .padding(12)
            }
            .frame(height: 360)
            Divider()
            footer
        }
        .frame(width: 360)
    }

    private var header: some View {
        HStack(spacing: 10) {
            MenuMark()
            VStack(alignment: .leading, spacing: 2) {
                Text("Task Tracker").font(.headline)
                HStack(spacing: 4) {
                    Text("\(store.activeTasks.count) tugas aktif")
                    if store.lateCount > 0 {
                        Text("·").foregroundStyle(.tertiary)
                        Text("\(store.lateCount) lewat deadline").foregroundStyle(.red)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            if store.isRefreshing || !store.busy.isEmpty {
                ProgressView().controlSize(.small).accessibilityLabel("Memuat tugas")
            } else {
                Button { Task { await store.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                    .keyboardShortcut("r")
                    .disabled(!store.isConnected || store.config.sources.isEmpty)
                    .help("Muat ulang")
                    .accessibilityLabel("Muat ulang")
            }
        }
        .padding(14)
    }

    @ViewBuilder private var notices: some View {
        if !store.isConnected && !store.needsSetup {
            notice("Google terputus. Daftar ini mungkin sudah lama.") {
                Button("Hubungkan") { Task { await store.connect() } }
                    .foregroundStyle(Color.primary)
                    .controlSize(.small)
                    .disabled(store.isSigningIn)
            }
        }
        if let message = store.errorMessage {
            notice(message) {
                Button { store.errorMessage = nil } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain)
                    .help("Tutup")
                    .accessibilityLabel("Tutup pesan")
            }
        }
    }

    private func notice(_ text: String, @ViewBuilder trailing: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(text).lineLimit(3).fixedSize(horizontal: false, vertical: true).help(text)
            Spacer(minLength: 0)
            trailing()
        }
        .font(.caption)
        .foregroundStyle(.orange)
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
    }

    @ViewBuilder private var groups: some View {
        if store.activeTasks.isEmpty {
            Text(store.isFirstLoad ? "Memuat tugas…" : "Belum ada tugas aktif.")
                .font(.callout).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
        }
        ForEach(MenuGroup.allCases, id: \.self) { group in
            let tasks = store.activeTasks.filter { MenuGroup($0) == group }
                .sorted { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
            if !tasks.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Circle().fill(group.color).frame(width: 6, height: 6)
                        Text(group.rawValue).font(.caption.weight(.bold)).foregroundStyle(.secondary)
                        Text("\(tasks.count)")
                            .font(.caption2.monospacedDigit())
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.primary.opacity(0.06), in: Capsule())
                    }
                    ForEach(tasks) { MenuTaskRow(controls: controls, task: $0) }
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button { open("main") } label: {
                Label("Panel Utama", systemImage: "macwindow").font(.caption.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(MenuStyle.accent)
            .fixedSize()
            .keyboardShortcut("o")

            Button { open("widget") } label: {
                Label("Widget", systemImage: "rectangle.on.rectangle").font(.caption.weight(.medium))
            }
            .buttonStyle(.bordered)
            .fixedSize()

            Spacer(minLength: 0)

            if let updated = store.lastRefresh {
                Text("Diperbarui \(updated.formatted(date: .omitted, time: .shortened))")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            Menu {
                Button("Pengaturan…") { SettingsOpener.open(openSettings) }
                Divider()
                Button("Keluar dari Task Tracker") { NSApp.terminate(nil) }
            } label: {
                Label("Pengaturan dan keluar", systemImage: "gearshape").labelStyle(.iconOnly)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Pengaturan dan keluar")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func open(_ window: String) {
        AppWindows.closeMenuBarPanel()
        openWindow(id: window)
        NSApp.activate()
    }
}

/// Two-line task summary shared by the main panel and the desktop widget.
struct CompactTaskRow: View {
    @Environment(TaskStore.self) private var store
    let task: SheetTask

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(task.title).fontWeight(.medium).lineLimit(1)
                Spacer(minLength: 0)
                if let due = task.dueDate { DueLabel(date: due, finished: task.phase == .approved) }
            }
            HStack(spacing: 8) {
                PhaseLabel(phase: task.phase)
                if store.config.sources.count > 1 { Text(task.sourceName) }
                ElapsedLabel(task: task)
                Spacer(minLength: 0)
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: Desktop widget

struct DesktopWidgetView: View {
    @Environment(TaskStore.self) private var store
    private let limit = 6

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(store.countTitle).font(.title3.weight(.bold))
                Spacer()
                UrgencyLabel()
            }
            if !store.activeTasks.isEmpty {
                TaskTimeline(tasks: store.activeTasks, laneHeight: 18, maxLanes: 4)
            }
            ForEach(store.activeTasks.prefix(limit)) { task in
                HStack(spacing: 8) {
                    CompactTaskRow(task: task)
                    if let url = store.state(task).outputURL.flatMap(URL.init(string:)) {
                        Link(destination: url) { DriveGlyph(linked: true) }
                            .help("Buka folder output")
                            .accessibilityLabel("Buka folder output \(task.title)")
                    }
                }
            }
            if store.activeTasks.count > limit {
                Text("\(store.activeTasks.count - limit) tugas lainnya").font(.subheadline).foregroundStyle(.secondary)
            }
            if store.activeTasks.isEmpty {
                Text(store.needsSetup ? "Selesaikan pengaturan dari menu bar." : "Semua beres untuk sekarang.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding([.horizontal, .bottom], 14)
        .padding(.top, 4) // sits right under the hidden title bar
        .frame(width: 300)
        .background(Theme.canvas)
    }
}
