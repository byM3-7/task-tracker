import Foundation
import TaskTrackerCore

nonisolated(unsafe) var failures = 0
nonisolated(unsafe) var passed = 0

func check(_ cond: @autoclosure () -> Bool, _ name: String) {
    if cond() { passed += 1 } else { failures += 1; print("FAIL: \(name)") }
}

// Header + task parsing, using the real column layout of the content lists.
let header = ["No", "DUE\nDate (H-7)", "UPLOAD\nDate", "Platform", "Format", "Content Title", "Pillar", "Link EP",
              "SMS", "Status Copy\n(SMS & CGH)", "VG", "Shoot", "GD", "Editor", "Status Visual\n(Editor & AD)", "CONTENT PROGRESS"]
func row(_ title: String, ep: String? = nil, vg: String = "", shoot: String = "", editor: String, status: String = "", progress: String = "",
         format: String = "Video") -> [SheetCell] {
    let texts = ["1", "Senin\n14 Desember 2026", "Kamis\n24 Desember 2026", "IG", format, title, "", "Link EP",
                 "Penulis", "Copy Approved", vg, shoot, "", editor, status, progress]
    return texts.enumerated().map { i, t in SheetCell(t, link: i == 7 ? ep : nil) }
}
let rows: [[SheetCell]] = [
    header.map { SheetCell($0) },
    row("CONTOH TUGAS", ep: "https://docs.google.com/x", vg: "Kamera A, Kamera B", shoot: "Shoot Done", editor: "Editor A", status: "WIP Video"),
    row("BELUM SHOOT", vg: "Kamera A, Kamera B", editor: "Editor A"),
    row("MILIK ORANG LAIN", editor: "Editor B"),
    row("REVISI", shoot: "Shoot Done", editor: "editor a", status: "Revisi Video"),
    row("SELESAI", editor: "Editor A, Editor B", status: "Visual Approved", progress: "APPROVAL OUTPUT"),
    row("UPLOADED", editor: "Editor A", progress: "UPLOADED"),
    row("", editor: "Editor A"),
    row("CONTOH TUGAS", editor: "Editor A"),
]
let tasks = SheetParser.tasks(rows: rows, spreadsheetId: "S", sourceName: "Contoh", tab: "BATCH 10", gid: 42, editor: "Editor A")
check(tasks.count == 6, "filters by editor and skips empty titles (got \(tasks.count))")
check(tasks.first?.phase == .wip, "WIP Video phase")
check(tasks.first?.editorialPlanURL == "https://docs.google.com/x", "EP hyperlink")
check(tasks.first?.statusColumn == "O", "status column letter")
check(tasks.first?.row == 2, "row number")
check(tasks.first?.dueDate != nil, "due date parsed")
check(tasks.first { $0.title == "BELUM SHOOT" }?.phase == .notShot, "VG filled, not shot")
check(tasks.first { $0.title == "REVISI" }?.phase == .revision, "revision phase, case-insensitive editor")
check(tasks.first { $0.title == "SELESAI" }?.phase == .approved, "Visual Approved")
check(tasks.first { $0.title == "UPLOADED" }?.phase == .approved, "progress UPLOADED")
check(Set(tasks.map(\.key)).count == tasks.count, "unique keys for duplicate titles")
check(SheetParser.sorted(tasks).first?.phase == .revision, "revision sorted first")

// Status writes: right row, right status, nothing overwritten
func parse(_ r: [[SheetCell]]) -> [SheetTask] { SheetParser.tasks(rows: r, spreadsheetId: "S", sourceName: "Contoh", tab: "T", gid: 1, editor: "Editor A") }
func one(_ status: String, progress: String = "") -> [[SheetCell]] { [rows[0], row("X", shoot: "Shoot Done", editor: "Editor A", status: status, progress: progress)] }
let blank = parse(one(""))[0]
func write(_ c: StatusChange, _ t: SheetTask, _ now: [SheetTask]) -> String {
    do { return try c.cell(for: t, in: now) ?? "none" } catch { return "error" }
}
check(StatusChange.start.value == "WIP Video" && StatusChange.revise.value == "Revisi Video", "status text matches the dropdown")
check(write(.start, blank, [blank]) == "O2", "start writes the empty status cell")
let moved = parse([rows[0], row("BARU", editor: "Editor B"), row("LAIN", editor: "Editor A")] + one("").dropFirst())
check(write(.start, blank, moved) == "O4", "start follows a row that moved")
for (s, p) in [("WIP Video", ""), ("Revisi Video", ""), ("Static Done", ""), ("Video Done", ""), ("Visual Approved", ""), ("", "UPLOADED")] {
    let now = parse(one(s, progress: p))
    check(write(.start, blank, now) == "none", "start leaves '\(s)\(p)' alone")
}
check(write(.start, blank, []) == "error", "missing row is an error")
let working = parse(one("WIP Video"))[0]
check(write(.revise, working, [working]) == "O2", "WIP moves to revision")
check(write(.revise, working, parse(one("Visual Approved"))) == "none", "approved is not moved back to revision")

