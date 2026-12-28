// Profile contains identity and practice tools; privacy controls live in Settings.
import SwiftUI

struct SharingView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Label("Your profile", systemImage: "person.crop.circle").font(.title2.weight(.semibold))
                    Spacer()
                    Button("Done") { dismiss() }.buttonPressFeedback().keyboardShortcut(.cancelAction)
                }
                ProfileEditor()
                Divider()
                AccountControls()
                Divider()
                HStack(spacing: 16) {
                    Button {
                        dismiss()
                        Task { @MainActor in
                            await Task.yield()
                            openWindow(id: "tracking")
                            NSApp.activate(ignoringOtherApps: true)
                        }
                    } label: { Label("Test tracking", systemImage: "keyboard") }.buttonPressFeedback()
                    QuickTourButton(beforeOpen: { dismiss() })
                }
                SettingsLink { Label("Privacy & Data Sharing settings", systemImage: "hand.raised") }
                Text("Your photo visibility is managed in Privacy & Data Sharing settings. Signing in never enables recording or development sharing.")
                    .font(.caption).foregroundStyle(.secondary)
            }.padding(26)
        }.frame(width: 510, height: 540)
    }
}

enum SettingsSection: String, CaseIterable, Identifiable {
    case general = "General"
    case recording = "Recording"
    case reminders = "Reminders & Surveys"
    case privacy = "Privacy & Data Sharing"
    case help = "Help"

    var id: Self { self }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .recording: "record.circle"
        case .reminders: "bell"
        case .privacy: "hand.raised"
        case .help: "questionmark.circle"
        }
    }
}

struct FocusFixSettingsLayout<Content: View>: View {
    @Binding var section: SettingsSection
    @ViewBuilder var content: (SettingsSection) -> Content

    var body: some View {
        NavigationSplitView {
            List(SettingsSection.allCases, selection: $section) { item in
                Label(item.rawValue, systemImage: item.symbol).tag(item)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 185, ideal: 205)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(section.rawValue).font(.title2.weight(.semibold))
                    content(section)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
            }
        }
    }
}

struct FocusFixSettings: View {
    @ObservedObject private var tracker = ActivityTracker.shared
    @ObservedObject private var automatic = AutomaticRecordingPreferences.shared
    @StateObject private var login = LoginLaunch()
    @AppStorage("focusfix.screenUseReminders") private var screenUseReminders = false
    @State private var section = SettingsSection.general
    @AppStorage(LeetCodeStudy.preferenceKey) private var leetCodeEnabled = false
    @ObservedObject private var leetCode = LeetCodeStudy.shared
    @State private var automaticConsentPresented = false
    @State private var recordingEnabled = RecordingNotice().enabled
    @State private var recordingConsentPresented = false

    var body: some View {
        FocusFixSettingsLayout(section: $section) { selection in
            switch selection {
            case .general:
                Toggle("Launch at login", isOn: Binding(get: { login.requested }, set: { login.setEnabled($0) }))
                Text(login.explanation).font(.caption).foregroundStyle(.secondary)
                if let error = login.error { Text(error).font(.caption).foregroundStyle(.red) }
            case .recording:
                recordingSettings
            case .reminders:
                reminderSettings
            case .privacy:
                ProfilePhotoPrivacySettings()
                DisclosureGroup("What is recorded and where it is stored") { PrivacyNoticeDetails().padding(.top, 8) }
                Divider()
                DevelopmentSharingControls()
                if let privacy = AppLinks.privacy { Link("Privacy policy", destination: privacy).buttonPressFeedback() }
            case .help:
                QuickTourButton()
                Link("Support on GitHub", destination: AppLinks.support).buttonPressFeedback()
                Text("Support issues are public. Keep personal information and recordings private.")
                    .font(.caption).foregroundStyle(.secondary)
                AdvancedSettingsView(tracker: tracker)
            }
        }
        .frame(minWidth: 650, minHeight: 450)
        .sheet(isPresented: $recordingConsentPresented, onDismiss: { recordingEnabled = RecordingNotice().enabled }) {
            RecordingNoticeView(tracker: tracker).interactiveDismissDisabled()
        }
        .sheet(isPresented: $automaticConsentPresented) {
            AutomaticRecordingNoticeView(onEnable: { automatic.enable() })
        }
        .onAppear { recordingEnabled = RecordingNotice().enabled; login.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in login.refresh() }
    }

