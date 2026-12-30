import AppKit
import SwiftUI
import TaskTrackerCore

// The menu bar panel has its own look, separate from Theme, which belongs to the main panel and the widget.

enum MenuStyle {
    static let accent = Color(nsColor: .systemIndigo)
}

/// Monogram on a light tile, for the panel header.
struct MenuMark: View {
    var body: some View {
        Image(nsImage: MenuBarIcon.image)
            .renderingMode(.template)
            .foregroundStyle(.black)
            .frame(width: 24, height: 24)
            .background(
                LinearGradient(colors: [Color(red: 0.99, green: 0.98, blue: 1), Color(red: 0.86, green: 0.84, blue: 0.97)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 5.5)
            )
            .frame(width: 30, height: 30)
            .accessibilityHidden(true)
    }
}

/// Sections of the menu bar list.
enum MenuGroup: String, CaseIterable {
    case running = "Sedang berjalan"
    case todo = "Belum mulai"
    case check = "Perlu dicek"

    init(_ task: SheetTask) {
        switch task.phase {
        case _ where task.statusColumn == nil: self = .check
        case .revision, .wip, .staticApproved, .staticWip, .staticRevision: self = .running
        case .todo, .notShot, .approved: self = task.statusVisual.isEmpty ? .todo : .check
        }
    }

    var color: Color {
        switch self {
        case .running: MenuStyle.accent
        case .todo: .secondary
        case .check: .orange
        }
    }
}

/// Open row, pending action and link editor of the menu bar list. Shared, so a pending action survives closing the panel.
@MainActor
final class MenuBarControls: ObservableObject {
    static let shared = MenuBarControls()
    static let delay: Duration = .seconds(4)

    enum Action: Equatable {
        case change(StatusChange)
        case finish

        var message: String {
            switch self {
            case .change(let change): "Menulis \(change.value) ke sheet…"
            case .finish: "Menandai selesai (lokal)…"
            }
        }
    }

    struct Pending: Equatable {
        let key: String
        let action: Action
    }

    @Published var expanded: String?
    @Published var hovered: String?
    @Published var confirming: String?
    @Published var editingLink: String?
    @Published var link = ""
    @Published private(set) var pending: Pending?
    private var timer: Task<Void, Never>?

    /// Waits a few seconds before acting, so a misclick can be cancelled without writing anything.
    func schedule(_ action: Action, for task: SheetTask, store: TaskStore) {
        guard pending == nil else { return }
        confirming = nil
        pending = Pending(key: task.key, action: action)
        timer = Task {
            try? await Task.sleep(for: Self.delay)
            // The store skips a task that is busy, so wait for it instead of losing the click.
            while !Task.isCancelled, store.isRefreshing || store.busy.contains(task.key) {
                try? await Task.sleep(for: .milliseconds(500))
            }
            guard !Task.isCancelled else { return }
            pending = nil
            switch action {
            case .change(let change) where change.isStart && store.state(task).startedAt == nil: store.start(task)
            case .change(let change): await store.changeStatus(task, change)
            case .finish: store.markFinished(task)
            }
        }
    }

    func cancel() {
        timer?.cancel()
        pending = nil
    }
}

/// A task in the menu bar: one action, details on click, quick links on hover.
struct MenuTaskRow: View {
    @Environment(TaskStore.self) private var store
    @ObservedObject var controls: MenuBarControls
    let task: SheetTask

