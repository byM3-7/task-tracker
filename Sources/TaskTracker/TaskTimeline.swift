import SwiftUI
import TaskTrackerCore

/// Active tasks as clips on a day ruler, with today as the playhead.
struct TaskTimeline: View {
    let tasks: [SheetTask]
    var focusedKey: String?
    var laneHeight: CGFloat = 24
    var maxLanes = 5
    var onSelect: (SheetTask) -> Void = { _ in }

    private let rulerHeight: CGFloat = 24
    private let gap: CGFloat = 4

    var body: some View {
        let layout = TimelineLayout(tasks: tasks, maxLanes: maxLanes)
        let lanes = max(layout.laneCount, 1)
        GeometryReader { proxy in
            let dayWidth = proxy.size.width / CGFloat(layout.days.count)
            let playheadX = (CGFloat(-layout.days.lowerBound) + 0.5) * dayWidth

            ZStack(alignment: .topLeading) {
                ForEach(0..<lanes, id: \.self) { lane in
                    RoundedRectangle(cornerRadius: 5).fill(Theme.track)
                        .frame(height: laneHeight)
                        .offset(y: y(lane))
                }
                ruler(layout.days, dayWidth: dayWidth)
                ForEach(layout.clips) { clip in
                    clipView(clip, days: layout.days, dayWidth: dayWidth, playheadX: playheadX)
                }
                playhead(x: playheadX, height: proxy.size.height)
            }
        }
        .frame(height: rulerHeight + CGFloat(lanes) * (laneHeight + gap) + 2)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Timeline tugas")
    }

    private func y(_ lane: Int) -> CGFloat { rulerHeight + CGFloat(lane) * (laneHeight + gap) }

    private func ruler(_ days: ClosedRange<Int>, dayWidth: CGFloat) -> some View {
        let step = max(1, Int((26 / dayWidth).rounded(.up)))
        return ForEach(days.filter { $0 != 0 && $0 % step == 0 }, id: \.self) { day in
            Text(date(day), format: .dateTime.day())
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 26)
                .offset(x: (CGFloat(day - days.lowerBound) + 0.5) * dayWidth - 13, y: 3)
        }
        .accessibilityHidden(true)
    }

    private func clipView(_ clip: TimelineLayout.Clip, days: ClosedRange<Int>, dayWidth: CGFloat, playheadX: CGFloat) -> some View {
        let x = CGFloat(clip.start - days.lowerBound) * dayWidth + 1
        let width = CGFloat(clip.end - clip.start + 1) * dayWidth - 2
        let color = clip.task.phase.color
        let focused = clip.task.key == focusedKey
        // Keep the title on the roomier side of the playhead so the line never crosses it.
        let played = min(max(playheadX - x, 0), width)
        let titleAfter = played > 0 && played < width && width - played >= played
        let titleWidth = played > 0 && played < width ? max(played, width - played) : width
        return Button { onSelect(clip.task) } label: {
            ZStack(alignment: .leading) {
                color.opacity(0.30)
                color.opacity(0.42).frame(width: played)
                Text(clip.task.title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .frame(width: titleWidth, alignment: .leading)
                    .offset(x: titleAfter ? played : 0)
            }
            .frame(width: width, height: laneHeight)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(color, lineWidth: focused ? 2 : 0))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .offset(x: x, y: y(clip.lane))
        .help(caption(clip.task))
        .accessibilityLabel(caption(clip.task))
    }

    private func playhead(x: CGFloat, height: CGFloat) -> some View {
        ZStack(alignment: .top) {
            Rectangle().fill(Theme.playhead).frame(width: 1.5, height: height - 8).offset(y: 8)
            Text(Date(), format: .dateTime.day())
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(Theme.canvas)
                .frame(width: 26, height: 18)
                .background(Theme.playhead, in: UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 8,
                                                                       bottomTrailingRadius: 8, topTrailingRadius: 4))
        }
        .offset(x: x - 13)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func date(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: Date()) ?? Date() }

    private func caption(_ task: SheetTask) -> String {
        [task.title, task.phase.label, task.dueDate.map { "due \(Fmt.shortDate($0))" },
         task.uploadDate.map { "upload \(Fmt.shortDate($0))" }].compactMap { $0 }.joined(separator: ", ")
    }
}