    private var recordingSettings: some View {
        Group {
            Toggle("Allow activity recording", isOn: Binding(get: { recordingEnabled }, set: { value in
                if value { recordingConsentPresented = true }
                else { tracker.disableRecording(); recordingEnabled = false }
            }))
            Text("Manual recording starts with Start work. Turning recording off stops both modes and keeps saved recordings.")
                .font(.caption).foregroundStyle(.secondary)
            Button("Manage Input Monitoring") { tracker.requestPermission() }.buttonPressFeedback().disabled(!recordingEnabled)
            Toggle("Enable automatic recording", isOn: Binding(get: { automatic.enabled }, set: { value in
                if value { automaticConsentPresented = true } else { automatic.disable() }
            })).disabled(!recordingEnabled)
            Text("Includes unknown and non-work computer use while FocusFix is running. Disable recording or quit FocusFix to stop capture.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var reminderSettings: some View {
        Group {
            Toggle("Screen-use break reminders outside declared work", isOn: $screenUseReminders)
                .onChange(of: screenUseReminders) { _, _ in tracker.reminderPreferenceChanged() }
            Divider()
            PersonalSurveySettings()
            Divider()
            Toggle("LeetCode study surveys", isOn: $leetCodeEnabled)
                .onChange(of: leetCodeEnabled) { _, enabled in if !enabled { leetCode.interrupt() } }
            Text("Start work on the LeetCode project to begin a one-hour period. Survey answers are saved locally.")
                .font(.caption).foregroundStyle(.secondary)
            Button("Export LeetCode periods…") { leetCode.export() }.buttonPressFeedback()
            if let error = leetCode.error { Text(error).font(.caption).foregroundStyle(.red) }
            Divider()
            Text("Prompt delivery").font(.headline)
            ForEach(PromptKind.allCases) { PromptDeliveryPicker(kind: $0) }
            if tracker.notificationPermission.needsAttention {
                Button(tracker.notificationPermission.opensSettings ? "Open notification settings" : "Enable notifications") {
                    if tracker.notificationPermission.opensSettings { tracker.openNotificationSettings() }
                    else { tracker.enableNotifications() }
                }.buttonPressFeedback().disabled(tracker.notificationPermissionBusy)
            }
            if let notice = tracker.notificationNotice { Text(notice).font(.caption).foregroundStyle(.secondary) }
        }
    }
}

private struct PromptDeliveryPicker: View {
    let kind: PromptKind
    @AppStorage private var delivery: PromptDelivery

    init(kind: PromptKind) {
        self.kind = kind
        _delivery = AppStorage(wrappedValue: .window, kind.preferenceKey)
    }

    var body: some View {
        Picker(kind.rawValue, selection: $delivery) {
            Text("Floating window").tag(PromptDelivery.window)
            Text("Notification").tag(PromptDelivery.notification)
        }
        .pickerStyle(.menu)
    }
}

struct PersonalSurveySettings: View {
    @ObservedObject private var preferences = SurveyPreferences.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Survey check-ins", isOn: Binding(
                get: { preferences.personalSurveysEnabled },
                set: { preferences.setPersonalSurveysEnabled($0) }))
            if preferences.personalSurveysEnabled {
                HStack {
                    Text("Prompts per day")
                    Spacer()
                    Text("\(preferences.promptsPerDay)").monospacedDigit()
                }
                Slider(value: Binding(
                    get: { Double(preferences.promptsPerDay) },
                    set: { preferences.setPromptsPerDay(Int($0.rounded())) }), in: 1...5, step: 1) {
                        Text("Prompts per day")
                    } minimumValueLabel: { Text("1") } maximumValueLabel: { Text("5") }
                    .accessibilityValue("\(preferences.promptsPerDay) prompts per day")
                Text("Up to \(preferences.promptsPerDay) check-ins per day at random times, at least 30 minutes apart. Prompts appear only while recording, outside breaks. Each asks about fatigue and productivity. Changes apply immediately.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Text("Personal check-ins do not enroll you in a study or enable sharing.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
