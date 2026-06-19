import ArgumentParser
import AppKit
import Foundation
import MCUCore

// Ensure NSApplication is initialized (required for ScreenCaptureKit)
@MainActor
func ensureAppInitialized() {
    _ = NSApplication.shared
}

@main
struct MCU: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "mcu",
        abstract: "Mac Computer Use — atomic tools for AI-driven macOS desktop automation",
        subcommands: [
            Permissions.self, ListApps.self, Activate.self,
            Screenshot.self, Click.self, Type.self, KeyCmd.self, Scroll.self, Drag.self,
        ]
    )
}

// MARK: - Helper functions

func ensurePermissions() -> Bool {
    let checker = PermissionChecker()
    guard checker.allGranted() else {
        checker.printStatus()
        return false
    }
    return true
}

/// Find app PID by name (matches localizedName, bundleIdentifier, and executable name)
func findAppPID(_ name: String) -> pid_t? {
    let apps = NSWorkspace.shared.runningApplications
    let lowered = name.lowercased()

    // 1. Exact localizedName match
    if let app = apps.first(where: { $0.localizedName == name }) {
        return app.processIdentifier
    }
    // 2. Bundle ID exact match
    if let app = apps.first(where: { $0.bundleIdentifier == name }) {
        return app.processIdentifier
    }
    // 3. Case-insensitive localizedName contains
    if let app = apps.first(where: { ($0.localizedName ?? "").lowercased().contains(lowered) }) {
        return app.processIdentifier
    }
    // 4. Bundle ID contains (e.g. "chrome" matches "com.google.Chrome")
    if let app = apps.first(where: { ($0.bundleIdentifier ?? "").lowercased().contains(lowered) }) {
        return app.processIdentifier
    }
    // 5. Executable name contains (e.g. "Finder" matches executable "Finder")
    if let app = apps.first(where: {
        guard let execURL = $0.executableURL else { return false }
        return execURL.lastPathComponent.lowercased().contains(lowered)
    }) {
        return app.processIdentifier
    }
    return nil
}

func printError(_ message: String) {
    FileHandle.standardError.write("Error: \(message)\n".data(using: .utf8)!)
}

func parseTarget(_ target: String) -> (index: Int?, coords: CGPoint?) {
    if target.contains(",") {
        let parts = target.split(separator: ",")
        if parts.count == 2, let x = Double(parts[0]), let y = Double(parts[1]) {
            return (nil, CGPoint(x: x, y: y))
        }
    }
    if let index = Int(target) {
        return (index, nil)
    }
    return (nil, nil)
}

// MARK: - permissions

struct Permissions: ParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Check and request required permissions")

    @Flag(name: .long, help: "Request permissions interactively")
    var request = false

    func run() {
        let checker = PermissionChecker()
        checker.printStatus()
        if request {
            if checker.accessibilityStatus() == .denied { checker.requestAccessibility() }
            if checker.screenRecordingStatus() == .denied { checker.requestScreenRecording() }
            print("\nRequested. Check System Settings → Privacy & Security.")
        }
        print("\nBinary: \(PermissionChecker.realBinaryPath())")
    }
}

// MARK: - list-apps

struct ListApps: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "list-apps", abstract: "List running applications")

    func run() async {
        let apps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
        for app in apps {
            let active = app.isActive ? " [active]" : ""
            print("  \(app.localizedName ?? "???")\(active)")
        }
    }
}

// MARK: - activate

struct Activate: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Bring an app to the foreground")

    @Argument(help: "App name") var appName: String

    func run() async {
        guard ensurePermissions() else { return }
        guard let pid = findAppPID(appName) else {
            printError("App '\(appName)' not found")
            return
        }
        guard let app = NSWorkspace.shared.runningApplications.first(where: { $0.processIdentifier == pid }) else {
            printError("App '\(appName)' not found")
            return
        }
        await MainActor.run {
            app.activate(options: .activateAllWindows)
        }
        print("Activated: \(app.localizedName ?? appName)")
    }
}

