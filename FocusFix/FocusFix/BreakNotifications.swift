// MARK: - FF: NOTIFICATIONS
// Delivers recording prompts and routes their actions back to FocusFix.

import AppKit
import SwiftUI
import UserNotifications

enum PromptDelivery: String {
    case window, notification
}

enum PromptKind: String, CaseIterable, Identifiable {
    case breakReminder = "Break reminders"
    case breakFinished = "Break finished"
    case checkIn = "Survey check-ins"
    case leetCode = "LeetCode surveys"

    var id: Self { self }

    var preferenceKey: String {
        switch self {
        case .breakReminder: "focusfix.promptDelivery.break"
        case .breakFinished: "focusfix.promptDelivery.breakFinished"
        case .checkIn: "focusfix.promptDelivery.checkIn"
        case .leetCode: "focusfix.promptDelivery.leetCode"
        }
    }

    var delivery: PromptDelivery {
        UserDefaults.standard.string(forKey: preferenceKey).flatMap(PromptDelivery.init(rawValue:)) ?? .window
    }
}

struct PromptButton {
    let title: String
    let action: String
}

@MainActor
final class FloatingPrompts {
    private var panels: [PromptKind: NSPanel] = [:]

    func show(_ kind: PromptKind, title: String, message: String, buttons: [PromptButton],
              onAction: @escaping (String) -> Void) {
        hide(kind)
        let view = VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            Text(message).fixedSize(horizontal: false, vertical: true)
            HStack {
                ForEach(buttons, id: \.action) { button in
                    Button(button.title) { onAction(button.action) }
                }
            }
        }
        .padding(18)
        .frame(width: 350, alignment: .leading)
        let host = NSHostingController(rootView: view)
        let panel = NSPanel(contentRect: .zero, styleMask: [.titled, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.title = "FocusFix"
        panel.contentViewController = host
        panel.setContentSize(host.view.fittingSize)
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
        if let frame = screen?.visibleFrame {
            let offset = CGFloat(PromptKind.allCases.firstIndex(of: kind) ?? 0) * 30
            panel.setFrameTopLeftPoint(NSPoint(x: frame.maxX - panel.frame.width - 18 - offset,
                                              y: frame.maxY - 18 - offset))
        }
        panels[kind] = panel
        panel.orderFrontRegardless()
    }

    func hide(_ kind: PromptKind) {
        panels.removeValue(forKey: kind)?.orderOut(nil)
    }
}

@MainActor
struct SystemNotificationPermissionClient: NotificationPermissionClient {
    // Translate macOS notification settings into the app's permission states.
    func status() async -> NotificationPermission {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined: return .notDetermined
        case .denied: return .denied
        case .authorized, .provisional, .ephemeral:
            return settings.alertSetting == .enabled && settings.alertStyle != .none ? .enabled : .quiet
        @unknown default: return .unavailable
        }
    }
    // Ask macOS to allow notification alerts.
    func request() async throws {
        _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
    }
}

// Native notifications are optional: the same actions remain in the app/menu bar.
@MainActor
final class BreakNotifications: NSObject, UNUserNotificationCenterDelegate {
    var onStartReminder: ((String, String) -> Void)?
    var allowStartReminder: ((String) -> Bool)?
    static let startCategory = "focusfix.start"
    static let startID = "focusfix.start.current"
    private var startToken: String?
    var onAction: ((String, String, String) -> Void)?
    var onStatus: ((String?) -> Void)?
    var onLeetCodeAction: ((Bool) -> Void)?
    private let center = UNUserNotificationCenter.current()
    private let floating = FloatingPrompts()
    private var generation = 0
    private var breakIDs: Set<String> = []
    private var checkInID: String?
    private var checkInGeneration = 0
    private var leetCodeNotificationID: String?

    // Register break/check-in action buttons and remove stale notifications from earlier runs.
    static func categories() -> Set<UNNotificationCategory> {
        let take = UNNotificationAction(identifier: "take", title: "Take a break", options: [.foreground])
        let skip = UNNotificationAction(identifier: "skip", title: "Skip", options: [])
        let snooze = UNNotificationAction(identifier: "snooze", title: "Snooze 10 min", options: [])
        let back = UNNotificationAction(identifier: "back", title: "I'm back", options: [.foreground])
        let answer = UNNotificationAction(identifier: "answer_check_in", title: "Answer", options: [.foreground])
        let skipCheckIn = UNNotificationAction(identifier: "skip_check_in", title: "Skip", options: [])
        let start = UNNotificationAction(identifier: "start", title: "Start work", options: [.foreground])
        let later = UNNotificationAction(identifier: "later", title: "Remind me in 15 minutes", options: [])
        let silence = UNNotificationAction(identifier: "silence", title: "I’m not working today", options: [])
        return [
            UNNotificationCategory(identifier: startCategory, actions: [start, later, silence],
                                   intentIdentifiers: [], options: [.customDismissAction]),
            UNNotificationCategory(identifier: "break_prompt", actions: [take, snooze, skip], intentIdentifiers: []),
            UNNotificationCategory(identifier: "break_finished", actions: [back], intentIdentifiers: []),
            UNNotificationCategory(identifier: "work_check_in", actions: [answer, skipCheckIn], intentIdentifiers: []),
            UNNotificationCategory(identifier: "leetcode_check_in", actions: [answer, skipCheckIn], intentIdentifiers: [])
        ]
    }

