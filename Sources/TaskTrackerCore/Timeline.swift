import Foundation

/// Places tasks on a day timeline. A clip runs from the due date to the upload date, so the
/// playhead (today) reaching a clip means the work is due, and leaving it means upload day has passed.
public struct TimelineLayout: Sendable {
    public struct Clip: Sendable, Identifiable {
        public var id: String { task.key }
        public var task: SheetTask
        /// Day offsets from today, both inclusive and already limited to `days`.
        public var start: Int
        public var end: Int
        public var lane: Int
    }

    public let days: ClosedRange<Int>
    public let clips: [Clip]
    public var laneCount: Int { (clips.map(\.lane).max() ?? -1) + 1 }

    public init(tasks: [SheetTask], now: Date = Date(), maxLanes: Int = 5) {
        let spans = tasks.compactMap { task -> (task: SheetTask, start: Int, end: Int)? in
            guard let due = task.dueDate else { return nil }
            let start = Fmt.daysUntil(due, now: now)
            let end = task.uploadDate.map { Fmt.daysUntil($0, now: now) } ?? start
            return (task, start, max(start, end))
        }
        let first = max(-10, min(-3, (spans.map(\.start).min() ?? 0) - 1))
        let last = min(16, max(7, (spans.map(\.end).max() ?? 0) + 1))
        days = first...last

        var laneEnds: [Int] = []
        var placed: [Clip] = []
        for span in spans.sorted(by: { ($0.start, $0.end) < ($1.start, $1.end) }) {
            let start = min(max(span.start, first), last), end = min(max(span.end, first), last)
            let lane = laneEnds.firstIndex { $0 < start } ?? laneEnds.count
            guard lane < maxLanes else { continue }
            if lane == laneEnds.count { laneEnds.append(end) } else { laneEnds[lane] = end }
            placed.append(Clip(task: span.task, start: start, end: end, lane: lane))
        }
        clips = placed
    }
}