// MARK: - screenshot (Skyshot: screenshot + AX tree)

struct Screenshot: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Capture screenshot + AX tree of an app")

    @Argument(help: "App name (or 'screen' for full screen)") var appName: String
    @Option(name: .long, help: "Save screenshot to file path") var output: String?

    func run() async {
        guard ensurePermissions() else { return }
        await MainActor.run { ensureAppInitialized() }

        let capture = ScreenCapture()
        let skyshotCap = SkyshotCapture()

        if appName.lowercased() == "screen" {
            // Full screen screenshot
            do {
                let image = try await capture.captureScreen()
                let path = output ?? "/tmp/mcu-screenshot.png"
                if image.savePNG(to: path) {
                    print("Screenshot saved: \(path)")
                    print("Size: \(image.width)x\(image.height)")
                } else {
                    printError("Failed to save screenshot")
                }
            } catch {
                printError("Capture failed: \(error)")
            }
            return
        }

        guard let pid = findAppPID(appName) else {
            printError("App '\(appName)' not found. Use 'mcu list-apps' to see running apps.")
            return
        }

        // Capture AX tree
        let skyshot = await skyshotCap.capture(pid: pid, appName: appName)
        print(skyshot.treeDescription)

        // Capture screenshot
        do {
            let image = try await capture.captureWindow(pid: pid)
            let path = output ?? "/tmp/mcu-\(appName.replacingOccurrences(of: " ", with: "-")).png"
            if image.savePNG(to: path) {
                print("\nScreenshot saved: \(path)")
            }
        } catch {
            print("\n[Screenshot failed: \(error)]")
        }
    }
}

// MARK: - click (4-tier: AXPress → AX hit-test → postToPid → HID)

struct Click: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Click element by index or coordinates")

    @Argument(help: "App name") var appName: String
    @Argument(help: "Element index or 'x,y' coordinates") var target: String
    @Option(name: .long, help: "Mouse button: left, right, middle") var button: String = "left"
    @Option(name: .long, help: "Click count (1=single, 2=double)") var count: Int = 1
    @Flag(name: .long, help: "Force global HID click (for file dialogs, web apps)")
    var hid = false

    func run() async {
        guard ensurePermissions() else { return }
        await MainActor.run { ensureAppInitialized() }

        guard let pid = findAppPID(appName) else {
            printError("App '\(appName)' not found")
            return
        }

        let skyshotCap = SkyshotCapture()
        let mouse = MouseController()
        let mouseButton = MouseButton(rawValue: button) ?? .left
        let (index, coords) = parseTarget(target)

        // Resolve click point
        var clickPoint: CGPoint
        if let idx = index {
            // Need to capture AX tree to resolve index
            _ = await skyshotCap.capture(pid: pid, appName: appName)
            guard let pt = await skyshotCap.elementCenter(atIndex: idx) else {
                printError("Element \(idx) not found or has no position")
                return
            }
            clickPoint = pt
        } else if let c = coords {
            clickPoint = c
        } else {
            printError("Invalid target: \(target)")
            return
        }

        // If --hid flag, skip AX tiers and go straight to global HID
        if !hid {
            // Tier 1: AX action (zero activation) — single left-click only
            if let idx = index, mouseButton == .left, count == 1 {
                let success = await skyshotCap.tryClickAction(atIndex: idx)
                if success {
                    print("Clicked element \(idx) via AXPress")
                    return
                }
            }

            // Tier 2: AX hit-test → AXPress
            if mouseButton == .left, count == 1 {
                let success = await skyshotCap.tryClickAtPosition(clickPoint, pid: pid)
                if success {
                    print("Clicked at (\(Int(clickPoint.x)),\(Int(clickPoint.y))) via AX hit-test")
                    return
                }
            }

            // Tier 3: CGEvent.postToPid (targets specific process)
            do {
                try mouse.clickPostToPid(at: clickPoint, pid: pid, button: mouseButton, clickCount: count)
                print("Clicked at (\(Int(clickPoint.x)),\(Int(clickPoint.y))) \(mouseButton.rawValue) x\(count) (postToPid)")
                return
            } catch {
                // Fall through to Tier 4
            }
        }

        // Tier 4: Global HID click (moves real cursor)
        do {
            try mouse.moveCursor(to: clickPoint)
            Thread.sleep(forTimeInterval: 0.1)
            try mouse.click(at: clickPoint, button: mouseButton, clickCount: count)
            print("Clicked at (\(Int(clickPoint.x)),\(Int(clickPoint.y))) \(mouseButton.rawValue) x\(count) (HID)")
        } catch {
            printError("All click strategies failed: \(error)")
        }
    }
}