// Motion content: still image first, and only the AD approves it
func motion(_ status: String, progress: String = "") -> SheetTask {
    parse([rows[0], row("X", editor: "Editor A", status: status, progress: progress, format: "Motion Graphic")])[0]
}
check(motion("").nextChange == .startStatic && motion("").startLabel == "Start Static", "motion starts with the still image")
check(motion("WIP Static").phase == .staticWip && motion("WIP Static").nextChange == .reviseStatic, "WIP Static moves to Revisi Static")
check(motion("Revisi Static").phase == .staticRevision && motion("Revisi Static").nextChange == nil, "Revisi Static waits for the AD")
check(motion("Static Approved").phase == .staticApproved && motion("Static Approved").nextChange == .start, "Static Approved is not finished")
check(motion("Static Approved").startLabel == "Start Video", "Static Approved starts the video")
check(motion("WIP Video").nextChange == .revise && motion("Visual Approved").nextChange == nil, "motion ends like any video")
check(motion("Static Approved", progress: "OUTPUT DONE").phase == .approved, "finished progress wins over a static status")
check(blank.nextChange == .start && blank.startLabel == "Start", "other formats skip the still image")
check(write(.startStatic, motion(""), [motion("")]) == "O2", "start static writes the empty status cell")
check(write(.start, motion("Static Approved"), [motion("Static Approved")]) == "O2", "start video replaces Static Approved")
check(write(.startStatic, motion(""), [motion("WIP Video")]) == "none", "start static leaves a filled status alone")
check(write(.start, motion("Static Approved"), [motion("Visual Approved")]) == "none", "start video leaves a final approval alone")
check(write(.revise, motion("WIP Static"), [motion("WIP Static")]) == "none", "a still image never becomes Revisi Video")

// Automatic tab selection, using real headers of tabs that must and must not be read
func cells(_ h: [String]) -> [[SheetCell]] { [h.map { SheetCell($0) }] }
check(SheetParser.isTaskList(rows), "current layout is a task list")
check(!SheetParser.isTaskList(cells(["Waktu", "Tab", "Baris", "Judul", "Field", "Dari", "Ke"])), "LOG tab skipped")
check(!SheetParser.isTaskList(cells(["No", "Content", "Due Date", "Format", "Link", "GD", "Editor", "Status"])), "old monthly layout skipped")
check(!SheetParser.isTaskList(cells(["No.", "Date", "Content Title", "Approval Visual Internal", "CONTENT PROGRESS"])), "ARTICLE tab skipped")
check(!SheetParser.isTaskList([]), "empty tab skipped")

// Formatting
check(Fmt.duration(21 * 3600 + 11 * 60 + 30) == "21j 11m", "duration hours")
check(Fmt.duration(59) == "0m", "duration < 1 min")
check(Fmt.columnLetter(0) == "A" && Fmt.columnLetter(25) == "Z" && Fmt.columnLetter(26) == "AA", "column letters")
check(Fmt.draftNumber(fromFileName: "CONTOH_Draft 2.mp4") == 2, "draft 2")
check(Fmt.draftNumber(fromFileName: "video_v3_final.mov") == 3, "v3")
check(Fmt.draftNumber(fromFileName: "REV-4.mp4") == 4, "rev-4")
check(Fmt.draftNumber(fromFileName: "Ponsel 14T.mp4") == nil, "no draft number")
check(Fmt.spreadsheetId(from: "https://docs.google.com/spreadsheets/d/1AbC_def-GHIjkl/edit#gid=0") == "1AbC_def-GHIjkl", "sheet id from url")
check(Fmt.driveFolderId(from: "https://drive.google.com/drive/folders/1vSIh55cof1IpMk2?usp=sharing") == "1vSIh55cof1IpMk2", "folder id from url")
check(Fmt.driveFolderId(from: "not a link") == nil, "invalid folder input")
check(Fmt.folderName("A/B   C\n") == "A-B C", "folder name sanitize")
check(Fmt.indonesianDate("Rabu\n2 Desember 2026") != nil, "indonesian date")

