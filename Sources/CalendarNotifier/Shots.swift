import AppKit
import NotifierCore
import SwiftUI

@MainActor
enum Shots {
    static func run(_ d: AppDelegate) async {
        let display = CGMainDisplayID()
        let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
        let modes = (CGDisplayCopyAllDisplayModes(display, options) as? [CGDisplayMode]) ?? []
        for m in modes { print("mode", m.width, m.height, m.pixelWidth, m.pixelHeight) }
        if let best = modes.filter({ $0.pixelWidth == 2 * $0.width && $0.width >= 800 }).max(by: { $0.width < $1.width }) {
            print("switch", CGDisplaySetDisplayMode(display, best, nil).rawValue, best.width, best.height)
            try? await Task.sleep(for: .seconds(3))
        }
        d.updates.available = Release(version: "99.0", download: URL(string: "https://example.com/a.zip")!)
        UserDefaults.standard.removeObject(forKey: "skippedVersion")
        NSApp.setActivationPolicy(.regular)
        let host = NSHostingView(rootView: Panel(accounts: d.accounts, gitHub: d.gitHub, notifications: d.notifications, settings: d.settings, updates: d.updates))
        let window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 350, height: 420), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.level = .floating
        window.acceptsMouseMovedEvents = true
        window.setContentSize(host.fittingSize)
        let screen = window.screen ?? NSScreen.main!
        print("scale", screen.backingScaleFactor, "size", host.fittingSize, "screen", screen.frame)
        window.setFrameTopLeftPoint(NSPoint(x: 200, y: screen.frame.maxY - 120))
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        try? await Task.sleep(for: .seconds(2))
        for (theme, name) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            NSApp.appearance = NSAppearance(named: name)
            // Points from the panel's top left corner.
            for (state, x, y) in [("rest", 175.0, 300.0), ("pill", 172.0, 24.0), ("x", 0.0, 24.0), ("pill-again", 172.0, 24.0)] {
                var target = CGPoint(x: 200 + x, y: 120 + y)
                if state == "x" { target.x = 200 + (Double(ProcessInfo.processInfo.environment["X_AT"] ?? "") ?? 230) }
                for step in 0..<6 {
                    let p = CGPoint(x: target.x, y: target.y + Double(5 - step) * 0.3)
                    CGWarpMouseCursorPosition(p)
                    CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
                    try? await Task.sleep(for: .milliseconds(80))
                }
                try? await Task.sleep(for: .seconds(1))
                print("mouse", state, NSEvent.mouseLocation)
                shoot("\(theme)-\(state)", "200,120,350,56")
                if state == "rest" {
                    shoot("\(theme)-panel", "200,120,350,\(Int(window.frame.height))")
                    if theme == "light" { shoot("screen", nil) }
                }
            }
        }
        exit(0)
    }

    static func shoot(_ name: String, _ rect: String?) {
        let p = Process()
        p.executableURL = URL(filePath: "/usr/sbin/screencapture")
        p.arguments = ["-x", "-C"] + (rect.map { ["-R", $0] } ?? []) + ["shots/\(name).png"]
        try? p.run()
        p.waitUntilExit()
        print("shot", name, p.terminationStatus)
    }
}
