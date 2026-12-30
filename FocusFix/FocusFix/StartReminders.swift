import AppKit
import Combine
import UserNotifications

// MARK: - FF: BALANCED START REMINDERS
// Owned for the entire app lifetime. ActivityTracker supplies the existing clock ticks
// and sleep/session transitions even when the collector has been closed.
@MainActor final class StartReminders: ObservableObject {
    static let shared = StartReminders()
    typealias Policy = StartReminderPolicy
    private let defaults = UserDefaults.standard
    private let enabledKey = "focusfix.start.enabled"
    private let historyKey = "focusfix.start.days"
    private let origin = ContinuousClock.now
    private let presenter = StartWelcomePresenter()
    private var policy: Policy
    private weak var notifications: BreakNotifications?
    private var previewing = false
    private var asleep = false
    private var quitting = false
    var ready = false
    var settingsOpen = false
    @Published private(set) var enabled: Bool
    @Published var chooseTask = false

    private init() {
        enabled = defaults.bool(forKey: enabledKey)
        let data = defaults.data(forKey: historyKey) ?? Data()
        policy = Policy(days: (try? JSONDecoder().decode([Policy.Day].self, from: data)) ?? [])
    }

    func connect(_ notifications: BreakNotifications) {
        self.notifications = notifications
        notifications.allowStartReminder = { [weak self] id in
            guard let self else { return false }
            return self.policy.valid(id, at: self.snapshot()) && !self.presenting
        }
        notifications.onStartReminder = { [weak self] id, raw in
            let action = raw == UNNotificationDefaultActionIdentifier ? Policy.Action.open :
                (Policy.Action(rawValue: raw) ?? .dismiss)
            self?.respond(action, id: id)
        }
    }

    func setEnabled(_ value: Bool, setup: Bool) {
        guard value != enabled else { return }
        enabled = value
        defaults.set(value, forKey: enabledKey)
        if value && setup {
            policy.deferSetup(snapshot())
            save()
        }
        if !value {
            _ = policy.sample(snapshot())
            clear()
        }
    }

    func silenceToday() {
        policy.silence(snapshot())
        save()
        clear()
    }

    func preview() {
        guard !presenter.visible, !asleep, !quitting else { return }
        previewing = true
        presenter.show(preview: true, banners: true) { [weak self] _ in
            self?.presenter.hide()
            self?.previewing = false
        }
        previewing = presenter.visible
    }

    private func clear() {
        presenter.hide()
        previewing = false
        notifications?.clearStartReminder()
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(policy.days), forKey: historyKey)
    }

    // Public system presentation flags and display mirroring are conservative signals.
    // These don't reveal arbitrary third-party screen sharing.
    private var presenting: Bool {
        let options = NSApp.currentSystemPresentationOptions
        if !options.intersection([.fullScreen, .hideDock, .hideMenuBar, .disableProcessSwitching]).isEmpty { return true }
        return NSScreen.screens.isEmpty || NSScreen.screens.contains { screen in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32 else { return true }
            return CGDisplayIsInMirrorSet(id) != 0 || CGDisplayIsAsleep(id) != 0
        }
    }

    private func snapshot() -> Policy.Sample {
        let tracker = ActivityTracker.shared
        let elapsed = origin.duration(to: .now).components
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let restrictions = Policy.Restrictions(
            setup: !ready || !LaunchCoordinator.shared.canRecord || settingsOpen || previewing ||
                QuickTourController.shared.isPresented,
            recordingOff: !RecordingNotice().enabled,
            paused: AutomaticRecordingPreferences.shared.userPaused,
            onBreak: tracker.breakPhase != .work || tracker.breakPromptPending || tracker.breakSetupPresented,
            checkIn: tracker.sessionCheckInPresented || tracker.timedCheckInPresented ||
                tracker.timedCheckInPending || LeetCodeStudy.shared.hasPendingSurvey,
            dialog: tracker.recordingNoticePresented || tracker.requestingNotifications || NSApp.modalWindow != nil ||
                NSApp.windows.contains { $0.isVisible && ($0.isSheet || $0.attachedSheet != nil) } ||
                (NSApp.isActive && BadgeController.shared.celebration != nil))
        return Policy.Sample(date: Date(), calendar: calendar,
            time: Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18,
            idle: SystemIdleTime.seconds(), enabled: enabled && !quitting, working: tracker.isWorking,
            asleep: asleep, restrictions: restrictions, banners: tracker.notificationPermission == .enabled)
    }

    func update(asleep: Bool, quitting: Bool) {
        self.asleep = asleep
        self.quitting = quitting
        if previewing && (asleep || quitting) { clear() }
        guard enabled, notifications != nil else { return }
        var state = snapshot()
        let old = policy
        if policy.current != nil && presenting { state.restrictions.presenting = true }
        let prompt = policy.sample(state)
        if old.current != nil && policy.current != old.current { clear() }
        if let prompt {
            if presenting {
                // A suppressed welcome hasn't been seen. Start a fresh wait after presentation.
                policy = old
                state.restrictions.presenting = true
                _ = policy.sample(state)
            } else if prompt.kind == .welcome {
                presenter.show(preview: false, banners: state.banners) { [weak self] action in
                    self?.respond(action, id: prompt.id)
                }
                if !presenter.visible { policy = old }
            } else {
                notifications?.sendStartReminder(prompt.id)
            }
        }
        if policy.days != old.days { save() }
    }

    private func respond(_ action: Policy.Action, id: String) {
        guard policy.current?.id == id else { return }
        var state = snapshot()
        if presenting { state.restrictions.presenting = true }
        let accepted = policy.respond(action, id: id, at: state)
        clear()
        guard accepted else { return }
        let tracker = ActivityTracker.shared
        switch action {
        case .start: tracker.startFromMenu { tracker.openMainWindow?() }
        case .tasks:
            chooseTask = true
            tracker.openMainWindow?()
        case .open: tracker.openMainWindow?()
        case .silence: save()
        case .later, .dismiss: break
        }
    }
}

extension ActivityTracker {
    func startFromMenu(showWindow: () -> Void) {
        LaunchCoordinator.shared.requestStart(start: {
            requestStart()
            if !isWorking { showWindow() }
        }, showWindow: showWindow)
    }
}
