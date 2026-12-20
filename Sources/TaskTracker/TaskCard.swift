import AppKit
import SwiftUI
import TaskTrackerCore

struct PhaseBadge: View {
    let phase: TaskPhase

    var color: Color {
        switch phase {
        case .revision: .orange
        case .wip: .blue
        case .todo: .gray
        case .notShot: .purple
        case .approved: .green
        }
    }

    var body: some View {
        Text(phase.label)
            .font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }
}

/// Drive-style glyph: grey with a "+" when no output folder, coloured when one is linked.
struct DriveGlyph: View {
    let linked: Bool

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Image(systemName: linked ? "triangle.fill" : "triangle")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(linked
                    ? AnyShapeStyle(LinearGradient(colors: [.green, .yellow, .blue], startPoint: .topLeading, endPoint: .bottomTrailing))
                    : AnyShapeStyle(Color.secondary))
            if !linked {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white, Color.accentColor)
                    .offset(x: 4, y: 3)
            }
        }
        .frame(width: 18, height: 16)
    }
}

struct OutputButton: View {
    @Environment(TaskStore.self) private var store
    let task: SheetTask
    @StateObject private var showPopover = Local(false)
    @StateObject private var link = Local("")

    var body: some View {
        let state = store.state(task)
        Button {
            if let url = state.outputURL.flatMap(URL.init(string:)) {
                NSWorkspace.shared.open(url)
            } else {
                showPopover.value = true
            }
        } label: {
            if store.busy.contains(task.key) {
                ProgressView().controlSize(.mini).frame(width: 18, height: 16)
            } else {
                DriveGlyph(linked: state.hasOutput)
            }
        }
        .buttonStyle(.plain)
        .help(state.hasOutput ? "Buka folder output" : "Hubungkan folder output")
        .popover(isPresented: $showPopover.value, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Input Link Output").font(.headline)
                TextField("Tempel link folder Google Drive", text: $link.value)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 280)
                    .onSubmit(save)
                HStack {
                    if store.source(for: task)?.outputParentFolderId?.isEmpty == false {
                        Button("Buat folder otomatis") {
                            showPopover.value = false
                            Task { await store.createOutputFolder(task) }
                        }
                    }
                    Spacer()
                    Button("Simpan", action: save)
                        .keyboardShortcut(.defaultAction)
                        .disabled(link.value.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .padding(14)
        }
    }

    private func save() {
        if store.setOutputLink(task, link.value) {
            link.value = ""
            showPopover.value = false
        }
    }
}

struct CommentsSection: View {
    @Environment(TaskStore.self) private var store
    let task: SheetTask
    @StateObject private var expanded = Local(false)

    var body: some View {
        DisclosureGroup(isExpanded: $expanded.value) {
            VStack(alignment: .leading, spacing: 6) {
                if store.loadingComments.contains(task.key) {
                    ProgressView().controlSize(.small)
                } else if let list = store.comments[task.key] {
                    if list.isEmpty {
                        Text("Belum ada komentar di file output.").font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(list) { c in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(c.draft.map { "Draft \($0)" } ?? c.fileName)
                                    .font(.system(size: 10, weight: .semibold))
                                Text("· \(c.author)").font(.system(size: 10))
                                if let d = c.created { Text("· \(Fmt.dateTime(d))").font(.system(size: 10)) }
                                if c.resolved { Image(systemName: "checkmark.circle").font(.system(size: 9)) }
                            }
                            .foregroundStyle(.secondary)
                            Text(c.text).font(.system(size: 11)).textSelection(.enabled)
                        }
                    }
                    Button("Muat ulang") { Task { await store.loadComments(task) } }
                        .buttonStyle(.link).font(.caption)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 4)
        } label: {
            Text("Komentar Drive").font(.caption)
        }
        .onChange(of: expanded.value) { _, open in
            if open, store.comments[task.key] == nil { Task { await store.loadComments(task) } }
        }
    }
}

struct TaskCard: View {
    @Environment(TaskStore.self) private var store
    let task: SheetTask

    var body: some View {
        let state = store.state(task)
        let started = state.startedAt != nil

        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(task.title)
                    .font(.system(size: 13, weight: .semibold))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                PhaseBadge(phase: task.phase)
            }

            if !started && task.phase != .approved {
                Button { store.start(task) } label: {
                    Text("Start").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            HStack(spacing: 10) {
                if let elapsed = store.elapsedText(task) {
                    Label(elapsed, systemImage: state.finishedAt == nil ? "clock" : "checkmark.circle")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                }
                OutputButton(task: task)
                if let ep = task.editorialPlanURL.flatMap(URL.init(string:)) {
                    Link("EP", destination: ep).font(.system(size: 11, weight: .semibold))
                }
                Spacer()
                if let due = task.dueDate {
                    Text("Due \(Fmt.shortDate(due))").font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }

            Text([task.sourceName, task.tab, task.platform, task.format].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            if task.phase == .notShot {
                Label("Belum shoot — VG: \(task.vg)", systemImage: "video.slash")
                    .font(.system(size: 11)).foregroundStyle(.purple)
            }

            if task.phase == .wip {
                Button {
                    Task { await store.moveToRevision(task) }
                } label: {
                    Label("Pindah ke Revisi Video", systemImage: "arrow.right.circle")
                }
                .controlSize(.small)
                .disabled(store.busy.contains(task.key) || task.statusColumn == nil)
            }

            if task.phase == .revision {
                HStack(spacing: 6) {
                    Text("Draft \(store.draftCount(task))").font(.system(size: 11, weight: .medium))
                    Button { store.addDraft(task) } label: { Image(systemName: "plus") }
                        .controlSize(.mini)
                        .help("Tambah draft")
                }
            }

            if state.outputFolderId != nil {
                CommentsSection(task: task)
            }
        }
        .padding(10)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 9))
        .contextMenu {
            Button("Salin judul") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(task.title, forType: .string)
            }
            if started { Button("Reset timer") { store.resetTimer(task) } }
            if started && state.finishedAt == nil { Button("Tandai selesai (lokal)") { store.markFinished(task) } }
            if state.hasOutput { Button("Lepas link output") { store.clearOutput(task) } }
        }
    }
}
