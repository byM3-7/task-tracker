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
    private let limit = 7

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if store.needsSetup {
                StatusBanner()
                SetupGuide().padding(8)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(store.countTitle).font(.title3.weight(.bold))
                    UrgencyLabel()
                    Spacer()
                    RefreshButton()
                }
                .padding(.leading, 8)
                StatusBanner()
                if !store.activeTasks.isEmpty {
                    TaskTimeline(tasks: store.activeTasks, laneHeight: 20, maxLanes: 4, onSelect: open).padding(.horizontal, 8)
                }
                taskRows
            }

            Divider()
            HStack(spacing: 2) {
                Button("Buka panel") { open(nil) }.keyboardShortcut("o")
                Spacer()
                IconButton(title: "Tampilkan widget desktop", systemImage: "macwindow.on.rectangle") {
                    AppWindows.closeMenuBarPanel()
                    openWindow(id: "widget")
                }
                IconButton(title: "Pengaturan", systemImage: "gearshape") { SettingsOpener.open(openSettings) }
                IconButton(title: "Keluar dari Task Tracker", systemImage: "power") { NSApp.terminate(nil) }
            }
            .padding(.leading, 8)
        }
        .padding(8)
        .frame(width: 340)
    }

    @ViewBuilder private var taskRows: some View {
        let active = store.activeTasks
        if active.isEmpty {
            Text(store.isFirstLoad ? "Memuat tugas…" : "Tidak ada tugas aktif.")
                .foregroundStyle(.secondary)
                .padding(8)
        } else {
            VStack(spacing: 0) {
                ForEach(active.prefix(limit)) { task in
                    Button { open(task) } label: {
                        CompactTaskRow(task: task).padding(.horizontal, 8).padding(.vertical, 6)
                    }
                    .buttonStyle(HoverButtonStyle())
                    .help(task.title)
                }
                if active.count > limit {
                    Button { open(nil) } label: {
                        Text("\(active.count - limit) tugas lainnya")
                            .font(.callout).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8).padding(.vertical, 6)
                    }
                    .buttonStyle(HoverButtonStyle())
                }
            }
        }
    }

    private func open(_ task: SheetTask?) {
        if let task { store.focusedTaskKey = task.key }
        AppWindows.closeMenuBarPanel()
        openWindow(id: "main")
        NSApp.activate()
    }
}

/// Two-line task summary shared by the menu bar and the desktop widget.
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