    func clearStartReminder() {
        startToken = nil
        center.removePendingNotificationRequests(withIdentifiers: [Self.startID])
        center.removeDeliveredNotifications(withIdentifiers: [Self.startID])
    }

    func sendStartReminder(_ token: String) {
        startToken = token
        let content = UNMutableNotificationContent()
        content.title = "Ready to start work?"
        content.categoryIdentifier = Self.startCategory
        content.userInfo = ["focusfix_start": token]
        let request = UNNotificationRequest(identifier: Self.startID, content: content, trigger: nil)
        Task { @MainActor [weak self] in
            guard let self, self.startToken == token, self.allowStartReminder?(token) == true else { return }
            do { try await self.center.add(request) }
            catch { self.onStartReminder?(token, "dismiss") }
            // An opt-out can race the system accepting this request. Preserve any newer prompt.
            if self.startToken == nil || (self.startToken == token && self.allowStartReminder?(token) != true) {
                self.clearStartReminder()
            }
        }
    }

    func configure() {
        center.delegate = self
        center.setNotificationCategories(Self.categories())
        clearStartReminder()
        clear()
        clearLeetCode()
    }
    // Show either a break suggestion or a break-timer-finished banner for the current prompt.
    func send(session: String, token: String, finished: Bool, screenUse: Bool = false, workPeriodID: String = "") {
        let version = generation
        let id = "focusfix-\(session)-\(token)-\(finished ? "end" : "prompt")"
        breakIDs.insert(id)
        let content = UNMutableNotificationContent()
        content.title = finished ? "Your break timer has finished" : screenUse ? "Screen-use break reminder" : "A moment for a work break?"
        content.body = finished ? "Return when you're ready. Extra time away is included in your break." : "Take a break, snooze, or skip this reminder. Use End work in FocusFix when you finish working."
        content.categoryIdentifier = finished ? "break_finished" : "break_prompt"
        content.userInfo = ["session": session, "token": token, "work_period_id": workPeriodID, "policy_version": ReminderRequest.policyVersion]
        let kind: PromptKind = finished ? .breakFinished : .breakReminder
        if kind.delivery == .window {
            let buttons = finished ? [PromptButton(title: "I’m back", action: "back")] : [
                PromptButton(title: "Take a break", action: "take"),
                PromptButton(title: "Snooze 10 min", action: "snooze"),
                PromptButton(title: "Skip", action: "skip")
            ]
            floating.show(kind, title: content.title, message: content.body, buttons: buttons) { [weak self] action in
                self?.floating.hide(kind)
                self?.onAction?(session, token, action)
            }
            return
        }
        Task {
            do {
                try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
                if generation != version {
                    center.removePendingNotificationRequests(withIdentifiers: [id])
                    center.removeDeliveredNotifications(withIdentifiers: [id])
                }
            } catch { onStatus?("Couldn't deliver the notification. The break controls are still available in FocusFix.") }
        }
    }
    // Remove both kinds of reminders and invalidate pending notification callbacks.
    func clear() {
        clearBreaks()
        clearCheckIn()
        // On launch/start/stop also remove leftovers from earlier app runs.
        let reminderCategories: Set<String> = ["break_prompt", "break_finished", "work_check_in", "leetcode_check_in"]
        center.getPendingNotificationRequests { [weak self] requests in
            let ids = requests.filter { reminderCategories.contains($0.content.categoryIdentifier) }.map(\.identifier)
            Task { @MainActor [weak self] in self?.removeStaleReminders(ids, delivered: false) }
        }
        center.getDeliveredNotifications { [weak self] notifications in
            let ids = notifications.filter { reminderCategories.contains($0.request.content.categoryIdentifier) }.map { $0.request.identifier }
            Task { @MainActor [weak self] in self?.removeStaleReminders(ids, delivered: true) }
        }
    }
    // Notification queries finish asynchronously. Keep reminders registered after clear() began.
    static func staleReminderIDs(_ candidates: [String], activeBreakIDs: Set<String>, activeCheckInID: String?) -> [String] {
        candidates.filter { !activeBreakIDs.contains($0) && $0 != activeCheckInID }
    }
    private func removeStaleReminders(_ candidates: [String], delivered: Bool) {
        let ids = Self.staleReminderIDs(candidates, activeBreakIDs: breakIDs, activeCheckInID: checkInID)
            .filter { $0 != leetCodeNotificationID }
        if delivered { center.removeDeliveredNotifications(withIdentifiers: ids) }
        else { center.removePendingNotificationRequests(withIdentifiers: ids) }
    }
    // Remove break reminders without clearing a separate survey reminder.
    func clearBreaks() {
        generation += 1
        floating.hide(.breakReminder)
        floating.hide(.breakFinished)
        center.removePendingNotificationRequests(withIdentifiers: Array(breakIDs))
        center.removeDeliveredNotifications(withIdentifiers: Array(breakIDs))
        breakIDs.removeAll()
    }
    // Show an Answer/Skip notification; the sliders themselves open in the app.
    func sendCheckIn(session: String, token: String) {
        clearCheckIn()
        let version = checkInGeneration
        let id = "focusfix-\(session)-\(token)-check-in"
        checkInID = id
        let content = UNMutableNotificationContent()
        content.title = CheckInPromptCopy.title
        content.body = CheckInPromptCopy.question
        content.categoryIdentifier = "work_check_in"
        content.userInfo = ["session": session, "token": token]
        if PromptKind.checkIn.delivery == .window {
            floating.show(.checkIn, title: content.title, message: content.body, buttons: [
                PromptButton(title: "Answer", action: "answer_check_in"),
                PromptButton(title: "Skip", action: "skip_check_in")
            ]) { [weak self] action in
                self?.floating.hide(.checkIn)
                self?.onAction?(session, token, action)
            }
            return
        }
        Task {
            do {
                try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
                if version != checkInGeneration {
                    center.removePendingNotificationRequests(withIdentifiers: [id])
                    center.removeDeliveredNotifications(withIdentifiers: [id])
                }
            } catch {
                onStatus?("Couldn't deliver the check-in notification. You can answer it in FocusFix or the menu bar.")
            }
        }
    }
    // Remove only the check-in notification and invalidate its pending callbacks.
    func clearCheckIn() {
        checkInGeneration += 1
        floating.hide(.checkIn)
        if let checkInID {
            center.removePendingNotificationRequests(withIdentifiers: [checkInID])
            center.removeDeliveredNotifications(withIdentifiers: [checkInID])
        }
        checkInID = nil
    }
    func sendLeetCode(id: UUID, closing: Bool) {
        clearLeetCode()
        let title = closing ? "LeetCode closing survey" : "LeetCode opening survey"
        let message = closing ? "Rate your fatigue and enter the names of accepted problems." : "Rate your mental fatigue at the start of this work period."
        let token = "focusfix-leetcode-\(id)-\(closing ? "close" : "open")"
        leetCodeNotificationID = token
        if PromptKind.leetCode.delivery == .window {
            floating.show(.leetCode, title: title, message: message, buttons: [
                PromptButton(title: "Answer", action: "answer_check_in"),
                PromptButton(title: "Skip", action: "skip_check_in")
            ]) { [weak self] action in self?.leetCodeAction(token: token, action: action) }
            return
        }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = message
        content.categoryIdentifier = "leetcode_check_in"
        content.userInfo = ["focusfix_leetcode": token]
        Task {
            do {
                try await center.add(UNNotificationRequest(identifier: token, content: content, trigger: nil))
                if leetCodeNotificationID != token {
                    center.removePendingNotificationRequests(withIdentifiers: [token])
                    center.removeDeliveredNotifications(withIdentifiers: [token])
                }
            } catch {
                onStatus?("Couldn’t deliver the LeetCode survey. You can answer it from the FocusFix menu bar.")
            }
        }
    }

