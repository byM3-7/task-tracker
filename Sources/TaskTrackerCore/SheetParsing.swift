import Foundation

public struct SheetCell: Sendable, Hashable {
    public var text: String
    public var link: String?
    public init(_ text: String, link: String? = nil) {
        self.text = text
        self.link = link
    }
}

/// Column positions found from the header row.
public struct ColumnMap: Sendable, Equatable {
    public var title: Int?
    public var editorialPlan: Int?
    public var vg: Int?
    public var shoot: Int?
    public var editor: Int?
    public var statusVisual: Int?
    public var progress: Int?
    public var due: Int?
    public var upload: Int?
    public var platform: Int?
    public var format: Int?

    public var isUsable: Bool { title != nil && editor != nil }
    /// The full task layout. Logs, calendars and older layouts lack at least one of these.
    public var isTaskList: Bool { isUsable && statusVisual != nil && progress != nil }

    static func normalize(_ s: String) -> String {
        s.lowercased()
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    public static func from(header: [String]) -> ColumnMap {
        var m = ColumnMap()
        for (i, raw) in header.enumerated() {
            let h = normalize(raw)
            if h.isEmpty { continue }
            if m.title == nil, h.contains("content title") || h == "title" || h == "judul" || h.hasPrefix("judul ") { m.title = i }
            else if m.editorialPlan == nil, h.contains("link ep") || h.contains("editorial plan") || h == "ep" { m.editorialPlan = i }
            else if m.vg == nil, h == "vg" { m.vg = i }
            else if m.shoot == nil, h == "shoot" { m.shoot = i }
            else if m.editor == nil, h == "editor" { m.editor = i }
            else if m.statusVisual == nil, h.hasPrefix("status visual") { m.statusVisual = i }
            else if m.progress == nil, h.contains("content progress") || h == "progress" { m.progress = i }
            else if m.due == nil, h.hasPrefix("due") || h.hasPrefix("deadline") { m.due = i }
            else if m.upload == nil, h.hasPrefix("upload") { m.upload = i }
            else if m.platform == nil, h == "platform" { m.platform = i }
            else if m.format == nil, h == "format" { m.format = i }
        }
        return m
    }
}

public enum SheetParser {
    public static func phase(statusVisual: String, progress: String, vg: String, shoot: String) -> TaskPhase {
        let s = statusVisual.lowercased()
        let p = progress.lowercased()
        let still = s.contains("static")
        if s.contains("approved") && !still || ["approved", "output done", "uploaded"].contains(where: { p.contains($0) }) {
            return .approved
        }
        if still {
            // An approved still image is a step on the way: the video still has to be made.
            if s.contains("approved") { return .staticApproved }
            if s.contains("revisi") { return .staticRevision }
            if s.contains("wip") { return .staticWip }
        }
        if s.contains("revisi") { return .revision }
        if s.contains("wip") { return .wip }
        let vgName = vg.trimmingCharacters(in: .whitespacesAndNewlines)
        let vgFilled = !vgName.isEmpty && vgName != "-"
        let shot = shoot.lowercased().contains("done")
        if vgFilled && !shot { return .notShot }
        return .todo
    }

    /// True when one of the first rows is a task list header.
    public static func isTaskList(_ rows: [[SheetCell]]) -> Bool {
        rows.prefix(5).contains { ColumnMap.from(header: $0.map(\.text)).isTaskList }
    }

    public static func editorMatches(_ cell: String, editor: String) -> Bool {
        let target = editor.trimmingCharacters(in: .whitespaces).lowercased()
        guard !target.isEmpty else { return false }
        return cell.split(whereSeparator: { ",/&+".contains($0) || $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .contains(target)
    }

    public static func taskKey(spreadsheetId: String, gid: Int, title: String) -> String {
        "\(spreadsheetId)/\(gid)/\(ColumnMap.normalize(title))"
    }

    /// Turns raw grid rows into the editor's tasks. Header is searched in the first 5 rows.
    public static func tasks(
        rows: [[SheetCell]],
        spreadsheetId: String,
        sourceName: String,
        tab: String,
        gid: Int,
        editor: String
    ) -> [SheetTask] {
        guard let headerIndex = rows.prefix(5).firstIndex(where: { ColumnMap.from(header: $0.map(\.text)).isUsable })
        else { return [] }
        let map = ColumnMap.from(header: rows[headerIndex].map(\.text))
        var seen = Set<String>()
        var out: [SheetTask] = []

        for (offset, row) in rows.enumerated() where offset > headerIndex {
            func cell(_ i: Int?) -> SheetCell? { i.flatMap { $0 < row.count ? row[$0] : nil } }
            func text(_ i: Int?) -> String { cell(i)?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }

            let title = text(map.title)
            guard !title.isEmpty, editorMatches(text(map.editor), editor: editor) else { continue }

            var key = taskKey(spreadsheetId: spreadsheetId, gid: gid, title: title)
            if seen.contains(key) { key += "#\(offset + 1)" }
            seen.insert(key)

            let status = text(map.statusVisual)
            let progress = text(map.progress)
            let vg = text(map.vg)
            let shoot = text(map.shoot)
            let epLink = cell(map.editorialPlan)?.link
                ?? (text(map.editorialPlan).hasPrefix("http") ? text(map.editorialPlan) : nil)
            let due = text(map.due)

            out.append(SheetTask(
                key: key,
                spreadsheetId: spreadsheetId,
                sourceName: sourceName,
                tab: tab,
                gid: gid,
                row: offset + 1,
                title: title,
                statusVisual: status,
                progress: progress,
                due: due,
                dueDate: Fmt.indonesianDate(due),
                upload: text(map.upload),
                platform: text(map.platform),
                format: text(map.format),
                editorialPlanURL: epLink,
                vg: vg,
                shoot: shoot,
                statusColumn: map.statusVisual.map(Fmt.columnLetter),
                phase: phase(statusVisual: status, progress: progress, vg: vg, shoot: shoot)
            ))
        }
        return out
    }

    public static func sorted(_ tasks: [SheetTask]) -> [SheetTask] {
        tasks.sorted { a, b in
            if a.phase.order != b.phase.order { return a.phase.order < b.phase.order }
            switch (a.dueDate, b.dueDate) {
            case let (x?, y?) where x != y: return x < y
            case (nil, _?): return false
            case (_?, nil): return true
            default: return a.title < b.title
            }
        }
    }
}
