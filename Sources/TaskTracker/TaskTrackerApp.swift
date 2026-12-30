import AppKit
import SwiftUI
import TaskTrackerCore

@main
struct TaskTrackerApp: App {
    private let store = TaskStore.shared

    var body: some Scene {
        MenuBarExtra {
            MenuBarView().environment(store)
        } label: {
            MenuBarLabel().environment(store)
        }
        .menuBarExtraStyle(.window)

        Window("Task Tracker", id: "main") {
            MainPanel().environment(store)
        }
        .defaultSize(width: 440, height: 660)
        .windowToolbarStyle(.unifiedCompact(showsTitle: false))
        .windowResizability(.contentMinSize)

        Window("Widget Task Tracker", id: "widget") {
            DesktopWidgetView().environment(store)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultPosition(.topTrailing)
        .windowBackgroundDragBehavior(.enabled)
        .windowLevel(store.config.widgetOnTop ? .floating : .normal)

        Settings {
            SettingsView().environment(store)
        }
    }
}

/// Icon and number of active tasks, with a dot while the timer of a WIP task is running.
struct MenuBarLabel: View {
    @Environment(TaskStore.self) private var store

    var body: some View {
        let count = store.activeTasks.count
        let working = store.activeTasks.contains {
            let state = store.state($0)
            return ($0.phase == .wip || $0.phase == .staticWip) && state.startedAt != nil && state.finishedAt == nil
        }
        HStack(spacing: 4) {
            Image(nsImage: MenuBarIcon.image).accessibilityLabel("Task Tracker")
            if count > 0 { Text(working ? "● \(count)" : "\(count)").monospacedDigit() }
        }
    }
}

enum MenuBarIcon {
    /// Template image, so macOS tints it for light and dark menu bars. Falls back when run outside the app bundle.
    @MainActor static let image: NSImage = {
        let image = Bundle.main.image(forResource: "MenuBarIcon")
            ?? NSImage(systemSymbolName: "checklist", accessibilityDescription: nil)
            ?? NSImage()
        image.size = NSSize(width: 16, height: 14.25)
        image.isTemplate = true
        return image
    }()
}

/// View-local state without SwiftUI's @State macro (its plugin ships only with full Xcode).
final class Local<Value>: ObservableObject {
    @Published var value: Value
    init(_ value: Value) { self.value = value }
}

enum AppWindows {
    /// Closes the menu bar popover so it does not stay expanded after opening another window.
    @MainActor static func closeMenuBarPanel() {
        for w in NSApp.windows where w.className.contains("MenuBarExtra") && w.isVisible {
            w.close()
        }
    }
}
