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
            HStack(spacing: 3) {
                Image(nsImage: MenuBarIcon.image).accessibilityLabel("Task Tracker")
                if !store.activeTasks.isEmpty { Text("\(store.activeTasks.count)") }
            }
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

enum MenuBarIcon {
    /// Template image, so macOS tints it for light and dark menu bars. Falls back when run outside the app bundle.
    @MainActor static let image: NSImage = {
        let image = Bundle.main.image(forResource: "MenuBarIcon")
            ?? NSImage(systemSymbolName: "checklist", accessibilityDescription: nil)
            ?? NSImage()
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
