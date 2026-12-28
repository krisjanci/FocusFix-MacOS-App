import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

nonisolated struct LeetCodePeriod: Codable, Identifiable {
    static let duration: TimeInterval = 60 * 60
    static let closingLead: TimeInterval = 2 * 60
    static let grace: TimeInterval = 5 * 60

    struct Response: Codable {
        let presentedAt: Date
        var answeredAt: Date?
        var fatigue: Int?
        var status = "pending"
    }

    let id: UUID
    let projectID: UUID
    let workPeriodID: UUID
    let startedAt: Date
    let deadline: Date
    var segments: [UUID]
    var opening: Response
    var closing: Response?
    var acceptedProblems: [String]?
    var workStatus = "in_progress"
    var endedAt: Date?
    var elapsedSeconds: TimeInterval?

    private enum CodingKeys: String, CodingKey {
        case id, projectID, workPeriodID, startedAt, deadline, segments, opening, closing
        case acceptedProblems, workStatus, endedAt, elapsedSeconds
    }

    init(projectID: UUID, workPeriodID: UUID, startedAt: Date, segment: UUID) {
        id = UUID()
        self.projectID = projectID
        self.workPeriodID = workPeriodID
        self.startedAt = startedAt
        deadline = startedAt.addingTimeInterval(Self.duration)
        segments = [segment]
        opening = Response(presentedAt: startedAt)
    }

    static func problemNames(_ text: String) -> [String] {
        var seen = Set<String>()
        return text.split(whereSeparator: \.isNewline).compactMap { line in
            let name = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, seen.insert(name.lowercased()).inserted else { return nil }
            return name
        }
    }
}

@MainActor
final class LeetCodeStudy: ObservableObject {
    static let shared = LeetCodeStudy()
    static let preferenceKey = "focusfix.leetCodeStudy"
    @Published private(set) var period: LeetCodePeriod?
    @Published private(set) var error: String?

    private let clock = ContinuousClock()
    private var started: ContinuousClock.Instant?
    private var timer: Task<Void, Never>?
    private var form: NSPanel?
    private weak var notifications: BreakNotifications?

    private static func folder() throws -> URL {
        try SessionFiles.root().deletingLastPathComponent().appendingPathComponent("LeetCodePeriods", isDirectory: true)
    }

    var hasPendingSurvey: Bool {
        guard let period else { return false }
        return period.closing?.status == "pending" || period.opening.status == "pending"
    }

    func projectChanged(id: UUID?, name: String?, segment: UUID, workPeriodID: UUID, notifications: BreakNotifications) {
        if let period, period.projectID == id { return }
        interrupt()
        guard UserDefaults.standard.bool(forKey: Self.preferenceKey), let id,
              name?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "leetcode" else { return }
        let new = LeetCodePeriod(projectID: id, workPeriodID: workPeriodID, startedAt: Date(), segment: segment)
        self.notifications = notifications
        started = clock.now
        save(new)
        guard period?.id == new.id else { started = nil; return }
        prompt(closing: false)
        timer = Task { [weak self] in
            guard let self, let start = started else { return }
            for seconds in [LeetCodePeriod.duration - LeetCodePeriod.closingLead,
                            LeetCodePeriod.duration, LeetCodePeriod.duration + LeetCodePeriod.grace] {
                do { try await clock.sleep(until: start.advanced(by: .seconds(seconds))) }
                catch { return }
                guard period?.id == new.id else { return }
                advance()
            }
        }
    }

    func addSegment(_ id: UUID) {
        guard var period, period.workStatus == "in_progress", !period.segments.contains(id) else { return }
        period.segments.append(id)
        save(period)
    }

    func endWork() {
        advance()
        if period?.workStatus == "in_progress" { interrupt() }
    }

    func interrupt() {
        timer?.cancel()
        timer = nil
        if var period {
            if period.workStatus == "in_progress" {
                period.workStatus = "interrupted"
                period.elapsedSeconds = min(elapsed, LeetCodePeriod.duration)
                period.endedAt = Date()
            }
            if period.opening.status == "pending" { period.opening.status = "missing" }
            if period.closing?.status == "pending" { period.closing?.status = "missing" }
            save(period)
        }
        period = nil
        started = nil
        dismissPrompt()
    }

    private var elapsed: TimeInterval {
        guard let started else { return 0 }
        let value = started.duration(to: clock.now).components
        return Double(value.seconds) + Double(value.attoseconds) / 1e18
    }

    private func advance() {
        guard var period, started != nil else { return }
        let time = elapsed
        if time >= LeetCodePeriod.duration - LeetCodePeriod.closingLead, period.closing == nil {
            if period.opening.status == "pending" { period.opening.status = "missing" }
            period.closing = .init(presentedAt: Date())
            dismissPrompt()
            save(period)
            if time < LeetCodePeriod.duration + LeetCodePeriod.grace { prompt(closing: true) }
        }
        if time >= LeetCodePeriod.duration, period.workStatus == "in_progress" {
            period.workStatus = "completed"
            period.elapsedSeconds = LeetCodePeriod.duration
            period.endedAt = period.deadline
            save(period)
        }
        if time >= LeetCodePeriod.duration + LeetCodePeriod.grace, period.closing?.status == "pending" {
            period.closing?.status = "missing"
            save(period)
            dismissPrompt()
        }
    }

