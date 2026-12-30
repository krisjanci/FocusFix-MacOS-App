import SwiftUI
import AppKit

// MARK: - FF: BALANCED START REMINDERS
struct StartWelcome: View {
    typealias Action = StartReminderPolicy.Action
    let preview: Bool
    let banners: Bool
    let respond: (Action) -> Void
    @Environment(\.accessibilityReduceTransparency) private var opaque

    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: "Good morning."
        case 12..<18: "Good afternoon."
        default: "Good evening."
        }
    }

    var body: some View {
        ZStack {
            if opaque { Color(nsColor: .windowBackgroundColor) }
            else { Rectangle().fill(.regularMaterial) }
            VStack(spacing: 0) {
                HStack {
                    if preview { Text("Preview · Actions only close this window").font(.callout) }
                    Spacer()
                    Button { respond(.dismiss) } label: {
                        Image(systemName: "xmark.circle.fill").font(.title).symbolRenderingMode(.hierarchical)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close welcome")
                    .keyboardShortcut(.cancelAction)
                }.padding(24)
                GeometryReader { area in
                    ScrollView {
                        VStack(spacing: 18) {
                            Image(nsImage: NSApp.applicationIconImage)
                                .resizable().scaledToFit().frame(width: 84, height: 84).accessibilityLabel("FocusFix")
                            Text(greeting).font(.system(size: 40, weight: .semibold, design: .rounded))
                                .accessibilityAddTraits(.isHeader)
                            Text("Ready to start work?").font(.title2).foregroundStyle(.secondary)
                            Button { respond(.start) } label: {
                                Label("Start work", systemImage: "play.fill")
                                    .font(.headline).foregroundStyle(.white).frame(width: 232, height: 46)
                                    .background(Color(red: 0.01, green: 0.43, blue: 0.39), in: Capsule())
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .padding(.top, 10)
                            Button("Choose a task") { respond(.tasks) }.buttonStyle(.link)
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 20) { alternatives }.fixedSize()
                                VStack(spacing: 12) { alternatives }
                            }.padding(.top, 16)
                            Text("Esc to dismiss").font(.callout).foregroundStyle(.secondary)
                        }
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 22).padding(.bottom, 68)
                        .frame(maxWidth: .infinity, minHeight: area.size.height)
                    }.scrollBounceBehavior(.basedOnSize)
                }
            }
        }
        .ignoresSafeArea()
    }

    @ViewBuilder private var alternatives: some View {
        if banners || preview {
            Button("Remind me in 15 minutes") { respond(.later) }
        }
        Button("I’m not working today") { respond(.silence) }
    }
}

@MainActor private final class WelcomePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    var onEscape: (() -> Void)?
    private let opened = ProcessInfo.processInfo.systemUptime
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 53 {
            onEscape?()
            return
        }
        // Don't turn typing meant for the previous window into a button press.
        if event.type == .keyDown,
           event.modifierFlags.intersection([.command, .control]).isEmpty,
           event.isARepeat || event.timestamp - opened < 0.5 { return }
        super.sendEvent(event)
    }
}

@MainActor final class StartWelcomePresenter: NSObject, NSWindowDelegate {
    private var panel: NSPanel?
    private var dismiss: (() -> Void)?
    var visible: Bool { panel != nil }

    func show(preview: Bool, banners: Bool, respond: @escaping (StartReminderPolicy.Action) -> Void) {
        guard panel == nil, let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
                ?? NSScreen.main else { return }
        let window = WelcomePanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                                  backing: .buffered, defer: false)
        panel = window
        dismiss = { respond(.dismiss) }
        window.onEscape = dismiss
        window.delegate = self
        window.title = "FocusFix · Ready to start work?"
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenNone, .transient]
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.contentView = NSHostingView(rootView: StartWelcome(preview: preview, banners: banners, respond: respond))
        window.setFrame(screen.frame, display: true)
        NotificationCenter.default.addObserver(self, selector: #selector(interrupted),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            workspace.addObserver(self, selector: #selector(interrupted), name: name, object: nil)
        }
        #if !FOCUSFIX_SYNTHETIC_TESTS
        let fade = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if fade { window.alphaValue = 0 }
        // A nonactivating panel leaves the previous app active and returns keyboard focus on orderOut.
        window.orderFrontRegardless()
        window.makeKey()
        if fade {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.22
                window.animator().alphaValue = 1
            }
        }
        #endif
    }

    func windowDidResignKey(_ notification: Notification) { interrupted() }
    @objc private func interrupted() { dismiss?() }

    func hide() {
        guard let panel else { return }
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        panel.delegate = nil
        self.panel = nil
        dismiss = nil
        panel.orderOut(nil)
        panel.contentView = nil
    }
}
