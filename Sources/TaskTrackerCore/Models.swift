import Foundation

/// One Google Sheet the app reads tasks from.
public struct SheetSource: Codable, Sendable, Identifiable, Hashable {
    public var id: String { spreadsheetId }
    public var spreadsheetId: String
    public var name: String
    /// Reads every visible tab that has the task columns, including tabs added later.
    public var allTabs: Bool
    /// Tab titles to read when `allTabs` is off.
    public var tabs: [String]
    /// Drive folder where output folders for this sheet are created.
    public var outputParentFolderId: String?

    public init(spreadsheetId: String, name: String, allTabs: Bool = true, tabs: [String] = [], outputParentFolderId: String? = nil) {
        self.spreadsheetId = spreadsheetId
        self.name = name
        self.allTabs = allTabs
        self.tabs = tabs
        self.outputParentFolderId = outputParentFolderId
    }

    /// Settings saved before `allTabs` existed keep their hand-picked tabs.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        spreadsheetId = try c.decode(String.self, forKey: .spreadsheetId)
        name = try c.decode(String.self, forKey: .name)
        allTabs = try c.decodeIfPresent(Bool.self, forKey: .allTabs) ?? false
        tabs = try c.decodeIfPresent([String].self, forKey: .tabs) ?? []
        outputParentFolderId = try c.decodeIfPresent(String.self, forKey: .outputParentFolderId)
    }
}

public struct AppConfig: Codable, Sendable, Equatable {
    public var editorName: String = ""
    public var sources: [SheetSource] = []
    /// Empty means finished tasks are not logged.
    public var obsidianLogPath: String = ""
    public var refreshMinutes: Int = 5
    public var widgetOnTop: Bool = false
    public var showFinished: Bool = false

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppConfig()
        editorName = try c.decodeIfPresent(String.self, forKey: .editorName) ?? d.editorName
        sources = try c.decodeIfPresent([SheetSource].self, forKey: .sources) ?? d.sources
        obsidianLogPath = try c.decodeIfPresent(String.self, forKey: .obsidianLogPath) ?? d.obsidianLogPath
        refreshMinutes = try c.decodeIfPresent(Int.self, forKey: .refreshMinutes) ?? d.refreshMinutes
        widgetOnTop = try c.decodeIfPresent(Bool.self, forKey: .widgetOnTop) ?? d.widgetOnTop
        showFinished = try c.decodeIfPresent(Bool.self, forKey: .showFinished) ?? d.showFinished
    }
}

public enum TaskPhase: String, Codable, Sendable, CaseIterable {
    case revision, wip, staticApproved, staticWip, staticRevision, todo, notShot, approved

    public var label: String {
        switch self {
        case .revision: "Revisi Video"
        case .wip: "WIP Video"
        case .staticApproved: "Static Approved"
        case .staticWip: "WIP Static"
        case .staticRevision: "Revisi Static"
        case .todo: "Belum mulai"
        case .notShot: "Belum shoot"
        case .approved: "Approved"
        }
    }

    /// Sort order in the task list: most urgent work first.
    public var order: Int {
        switch self {
        case .revision: 0
        case .wip, .staticApproved, .staticWip: 1
        case .staticRevision: 2 // waiting for the AD
        case .todo: 3
        case .notShot: 4
        case .approved: 5
        }
    }
}

/// A task row read from a sheet, filtered to the configured editor.
public struct SheetTask: Identifiable, Sendable, Hashable {
    public var id: String { key }
    public var key: String
    public var spreadsheetId: String
    public var sourceName: String
    public var tab: String
    public var gid: Int
    public var row: Int
    public var title: String
    public var statusVisual: String
    public var progress: String
    public var due: String
    public var dueDate: Date?
    public var upload: String
    public var uploadDate: Date? { Fmt.indonesianDate(upload) }
    public var platform: String
    public var format: String
    public var editorialPlanURL: String?
    public var vg: String
    public var shoot: String
    /// Column letter of "Status Visual", for writing the status.
    public var statusColumn: String?
    public var phase: TaskPhase

    /// Motion content gets a still image approved by the AD before the video starts.
    public var isMotion: Bool { format.lowercased().contains("motion") }
    /// The one status the app may write next, if any.
    public var nextChange: StatusChange? { StatusChange.allCases.first { $0.applies(to: self) } }

    public var startLabel: String {
        switch nextChange {
        case .startStatic: "Start Static"
        case .start where phase == .staticApproved: "Start Video"
        default: "Start"
        }
    }
}

/// The status changes the app may write to "Status Visual". Approvals are left to the AD.
public enum StatusChange: Sendable, CaseIterable {
    case startStatic, reviseStatic, start, revise

    public var value: String {
        switch self {
        case .startStatic: "WIP Static"
        case .reviseStatic: "Revisi Static"
        case .start: "WIP Video"
        case .revise: "Revisi Video"
        }
    }

    public var isStart: Bool { self == .start || self == .startStatic }

    /// Start only fills an empty status or follows Static Approved, so it never undoes a revision, a final approval
    /// or someone else's entry.
    public func applies(to task: SheetTask) -> Bool {
        guard task.statusColumn != nil else { return false }
        let untouched = task.statusVisual.isEmpty && task.phase != .approved
        switch self {
        case .startStatic: return untouched && task.isMotion
        case .reviseStatic: return task.phase == .staticWip
        case .start: return task.phase == .staticApproved || untouched && !task.isMotion
        case .revise: return task.phase == .wip
        }
    }

    /// Cell to write, looked up in freshly read tasks because rows may have moved. Nil when the status no longer needs this change.
    public func cell(for task: SheetTask, in current: [SheetTask]) throws -> String? {
        guard let now = current.first(where: { $0.key == task.key }) else {
            throw TTError.invalidInput("\(task.title) tidak ditemukan lagi di tab \(task.tab).")
        }
        guard applies(to: now), let column = now.statusColumn else { return nil }
        return "\(column)\(now.row)"
    }
}

/// Data the app keeps locally for a task (never written to the sheet).
public struct TaskLocalState: Codable, Sendable, Equatable {
    public var startedAt: Date?
    public var finishedAt: Date?
    public var draftCount: Int = 0
    public var outputFolderId: String?
    public var outputURL: String?
    public var loggedToObsidian: Bool = false
    public var seenActive: Bool = false

    public init() {}

    public var hasOutput: Bool { outputURL?.isEmpty == false }
}

public struct DriveFile: Sendable, Hashable, Decodable {
    public var id: String
    public var name: String
    public var mimeType: String?
    public var webViewLink: String?
    public var trashed: Bool?

    public var isFolder: Bool { mimeType == "application/vnd.google-apps.folder" }
}

public struct DraftComment: Sendable, Hashable, Identifiable {
    public var id: String
    public var draft: Int?
    public var fileName: String
    public var author: String
    public var text: String
    public var created: Date?
    public var resolved: Bool
}

public enum TTError: LocalizedError, Sendable {
    case noClient
    case notConnected
    case oauth(String)
    case api(Int, String)
    case invalidInput(String)
    case io(String)

    public var errorDescription: String? {
        switch self {
        case .noClient: "OAuth client belum ada. Impor file OAuth Desktop JSON di Pengaturan."
        case .notConnected: "Akun Google belum terhubung."
        case .oauth(let m): "Login Google gagal: \(m)"
        case .api(let code, let m): "Google API error \(code): \(m)"
        case .invalidInput(let m): m
        case .io(let m): m
        }
    }
}
