import AppKit
import SwiftUI

// Compile with StartWelcome.swift and StartReminderPolicy.swift. Supply an output directory.
@main struct WelcomePreview {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        NSApp.applicationIconImage = NSImage(contentsOfFile:
            "FocusFix/FocusFix/Assets.xcassets/AppIcon macOS.appiconset/FocusFixLogo256px.png")
        #if FOCUSFIX_SYNTHETIC_TESTS
        let presenter = StartWelcomePresenter()
        var dismissed = 0
        for index in 0..<3 {
            presenter.show(preview: true, banners: true) { action in
                precondition(action == .dismiss)
                dismissed += 1
                presenter.hide()
            }
            precondition(presenter.visible)
            if index == 0 {
                NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
            } else if index == 1 {
                presenter.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
            } else {
                let panel = NSApp.windows.first { $0 is NSPanel && $0.title.hasPrefix("FocusFix ·") && $0.contentView != nil }!
                precondition(!panel.isVisible)
                let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                    windowNumber: panel.windowNumber, context: nil, characters: "\u{1b}",
                    charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!
                panel.sendEvent(escape)
            }
            precondition(!presenter.visible && dismissed == index + 1)
        }
        print("Offscreen display change, focus loss and Escape dismissal passed")
        #endif
        for (name, width, height, dark) in [("compact", 600, 520, false), ("dark", 960, 640, true)] {
            let frame = CGRect(x: 0, y: 0, width: width, height: height)
            let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let view = NSHostingView(rootView: StartWelcome(preview: true, banners: true) { _ in })
            window.contentView = view
            view.frame = frame
            view.layoutSubtreeIfNeeded()
            let image = view.bitmapImageRepForCachingDisplay(in: frame)!
            view.cacheDisplay(in: frame, to: image)
            try image.representation(using: .png, properties: [:])!.write(to:
                URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(name + ".png"))
        }
    }
}
