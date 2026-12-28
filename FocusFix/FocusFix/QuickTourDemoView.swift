import SwiftUI

// Share the app’s presentation while routing practice actions to the tour’s local state.
struct QuickTourDemoView: View {
    @ObservedObject var tour: QuickTourController
    let reduceMotion: Bool
    var nameFocus: FocusState<Bool>.Binding
    @State private var settings = SettingsSection.privacy
    @State private var recordingMode = RecordingLibraryMode.named
    private let teal = Color(red: 0.02, green: 0.60, blue: 0.54)

    var body: some View {
        Group {
            switch tour.phase {
            case .plan, .duration, .confirmStart: planning
            case .startBreak: breakSetup
            case .savedSession: library
            case .editName, .name: profile
            case .privacy, .sharing: settingsPractice
            default: dashboard
            }
        }
        .transition(.opacity)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: tour.phase)
    }

    private func action(_ action: QuickTourAction) -> () -> Void {
        let phase = tour.phase
        let visit = tour.visit
        return { tour.perform(action, phase: phase, visit: visit) }
    }

    private var dashboard: some View {
        let resting = tour.phase == .returned
        let working = tour.phase != .start && !tour.saved
        return VStack(alignment: .leading, spacing: 20) {
            CollectorHeader(profile: UserProfile(name: tour.demoName), onProfile: action(.profile)) {
                WorkStreakFlame(status: WorkStreakStatus(count: 0, frozen: false))
            }.practiceTarget(tour.phase == .profile ? .profile : nil)

            VStack(spacing: 16) {
                if resting {
                    CollectorBreakClock(time: "00:05:00", activity: "Stretch", waiting: false)
                } else {
                    SessionClockFace(time: durationText(Double(tour.elapsed)))
                }
                ConditionChipLayout(spacing: 8) {
                    CollectorTimerChip(title: "Projects", symbol: "doc.text", action: {})
                    CollectorTimerChip(title: "Calendar", symbol: "calendar", action: {})
                    CollectorTimerChip(title: "Conditions", symbol: "plus", action: {})
                    if tour.breaks > 0 && working {
                        CollectorTimerChip(title: "Edit activity", symbol: "square.and.pencil", action: {})
                    }
                }
                .allowsHitTesting(false)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity).padding(26)
            .background {
                TagTintBackground(colors: [], opacity: resting ? 0.2 : 0.15)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
            }
            .overlay(alignment: .topTrailing) {
                Image(systemName: "circle.lefthalf.filled").frame(width: 28, height: 24).padding(10)
                    .accessibilityHidden(true)
            }
            .practiceTarget(tour.phase == .work ? .work : nil)

            DailyProgressDisplay(workMinutes: tour.dailyMinutes, complete: tour.dailyMinutes == 60,
                                 workSeconds: Double(tour.dailyMinutes * 60), active: working && !resting)
                .practiceTarget(tour.phase == .progress ? .progress : nil)

            HStack(spacing: 12) {
                if working {
                    CollectorActionButton(title: "End work", symbol: "stop.fill", action: action(.save))
                        .practiceTarget(tour.phase == .save ? .save : nil)
                    if resting {
                        CollectorActionButton(title: "I'm back", symbol: "arrow.uturn.backward", action: action(.returned))
                            .practiceTarget(.returned)
                    } else {
                        CollectorActionButton(title: "Take a break", symbol: "leaf", action: action(.takeBreak))
                            .practiceTarget(tour.phase == .takeBreak ? .takeBreak : nil)
                    }
                } else {
                    CollectorActionButton(title: "Start work", symbol: "play.fill", action: action(.quickStart))
                        .practiceTarget(tour.phase == .start ? .start : nil)
                }
            }

            CollectorFooter(openSessions: action(.sessions)) {
                Label("Groups", systemImage: "person.2").foregroundStyle(.secondary)
            } trailing: {
                Label("Analytics", systemImage: "chart.bar.xaxis").foregroundStyle(.secondary)
            }
            .practiceTarget(tour.phase == .sessions ? .sessions : nil)
        }
    }

    private var planning: some View {
        let phase = tour.phase
        let visit = tour.visit
        return WorkTargetForm(working: false, asksForFatigue: false, targetMinutes: tour.minutes, practicePhase: phase,
            onPracticeAction: { selection in
                if phase == .plan {
                    tour.perform(.plan, phase: phase, visit: visit)
                    tour.perform(selection, phase: .duration, visit: visit)
                } else {
                    tour.perform(selection, phase: phase, visit: visit)
                }
            }) { _ in
                tour.perform(.confirmStart, phase: .confirmStart, visit: visit)
            }
    }

    private var breakSetup: some View {
        let start = action(.startBreak)
        return BreakSetupForm(asksForRatings: false, practice: true, onCancel: { tour.back() }) { _, _, _, _ in start() }
    }

    private var library: some View {
        RecordingLibraryLayout(mode: $recordingMode) {
            if recordingMode == .named {
                List {
                    NamedRecordingRow(title: "LeetCode · Array Practice", startedAt: .now, duration: 32 * 60)
                }.listStyle(.inset)
            } else {
                List {
                    NamedRecordingRow(title: "FocusFix session", startedAt: .now, duration: 32 * 60)
                }.listStyle(.inset)
            }
            Divider()
            HStack {
                Button {} label: { Image(systemName: "arrow.clockwise") }
                    .accessibilityLabel("Refresh recordings")
                Spacer()
                Button("Export All Parts…") {}
                Button("Export Selected Parts…") {}.buttonStyle(.borderedProminent)
            }
            .padding(18)
            .accessibilityHidden(true)
        }
        .frame(height: 262)
        .practiceTarget(.savedSession)
    }

    private var profile: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Label("Your profile", systemImage: "person.crop.circle").font(.title2.weight(.semibold))
                Spacer()
                Button("Done") {}.disabled(true)
            }
            HStack(spacing: 14) {
                ProfileAvatar(profile: UserProfile(name: tour.demoName), size: 62)
                VStack(alignment: .leading, spacing: 4) {
                    if tour.phase == .name {
                        TextField("Display name", text: Binding(get: { tour.demoName }, set: tour.editName))
                            .textFieldStyle(.roundedBorder).font(.headline).focused(nameFocus)
                            .accessibilityLabel("Display name").practiceTarget(.name)
                    } else {
                        Button(tour.demoName, action: action(.editName)).buttonPressFeedback()
                            .buttonStyle(.plain).font(.headline).practiceTarget(.editName)
                    }
                    Text("Profile on this Mac").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            if tour.phase == .name {
                Button("Save profile", action: action(.next)).buttonPressFeedback().buttonStyle(.borderedProminent)
            }
        }.padding(20)
    }

    private var settingsPractice: some View {
        FocusFixSettingsLayout(section: $settings) { section in
            switch section {
            case .profile:
                ProfileAvatar(profile: UserProfile(name: tour.demoName), size: 44)
                Text(tour.demoName)
            case .general:
                Toggle("Launch at login", isOn: .constant(false))
            case .recording:
                Toggle("Allow activity recording", isOn: .constant(true))
                Button("Manage Input Monitoring") {}
                Toggle("Enable automatic recording", isOn: .constant(false))
            case .reminders:
                Toggle("Screen-use break reminders outside declared work", isOn: .constant(false))
                Toggle("Survey check-ins", isOn: .constant(false))
                Toggle("LeetCode study surveys", isOn: .constant(false))
                Text("Prompt delivery").font(.headline)
                ForEach(PromptKind.allCases) { kind in
                    Picker(kind.rawValue, selection: .constant(PromptDelivery.window)) {
                        Text("Floating window").tag(PromptDelivery.window)
                        Text("Notification").tag(PromptDelivery.notification)
                    }
                    .pickerStyle(.menu)
                }
            case .privacy:
                DisclosureGroup("What is recorded and where it is stored") { PrivacyNoticeDetails() }
                Divider()
                Text("Data sharing").font(.headline)
                Text("Sharing requires approval and your explicit consent.").font(.caption).foregroundStyle(.secondary)
            case .help:
                Label("Quick tour", systemImage: "book.closed")
                Text("Support on GitHub")
            }
        }
        .frame(height: 295)
        .practiceTarget(tour.phase)
    }
}
