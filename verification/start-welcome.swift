import AppKit
import SwiftUI

// Compile with StartWelcome.swift and StartReminderPolicy.swift. Supply an output directory.
@main struct WelcomePreview {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        NSApp.applicationIconImage = NSImage(contentsOfFile:
            "FocusFix/FocusFix/Assets.xcassets/AppIcon macOS.appiconset/FocusFixLogo256px.png")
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