// MARK: - type (CGEvent Unicode, bypasses IME)

struct Type: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "type", abstract: "Type text into focused element")

    @Argument(help: "App name") var appName: String
    @Argument(help: "Text to type") var text: String

    func run() async {
        guard ensurePermissions() else { return }

        guard let pid = findAppPID(appName) else {
            printError("App '\(appName)' not found")
            return
        }

        let keyboard = KeyboardController()

        // Tier 1: CGEvent Unicode (bypasses IME)
        do {
            try keyboard.typeText(text)
            print("Typed \(text.count) chars via CGEvent Unicode")
            return
        } catch {
            // Fall through
        }

        // Tier 2: AX setValue on focused element
        let skyshotCap = SkyshotCapture()
        let success = await skyshotCap.setFocusedValue(text, pid: pid)
        if success {
            print("Typed \(text.count) chars via AX setValue")
        } else {
            printError("Type failed: all strategies exhausted")
        }
    }
}

// MARK: - key

struct KeyCmd: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "key", abstract: "Press key combination")

    @Argument(help: "App name") var appName: String
    @Argument(help: "Key spec: 'super+c', 'Return', 'ctrl+shift+a'") var keySpec: String

    func run() async {
        guard ensurePermissions() else { return }

        guard findAppPID(appName) != nil else {
            printError("App '\(appName)' not found")
            return
        }

        let keyboard = KeyboardController()
        do {
            try keyboard.pressKey(keySpec)
            print("Pressed: \(keySpec)")
        } catch {
            printError("Key press failed: \(error)")
        }
    }
}

// MARK: - scroll

struct Scroll: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Scroll at a position")

    @Argument(help: "App name") var appName: String
    @Argument(help: "'x,y' coordinates") var target: String
    @Argument(help: "Direction: up, down, left, right") var direction: String
    @Option(name: .long, help: "Pages to scroll") var pages: Double = 1.0

    func run() async {
        guard ensurePermissions() else { return }

        let mouse = MouseController()
        let (_, coords) = parseTarget(target)
        guard let point = coords else {
            printError("Invalid coordinates: \(target)")
            return
        }

        let dir = ScrollDirection(rawValue: direction) ?? .down
        do {
            try mouse.scroll(at: point, direction: dir, pages: pages)
            print("Scrolled \(direction) \(pages) pages at (\(Int(point.x)),\(Int(point.y)))")
        } catch {
            printError("Scroll failed: \(error)")
        }
    }
}

// MARK: - drag

struct Drag: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Drag from one point to another")

    @Argument(help: "App name") var appName: String
    @Argument(help: "Start 'x,y'") var from: String
    @Argument(help: "End 'x,y'") var to: String

    func run() async {
        guard ensurePermissions() else { return }

        let mouse = MouseController()
        let (_, start) = parseTarget(from)
        let (_, end) = parseTarget(to)
        guard let s = start, let e = end else {
            printError("Invalid coordinates")
            return
        }

        do {
            try mouse.drag(from: s, to: e)
            print("Dragged from (\(Int(s.x)),\(Int(s.y))) to (\(Int(e.x)),\(Int(e.y)))")
        } catch {
            printError("Drag failed: \(error)")
        }
    }
}
