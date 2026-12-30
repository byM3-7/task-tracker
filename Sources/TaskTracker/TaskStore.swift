import AppKit
import Foundation
import Observation
import TaskTrackerCore

@MainActor
@Observable
final class TaskStore {
    static let shared = TaskStore()

    var config: AppConfig { didSet { if config != oldValue { saveConfig(); if config.refreshMinutes != oldValue.refreshMinutes { startTimer() } } } }
    private(set) var states: [String: TaskLocalState]
    private(set) var tasks: [SheetTask] = []
    private(set) var hasClient = false
    private(set) var isConnected = false
    private(set) var isRefreshing = false
    private(set) var isSigningIn = false
    private(set) var lastRefresh: Date?
    var errorMessage: String?
    private(set) var comments: [String: [DraftComment]] = [:]
    private(set) var loadingComments: Set<String> = []
    private(set) var busy: Set<String> = []
    var settingsTab: SettingsTab = .account
    /// Task shown in full in the main panel; the most urgent one until the user picks another.
    var focusedTaskKey: String?

    private let api = GoogleAPI()
    private var timerTask: Task<Void, Never>?

    init() {
        config = Persistence.load(AppConfig.self, from: Persistence.configURL) ?? AppConfig()
        states = Persistence.load([String: TaskLocalState].self, from: Persistence.stateURL) ?? [:]
        Task {
            await refreshAuthState()
            await refresh()
        }
        startTimer()
    }

    // MARK: Derived

    var activeTasks: [SheetTask] { tasks.filter { $0.phase != .approved } }
    /// Newest first.
    var finishedTasks: [SheetTask] {
        tasks.filter { $0.phase == .approved }.sorted { ($0.dueDate ?? .distantPast) > ($1.dueDate ?? .distantPast) }
    }

    var focusedTask: SheetTask? { tasks.first { $0.key == focusedTaskKey } ?? activeTasks.first }

    /// Setup is done once an account is connected and at least one sheet is chosen.
    var needsSetup: Bool { tasks.isEmpty && (!isConnected || config.sources.isEmpty || !hasEditorName) }
    var hasEditorName: Bool { !config.editorName.trimmingCharacters(in: .whitespaces).isEmpty }

    var countTitle: String { activeTasks.isEmpty ? "Task Tracker" : "\(activeTasks.count) tugas aktif" }

    var isFirstLoad: Bool { isRefreshing && lastRefresh == nil }

    var lateCount: Int { activeTasks.compactMap(\.dueDate).filter { Fmt.daysUntil($0) < 0 }.count }
    var dueTodayCount: Int { activeTasks.compactMap(\.dueDate).filter { Fmt.daysUntil($0) == 0 }.count }

    func state(_ task: SheetTask) -> TaskLocalState { states[task.key] ?? TaskLocalState() }

    func elapsedText(_ task: SheetTask) -> String? {
        let s = state(task)
        guard let start = s.startedAt else { return nil }
        return Fmt.duration((s.finishedAt ?? Date()).timeIntervalSince(start))
    }

    func source(for task: SheetTask) -> SheetSource? {
        config.sources.first { $0.spreadsheetId == task.spreadsheetId }
    }

    // MARK: Persistence

    private func saveConfig() {
        do { try Persistence.save(config, to: Persistence.configURL) } catch { errorMessage = error.localizedDescription }
    }

    private func update(_ key: String, _ change: (inout TaskLocalState) -> Void) {
        var s = states[key] ?? TaskLocalState()
        change(&s)
        states[key] = s
        do { try Persistence.save(states, to: Persistence.stateURL) } catch { errorMessage = error.localizedDescription }
    }

