import AppKit
import SwiftUI
import TaskTrackerCore

// MARK: Main panel

struct MainPanel: View {
    @Environment(TaskStore.self) private var store

    var body: some View {
        Group {
            if store.needsSetup {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        StatusBanner()
                        SetupGuide()
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity)
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    MainHeader()
                    StatusBanner()
                    TaskList()
                }
                .padding([.horizontal, .top], 12)
            }
        }
        .frame(minWidth: 300, minHeight: 260)
    }
}

private struct MainHeader: View {
    @Environment(TaskStore.self) private var store
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        HStack(spacing: 2) {
            VStack(alignment: .leading, spacing: 1) {
                Text(store.countTitle).font(.title3.weight(.semibold))
                if let urgency = store.urgencySummary {
                    Text(urgency).font(.callout).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let last = store.lastRefresh {
                Text(last.formatted(date: .omitted, time: .shortened))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .help("Terakhir diperbarui")
                    .accessibilityLabel("Diperbarui \(last.formatted(date: .omitted, time: .shortened))")
            }
            RefreshButton()
            IconButton(title: "Pengaturan", systemImage: "gearshape") { SettingsOpener.open(openSettings) }
        }
        .padding(.leading, 2)
    }
}

private struct TaskList: View {
    @Environment(TaskStore.self) private var store

    var body: some View {
        @Bindable var store = store
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                if store.isFirstLoad {
                    ProgressView("Memuat tugas…").frame(maxWidth: .infinity).padding(.vertical, 48)
                } else if store.activeTasks.isEmpty {
                    ContentUnavailableView(
                        "Tidak ada tugas aktif",
                        systemImage: "checkmark.circle",
                        description: Text("Tugas baru untuk \(store.config.editorName) muncul di sini setelah Sheet diperbarui.")
                    )
                    .padding(.vertical, 24)
                }

                ForEach(store.activeGroups, id: \.phase) { group in
                    HStack(spacing: 6) {
                        PhaseLabel(phase: group.phase).font(.headline)
                        Text("\(group.tasks.count)").foregroundStyle(.secondary).monospacedDigit()
                    }
                    .padding(.leading, 2)
                    .padding(.top, 8)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)

                    ForEach(group.tasks) { TaskCard(task: $0) }
                }

                if !store.finishedTasks.isEmpty {
                    DisclosureGroup(isExpanded: $store.config.showFinished) {
                        LazyVStack(spacing: 8) {
                            ForEach(store.finishedTasks) { TaskCard(task: $0) }
                        }
                        .padding(.top, 6)
                    } label: {
                        HStack(spacing: 6) {
                            Text("Selesai").font(.headline)
                            Text("\(store.finishedTasks.count)").foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                    .padding(.top, 10)
                }
            }
            .padding(.bottom, 12)
        }
        .scrollBounceBehavior(.basedOnSize)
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
                HStack(spacing: 6) {
                    Text(store.countTitle).font(.headline)
                    if let urgency = store.urgencySummary {
                        Text(urgency).font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    RefreshButton()
                }
                .padding(.leading, 8)
                StatusBanner()
                taskRows
            }

            Divider()
            HStack(spacing: 2) {
                Button("Buka panel", action: openMain).keyboardShortcut("o")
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
                    Button(action: openMain) {
                        CompactTaskRow(task: task).padding(.horizontal, 8).padding(.vertical, 6)
                    }
                    .buttonStyle(HoverButtonStyle())
                    .help(task.title)
                }
                if active.count > limit {
                    Button(action: openMain) {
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

    private func openMain() {
        AppWindows.closeMenuBarPanel()
        openWindow(id: "main")
        NSApp.activate()
    }
}

/// Two-line task summary shared by the menu bar and the desktop widget.
struct CompactTaskRow: View {
    let task: SheetTask

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(task.title).fontWeight(.medium).lineLimit(1)
                Spacer(minLength: 0)
                if let due = task.dueDate { DueLabel(date: due) }
            }
            HStack(spacing: 8) {
                PhaseLabel(phase: task.phase)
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
                Text(store.countTitle).font(.headline)
                Spacer()
                if let urgency = store.urgencySummary {
                    Text(urgency).font(.subheadline).foregroundStyle(.secondary)
                }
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
        .frame(width: 290)
        .background(.regularMaterial)
    }
}
