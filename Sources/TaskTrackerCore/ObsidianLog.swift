import Foundation

/// Appends finished tasks to a Markdown table in the Obsidian vault.
public enum ObsidianLog {
    public static let header = """
    | Nama Tugas | Waktu Pengerjaan | Link | Editorial Plan |
    |---|---:|---|---|
    """

    public struct Entry: Sendable {
        public var key: String
        public var title: String
        public var duration: String
        public var link: String
        public var editorialPlan: String
        public init(key: String, title: String, duration: String, link: String, editorialPlan: String) {
            self.key = key
            self.title = title
            self.duration = duration
            self.link = link
            self.editorialPlan = editorialPlan
        }
    }

    public static func marker(for key: String) -> String {
        let b64 = Data(key.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return "<!-- task-tracker:\(b64) -->"
    }

    static func cell(_ s: String) -> String {
        let t = s.replacingOccurrences(of: "|", with: "\\|")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? "-" : t
    }

    public static func expand(_ path: String) -> URL {
        URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
    }

    /// Returns the new file content, or nil if the task is already logged.
    public static func appending(_ entry: Entry, to content: String) -> String? {
        let titleCell = "| \(cell(entry.title)) |"
        if content.contains(marker(for: entry.key)) { return nil }
        if content.components(separatedBy: .newlines).contains(where: {
            $0.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix(titleCell.lowercased())
        }) { return nil }

        let row = "| \(cell(entry.title)) | \(cell(entry.duration)) | \(cell(entry.link)) | \(cell(entry.editorialPlan)) | \(marker(for: entry.key))"
        var out = content
        let lastLine = content.components(separatedBy: .newlines)
            .last(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty })?
            .trimmingCharacters(in: .whitespaces) ?? ""

        if lastLine.hasPrefix("|") {
            if !out.hasSuffix("\n") { out += "\n" }
        } else {
            if !out.isEmpty { out += out.hasSuffix("\n") ? "\n" : "\n\n" }
            out += header + "\n"
        }
        out += row + "\n"
        return out
    }

    /// Writes the entry. The vault folder must already exist; the file is created if missing.
    @discardableResult
    public static func append(_ entry: Entry, path: String) throws -> Bool {
        let url = expand(path)
        let dir = url.deletingLastPathComponent()
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue else {
            throw TTError.io("Folder log Obsidian tidak ditemukan: \(dir.path). Atur path di Pengaturan.")
        }
        let existing = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        guard let updated = appending(entry, to: existing) else { return false }
        do {
            try updated.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            throw TTError.io("Gagal menulis log Obsidian: \(error.localizedDescription)")
        }
        return true
    }
}