    private func startTimer() {
        timerTask?.cancel()
        let minutes = max(1, config.refreshMinutes)
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(minutes * 60))
                await self?.refresh()
            }
        }
    }

    // MARK: Auth

    func refreshAuthState() async {
        hasClient = await GoogleAuth.shared.hasClient
        isConnected = await GoogleAuth.shared.isConnected
    }

    func importClient(from url: URL) async {
        do {
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            let client = try OAuthClient.parse(json: Data(contentsOf: url))
            try await GoogleAuth.shared.saveClient(client)
            await refreshAuthState()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func connect() async {
        isSigningIn = true
        defer { isSigningIn = false }
        do {
            try await GoogleAuth.shared.signIn { url in
                await MainActor.run { _ = NSWorkspace.shared.open(url) }
            }
            NSApp.activate()
            await refreshAuthState()
            errorMessage = nil
            await refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func disconnect() async {
        await GoogleAuth.shared.signOut()
        await refreshAuthState()
    }

    // MARK: Refresh

    func refresh() async {
        guard !isRefreshing else { return }
        await refreshAuthState()
        guard isConnected, !config.sources.isEmpty else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        var all: [SheetTask] = []
        var errors: [String] = []
        for source in config.sources {
            do {
                let tabs = source.allTabs ? try await api.taskTabs(source.spreadsheetId) : source.tabs
                if tabs.isEmpty { errors.append("\(source.name): tidak ada tab dengan kolom tugas.") }
                for grid in try await api.grids(source.spreadsheetId, tabs: tabs) {
                    all += SheetParser.tasks(rows: grid.rows, spreadsheetId: source.spreadsheetId, sourceName: source.name,
                                             tab: grid.tab, gid: grid.gid, editor: config.editorName)
                }
            } catch TTError.notConnected {
                await refreshAuthState()
                errorMessage = TTError.notConnected.localizedDescription
                return
            } catch {
                // Keep showing what was read last time instead of dropping the whole sheet.
                all += tasks.filter { $0.spreadsheetId == source.spreadsheetId }
                errors.append("\(source.name): \(error.localizedDescription)")
            }
        }
        tasks = SheetParser.sorted(all)
        lastRefresh = Date()
        errorMessage = errors.isEmpty ? nil : errors.joined(separator: "\n")
        reconcile()
    }

    /// Records finish time when a task turns Approved and logs it to Obsidian once.
    private func reconcile() {
        for task in tasks {
            let s = state(task)
            if task.phase != .approved {
                if !s.seenActive { update(task.key) { $0.seenActive = true } }
                continue
            }
            if s.startedAt != nil, s.finishedAt == nil { update(task.key) { $0.finishedAt = Date() } }
            if !state(task).loggedToObsidian, s.startedAt != nil || s.seenActive {
                logToObsidian(task)
            }
        }
    }

    private func logToObsidian(_ task: SheetTask) {
        guard !config.obsidianLogPath.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        let s = state(task)
        let entry = ObsidianLog.Entry(
            key: task.key,
            title: task.title,
            duration: elapsedText(task) ?? "-",
            link: s.outputURL ?? "-",
            editorialPlan: task.editorialPlanURL ?? "-"
        )
        do {
            try ObsidianLog.append(entry, path: config.obsidianLogPath)
            update(task.key) { $0.loggedToObsidian = true }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: Task actions

    func start(_ task: SheetTask) {
        update(task.key) { $0.startedAt = Date(); $0.finishedAt = nil }
        Task {
            if let change = task.nextChange, change.isStart { await changeStatus(task, change) }
            if !state(task).hasOutput, source(for: task)?.outputParentFolderId?.isEmpty == false {
                await createOutputFolder(task)
            }
        }
    }

    func resetTimer(_ task: SheetTask) {
        update(task.key) { $0.startedAt = nil; $0.finishedAt = nil }
    }

    func markFinished(_ task: SheetTask) {
        update(task.key) { s in
            if s.startedAt != nil, s.finishedAt == nil { s.finishedAt = Date() }
        }
        if !state(task).loggedToObsidian { logToObsidian(task) }
    }

    func addDraft(_ task: SheetTask) {
        update(task.key) { $0.draftCount = max($0.draftCount, 1) + 1 }
    }

    func draftCount(_ task: SheetTask) -> Int { max(state(task).draftCount, 1) }

    func createOutputFolder(_ task: SheetTask) async {
        guard let parent = source(for: task)?.outputParentFolderId, !parent.isEmpty else {
            errorMessage = "Folder output untuk \(task.sourceName) belum diatur di Pengaturan."
            return
        }
        busy.insert(task.key)
        defer { busy.remove(task.key) }
        do {
            let folder = try await api.ensureFolder(named: Fmt.folderName(task.title), in: parent)
            update(task.key) {
                $0.outputFolderId = folder.id
                $0.outputURL = folder.webViewLink ?? Fmt.driveFolderURL(folder.id)
            }
        } catch {
            errorMessage = "Gagal membuat folder output: \(error.localizedDescription)"
        }
    }

    func setOutputLink(_ task: SheetTask, _ input: String) -> Bool {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let folderId = Fmt.driveFolderId(from: trimmed)
        guard folderId != nil || trimmed.hasPrefix("http") else {
            errorMessage = "Link output tidak dikenali."
            return false
        }
        update(task.key) {
            $0.outputFolderId = folderId
            $0.outputURL = trimmed.hasPrefix("http") ? trimmed : Fmt.driveFolderURL(folderId!)
        }
        return true
    }

    func clearOutput(_ task: SheetTask) {
        update(task.key) { $0.outputFolderId = nil; $0.outputURL = nil }
        comments[task.key] = nil
    }

    /// Writes the status to the sheet: empty -> WIP Video -> Revisi Video. Motion content goes through the Static steps first.
    func changeStatus(_ task: SheetTask, _ change: StatusChange) async {
        guard !busy.contains(task.key) else { return }
        busy.insert(task.key)
        defer { busy.remove(task.key) }
        do {
            let grids = try await api.grids(task.spreadsheetId, tabs: [task.tab])
            let current = grids.flatMap {
                SheetParser.tasks(rows: $0.rows, spreadsheetId: task.spreadsheetId, sourceName: task.sourceName,
                                  tab: $0.tab, gid: $0.gid, editor: config.editorName)
            }
            if let cell = try change.cell(for: task, in: current) {
                try await api.updateCell(task.spreadsheetId, tab: task.tab, a1: cell, value: change.value)
                if change == .revise { update(task.key) { $0.draftCount = max($0.draftCount, 1) } }
            }
            await refresh()
        } catch {
            errorMessage = "Gagal mengubah status jadi \(change.value): \(error.localizedDescription)"
        }
    }

    func loadComments(_ task: SheetTask) async {
        guard let folder = state(task).outputFolderId else { return }
        loadingComments.insert(task.key)
        defer { loadingComments.remove(task.key) }
        do {
            comments[task.key] = try await api.draftComments(folderId: folder)
        } catch {
            errorMessage = "Gagal memuat komentar Drive: \(error.localizedDescription)"
        }
    }

    // MARK: Sources

    func fetchSpreadsheet(_ input: String) async throws -> (id: String, info: GoogleAPI.SpreadsheetInfo) {
        guard let id = Fmt.spreadsheetId(from: input) else { throw TTError.invalidInput("Link Google Sheet tidak dikenali.") }
        return (id, try await api.spreadsheetInfo(id))
    }

    func upsertSource(_ source: SheetSource) {
        if let i = config.sources.firstIndex(where: { $0.spreadsheetId == source.spreadsheetId }) {
            config.sources[i] = source
        } else {
            config.sources.append(source)
        }
        Task { await refresh() }
    }

    func removeSource(_ source: SheetSource) {
        config.sources.removeAll { $0.spreadsheetId == source.spreadsheetId }
        tasks.removeAll { $0.spreadsheetId == source.spreadsheetId }
    }
}
