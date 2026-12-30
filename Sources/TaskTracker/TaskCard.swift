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
            HStack(spacing: 6) {
                if store.busy.contains(task.key) {
                    ProgressView().controlSize(.mini).frame(width: 15, height: 13)
                } else {
                    DriveGlyph(linked: state.hasOutput)
                }
                if state.hasOutput { Text("Output") }
            }
            .padding(.horizontal, 8)
            .frame(minHeight: 28)
        }
        .buttonStyle(HoverButtonStyle())
        .disabled(store.busy.contains(task.key))
        .help(state.hasOutput ? "Buka folder output" : "Hubungkan folder output (opsional)")
        .accessibilityLabel(state.hasOutput ? "Buka folder output" : "Hubungkan folder output")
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

/// The task in focus: what it is, when it is due, and the one next action.
struct TaskCard: View {
    @Environment(TaskStore.self) private var store
    let task: SheetTask
    @StateObject private var confirmingReset = Local(false)

    private var started: Bool { store.state(task).startedAt != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                PhaseLabel(phase: task.phase).font(.callout.weight(.medium))
                Spacer()
                moreMenu
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(task.title)
                    .font(.system(size: 20, weight: .semibold))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                schedule
                Text([task.sourceName, task.platform, task.format].filter { !$0.isEmpty }.joined(separator: " · "))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .help("\(task.sourceName), tab \(task.tab), baris \(task.row)")
                if task.phase == .notShot {
                    Text("Menunggu shoot oleh \(task.vg)").foregroundStyle(.secondary)
                }
                if task.phase == .staticRevision {
                    Text("Menunggu AD approve static").foregroundStyle(.secondary)
                }
            }

            if started { WorkTime(task: task) }
            nextAction
            tools
            if store.state(task).outputFolderId != nil { CommentsSection(task: task) }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
        .contextMenu { actions }
        .confirmationDialog("Reset timer untuk \(task.title)?", isPresented: $confirmingReset.value) {
            Button("Reset timer", role: .destructive) { store.resetTimer(task) }
        } message: {
            Text("Waktu pengerjaan \(store.elapsedText(task) ?? "") akan dihapus. Status di Sheet tidak berubah.")
        }
    }

    @ViewBuilder private var schedule: some View {
        HStack(spacing: 12) {
            if let due = task.dueDate { DueLabel(date: due, finished: task.phase == .approved) }
            if let upload = task.uploadDate {
                Text("Upload \(Fmt.shortDate(upload))").foregroundStyle(.secondary).fixedSize()
            }
        }
    }

    @ViewBuilder private var nextAction: some View {
        let change = task.nextChange
        if !started && task.phase != .approved {
            Button { store.start(task) } label: {
                Label(task.startLabel, systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(InkButtonStyle())
            .help(change.flatMap { $0.isStart ? "Mulai timer dan ubah Status Visual jadi \($0.value)" : nil } ?? "Mulai timer")
        } else if let change, change.isStart {
            // Static was approved, or the sheet has no status yet, for example after a failed write.
            if store.state(task).finishedAt == nil { statusButton("Ubah ke \(change.value)", change) }
        } else if let change {
            statusButton("Pindah ke \(change.value)", change)
        }
    }

    private func statusButton(_ title: String, _ change: StatusChange) -> some View {
        Button { Task { await store.changeStatus(task, change) } } label: {
            Text(title).frame(maxWidth: .infinity)
        }
        .buttonStyle(InkButtonStyle())
        .help("Mengubah Status Visual di Google Sheet")
        .disabled(store.busy.contains(task.key) || !change.applies(to: task))
    }

    private var tools: some View {
        ViewThatFits(in: .horizontal) {
            toolRow(planTitle: "Editorial Plan")
            toolRow(planTitle: "EP")
        }
        .padding(.horizontal, -8)
    }

    private func toolRow(planTitle: String) -> some View {
        HStack(spacing: 4) {
            if let plan = task.editorialPlanURL.flatMap(URL.init(string:)) {
                Link(destination: plan) {
                    Label(planTitle, systemImage: "doc.text").padding(.horizontal, 8).frame(minHeight: 28)
                }
                .buttonStyle(HoverButtonStyle())
                .help("Buka Editorial Plan")
                .accessibilityLabel("Buka Editorial Plan")
            }
            OutputButton(task: task)
            Spacer(minLength: 0)
            if task.phase == .revision {
                Text("Draft \(store.draftCount(task))").fontWeight(.semibold).monospacedDigit().contentTransition(.numericText())
                IconButton(title: "Tambah draft", systemImage: "plus") { withAnimation { store.addDraft(task) } }
            }
        }
        .lineLimit(1)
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

/// Working time as large figures with small units: 21j 11m.
private struct WorkTime: View {
    @Environment(TaskStore.self) private var store
    let task: SheetTask

    var body: some View {
        TimelineView(.everyMinute) { _ in
            let text = store.elapsedText(task) ?? ""
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                text.reduce(Text("")) { line, character in
                    line + (character.isLetter
                        ? Text(String(character)).font(.title3.weight(.medium)).foregroundColor(.secondary)
                        : Text(String(character)).font(.system(size: 34, weight: .semibold).monospacedDigit()))
                }
                Text(store.state(task).finishedAt == nil ? "berjalan" : "selesai").foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Waktu pengerjaan \(text)")
        }
    }
}
