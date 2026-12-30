import Foundation

// MARK: - FF: BALANCED START REMINDERS
// Only daily decisions survive a relaunch. Encounters and action tokens die with the process.
nonisolated struct StartReminderPolicy {
    struct Day: Codable, Equatable {
        var key: Int
        var satisfied = false
        var deferred = false
        var silent = false
        var count = 0
    }
    struct Restrictions {
        var setup = false
        var recordingOff = false
        var paused = false
        var onBreak = false
        var checkIn = false
        var dialog = false
        var presenting = false
        var blocked: Bool { setup || recordingOff || paused || onBreak || checkIn || dialog || presenting }
    }
    struct Sample {
        var date: Date
        var calendar: Calendar
        var time: Double // ContinuousClock seconds, including sleep
        var idle: Double
        var enabled = true
        var working = false
        var asleep = false
        var restrictions = Restrictions()
        var banners = true

        var day: Int {
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            return (parts.year ?? 0) * 10000 + (parts.month ?? 0) * 100 + (parts.day ?? 0)
        }
        var active: Bool { idle.isFinite && idle >= 0 && idle < idleLimit }
        var eligible: Bool { enabled && !working && !asleep && !restrictions.blocked && active }
    }
    enum Kind { case welcome, returned, followUp, snooze }
    enum Action: String { case start, tasks, later, silence, dismiss, open }
    struct Prompt: Equatable {
        let kind: Kind
        let id = UUID().uuidString
    }
    static let idleLimit = 30.0
    static let wait = 120.0
    static let absence = 1800.0
    static let delay = 900.0
    static let limit = 3
    private(set) var days: [Day] = []
    private(set) var current: Prompt?
    private var due: (time: Double, kind: Kind)?
    private var previous: Double?
    private var sleepStart: Double?
    private var waitingForReturn = false
    private var returned = false
    private var credit = 0.0
    private var freshAfter: Double?

    init(days: [Day] = []) { self.days = days }

    private mutating func resetEncounter() {
        current = nil
        due = nil
        returned = false
        credit = 0
        freshAfter = nil
    }

    private mutating func selectDay(_ sample: Sample) {
        guard days.first?.key != sample.day else { return }
        let today = days.first { $0.key == sample.day } ?? Day(key: sample.day)
        // Keep a small rolling set so crossing a timezone boundary and back cannot replay a welcome.
        days = [today] + days.filter { $0.key != sample.day }.prefix(6)
        resetEncounter()
        previous = nil
        waitingForReturn = false
        sleepStart = nil
    }

    mutating func deferSetup(_ sample: Sample) {
        selectDay(sample)
        days[0].deferred = true
        resetEncounter()
    }

    mutating func silence(_ sample: Sample) {
        selectDay(sample)
        days[0].silent = true
        resetEncounter()
    }

    mutating func sample(_ s: Sample) -> Prompt? {
        selectDay(s)
        let dt = s.time - (previous ?? s.time)
        previous = s.time
        if s.working { days[0].satisfied = true }
        guard s.enabled, !days[0].silent else {
            resetEncounter()
            sleepStart = nil
            waitingForReturn = false
            return nil
        }
        if s.asleep {
            if sleepStart == nil { sleepStart = s.time }
            credit = 0
            freshAfter = nil
            current = nil
        } else if let start = sleepStart {
            if s.time - start >= Self.absence { waitingForReturn = true }
            sleepStart = nil
            freshAfter = s.time
        }
        if s.idle.isFinite && s.idle >= Self.absence { waitingForReturn = true }
        if waitingForReturn {
            resetEncounter()
            guard !s.asleep, s.active else { return nil }
            waitingForReturn = false
            days[0].deferred = false
            returned = true
            freshAfter = s.time
        }
        guard !s.working, !s.restrictions.blocked else { resetEncounter(); return nil }
        if !s.banners {
            due = nil
            if current?.kind != .welcome { current = nil }
        }
        if let deadline = due, deadline.time <= s.time {
            due = nil
            current = nil
            guard s.eligible, s.banners, s.time - deadline.time < 10,
                  deadline.kind == .snooze || days[0].count < Self.limit else { return nil }
            return show(deadline.kind, at: s.time)
        }
        guard !s.asleep, s.active else { current = nil; return nil }
        guard current == nil, due == nil, !days[0].deferred,
              days[0].count < Self.limit, !days[0].satisfied || returned else { return nil }
        guard let freshAfter, dt >= 0, dt <= 10 else {
            freshAfter = s.time
            credit = 0
            return nil
        }
        guard s.time - s.idle >= freshAfter else { return nil }
        credit += dt
        guard credit >= Self.wait, s.idle >= 1 else { return nil }
        if days[0].satisfied && !s.banners { returned = false; return nil }
        return show(days[0].satisfied ? .returned : .welcome, at: s.time)
    }

    private mutating func show(_ kind: Kind, at time: Double) -> Prompt {
        resetEncounter()
        days[0].satisfied = true
        if kind != .snooze { days[0].count += 1 }
        if kind == .returned && days[0].count < Self.limit { due = (time + Self.delay, .followUp) }
        let prompt = Prompt(kind: kind)
        current = prompt
        return prompt
    }

    func valid(_ id: String, at s: Sample) -> Bool {
        guard let current, current.id == id, days.first?.key == s.day, s.eligible,
              current.kind == .welcome || s.banners else { return false }
        return true
    }

    mutating func respond(_ action: Action, id: String, at s: Sample) -> Bool {
        guard current?.id == id else { return false }
        let allowed = valid(id, at: s)
        resetEncounter()
        guard allowed else { return false }
        if action == .silence { silence(s) }
        if action == .later && s.banners { due = (s.time + Self.delay, .snooze) }
        return true
    }
}