    private var state: TaskLocalState { store.state(task) }
    private var expanded: Bool { controls.expanded == task.key }
    private var hovered: Bool { controls.hovered == task.key }
    private var pending: MenuBarControls.Pending? { controls.pending.flatMap { $0.key == task.key ? $0 : nil } }
    private var openComments: [DraftComment] { (store.comments[task.key] ?? []).filter { !$0.resolved } }
    private var planURL: URL? { task.editorialPlanURL.flatMap(URL.init(string:)) }
    private var outputURL: URL? { state.outputURL.flatMap(URL.init(string:)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Circle().fill(tint).frame(width: 7, height: 7)
                Text(task.title)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .lineLimit(expanded ? 3 : 1)
                    .help(task.title)
                Spacer(minLength: 6)
                if pending == nil { primaryAction }
            }

            HStack(spacing: 6) {
                SourceTag(name: task.sourceName).lineLimit(1).layoutPriority(-1)
                MenuDueBadge(date: task.dueDate, text: task.due).lineLimit(1)
                progressInfo
                Spacer(minLength: 0)
                if hovered && !expanded { quickLinks }
            }
            .padding(.leading, 15)

            if expanded { detail.padding(.leading, 15) }
            if controls.confirming == task.key, let change = task.nextChange, change.isStart { startConfirmation(change) }
            if let pending { undoBar(pending) }
        }
        .padding(9)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(expanded || hovered ? MenuStyle.accent.opacity(expanded ? 0.35 : 0.2) : Color.primary.opacity(0.07), lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onHover { inside in
            if inside { controls.hovered = task.key } else if hovered { controls.hovered = nil }
        }
        .onTapGesture(perform: toggle)
        .accessibilityAction(named: expanded ? "Tutup detail" : "Tampilkan detail", toggle)
    }

    private func toggle() {
        withAnimation(.easeInOut(duration: 0.15)) { controls.expanded = expanded ? nil : task.key }
        controls.editingLink = nil
        if expanded, state.outputFolderId != nil, store.comments[task.key] == nil {
            Task { await store.loadComments(task) }
        }
    }

    private var tint: Color {
        if task.statusColumn == nil { return .orange }
        switch task.phase {
        case .wip, .staticWip: return MenuStyle.accent
        case .revision, .staticRevision: return .orange
        case .staticApproved: return .teal
        case .approved: return .green
        case .todo, .notShot: return task.statusVisual.isEmpty ? .secondary : .purple
        }
    }

    // MARK: Action

    @ViewBuilder private var primaryAction: some View {
        let blocked = controls.pending != nil || store.busy.contains(task.key)
        if let change = task.nextChange, change.isStart {
            if state.finishedAt == nil {
                Button {
                    if task.phase == .notShot {
                        withAnimation(.easeInOut(duration: 0.15)) { controls.confirming = task.key }
                    } else {
                        controls.schedule(.change(change), for: task, store: store)
                    }
                } label: {
                    Label(task.startLabel, systemImage: "play.fill").font(.caption.weight(.medium))
                }
                .buttonStyle(.borderedProminent)
                .tint(MenuStyle.accent)
                .controlSize(.small)
                .disabled(blocked || !store.isConnected)
                .help("Mulai timer dan tulis \(change.value) ke sheet")
            }
        } else if let change = task.nextChange {
            Button { controls.schedule(.change(change), for: task, store: store) } label: {
                Label(change == .reviseStatic ? "Revisi Static" : "Revisi", systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption.weight(.medium))
            }
            .buttonStyle(.bordered)
            .tint(.orange)
            .controlSize(.small)
            .disabled(blocked || !store.isConnected)
            .help("Tulis \(change.value) ke sheet")
        } else if task.phase == .staticRevision {
            Text("Tunggu AD")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .help("Revisi Static: lanjut ke WIP Video setelah AD mengubahnya jadi Static Approved.")
        } else if task.phase == .revision, state.finishedAt == nil {
            Button { controls.schedule(.finish, for: task, store: store) } label: {
                Label("Selesai", systemImage: "checkmark.circle.fill").font(.caption.weight(.medium))
            }
            .buttonStyle(.bordered)
            .tint(.green)
            .controlSize(.small)
            .disabled(blocked || state.startedAt == nil)
            .help(state.startedAt == nil ? "Timer tugas ini belum pernah dimulai di Mac ini" : "Hentikan timer (lokal). Status di Sheet tidak berubah.")
        }
    }

    // MARK: Second line

