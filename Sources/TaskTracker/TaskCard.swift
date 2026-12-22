import AppKit
import SwiftUI
import TaskTrackerCore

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
            HStack(spacing: 5) {
                if store.busy.contains(task.key) {
                    ProgressView().controlSize(.mini).frame(width: 15, height: 13)
                } else {
                    DriveGlyph(linked: state.hasOutput)
                }
                Text("Output")
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
        }
        .buttonStyle(HoverButtonStyle())
        .disabled(store.busy.contains(task.key))
        .help(state.hasOutput ? "Buka folder output" : "Hubungkan folder output")
        .popover(isPresented: $showPopover.value, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Folder output").font(.headline)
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
            VStack(alignment: .leading, spacing: 10) {
                if store.loadingComments.contains(task.key) {
                    ProgressView().controlSize(.small)
                } else {
                    if let list = store.comments[task.key] {
                        if list.isEmpty {
                            Text("Belum ada komentar di file output.").font(.callout).foregroundStyle(.secondary)
                        }
                        ForEach(list) { CommentRow(comment: $0) }
                    }
                    Button("Muat ulang komentar") { Task { await store.loadComments(task) } }
                        .buttonStyle(.link)
                        .font(.subheadline)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 6)
        } label: {
            HStack(spacing: 5) {
                Text("Komentar Drive")
                if let count = store.comments[task.key]?.count {
                    Text("\(count)").foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .font(.callout)
        }
        .onChange(of: expanded.value) { _, open in
            if open, store.comments[task.key] == nil { Task { await store.loadComments(task) } }
        }
    }
}

private struct CommentRow: View {
    let comment: DraftComment

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(comment.author).fontWeight(.semibold)
                Text(comment.draft.map { "Draft \($0)" } ?? comment.fileName).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                if comment.resolved {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        .help("Sudah diselesaikan").accessibilityLabel("Sudah diselesaikan")
                }
                if let created = comment.created {
                    Text(Fmt.dateTime(created)).foregroundStyle(.secondary).fixedSize()
                }
            }
            .font(.subheadline)
            .lineLimit(1)
            Text(comment.text)
                .font(.callout)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct TaskCard: View {
    @Environment(TaskStore.self) private var store
    let task: SheetTask
    @StateObject private var confirmingReset = Local(false)

    private var started: Bool { store.state(task).startedAt != nil }
    private var meta: String {
        [task.sourceName, task.tab, task.platform, task.format].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(task.title)
                        .font(.body.weight(.semibold))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if let due = task.dueDate { DueLabel(date: due, finished: task.phase == .approved) }
                }
                Text(meta).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).help(meta)
                if task.phase == .notShot {
                    Text("Menunggu shoot oleh \(task.vg)").font(.subheadline).foregroundStyle(.secondary)
                }
            }

            if !started && task.phase != .approved { startButton }

            HStack(spacing: 4) {
                if started {
                    ElapsedLabel(task: task).fontWeight(.medium).padding(.trailing, 4)
                }
                OutputButton(task: task).padding(.leading, started ? 0 : -6)
                if let plan = task.editorialPlanURL.flatMap(URL.init(string:)) {
                    Link(destination: plan) {
                        Text("EP").padding(.horizontal, 6).padding(.vertical, 4)
                    }
                    .buttonStyle(HoverButtonStyle())
                    .help("Buka Editorial Plan")
                    .accessibilityLabel("Buka Editorial Plan")
                }
                Spacer(minLength: 0)
                moreMenu
            }
            .font(.callout)

            if task.phase == .wip {
                Button { Task { await store.moveToRevision(task) } } label: {
                    Text("Pindah ke Revisi Video")
                }
                .help("Mengubah Status Visual di Google Sheet")
                .disabled(store.busy.contains(task.key) || task.statusColumn == nil)
            }

            if task.phase == .revision {
                HStack(spacing: 8) {
                    Text("Draft \(store.draftCount(task))").fontWeight(.medium).monospacedDigit()
                    Button { store.addDraft(task) } label: {
                        Label("Tambah draft", systemImage: "plus").labelStyle(.iconOnly)
                    }
                    .controlSize(.small)
                    .help("Tambah draft")
                }
                .font(.callout)
            }

            if store.state(task).outputFolderId != nil { CommentsSection(task: task) }
        }
        .padding(12)
        .background(Color(nsColor: .quaternarySystemFill), in: RoundedRectangle(cornerRadius: 10))
        .contextMenu { actions }
        .confirmationDialog("Reset timer untuk \(task.title)?", isPresented: $confirmingReset.value) {
            Button("Reset timer", role: .destructive) { store.resetTimer(task) }
        } message: {
            Text("Waktu pengerjaan \(store.elapsedText(task) ?? "") akan dihapus.")
        }
    }

    /// Filled only where starting makes sense now; a task that is not shot yet gets a quiet button.
    @ViewBuilder private var startButton: some View {
        let button = Button { store.start(task) } label: { Text("Start").frame(maxWidth: .infinity) }
        if task.phase == .notShot { button.buttonStyle(.bordered) } else { button.buttonStyle(.borderedProminent) }
    }

    private var moreMenu: some View {
        Menu { actions } label: {
            Label("Tindakan lain", systemImage: "ellipsis").labelStyle(.iconOnly)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Tindakan lain")
    }

    @ViewBuilder private var actions: some View {
        let state = store.state(task)
        Button("Salin judul") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(task.title, forType: .string)
        }
        if started && state.finishedAt == nil { Button("Tandai selesai (lokal)") { store.markFinished(task) } }
        if state.hasOutput { Button("Lepas link output") { store.clearOutput(task) } }
        if started {
            Divider()
            Button("Reset timer…", role: .destructive) { confirmingReset.value = true }
        }
    }
}
