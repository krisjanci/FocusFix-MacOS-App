// MARK: - FF: UI
// Registers app windows, menu-bar controls, appearance and the once-per-launch opening animation.

import SwiftUI
import AppKit
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate, ObservableObject {
    @Published var loginLaunch = false
    private var progressTimer: Timer?
    func applicationDidFinishLaunching(_ notification: Notification) {
        loginLaunch = loginLaunch || LoginEvent.matches(NSAppleEventManager.shared().currentAppleEvent)
        do { try RetiredDailySurvey.cleanup() }
        catch { NSLog("Retired daily survey cleanup will retry next launch: %@", error.localizedDescription) }
        BadgeController.shared.start(tracker: ActivityTracker.shared)
        progressTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { _ in
            Task { @MainActor in ActivityTracker.shared.reconcileProgress() }
        }
    }
    // Register notification actions before the app finishes launching.
    func applicationWillFinishLaunching(_ notification: Notification) {
        loginLaunch = LoginEvent.matches(NSAppleEventManager.shared().currentAppleEvent)
        ActivityTracker.shared.configureNotifications()
    }
    // Keep FocusFix running in the menu bar after the last window closes.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

@main struct MyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var tracker = ActivityTracker.shared
    @StateObject private var launch = LaunchCoordinator.shared
    @StateObject private var account = AccountController.shared
    // Instantiate the durable queue even when the user never opens Settings this launch.
    @StateObject private var research = ResearchSharingController.shared
    @StateObject private var development = DevelopmentSharingController.shared
    @State private var launchFinished = false
    @StateObject private var profileNavigation = ProfileNavigation()
    // Fill the menu bar with the tightly cropped brand mark, leaving 1 point per edge.
    private static let menuBarLogo: NSImage = {
        let image = NSImage(named: "MenuBarLogo")!.copy() as! NSImage
        let side = NSStatusBar.system.thickness - 2
        image.size = NSSize(width: side, height: side)
        image.isTemplate = false
        return image
    }()
    // Create the main window, session/test windows and menu bar, applying the remembered appearance.
    var body: some Scene {
        Window("FocusFix", id: "collector") {
            CollectorRootView(tracker: tracker, launch: launch, account: account, launchFinished: $launchFinished)
                .modifier(SavedAppearance())
                .environmentObject(profileNavigation)
                .environmentObject(delegate)
                .onAppear { research.checkDue(); development.checkDue(); SocialController.shared.start(); tracker.reconcileProgress() }
        }.windowResizability(.contentSize)
        .commands { FocusFixCommands(profileNavigation: profileNavigation) }
        Window("About, privacy & support — FocusFix", id: "about") {
            AboutView().modifier(SavedAppearance())
        }.defaultSize(width: 560, height: 650)
        Window("Sessions — FocusFix", id: "sessions") {
            SessionLibraryView(tracker: tracker).modifier(SavedAppearance())
        }.defaultSize(width: 760, height: 520)
        Window("Groups — FocusFix", id: "groups") {
            GroupsView().modifier(SavedAppearance()).environmentObject(profileNavigation)
        }.defaultSize(width: 400, height: 540)
        Window("Test tracking — FocusFix", id: "tracking") {
            TrackingTestView(tracker: tracker).modifier(SavedAppearance())
        }.windowResizability(.contentSize)
        MenuBarExtra {
            RecordingMenu(tracker: tracker, launch: launch)
        } label: {
            Label {
                Text(tracker.breakPhase != .work && tracker.isRecording ? "FocusFix on break" : tracker.isRecording ? "FocusFix recording" : "FocusFix")
            } icon: {
                Image(nsImage: Self.menuBarLogo).renderingMode(.original)
            }
        }
    }
}

private struct RecordingMenu: View {
    @ObservedObject var tracker: ActivityTracker
    @ObservedObject var launch: LaunchCoordinator
    @ObservedObject private var reminders = StartReminders.shared
    @ObservedObject private var leetCode = LeetCodeStudy.shared
    @Environment(\.openWindow) private var openWindow
    // Expose session, break and survey controls while the main window is closed.
    var body: some View {
        Text(tracker.recordingStatus)
        ProgressMenuSummary(tracker: tracker)
        if leetCode.hasPendingSurvey {
            Button("Answer LeetCode survey…") { leetCode.showSurvey() }
        }
        Button("Groups") { openWindow(id: "groups"); NSApp.activate(ignoringOtherApps: true) }
        if tracker.isRecording, tracker.sessionWorkPlan.targetMinutes != nil {
            Text(tracker.sessionWorkPlan.summary)
            if tracker.sessionWorkPlan.isComplete {
                Text("Plan complete")
                if tracker.sessionWorkPlan.reminderPending {
                    Button("Keep going") { tracker.keepGoingAfterPlan() }
                }
            }
        }
        Button("Show FocusFix") {
            openWindow(id: "collector")
            NSApp.activate(ignoringOtherApps: true)
        }
        Button(tracker.isRecording && tracker.userContext == .work ? "End work" : "Start work") {
            if tracker.isRecording && tracker.userContext == .work { tracker.endWork() } else {
                tracker.startFromMenu {
                    openWindow(id: "collector")
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
        }
        if reminders.enabled {
            Button("Silence start reminders for today") { reminders.silenceToday() }
        }
        if tracker.isRecording {
            if tracker.timedCheckInPending {
                Button("Answer check-in") {
                    openWindow(id: "collector")
                    NSApp.activate(ignoringOtherApps: true)
                    tracker.openTimedCheckIn()
                }
                Button("Skip check-in") { tracker.skipTimedCheckIn() }
                Divider()
            }
            if tracker.breakPhase != .work {
                Button("I'm back") { tracker.returnFromBreak() }
            } else if tracker.isWorking {
                Button(tracker.breakPromptPending ? "Break suggested — take a break" : "Take a break") {
                    tracker.chooseBreak()
                    openWindow(id: "collector")
                    NSApp.activate(ignoringOtherApps: true)
                }.disabled(tracker.timedCheckInPresented)
                if tracker.breakPromptPending {
                    Button("Skip — wait 25 min") { tracker.deferBreak(snooze: false) }
                    Button("Snooze 10 min") { tracker.deferBreak(snooze: true) }
                }
            }
        }
        Button("Work target…") {
            openWindow(id: "collector")
            NSApp.activate(ignoringOtherApps: true)
            tracker.requestWorkTarget()
        }
        Button("Sessions") {
            openWindow(id: "sessions")
            NSApp.activate(ignoringOtherApps: true)
        }
        Divider()
        QuickTourButton()
        Button("About, privacy & support") {
            openWindow(id: "about")
            NSApp.activate(ignoringOtherApps: true)
        }
        Button("Quit FocusFix") {
            tracker.prepareToQuit()
            NSApp.terminate(nil)
        }.keyboardShortcut("q")
    }
}

private struct FocusFixCommands: Commands {
    let profileNavigation: ProfileNavigation
    @Environment(\.openWindow) private var openWindow
    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About FocusFix") { openWindow(id: "about") }
        }
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") {
                profileNavigation.open(.general)
                openWindow(id: "collector")
                NSApp.activate()
            }.keyboardShortcut(",")
        }
        CommandGroup(replacing: .help) {
            QuickTourButton()
            Button("Privacy & support") { openWindow(id: "about") }
            Link("FocusFix support", destination: AppLinks.support)
        }
    }
}