    @ViewBuilder private var progressInfo: some View {
        if let start = state.startedAt {
            let running = state.finishedAt == nil
            HStack(spacing: 4) {
                Circle().fill(running ? Color.green : .secondary).frame(width: 5, height: 5)
                Text(running ? "Mulai \(start.formatted(date: .omitted, time: .shortened))" : "Selesai \(store.elapsedText(task) ?? "")")
            }
            .font(.caption2.monospacedDigit().weight(.medium))
            .foregroundStyle(running ? Color.green : .secondary)
            .fixedSize()
            .help("Mulai \(Fmt.dateTime(start)), waktu pengerjaan \(store.elapsedText(task) ?? "")")
        } else if task.phase == .notShot {
            Text("Belum shoot")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.orange)
                .fixedSize()
                .help("Menunggu shoot oleh \(task.vg)")
        } else if task.phase == .wip || task.phase == .staticWip {
            Image(systemName: "clock.badge.questionmark")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .help("Tanpa waktu mulai")
        } else if task.phase == .revision {
            HStack(spacing: 6) {
                Text("Draft \(store.draftCount(task))")
                if !openComments.isEmpty {
                    Label("\(openComments.count)", systemImage: "text.bubble").help("Komentar Drive belum selesai")
                }
            }
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)
            .fixedSize()
        }
    }

    private var quickLinks: some View {
        HStack(spacing: 2) {
            if let planURL {
                Link(destination: planURL) { quickIcon("doc.text") }
                    .help("Buka Editorial Plan")
                    .accessibilityLabel("Buka Editorial Plan")
            }
            if let outputURL {
                Link(destination: outputURL) { quickIcon("folder") }
                    .help("Buka folder output")
                    .accessibilityLabel("Buka folder output")
            }
            Button(action: copyTitle) { quickIcon("doc.on.doc") }
                .help("Salin judul")
                .accessibilityLabel("Salin judul")
        }
        .buttonStyle(.plain)
    }

    private func quickIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(width: 22, height: 20)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
    }

    // MARK: Details

    private var detail: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if let planURL {
                    Link(destination: planURL) {
                        HStack(spacing: 3) {
                            Text("EP")
                            Image(systemName: "arrow.up.right").font(.system(size: 8, weight: .bold))
                        }
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(MenuStyle.accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(MenuStyle.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                    .help("Buka Editorial Plan")
                    .accessibilityLabel("Buka Editorial Plan")
                }

                outputLink

                if task.phase == .revision {
                    Button { store.addDraft(task) } label: {
                        Label("Draft \(store.draftCount(task) + 1)", systemImage: "plus").font(.caption2.weight(.medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Tambah hitungan draft (lokal)")
                }

                Spacer(minLength: 0)

                Button(action: copyTitle) {
                    Label("Salin", systemImage: "doc.on.doc").font(.caption2.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Salin judul")
            }

            if controls.editingLink == task.key { linkEditor }

            if let latest = openComments.last {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        Image(systemName: "text.bubble")
                        Text(latest.draft.map { "Draft \($0)" } ?? latest.fileName).fontWeight(.semibold)
                        if openComments.count > 1 {
                            Text("· \(openComments.count - 1) komentar lain di panel").foregroundStyle(.tertiary)
                        }
                    }
                    Text(latest.text).lineLimit(3).textSelection(.enabled)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
            }
        }
    }

    private var outputLink: some View {
        HStack(spacing: 6) {
            if let outputURL {
                Link(destination: outputURL) { MenuDriveMark(linked: true) }
                    .help("Buka folder output")
                    .accessibilityLabel("Buka folder output")
            } else {
                Button {
                    if store.source(for: task)?.outputParentFolderId?.isEmpty == false {
                        Task { await store.createOutputFolder(task) }
                    } else {
                        editLink()
                    }
                } label: { MenuDriveMark(linked: false) }
                .disabled(store.busy.contains(task.key) || !store.isConnected)
                .help("Hubungkan folder output")
                .accessibilityLabel("Hubungkan folder output")
            }
            Button(action: editLink) { Image(systemName: "pencil").font(.caption2) }
                .help("Ubah link folder output")
                .accessibilityLabel("Ubah link folder output")
        }
        .buttonStyle(.plain)
    }

    private var linkEditor: some View {
        HStack(spacing: 6) {
            TextField("Tempel link folder Google Drive", text: $controls.link)
                .textFieldStyle(.roundedBorder)
                .onSubmit(saveLink)
            Button("Batal") { controls.editingLink = nil }
            Button("Simpan", action: saveLink)
                .disabled(controls.link.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .font(.caption)
        .controlSize(.small)
    }

    private func editLink() {
        controls.link = state.outputURL ?? ""
        controls.editingLink = controls.editingLink == task.key ? nil : task.key
    }

    private func saveLink() {
        if store.setOutputLink(task, controls.link) { controls.editingLink = nil }
    }

    // MARK: Confirm and undo

    private func startConfirmation(_ change: StatusChange) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Shoot belum Done di sheet.", systemImage: "exclamationmark.triangle.fill")
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Batal") { controls.confirming = nil }.buttonStyle(.bordered)
                Button("Tetap mulai") { controls.schedule(.change(change), for: task, store: store) }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
            }
            .controlSize(.small)
        }
        .font(.caption)
        .foregroundStyle(.orange)
        .padding(8)
        .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
    }

    private func undoBar(_ pending: MenuBarControls.Pending) -> some View {
        HStack(spacing: 6) {
            ProgressView().controlSize(.mini)
            Text(pending.action.message)
            Spacer(minLength: 4)
            Button("Batalkan") { controls.cancel() }.buttonStyle(.borderless).fontWeight(.semibold)
        }
        .font(.caption)
        .foregroundStyle(MenuStyle.accent)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(MenuStyle.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
    }

    private func copyTitle() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(task.title, forType: .string)
    }
}

private struct SourceTag: View {
    let name: String

    var body: some View {
        Text(name)
            .font(.caption2.weight(.bold))
            .foregroundStyle(MenuStyle.accent)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(MenuStyle.accent.opacity(0.09), in: Capsule())
    }
}

private struct MenuDueBadge: View {
    let date: Date?
    let text: String

    var body: some View {
        let days = date.map { Fmt.daysUntil($0) }
        let urgent = days.map { $0 <= 0 } ?? false
        let look = look(days)
        HStack(spacing: 4) {
            Image(systemName: look.icon)
            Text(label(days))
        }
        .font(.caption2.weight(urgent ? .semibold : .regular))
        .foregroundStyle(look.color)
        .padding(.horizontal, 6)
        .padding(.vertical, 2.5)
        .background(look.color.opacity(date == nil ? 0.05 : 0.1), in: RoundedRectangle(cornerRadius: 5))
    }

    private func label(_ days: Int?) -> String {
        guard let date, let days else { return text.isEmpty ? "Tanpa deadline" : text }
        return days < 0 ? "Lewat (\(Fmt.shortDate(date)))" : Fmt.dueLabel(date)
    }

    private func look(_ days: Int?) -> (icon: String, color: Color) {
        switch days {
        case let d? where d < 0: ("exclamationmark.circle.fill", .red)
        case 0?: ("flame.fill", .orange)
        case 1?: ("clock.fill", .yellow)
        default: ("calendar", .secondary)
        }
    }
}

/// Outlined Drive mark: green when a folder is linked, grey with a "+" when not.
private struct MenuDriveMark: View {
    let linked: Bool

    var body: some View {
        Canvas { context, size in
            let scale = size.width * 0.8 / 87.3
            let origin = CGPoint(x: size.width * 0.1, y: (size.height - 75.6 * scale) / 2)
            let bars: [[(CGFloat, CGFloat)]] = [
                [(29.1, 0), (43.65, 25.2), (14.55, 75.6), (0, 50.4)],
                [(29.1, 0), (58.2, 0), (87.3, 50.4), (58.2, 50.4)],
                [(29.1, 50.4), (87.3, 50.4), (72.75, 75.6), (14.55, 75.6)],
            ]
            for bar in bars {
                var path = Path()
                path.addLines(bar.map { CGPoint(x: origin.x + $0.0 * scale, y: origin.y + $0.1 * scale) })
                path.closeSubpath()
                context.stroke(path, with: .color(linked ? .green : .secondary), style: StrokeStyle(lineWidth: 1.25, lineJoin: .round))
            }
        }
        .frame(width: 20, height: 20)
        .contentShape(Rectangle())
        .overlay(alignment: .bottomTrailing) {
            if !linked {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Color.primary)
                    .background(Color(nsColor: .controlBackgroundColor), in: Circle())
                    .offset(x: 4, y: 3)
            }
        }
    }
}
