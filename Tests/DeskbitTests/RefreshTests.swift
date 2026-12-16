import Foundation
import Testing
@testable import Deskbit

@Test func usageRefreshesEveryMinuteAndCalendarEveryFive() throws {
    var schedule = RefreshSchedule()
    let start = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 10)))
    #expect(schedule.next(at: start) == .all)
    for minute in 0...5 {
        let now = start.addingTimeInterval(Double(60 * minute))
        let scope = try #require(schedule.next(at: now))
        #expect(scope == (minute % 5 == 0 ? .all : .usage))
        schedule.started(scope, at: now)
        #expect(schedule.next(at: now.addingTimeInterval(59)) == nil)
    }
    let manual = start.addingTimeInterval(352)
    schedule.started(.all, at: manual)
    #expect(schedule.next(at: manual.addingTimeInterval(10)) == nil)
    #expect(schedule.next(at: manual.addingTimeInterval(60)) == .usage)
    #expect(schedule.next(at: manual.addingTimeInterval(3600)) == .all)
    #expect(schedule.next(at: start) == .all)
    let midnight = Calendar.current.startOfDay(for: start)
    schedule.started(.all, at: midnight.addingTimeInterval(-5))
    #expect(schedule.next(at: midnight) == .all)
}