    func clearLeetCode() {
        floating.hide(.leetCode)
        guard let id = leetCodeNotificationID else { return }
        leetCodeNotificationID = nil
        center.removePendingNotificationRequests(withIdentifiers: [id])
        center.removeDeliveredNotifications(withIdentifiers: [id])
    }

    private func leetCodeAction(token: String, action: String) {
        guard token == leetCodeNotificationID else { return }
        onLeetCodeAction?(action == "skip_check_in")
    }

    // Allow a banner/list entry even while FocusFix is the foreground app.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        if let token = notification.request.content.userInfo["focusfix_start"] as? String {
            Task { @MainActor [weak self] in
                completionHandler(self?.allowStartReminder?(token) == true ? [.banner, .list] : [])
            }
        } else { completionHandler([.banner, .list]) }
    }
    // Forward a clicked notification action to the main thread with its session and prompt IDs.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        if let token = info["focusfix_start"] as? String {
            let action = response.actionIdentifier
            Task { @MainActor [weak self] in
                self?.onStartReminder?(token, action)
                completionHandler()
            }
            return
        }
        if info["focusfix_badge"] != nil {
            Task { @MainActor in
                if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
                    BadgeController.shared.requestCollection()
                }
                completionHandler()
            }
            return
        }
        if let token = info["focusfix_leetcode"] as? String {
            let action = response.actionIdentifier
            Task { @MainActor [weak self] in
                self?.leetCodeAction(token: token, action: action)
                completionHandler()
            }
            return
        }
        let session = info["session"] as? String ?? ""
        let token = info["token"] as? String ?? ""
        let action = response.actionIdentifier
        Task { @MainActor [weak self] in
            self?.onAction?(session, token, action)
            completionHandler()
        }
    }
}
