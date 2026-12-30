import Foundation

@main struct StartReminderTests {
    typealias Policy = StartReminderPolicy
    static func main() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let noon = calendar.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 12))!
        var s = Policy.Sample(date: noon, calendar: calendar, time: 0, idle: 2)
        var p = Policy()
        func tick(_ seconds: Double = 5, idle: Double = 2) -> Policy.Prompt? {
            s.time += seconds
            s.idle = idle
            return p.sample(s)
        }
        func quiet(_ ticks: Int) { for _ in 0..<ticks { precondition(tick() == nil) } }
        func welcome() -> String {
            p = Policy()
            quiet(24)
            let prompt = tick()!
            precondition(prompt.kind == .welcome)
            return prompt.id
        }
        func back() -> String {
            precondition(tick(1800, idle: 1800) == nil)
            quiet(24)
            let prompt = tick()!
            precondition(prompt.kind == .returned)
            return prompt.id
        }
        let first = welcome()
        precondition(p.respond(.dismiss, id: first, at: s))
        precondition(!p.respond(.start, id: first, at: s))
        let data = try JSONEncoder().encode(p.days)
        p = Policy(days: try JSONDecoder().decode([Policy.Day].self, from: data))
        quiet(30)
        let second = back()
        precondition(tick(899) == nil && tick(1)?.kind == .followUp)
        precondition(!p.respond(.start, id: second, at: s))
        precondition(tick(900) == nil)
        _ = tick(1801, idle: 1801)
        quiet(30)
        precondition(p.days[0].count == 3)
        _ = welcome()
        let dismissed = back()
        precondition(p.respond(.dismiss, id: dismissed, at: s) && tick(900) == nil)
        let last = back()
        precondition(p.respond(.later, id: last, at: s))
        precondition(tick(900)?.kind == .snooze && tick(900) == nil && p.days[0].count == 3)
        let skip = welcome()
        precondition(p.respond(.silence, id: skip, at: s))
        _ = tick(1801, idle: 1801)
        quiet(30)
        s.date = noon.addingTimeInterval(86400)
        quiet(24)
        precondition(tick()?.kind == .welcome)
        s.date = noon
        quiet(30)
        p = Policy()
        p.deferSetup(s)
        quiet(30)
        s.asleep = true
        _ = tick()
        _ = tick(900)
        s.asleep = false
        _ = tick(900)
        quiet(23)
        precondition(tick()?.kind == .welcome)
        p = Policy()
        s.working = true
        _ = tick()
        s.working = false
        s.asleep = true
        _ = tick()
        s.asleep = false
        _ = tick(1799)
        quiet(30)
        let action = back()
        s.restrictions.paused = true
        precondition(!p.respond(.start, id: action, at: s))
        quiet(30)
        s.restrictions.paused = false
        s.banners = false
        _ = welcome()
        _ = tick(1800, idle: 1800)
        quiet(30)
        s.banners = true
        let snoozed = welcome()
        precondition(p.respond(.later, id: snoozed, at: s))
        s.enabled = false
        _ = tick()
        s.enabled = true
        precondition(tick(895) == nil)
        p = Policy()
        quiet(20)
        _ = tick(60)
        quiet(23)
        precondition(tick(idle: 0) == nil && tick()?.kind == .welcome)
        for reason in [Policy.Restrictions(setup: true), .init(recordingOff: true), .init(paused: true),
                       .init(onBreak: true), .init(checkIn: true), .init(dialog: true), .init(presenting: true)] {
            let id = welcome()
            s.restrictions = reason
            precondition(!p.valid(id, at: s) && !p.respond(.start, id: id, at: s))
            p = Policy()
            quiet(40)
            s.restrictions = .init()
            quiet(24)
            precondition(tick()?.kind == .welcome)
        }
        let expired = welcome()
        s.date = noon.addingTimeInterval(86400)
        precondition(!p.respond(.start, id: expired, at: s))
        for idle in 0...40 { precondition(tick(5, idle: Double(idle * 5 + 2)) == nil) }
        quiet(23)
        precondition(tick()?.kind == .welcome)
        let beforePause = welcome()
        precondition(p.respond(.later, id: beforePause, at: s))
        s.restrictions.paused = true
        _ = tick()
        s.restrictions.paused = false
        precondition(tick(895) == nil)
        let beforeWork = welcome()
        precondition(p.respond(.later, id: beforeWork, at: s))
        s.working = true
        _ = tick()
        s.working = false
        precondition(tick(895) == nil)
        let missed = welcome()
        precondition(p.respond(.later, id: missed, at: s))
        precondition(tick(901, idle: 31) == nil && tick() == nil)
        let stale = welcome()
        s.asleep = true
        precondition(!p.respond(.start, id: stale, at: s))
        s.asleep = false
        let live = welcome()
        precondition(p.respond(.start, id: live, at: s) && !p.respond(.start, id: live, at: s))
        // A timezone change within the same civil day must not replay the welcome.
        s.calendar.timeZone = TimeZone(identifier: "America/New_York")!
        quiet(30)
        s.date = s.date.addingTimeInterval(-3600)
        quiet(30)
        precondition(p.days.count == 1)
        print("Balanced start reminder policy passed")
    }
}
