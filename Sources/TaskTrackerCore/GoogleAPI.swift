import Foundation

/// Sheets v4 + Drive v3 calls used by the app.
public struct GoogleAPI: Sendable {
    public init() {}

    private static let pathAllowed: CharacterSet = {
        var s = CharacterSet.alphanumerics
        s.insert(charactersIn: "-._~!'*:")
        return s
    }()

    static func encodePath(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: pathAllowed) ?? s
    }

    static func quoteTab(_ tab: String) -> String {
        "'\(tab.replacingOccurrences(of: "'", with: "''"))'"
    }

    private func send(_ url: URL, method: String = "GET", json: Any? = nil) async throws -> [String: Any] {
        let token = try await GoogleAuth.shared.token()
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let json {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: json)
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        guard (200..<300).contains(code) else {
            let msg = ((obj["error"] as? [String: Any])?["message"] as? String) ?? String(decoding: data.prefix(300), as: UTF8.self)
            throw TTError.api(code, msg)
        }
        return obj
    }

    private func url(_ base: String, _ query: [String: String] = [:], repeated: [(String, String)] = []) -> URL {
        var c = URLComponents(string: base)!
        let items = query.sorted { $0.key < $1.key }.map { ($0.key, $0.value) } + repeated
        if !items.isEmpty { c.queryItems = items.map { URLQueryItem(name: $0.0, value: $0.1) } }
        // URLComponents leaves "+" alone, which Google reads as a space.
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return c.url!
    }

    // MARK: Sheets

    public struct SpreadsheetInfo: Sendable {
        public var title: String
        /// Visible tabs; hidden ones are archives.
        public var tabs: [String]
    }

    public struct Grid: Sendable {
        public var tab: String
        public var gid: Int
        public var rows: [[SheetCell]]
    }

    public func spreadsheetInfo(_ id: String) async throws -> SpreadsheetInfo {
        let obj = try await send(url("https://sheets.googleapis.com/v4/spreadsheets/\(id)",
                                     ["fields": "properties.title,sheets.properties(title,hidden,sheetType)"]))
        let title = (obj["properties"] as? [String: Any])?["title"] as? String ?? id
        let tabs = (obj["sheets"] as? [[String: Any]] ?? []).compactMap { sheet -> String? in
            guard let p = sheet["properties"] as? [String: Any], p["hidden"] as? Bool != true,
                  p["sheetType"] as? String ?? "GRID" == "GRID" else { return nil }
            return p["title"] as? String
        }
        return SpreadsheetInfo(title: title, tabs: tabs)
    }

    /// Visible tabs whose header has the task columns.
    public func taskTabs(_ id: String) async throws -> [String] {
        let tabs = try await spreadsheetInfo(id).tabs
        return try await grids(id, tabs: tabs, rows: 5).filter { SheetParser.isTaskList($0.rows) }.map(\.tab)
    }

    /// Cell text plus hyperlinks (cell link or rich-text link) for several tabs in one read.
    public func grids(_ id: String, tabs: [String], rows rowLimit: Int = 2000) async throws -> [Grid] {
        guard !tabs.isEmpty else { return [] }
        let fields = "sheets(properties(sheetId,title),data(rowData(values(formattedValue,hyperlink,textFormatRuns(format(link(uri)))))))"
        let obj = try await send(url("https://sheets.googleapis.com/v4/spreadsheets/\(id)", ["fields": fields],
                                     repeated: tabs.map { ("ranges", "\(Self.quoteTab($0))!A1:AD\(rowLimit)") }))
        return (obj["sheets"] as? [[String: Any]] ?? []).map { sheet in
            let properties = sheet["properties"] as? [String: Any]
            let rowData = ((sheet["data"] as? [[String: Any]])?.first?["rowData"] as? [[String: Any]]) ?? []
            let rows: [[SheetCell]] = rowData.map { row in
                (row["values"] as? [[String: Any]] ?? []).map { v in
                    let runLink = (v["textFormatRuns"] as? [[String: Any]])?.lazy.compactMap {
                        (($0["format"] as? [String: Any])?["link"] as? [String: Any])?["uri"] as? String
                    }.first
                    return SheetCell(v["formattedValue"] as? String ?? "", link: (v["hyperlink"] as? String) ?? runLink)
                }
            }
            return Grid(tab: properties?["title"] as? String ?? "", gid: properties?["sheetId"] as? Int ?? 0, rows: rows)
        }
    }

    public func updateCell(_ id: String, tab: String, a1: String, value: String) async throws {
        let range = Self.encodePath("\(Self.quoteTab(tab))!\(a1)")
        _ = try await send(
            url("https://sheets.googleapis.com/v4/spreadsheets/\(id)/values/\(range)", ["valueInputOption": "USER_ENTERED"]),
            method: "PUT",
            json: ["values": [[value]]]
        )
    }

    // MARK: Drive

    private static let fileFields = "id,name,mimeType,webViewLink,trashed"

    private func decodeFile(_ obj: [String: Any]) -> DriveFile? {
        guard let id = obj["id"] as? String else { return nil }
        return DriveFile(id: id, name: obj["name"] as? String ?? "", mimeType: obj["mimeType"] as? String,
                         webViewLink: obj["webViewLink"] as? String, trashed: obj["trashed"] as? Bool)
    }

    public func file(_ id: String) async throws -> DriveFile? {
        let obj = try await send(url("https://www.googleapis.com/drive/v3/files/\(id)",
                                     ["fields": Self.fileFields, "supportsAllDrives": "true"]))
        return decodeFile(obj)
    }

    public func list(query: String) async throws -> [DriveFile] {
        var out: [DriveFile] = []
        var pageToken: String?
        repeat {
            var q = [
                "q": query,
                "fields": "nextPageToken,files(\(Self.fileFields))",
                "pageSize": "200",
                "supportsAllDrives": "true",
                "includeItemsFromAllDrives": "true",
            ]
            if let pageToken { q["pageToken"] = pageToken }
            let obj = try await send(url("https://www.googleapis.com/drive/v3/files", q))
            out += (obj["files"] as? [[String: Any]] ?? []).compactMap(decodeFile)
            pageToken = obj["nextPageToken"] as? String
        } while pageToken != nil
        return out
    }

    static func escapeQuery(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
    }

    public func findFolder(named name: String, in parent: String) async throws -> DriveFile? {
        try await list(query: "'\(parent)' in parents and name = '\(Self.escapeQuery(name))' and mimeType = 'application/vnd.google-apps.folder' and trashed = false").first
    }

    public func createFolder(named name: String, in parent: String) async throws -> DriveFile {
        let obj = try await send(
            url("https://www.googleapis.com/drive/v3/files", ["fields": Self.fileFields, "supportsAllDrives": "true"]),
            method: "POST",
            json: ["name": name, "mimeType": "application/vnd.google-apps.folder", "parents": [parent]]
        )
        guard let f = decodeFile(obj) else { throw TTError.api(0, "Respons pembuatan folder kosong.") }
        return f
    }

    /// Reuses a folder with the same name if one exists, otherwise creates it.
    public func ensureFolder(named name: String, in parent: String) async throws -> DriveFile {
        if let existing = try await findFolder(named: name, in: parent) { return existing }
        return try await createFolder(named: name, in: parent)
    }

    /// Comments on every file in the output folder (and one level of subfolders), labelled by draft number.
    public func draftComments(folderId: String) async throws -> [DraftComment] {
        var files = try await list(query: "'\(folderId)' in parents and trashed = false")
        for sub in files.filter(\.isFolder) {
            files += try await list(query: "'\(sub.id)' in parents and trashed = false").filter { !$0.isFolder }
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        var out: [DraftComment] = []
        for f in files where !f.isFolder {
            let obj = try await send(url("https://www.googleapis.com/drive/v3/files/\(f.id)/comments", [
                "fields": "comments(id,content,createdTime,resolved,author(displayName))",
                "pageSize": "100",
                "includeDeleted": "false",
            ]))
            for c in obj["comments"] as? [[String: Any]] ?? [] {
                out.append(DraftComment(
                    id: c["id"] as? String ?? UUID().uuidString,
                    draft: Fmt.draftNumber(fromFileName: f.name),
                    fileName: f.name,
                    author: (c["author"] as? [String: Any])?["displayName"] as? String ?? "?",
                    text: c["content"] as? String ?? "",
                    created: (c["createdTime"] as? String).flatMap { iso.date(from: $0) },
                    resolved: c["resolved"] as? Bool ?? false
                ))
            }
        }
        return out.sorted { ($0.draft ?? 0, $0.created ?? .distantPast) < ($1.draft ?? 0, $1.created ?? .distantPast) }
    }
}