// Due labels count calendar days, not 24-hour blocks
let lateEvening = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 23, minute: 30))!
func due(_ text: String) -> String { Fmt.dueLabel(Fmt.indonesianDate(text)!, now: lateEvening) }
check(due("20 Desember 2026") == "Telat 2 hari", "overdue label")
check(due("22 Desember 2026") == "Hari ini", "due today, even late in the day")
check(due("23 Desember 2026") == "Besok", "due tomorrow")
check(due("31 Desember 2026") == "31 Des", "later due date")

// Timeline: clip = due date to upload date, offsets counted from today
let line = TimelineLayout(tasks: tasks, now: Fmt.indonesianDate("18 Desember 2026")!, maxLanes: 3)
check(line.clips.first.map { [$0.start, $0.end] } == [-4, 6], "clip spans due to upload")
check(line.days.contains(0) && line.days.lowerBound < -4 && line.days.upperBound > 6, "today and clips fit the range")
check(line.laneCount == 3 && line.clips.count == 3, "overlapping clips stack up to the lane limit")
let late = TimelineLayout(tasks: tasks, now: Fmt.indonesianDate("18 Maret 2027")!)
check(late.clips.allSatisfy { late.days.contains($0.start) && late.days.contains($0.end) }, "old clips stay in range")
check(TimelineLayout(tasks: []).laneCount == 0, "empty timeline")

// Obsidian log
let entry = ObsidianLog.Entry(key: "S/42/contoh", title: "CONTOH | TUGAS", duration: "3j 2m",
                              link: "https://drive.google.com/drive/folders/x", editorialPlan: "")
let fresh = ObsidianLog.appending(entry, to: "")
check(fresh?.hasPrefix("| Nama Tugas |") == true, "header written to empty log")
check(fresh?.contains("CONTOH \\| TUGAS") == true, "pipes escaped")
check(fresh.flatMap { ObsidianLog.appending(entry, to: $0) } == nil, "no duplicate entry")
let afterNotes = ObsidianLog.appending(entry, to: "# Catatan\nisi\n")
check(afterNotes?.contains("isi\n\n| Nama Tugas |") == true, "new table after prose")
let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("tt-check-\(UUID().uuidString)")
try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
let logPath = tmp.appendingPathComponent("Log File.md").path
check((try? ObsidianLog.append(entry, path: logPath)) == true, "writes log file")
check((try? ObsidianLog.append(entry, path: logPath)) == false, "second write skipped")
check((try? ObsidianLog.append(entry, path: "/nonexistent-dir-xyz/Log.md")) == nil, "missing vault folder is an error")
try? FileManager.default.removeItem(at: tmp)

// OAuth client parsing and PKCE
let desktop = #"{"installed":{"client_id":"abc.apps.googleusercontent.com","client_secret":"s","auth_uri":"https://accounts.google.com/o/oauth2/auth","token_uri":"https://oauth2.googleapis.com/token"}}"#
check((try? OAuthClient.parse(json: Data(desktop.utf8)))?.clientId == "abc.apps.googleusercontent.com", "desktop client json")
check((try? OAuthClient.parse(json: Data(#"{"web":{"client_id":"x"}}"#.utf8))) == nil, "web client rejected")
let v = PKCE.verifier()
check(v.count == 64 && PKCE.challenge(for: v).count == 43, "pkce lengths")

// Config decoding tolerates missing keys
let cfg = try? JSONDecoder().decode(AppConfig.self, from: Data(#"{"editorName":"Editor A"}"#.utf8))
check(cfg?.refreshMinutes == 5, "config defaults")
check(cfg?.editorName == "Editor A", "saved editor name kept")
check(AppConfig().editorName.isEmpty && AppConfig().obsidianLogPath.isEmpty && AppConfig().sources.isEmpty, "a new install carries no personal data")
let oldSource = try? JSONDecoder().decode(SheetSource.self, from: Data(#"{"spreadsheetId":"S","name":"N","tabs":["A"]}"#.utf8))
check(oldSource?.allTabs == false && oldSource?.tabs == ["A"], "older sources keep their chosen tabs")

print("\(passed) passed, \(failures) failed")
exit(failures == 0 ? 0 : 1)
