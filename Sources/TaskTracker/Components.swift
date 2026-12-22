import AppKit
import SwiftUI
import TaskTrackerCore

extension TaskPhase {
    var color: Color {
        switch self {
        case .revision: .orange
        case .wip: .blue
        case .todo: .gray
        case .notShot: .purple
        case .approved: .green
        }
    }
}

extension Color {
    /// Red that stays readable as small text in both appearances.
    static let overdue = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 1.0, green: 0.52, blue: 0.48, alpha: 1)
            : NSColor(srgbRed: 0.76, green: 0.11, blue: 0.10, alpha: 1)
    })
}

/// Colour lives in the dot; the label keeps the normal text colour so it stays readable.
struct PhaseLabel: View {
    let phase: TaskPhase

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(phase.color).frame(width: 7, height: 7)
            Text(phase.label)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Deadline text. Only a missed deadline gets a warning colour.
struct DueLabel: View {
    let date: Date
    var finished = false

    var body: some View {
        let days = Fmt.daysUntil(date)
        let late = days < 0 && !finished
        let today = days == 0 && !finished
        Text(finished ? Fmt.shortDate(date) : Fmt.dueLabel(date))
            .font(.subheadline.weight(late || today ? .semibold : .regular))
            .foregroundStyle(late ? AnyShapeStyle(Color.overdue) : today ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            .lineLimit(1)
            .fixedSize()
            .help("Deadline \(Fmt.shortDate(date))")
            .accessibilityLabel("Deadline \(Fmt.dueLabel(date))")
    }
}

/// Working time, redrawn once a minute while the task is running.
struct ElapsedLabel: View {
    @Environment(TaskStore.self) private var store
    let task: SheetTask
    var showsIcon = true

    var body: some View {
        if store.state(task).startedAt != nil {
            TimelineView(.everyMinute) { _ in
                let text = store.elapsedText(task) ?? ""
                HStack(spacing: 4) {
                    if showsIcon {
                        Image(systemName: store.state(task).finishedAt == nil ? "clock" : "checkmark.circle")
                    }
                    Text(text).monospacedDigit()
                }
                .lineLimit(1)
                .fixedSize()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Waktu pengerjaan \(text)")
            }
        }
    }
}

/// Google Drive mark: grey with a "+" when no output folder, coloured when one is linked.
struct DriveGlyph: View {
    let linked: Bool

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / 87.3, size.height / 75.6)
            func fill(_ points: [(CGFloat, CGFloat)], _ color: Color) {
                var path = Path()
                path.addLines(points.map { CGPoint(x: $0.0 * scale, y: $0.1 * scale) })
                path.closeSubpath()
                context.fill(path, with: .color(linked ? color : .secondary))
            }
            fill([(29.1, 0), (43.65, 25.2), (14.55, 75.6), (0, 50.4)], Color(red: 0.06, green: 0.62, blue: 0.35))
            fill([(29.1, 0), (58.2, 0), (87.3, 50.4), (58.2, 50.4)], Color(red: 1.0, green: 0.76, blue: 0.03))
            fill([(29.1, 50.4), (87.3, 50.4), (72.75, 75.6), (14.55, 75.6)], Color(red: 0.26, green: 0.52, blue: 0.96))
        }
        .frame(width: 15, height: 13)
        .overlay(alignment: .bottomTrailing) {
            if !linked {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white, Color.accentColor)
                    .offset(x: 4, y: 3)
            }
        }
        .padding(.trailing, linked ? 0 : 3)
        .accessibilityHidden(true)
    }
}

/// Icon-only button with a comfortable hit area, a tooltip and a spoken label.
struct IconButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .frame(width: 26, height: 24)
        }
        .buttonStyle(HoverButtonStyle())
        .help(title)
    }
}

/// Quiet until hovered; used for icon buttons and clickable rows.
struct HoverButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Row(configuration: configuration) }

    private struct Row: View {
        let configuration: ButtonStyleConfiguration
        @StateObject private var hovering = Local(false)

        var body: some View {
            configuration.label
                .contentShape(Rectangle())
                .background(
                    Color.primary.opacity(configuration.isPressed ? 0.14 : hovering.value ? 0.07 : 0),
                    in: RoundedRectangle(cornerRadius: 6)
                )
                .onHover { hovering.value = $0 }
        }
    }
}

struct RefreshButton: View {
    @Environment(TaskStore.self) private var store

    var body: some View {
        if store.isRefreshing {
            ProgressView().controlSize(.small).frame(width: 26, height: 24)
                .accessibilityLabel("Memuat tugas")
        } else {
            IconButton(title: "Muat ulang", systemImage: "arrow.clockwise") { Task { await store.refresh() } }
                .keyboardShortcut("r")
                .disabled(!store.isConnected)
        }
    }
}

/// Problems the user can act on: a lost connection, or the last error.
struct StatusBanner: View {
    @Environment(TaskStore.self) private var store

    var body: some View {
        if !store.isConnected && !store.needsSetup {
            banner("wifi.exclamationmark", "Google terputus. Daftar ini mungkin sudah lama.") {
                Button("Hubungkan") { Task { await store.connect() } }
                    .controlSize(.small)
                    .disabled(store.isSigningIn)
            }
        }
        if let message = store.errorMessage {
            banner("exclamationmark.triangle.fill", message) {
                IconButton(title: "Tutup pesan", systemImage: "xmark") { store.errorMessage = nil }
            }
        }
    }

    private func banner(_ icon: String, _ text: String, @ViewBuilder trailing: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: icon).foregroundStyle(.orange)
            Text(text).font(.callout).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            trailing()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }
}

/// First-run checklist: shows what is done and offers only the next step.
struct SetupGuide: View {
    @Environment(TaskStore.self) private var store
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Siapkan Task Tracker").font(.title3.weight(.semibold))
                Text("Cukup sekali di Mac ini.").foregroundStyle(.secondary)
            }
            step(1, "Impor OAuth JSON", "File dari Google Cloud Console, disimpan di Keychain.", done: store.hasClient, ready: true) {
                Button("Buka Akun") { SettingsOpener.open(openSettings, tab: .account) }
            }
            step(2, "Hubungkan akun Google", "Login lewat browser.", done: store.isConnected, ready: store.hasClient) {
                Button(store.isSigningIn ? "Menunggu login…" : "Hubungkan") { Task { await store.connect() } }
                    .disabled(store.isSigningIn)
            }
            step(3, "Pilih Sheet dan tab", "Tugas \(store.config.editorName) diambil dari sini.",
                 done: !store.config.sources.isEmpty, ready: store.isConnected) {
                Button("Pilih Sheet") { SettingsOpener.open(openSettings, tab: .sources) }
            }
        }
        .frame(maxWidth: 380, alignment: .leading)
    }

    private func step(_ number: Int, _ title: String, _ detail: String, done: Bool, ready: Bool,
                      @ViewBuilder action: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: done ? "checkmark.circle.fill" : "\(number).circle")
                .font(.title3)
                .foregroundStyle(done ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
                .accessibilityLabel(done ? "Selesai" : "Langkah \(number)")
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.medium)
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if ready && !done { action().buttonStyle(.borderedProminent).padding(.top, 6) }
            }
        }
    }
}

enum SettingsOpener {
    @MainActor static func open(_ openSettings: OpenSettingsAction, tab: SettingsTab? = nil) {
        if let tab { TaskStore.shared.settingsTab = tab }
        AppWindows.closeMenuBarPanel()
        NSApp.activate()
        openSettings()
    }
}
