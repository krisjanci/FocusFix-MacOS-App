import SwiftUI

struct StartReminderSettings: View {
    let setup: Bool
    @StateObject private var login = LoginLaunch()
    @ObservedObject private var reminders = StartReminders.shared
    @ObservedObject private var tracker = ActivityTracker.shared
    @ObservedObject private var automatic = AutomaticRecordingPreferences.shared
    @State private var consent = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if setup { Text("Recommended").font(.headline) }
            Toggle("Launch at login", isOn: Binding(get: { login.requested }, set: login.setEnabled))
            Text(login.explanation).font(.caption).foregroundStyle(.secondary)
            if let error = login.error { Text(error).font(.caption).foregroundStyle(.red) }
            Divider()
            Toggle("Balanced start reminders", isOn: Binding(get: { reminders.enabled },
                set: { reminders.setEnabled($0, setup: setup) }))
            Text("After two minutes of activity, FocusFix can show a full-screen welcome once a day. Later reminders are notifications.")
            Text("Keep FocusFix running in the menu bar. Reminders use time since your last input and stop when recording is off or paused.")
                .font(.caption).foregroundStyle(.secondary)
            if setup && reminders.enabled {
                Text("Your first welcome waits until you return after 30 minutes away or start a new day.")
                    .font(.caption)
            }
            Button("Preview welcome") { reminders.preview() }
            if reminders.enabled { notificationControls }
            Divider()
            if setup {
                Toggle("Enable automatic recording", isOn: Binding(get: { automatic.enabled }, set: {
                    if $0 { consent = true } else { automatic.disable() }
                })).disabled(!RecordingNotice().enabled)
                Text("Optional. This includes non-work activity. Start work still marks when work begins.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !RecordingNotice().enabled {
                Text("Recording is off. You can enable it in Settings → Recording.").font(.callout)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
        .sheet(isPresented: $consent) {
            AutomaticRecordingNoticeView(onEnable: { automatic.enable() })
        }
    }

    private func refresh() {
        login.refresh()
        tracker.refreshNotificationPermission()
    }

    @ViewBuilder private var notificationControls: some View {
        switch tracker.notificationPermission {
        case .checking: Text("Checking notification access…")
        case .enabled: Label("Notifications enabled", systemImage: "checkmark.circle")
        case .notDetermined:
            Button("Allow notifications for later reminders") { tracker.enableNotifications() }
                .disabled(tracker.notificationPermissionBusy)
        case .denied, .quiet, .unavailable:
            Text("Banners are unavailable. The daily welcome still works.").font(.callout)
            Button("Open notification settings") { tracker.openNotificationSettings() }
        }
    }
}

struct StartReminderInvitation: View {
    let finish: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Remember to start work", systemImage: "bell.badge")
                .font(.title2.weight(.semibold))
            ScrollView {
                StartReminderSettings(setup: true)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 8)
            }
            Divider()
            HStack {
                Text("Change these choices in Settings.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Skip", action: finish).keyboardShortcut(.cancelAction)
                Button("Done", action: finish).buttonStyle(.borderedProminent)
            }
        }
        .padding(22)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
