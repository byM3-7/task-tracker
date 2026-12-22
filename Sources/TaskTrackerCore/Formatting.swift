import Foundation

public enum Fmt {
    /// "21j 11m" style duration (j = jam).
    public static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds) / 60)
        let h = total / 60, m = total % 60
        return h > 0 ? "\(h)j \(m)m" : "\(m)m"
    }

    private static let months: [String: Int] = [
        "januari": 1, "februari": 2, "maret": 3, "april": 4, "mei": 5, "juni": 6,
        "juli": 7, "agustus": 8, "september": 9, "oktober": 10, "november": 11, "desember": 12,
        "jan": 1, "feb": 2, "mar": 3, "apr": 4, "jun": 6, "jul": 7, "agu": 8, "agt": 8,
        "aug": 8, "sep": 9, "sept": 9, "okt": 10, "oct": 10, "nov": 11, "des": 12, "dec": 12,
    ]

    /// Parses "Senin\n14 Desember 2026" or "14 Des 2026".
    public static func indonesianDate(_ text: String) -> Date? {
        let pattern = #"(\d{1,2})\s+([A-Za-z]+)\s+(\d{4})"#
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let dR = Range(m.range(at: 1), in: text),
              let mR = Range(m.range(at: 2), in: text),
              let yR = Range(m.range(at: 3), in: text),
              let month = months[text[mR].lowercased()] else { return nil }
        var comps = DateComponents()
        comps.day = Int(text[dR]); comps.month = month; comps.year = Int(text[yR])
        comps.hour = 12
        return Calendar(identifier: .gregorian).date(from: comps)
    }

    public static func shortDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "id_ID")
        f.dateFormat = "d MMM"
        return f.string(from: date)
    }

    /// Whole calendar days from `now` until `date`; negative when it has passed.
    public static func daysUntil(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
    }

    /// "Telat 2 hari", "Hari ini", "Besok", otherwise "24 Des".
    public static func dueLabel(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        switch daysUntil(date, now: now, calendar: calendar) {
        case let d where d < 0: "Telat \(-d) hari"
        case 0: "Hari ini"
        case 1: "Besok"
        default: shortDate(date)
        }
    }

    public static func dateTime(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "id_ID")
        f.dateFormat = "d MMM HH:mm"
        return f.string(from: date)
    }

    /// Draft number from a file name: "Draft 2", "D3", "v4", "REV_2", "draft-5".
    public static func draftNumber(fromFileName name: String) -> Int? {
        let pattern = #"(?i)(?:^|[^a-z])(?:draft|rev|revisi|d|v)\s*[-_ ]?\s*(\d{1,3})(?!\d)"#
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)),
              let r = Range(m.range(at: 1), in: name) else { return nil }
        return Int(name[r])
    }

    /// Spreadsheet ID from a URL or a bare ID.
    public static func spreadsheetId(from input: String) -> String? {
        let s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = capture(#"/spreadsheets/d/([A-Za-z0-9_-]+)"#, in: s) { return id }
        return isBareId(s) ? s : nil
    }

    /// Drive folder ID from a folder URL, an "id=" URL or a bare ID.
    public static func driveFolderId(from input: String) -> String? {
        let s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = capture(#"/folders/([A-Za-z0-9_-]+)"#, in: s) { return id }
        if let id = capture(#"[?&]id=([A-Za-z0-9_-]+)"#, in: s) { return id }
        return isBareId(s) ? s : nil
    }

    public static func driveFolderURL(_ id: String) -> String {
        "https://drive.google.com/drive/folders/\(id)"
    }

    /// Folder name safe for Drive (no slashes, trimmed, single spaces).
    public static func folderName(_ title: String) -> String {
        title.replacingOccurrences(of: "/", with: "-")
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// 0 -> A, 25 -> Z, 26 -> AA.
    public static func columnLetter(_ index: Int) -> String {
        var n = index + 1
        var s = ""
        while n > 0 {
            let r = (n - 1) % 26
            s = String(UnicodeScalar(65 + r)!) + s
            n = (n - 1) / 26
        }
        return s
    }

    private static func isBareId(_ s: String) -> Bool {
        s.count >= 10 && s.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
    }

    private static func capture(_ pattern: String, in s: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
              let r = Range(m.range(at: 1), in: s) else { return nil }
        return String(s[r])
    }
}
