@testable import AgentControlMacRuntime
import XCTest

final class BackupScheduleParserTests: XCTestCase {
    func testParsesChineseCalendarLikeIntervals() throws {
        XCTAssertEqual(BackupScheduleParser.parse("每天")?.unit, .day)
        XCTAssertEqual(BackupScheduleParser.parse("每周")?.unit, .week)
        XCTAssertEqual(BackupScheduleParser.parse("每月")?.unit, .month)
        XCTAssertEqual(BackupScheduleParser.parse("每两个月")?.interval, 2)
        XCTAssertEqual(BackupScheduleParser.parse("每年")?.unit, .year)
        XCTAssertEqual(BackupScheduleParser.parse("每两天")?.interval, 2)
        XCTAssertEqual(BackupScheduleParser.parse("每 3 小时")?.intervalMinutes, 180)
        XCTAssertEqual(BackupScheduleParser.parse("每 45 分钟")?.intervalMinutes, 45)
    }

    func testParsesEnglishIntervals() throws {
        XCTAssertEqual(BackupScheduleParser.parse("daily")?.unit, .day)
        XCTAssertEqual(BackupScheduleParser.parse("weekly")?.unit, .week)
        XCTAssertEqual(BackupScheduleParser.parse("monthly")?.unit, .month)
        XCTAssertEqual(BackupScheduleParser.parse("every 2 months")?.interval, 2)
        XCTAssertEqual(BackupScheduleParser.parse("yearly")?.unit, .year)
        XCTAssertEqual(BackupScheduleParser.parse("every 2 days")?.interval, 2)
        XCTAssertEqual(BackupScheduleParser.parse("3h")?.intervalMinutes, 180)
    }

    func testDisplayTextUsesReadableUnitsAndTime() {
        let text = AppText(language: .simplifiedChinese)
        let time = BackupScheduleParser.time(hour: 9, minute: 30)

        XCTAssertEqual(BackupScheduleParser.displayText(interval: 1, unit: .day, time: time, text: text), "每天 09:30")
        XCTAssertEqual(BackupScheduleParser.displayText(interval: 2, unit: .day, time: time, text: text), "每 2 天 09:30")
        XCTAssertEqual(BackupScheduleParser.displayText(interval: 1, unit: .week, time: time, weekday: 2, text: text), "每周 周一 09:30")
        XCTAssertEqual(BackupScheduleParser.displayText(interval: 1, unit: .month, time: time, monthDay: 15, text: text), "每月 15 日 09:30")
        XCTAssertEqual(BackupScheduleParser.displayText(interval: 2, unit: .year, time: time, yearMonth: 5, yearDay: 14, text: text), "每 2 年 5 月 14 日 09:30")
        XCTAssertEqual(BackupScheduleParser.displayText(interval: 3, unit: .hour, time: time, text: text), "每 3 小时，从 09:30 起")
    }

    func testScheduleUsesSelectedTimeAndInterval() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let anchor = try XCTUnwrap(calendar.date(from: DateComponents(
            timeZone: calendar.timeZone,
            year: 2026,
            month: 5,
            day: 14,
            hour: 9,
            minute: 30
        )))
        let time = BackupScheduleParser.time(hour: 9, minute: 30, calendar: calendar, anchorDate: anchor)
        let beforeNextRun = try XCTUnwrap(calendar.date(from: DateComponents(
            timeZone: calendar.timeZone,
            year: 2026,
            month: 5,
            day: 16,
            hour: 9,
            minute: 29
        )))
        let nextRun = try XCTUnwrap(calendar.date(from: DateComponents(
            timeZone: calendar.timeZone,
            year: 2026,
            month: 5,
            day: 16,
            hour: 9,
            minute: 30
        )))

        XCTAssertFalse(BackupScheduleParser.shouldRun(
            lastRunAt: anchor,
            now: beforeNextRun,
            interval: 2,
            unit: .day,
            time: time,
            calendar: calendar
        ))
        XCTAssertTrue(BackupScheduleParser.shouldRun(
            lastRunAt: anchor,
            now: nextRun,
            interval: 2,
            unit: .day,
            time: time,
            calendar: calendar
        ))
    }

    func testScheduleUsesCalendarMonthsAndYears() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let anchor = try XCTUnwrap(calendar.date(from: DateComponents(
            timeZone: calendar.timeZone,
            year: 2026,
            month: 5,
            day: 14,
            hour: 9,
            minute: 30
        )))
        let time = BackupScheduleParser.time(hour: 9, minute: 30, calendar: calendar, anchorDate: anchor)
        let nextMonthRun = try XCTUnwrap(calendar.date(from: DateComponents(
            timeZone: calendar.timeZone,
            year: 2026,
            month: 6,
            day: 15,
            hour: 9,
            minute: 30
        )))
        let nextYearRun = try XCTUnwrap(calendar.date(from: DateComponents(
            timeZone: calendar.timeZone,
            year: 2027,
            month: 5,
            day: 14,
            hour: 9,
            minute: 30
        )))

        XCTAssertTrue(BackupScheduleParser.shouldRun(
            lastRunAt: anchor,
            now: nextMonthRun,
            interval: 1,
            unit: .month,
            time: time,
            monthDay: 15,
            calendar: calendar
        ))
        XCTAssertTrue(BackupScheduleParser.shouldRun(
            lastRunAt: anchor,
            now: nextYearRun,
            interval: 1,
            unit: .year,
            time: time,
            yearMonth: 5,
            yearDay: 14,
            calendar: calendar
        ))
    }

    func testWeeklyScheduleUsesSelectedWeekday() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let anchor = try XCTUnwrap(calendar.date(from: DateComponents(
            timeZone: calendar.timeZone,
            year: 2026,
            month: 5,
            day: 14,
            hour: 9,
            minute: 30
        )))
        let time = BackupScheduleParser.time(hour: 9, minute: 30, calendar: calendar, anchorDate: anchor)
        let nextMonday = try XCTUnwrap(calendar.date(from: DateComponents(
            timeZone: calendar.timeZone,
            year: 2026,
            month: 5,
            day: 18,
            hour: 9,
            minute: 30
        )))

        XCTAssertTrue(BackupScheduleParser.shouldRun(
            lastRunAt: anchor,
            now: nextMonday,
            interval: 1,
            unit: .week,
            time: time,
            weekday: 2,
            calendar: calendar
        ))
    }
}