    private func prompt(closing: Bool) {
        guard let period else { return }
        notifications?.sendLeetCode(id: period.id, closing: closing)
    }

    func showSurvey() {
        advance()
        guard let period, hasPendingSurvey else { return }
        if let form { form.makeKeyAndOrderFront(nil); return }
        let isClosing = period.closing != nil
        notifications?.clearLeetCode()
        let panel = NSPanel(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        panel.title = "FocusFix"
        panel.isReleasedWhenClosed = false
        let host = NSHostingController(rootView: LeetCodeSurveyForm(closing: isClosing, deadline: period.deadline) { [weak self] fatigue, names in
            self?.answer(id: period.id, closing: isClosing, fatigue: fatigue, names: names)
        }.modifier(SavedAppearance()))
        panel.contentViewController = host
        panel.setContentSize(host.view.fittingSize)
        panel.center()
        form = panel
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }

    func skipSurvey() {
        advance()
        guard let period, hasPendingSurvey else { return }
        answer(id: period.id, closing: period.closing != nil, fatigue: nil, names: nil)
    }

    private func answer(id: UUID, closing: Bool, fatigue: Int?, names: String?) {
        advance()
        guard var period, period.id == id else { return }
        let timestamp = Date()
        if closing {
            guard period.closing?.status == "pending" else { return }
            period.closing?.fatigue = fatigue
            period.closing?.answeredAt = timestamp
            period.closing?.status = fatigue == nil ? "skipped" : elapsed >= LeetCodePeriod.duration ? "late" : "answered"
            period.acceptedProblems = names.map(LeetCodePeriod.problemNames)
        } else {
            guard period.opening.status == "pending" else { return }
            period.opening.fatigue = fatigue
            period.opening.answeredAt = timestamp
            period.opening.status = fatigue == nil ? "skipped" : "answered"
        }
        save(period)
        if error == nil { dismissPrompt() }
    }

    private func dismissPrompt() {
        notifications?.clearLeetCode()
        form?.close()
        form = nil
    }

    private func save(_ value: LeetCodePeriod) {
        do {
            let folder = try Self.folder()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(value).write(to: folder.appendingPathComponent(value.id.uuidString + ".json"), options: .atomic)
            period = value
            error = nil
        } catch {
            self.error = "Couldn’t save the LeetCode period. \(error.localizedDescription)"
        }
    }

    func export() {
        do {
            let folder = try Self.folder()
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let files = FileManager.default.fileExists(atPath: folder.path)
                ? try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                : []
            let records = try files.filter { $0.pathExtension == "json" }.compactMap { file -> LeetCodePeriod? in
                let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                guard values.isRegularFile == true, values.isSymbolicLink != true else { return nil }
                var record = try decoder.decode(LeetCodePeriod.self, from: Data(contentsOf: file))
                if record.id != period?.id {
                    if record.workStatus == "in_progress" { record.workStatus = "interrupted" }
                    if record.opening.status == "pending" { record.opening.status = "missing" }
                    if record.closing?.status == "pending" { record.closing?.status = "missing" }
                }
                return record
            }.sorted { $0.startedAt < $1.startedAt }
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.json]
            panel.nameFieldStringValue = "FocusFix-LeetCode-periods.json"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(records).write(to: url, options: .atomic)
            error = nil
        } catch {
            self.error = "Couldn’t export the LeetCode periods. \(error.localizedDescription)"
        }
    }
}

private struct LeetCodeSurveyForm: View {
    let closing: Bool
    let deadline: Date
    let onAnswer: (Int?, String?) -> Void
    @State private var fatigue: Int?
    @State private var names = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text(closing ? "LeetCode closing survey" : "LeetCode opening survey").font(.title2.bold())
            Text("How mentally fatigued do you feel right now?")
            Picker("Mental fatigue (0 = none, 10 = extreme)", selection: $fatigue) {
                Text("Choose a rating").tag(nil as Int?)
                ForEach(0...10, id: \.self) { Text(String($0)).tag(Optional($0)) }
            }
            if closing {
                Text("Accepted problem names").font(.headline)
                Text("Enter one problem per line. Include only problems accepted by \(deadline.formatted(date: .omitted, time: .shortened)). Leave this empty if none were accepted.")
                    .foregroundStyle(.secondary)
                TextEditor(text: $names).frame(minHeight: 85)
                    .accessibilityLabel("Accepted problem names")
            }
            HStack {
                Spacer()
                Button("Skip") { onAnswer(nil, nil) }
                Button("Save") { onAnswer(fatigue, closing ? names : nil) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(fatigue == nil)
            }
        }
        .padding(22)
        .frame(width: 440)
    }
}
