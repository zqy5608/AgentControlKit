import Foundation

enum BackupScheduleUnit: String, CaseIterable, Identifiable, Sendable {
    case minute
    case hour
    case day
    case week
    case month
    case year

    var id: String { rawValue }

    var minutes: Int {
        switch self {
        case .minute:
            return 1
        case .hour:
            return 60
        case .day:
            return 60 * 24
        case .week:
            return 60 * 24 * 7
        case .month:
            return 60 * 24 * 30
        case .year:
            return 60 * 24 * 365
        }
    }

    init?(cliValue: String) {
        switch cliValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "minute", "minutes", "min", "mins", "m", "分钟", "分":
            self = .minute
        case "hour", "hours", "hr", "hrs", "h", "小时":
            self = .hour
        case "day", "days", "d", "天", "日":
            self = .day
        case "week", "weeks", "w", "周", "星期", "礼拜":
            self = .week
        case "month", "months", "mo", "mos", "月", "个月":
            self = .month
        case "year", "years", "yr", "yrs", "y", "年":
            self = .year
        default:
            return nil
        }
    }

    func title(interval: Int, text: AppText) -> String {
        switch self {
        case .minute:
            return interval == 1 ? text.t("分钟", "Minute") : text.t("分钟", "Minutes")
        case .hour:
            return interval == 1 ? text.t("小时", "Hour") : text.t("小时", "Hours")
        case .day:
            return interval == 1 ? text.t("天", "Day") : text.t("天", "Days")
        case .week:
            return interval == 1 ? text.t("周", "Week") : text.t("周", "Weeks")
        case .month:
            return interval == 1 ? text.t("月", "Month") : text.t("月", "Months")
        case .year:
            return interval == 1 ? text.t("年", "Year") : text.t("年", "Years")
        }
    }
}

struct BackupSchedule: Equatable, Sendable {
    let originalText: String
    let interval: Int
    let unit: BackupScheduleUnit
    let time: Date

    var intervalMinutes: Int {
        BackupScheduleParser.normalizedMinutes(interval * unit.minutes)
    }

    func displayText(_ text: AppText) -> String {
        BackupScheduleParser.displayText(interval: interval, unit: unit, time: time, text: text)
    }
}

enum BackupScheduleParser {
    static let defaultText = "每 1 小时"
    static let defaultInterval = 1
    static let defaultUnit = BackupScheduleUnit.hour
    static let minimumInterval = 1
    static let minimumMinutes = 1
    static let maximumMinutes = 60 * 24 * 365 * 10

    static func parse(_ rawValue: String, time: Date = defaultTime()) -> BackupSchedule? {
        let original = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !original.isEmpty else { return nil }

        if let components = parseEnglish(original) ?? parseChinese(original) {
            return BackupSchedule(
                originalText: original,
                interval: normalizedInterval(components.interval, unit: components.unit),
                unit: components.unit,
                time: time
            )
        }
        return nil
    }

    static func displayText(
        interval: Int,
        unit: BackupScheduleUnit,
        time: Date,
        weekday: Int = defaultWeekday(),
        monthDay: Int = defaultMonthDay(),
        yearMonth: Int = defaultYearMonth(),
        yearDay: Int = defaultMonthDay(),
        text: AppText
    ) -> String {
        let normalized = normalizedInterval(interval, unit: unit)
        let base: String
        switch unit {
        case .minute:
            base = normalized == 1
                ? text.t("每分钟", "Every minute")
                : text.t("每 \(normalized) 分钟", "Every \(normalized) minutes")
        case .hour:
            base = normalized == 1
                ? text.t("每小时", "Hourly")
                : text.t("每 \(normalized) 小时", "Every \(normalized) hours")
        case .day:
            base = normalized == 1
                ? text.t("每天", "Daily")
                : text.t("每 \(normalized) 天", "Every \(normalized) days")
        case .week:
            base = normalized == 1
                ? text.t("每周 \(weekdayTitle(weekday, text: text))", "Weekly on \(weekdayTitle(weekday, text: text))")
                : text.t("每 \(normalized) 周 \(weekdayTitle(weekday, text: text))", "Every \(normalized) weeks on \(weekdayTitle(weekday, text: text))")
        case .month:
            base = normalized == 1
                ? text.t("每月 \(normalizedMonthDay(monthDay)) 日", "Monthly on day \(normalizedMonthDay(monthDay))")
                : text.t("每 \(normalized) 个月 \(normalizedMonthDay(monthDay)) 日", "Every \(normalized) months on day \(normalizedMonthDay(monthDay))")
        case .year:
            let month = normalizedMonth(yearMonth)
            let day = normalizedYearDay(yearDay, month: month)
            base = normalized == 1
                ? text.t("每年 \(month) 月 \(day) 日", "Yearly on \(monthTitle(month, text: text)) \(day)")
                : text.t("每 \(normalized) 年 \(month) 月 \(day) 日", "Every \(normalized) years on \(monthTitle(month, text: text)) \(day)")
        }

        let clock = timeString(for: time)
        switch unit {
        case .minute, .hour:
            return text.t("\(base)，从 \(clock) 起", "\(base), anchored at \(clock)")
        case .day, .week, .month, .year:
            return "\(base) \(clock)"
        }
    }

    static func displayText(forMinutes minutes: Int, text: AppText) -> String {
        let components = scheduleComponents(forMinutes: minutes)
        return displayText(
            interval: components.interval,
            unit: components.unit,
            time: defaultTime(),
            text: text
        )
    }

    static func scheduleComponents(forMinutes minutes: Int) -> (interval: Int, unit: BackupScheduleUnit) {
        let normalized = normalizedMinutes(minutes)
        for unit in [BackupScheduleUnit.year, .month, .week, .day, .hour, .minute] {
            guard normalized % unit.minutes == 0 else { continue }
            let interval = normalized / unit.minutes
            if interval <= maxInterval(for: unit) {
                return (interval, unit)
            }
        }
        return (normalizedInterval(normalized, unit: .minute), .minute)
    }

    static func normalizedInterval(_ interval: Int, unit: BackupScheduleUnit) -> Int {
        min(max(interval, minimumInterval), maxInterval(for: unit))
    }

    static func maxInterval(for unit: BackupScheduleUnit) -> Int {
        switch unit {
        case .minute:
            return 24 * 60
        case .hour:
            return 24 * 365
        case .day:
            return 365 * 10
        case .week:
            return 52 * 10
        case .month:
            return 12 * 10
        case .year:
            return 10
        }
    }

    static func normalizedMinutes(_ minutes: Int) -> Int {
        min(max(minutes, minimumMinutes), maximumMinutes)
    }

    static func normalizedWeekday(_ weekday: Int) -> Int {
        min(max(weekday, 1), 7)
    }

    static func normalizedMonthDay(_ day: Int) -> Int {
        min(max(day, 1), 31)
    }

    static func normalizedMonth(_ month: Int) -> Int {
        min(max(month, 1), 12)
    }

    static func normalizedYearDay(_ day: Int, month: Int) -> Int {
        min(max(day, 1), maxDay(inMonth: month))
    }

    static func maxDay(inMonth month: Int) -> Int {
        switch normalizedMonth(month) {
        case 2:
            return 29
        case 4, 6, 9, 11:
            return 30
        default:
            return 31
        }
    }

    static func defaultWeekday(calendar: Calendar = .current, date: Date = Date()) -> Int {
        normalizedWeekday(calendar.component(.weekday, from: date))
    }

    static func defaultMonthDay(calendar: Calendar = .current, date: Date = Date()) -> Int {
        normalizedMonthDay(calendar.component(.day, from: date))
    }

    static func defaultYearMonth(calendar: Calendar = .current, date: Date = Date()) -> Int {
        normalizedMonth(calendar.component(.month, from: date))
    }

    static func defaultTime(calendar: Calendar = .current) -> Date {
        time(hour: 9, minute: 0, calendar: calendar)
    }

    static func time(hour: Int, minute: Int, calendar: Calendar = .current, anchorDate: Date = Date()) -> Date {
        var components = calendar.dateComponents([.year, .month, .day], from: anchorDate)
        components.hour = min(max(hour, 0), 23)
        components.minute = min(max(minute, 0), 59)
        components.second = 0
        components.nanosecond = 0
        return calendar.date(from: components) ?? anchorDate
    }

    static func parseTime(_ rawValue: String, calendar: Calendar = .current) -> Date? {
        let parts = rawValue.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":")
        guard parts.count == 2,
              let hour = Int(parts[0]),
              let minute = Int(parts[1]),
              (0...23).contains(hour),
              (0...59).contains(minute) else {
            return nil
        }
        return time(hour: hour, minute: minute, calendar: calendar)
    }

    static func parseWeekday(_ rawValue: String) -> Int? {
        let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let intValue = Int(value), (1...7).contains(intValue) {
            return intValue
        }
        switch value {
        case "sunday", "sun", "周日", "周天", "星期日", "星期天", "礼拜日", "礼拜天", "日", "天":
            return 1
        case "monday", "mon", "周一", "星期一", "礼拜一", "一":
            return 2
        case "tuesday", "tue", "tues", "周二", "星期二", "礼拜二", "二":
            return 3
        case "wednesday", "wed", "周三", "星期三", "礼拜三", "三":
            return 4
        case "thursday", "thu", "thur", "thurs", "周四", "星期四", "礼拜四", "四":
            return 5
        case "friday", "fri", "周五", "星期五", "礼拜五", "五":
            return 6
        case "saturday", "sat", "周六", "星期六", "礼拜六", "六":
            return 7
        default:
            return nil
        }
    }

    static func timeString(for date: Date, calendar: Calendar = .current) -> String {
        let components = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", components.hour ?? 0, components.minute ?? 0)
    }

    static func yearString(for date: Date, calendar: Calendar = .current) -> String {
        "\(calendar.component(.year, from: date))"
    }

    static func weekdayTitle(_ weekday: Int, text: AppText) -> String {
        switch normalizedWeekday(weekday) {
        case 1:
            return text.t("周日", "Sunday")
        case 2:
            return text.t("周一", "Monday")
        case 3:
            return text.t("周二", "Tuesday")
        case 4:
            return text.t("周三", "Wednesday")
        case 5:
            return text.t("周四", "Thursday")
        case 6:
            return text.t("周五", "Friday")
        default:
            return text.t("周六", "Saturday")
        }
    }

    static func monthTitle(_ month: Int, text: AppText) -> String {
        let normalized = normalizedMonth(month)
        let english = Calendar(identifier: .gregorian).monthSymbols[normalized - 1]
        return text.t("\(normalized) 月", english)
    }

    static func shouldRun(
        lastRunAt: Date?,
        now: Date = Date(),
        interval: Int,
        unit: BackupScheduleUnit,
        time: Date,
        weekday: Int = defaultWeekday(),
        monthDay: Int = defaultMonthDay(),
        yearMonth: Int = defaultYearMonth(),
        yearDay: Int = defaultMonthDay(),
        calendar: Calendar = .current
    ) -> Bool {
        let normalized = normalizedInterval(interval, unit: unit)
        if let lastRunAt {
            guard let next = scheduledDate(
                after: lastRunAt,
                interval: normalized,
                unit: unit,
                time: time,
                weekday: weekday,
                monthDay: monthDay,
                yearMonth: yearMonth,
                yearDay: yearDay,
                calendar: calendar
            ) else {
                return true
            }
            return now >= next
        }

        guard let previous = scheduledDate(
            onOrBefore: now,
            interval: normalized,
            unit: unit,
            time: time,
            weekday: weekday,
            monthDay: monthDay,
            yearMonth: yearMonth,
            yearDay: yearDay,
            calendar: calendar
        ) else {
            return false
        }
        return now.timeIntervalSince(previous) < 90
    }

    private static func scheduledDate(
        after reference: Date,
        interval: Int,
        unit: BackupScheduleUnit,
        time: Date,
        weekday: Int,
        monthDay: Int,
        yearMonth: Int,
        yearDay: Int,
        calendar: Calendar
    ) -> Date? {
        if let previous = scheduledDate(
            onOrBefore: reference,
            interval: interval,
            unit: unit,
            time: time,
            weekday: weekday,
            monthDay: monthDay,
            yearMonth: yearMonth,
            yearDay: yearDay,
            calendar: calendar
        ) {
            return nextOccurrence(
                after: previous,
                interval: interval,
                unit: unit,
                weekday: weekday,
                monthDay: monthDay,
                yearMonth: yearMonth,
                yearDay: yearDay,
                calendar: calendar
            )
        }

        let anchor = recurrenceAnchor(
            unit: unit,
            time: time,
            weekday: weekday,
            monthDay: monthDay,
            yearMonth: yearMonth,
            yearDay: yearDay,
            calendar: calendar
        )
        guard let anchor else { return nil }
        return anchor > reference
            ? anchor
            : nextOccurrence(after: anchor, interval: interval, unit: unit, weekday: weekday, monthDay: monthDay, yearMonth: yearMonth, yearDay: yearDay, calendar: calendar)
    }

    private static func scheduledDate(
        onOrBefore reference: Date,
        interval: Int,
        unit: BackupScheduleUnit,
        time: Date,
        weekday: Int,
        monthDay: Int,
        yearMonth: Int,
        yearDay: Int,
        calendar: Calendar
    ) -> Date? {
        guard let anchor = recurrenceAnchor(
            unit: unit,
            time: time,
            weekday: weekday,
            monthDay: monthDay,
            yearMonth: yearMonth,
            yearDay: yearDay,
            calendar: calendar
        ), reference >= anchor else {
            return nil
        }

        switch unit {
        case .minute, .hour:
            let intervalSeconds = TimeInterval(interval * unit.minutes * 60)
            guard intervalSeconds > 0 else { return nil }
            let steps = floor(reference.timeIntervalSince(anchor) / intervalSeconds)
            return anchor.addingTimeInterval(steps * intervalSeconds)
        case .day, .week, .month, .year:
            var candidate = anchor
            while let next = nextOccurrence(
                after: candidate,
                interval: interval,
                unit: unit,
                weekday: weekday,
                monthDay: monthDay,
                yearMonth: yearMonth,
                yearDay: yearDay,
                calendar: calendar
            ), next <= reference {
                candidate = next
            }
            return candidate <= reference ? candidate : nil
        }
    }

    private static func recurrenceAnchor(
        unit: BackupScheduleUnit,
        time: Date,
        weekday: Int,
        monthDay: Int,
        yearMonth: Int,
        yearDay: Int,
        calendar: Calendar
    ) -> Date? {
        let base = normalizedAnchor(time, calendar: calendar)
        switch unit {
        case .minute, .hour, .day:
            return base
        case .week:
            return firstWeeklyOccurrence(onOrAfter: base, weekday: weekday, calendar: calendar)
        case .month:
            return firstMonthlyOccurrence(onOrAfter: base, day: monthDay, calendar: calendar)
        case .year:
            return firstYearlyOccurrence(onOrAfter: base, month: yearMonth, day: yearDay, calendar: calendar)
        }
    }

    private static func nextOccurrence(
        after date: Date,
        interval: Int,
        unit: BackupScheduleUnit,
        weekday: Int,
        monthDay: Int,
        yearMonth: Int,
        yearDay: Int,
        calendar: Calendar
    ) -> Date? {
        switch unit {
        case .minute, .hour:
            return date.addingTimeInterval(TimeInterval(interval * unit.minutes * 60))
        case .day:
            return calendar.date(byAdding: .day, value: interval, to: date)
        case .week:
            return calendar.date(byAdding: .day, value: interval * 7, to: date)
        case .month:
            return nextMonthlyOccurrence(after: date, interval: interval, day: monthDay, calendar: calendar)
        case .year:
            return nextYearlyOccurrence(after: date, interval: interval, month: yearMonth, day: yearDay, calendar: calendar)
        }
    }

    private static func firstWeeklyOccurrence(
        onOrAfter reference: Date,
        weekday: Int,
        calendar: Calendar
    ) -> Date? {
        let targetWeekday = normalizedWeekday(weekday)
        let currentWeekday = calendar.component(.weekday, from: reference)
        let delta = (targetWeekday - currentWeekday + 7) % 7
        guard var candidate = calendar.date(byAdding: .day, value: delta, to: reference) else {
            return nil
        }
        if candidate < reference {
            candidate = calendar.date(byAdding: .day, value: 7, to: candidate) ?? candidate
        }
        return candidate
    }

    private static func firstMonthlyOccurrence(
        onOrAfter reference: Date,
        day: Int,
        calendar: Calendar
    ) -> Date? {
        let components = calendar.dateComponents([.year, .month], from: reference)
        guard let year = components.year, let month = components.month else { return nil }
        return monthlyOccurrence(onOrAfter: reference, startYear: year, startMonth: month, interval: 1, day: day, calendar: calendar)
    }

    private static func nextMonthlyOccurrence(
        after reference: Date,
        interval: Int,
        day: Int,
        calendar: Calendar
    ) -> Date? {
        let components = calendar.dateComponents([.year, .month], from: reference)
        guard let year = components.year, let month = components.month else { return nil }
        return monthlyOccurrence(onOrAfter: reference, startYear: year, startMonth: month + interval, interval: interval, day: day, calendar: calendar)
    }

    private static func monthlyOccurrence(
        onOrAfter reference: Date,
        startYear: Int,
        startMonth: Int,
        interval: Int,
        day: Int,
        calendar: Calendar
    ) -> Date? {
        let normalizedDay = normalizedMonthDay(day)
        var monthOffset = 0
        while monthOffset <= maxInterval(for: .month) {
            let totalMonth = startMonth + monthOffset
            let year = startYear + (totalMonth - 1) / 12
            let month = ((totalMonth - 1) % 12) + 1
            if let candidate = date(year: year, month: month, day: normalizedDay, matchingTimeOf: reference, calendar: calendar),
               candidate >= reference {
                return candidate
            }
            monthOffset += interval
        }
        return nil
    }

    private static func firstYearlyOccurrence(
        onOrAfter reference: Date,
        month: Int,
        day: Int,
        calendar: Calendar
    ) -> Date? {
        let year = calendar.component(.year, from: reference)
        return yearlyOccurrence(onOrAfter: reference, startYear: year, interval: 1, month: month, day: day, calendar: calendar)
    }

    private static func nextYearlyOccurrence(
        after reference: Date,
        interval: Int,
        month: Int,
        day: Int,
        calendar: Calendar
    ) -> Date? {
        let year = calendar.component(.year, from: reference) + interval
        return yearlyOccurrence(onOrAfter: reference, startYear: year, interval: interval, month: month, day: day, calendar: calendar)
    }

    private static func yearlyOccurrence(
        onOrAfter reference: Date,
        startYear: Int,
        interval: Int,
        month: Int,
        day: Int,
        calendar: Calendar
    ) -> Date? {
        let normalizedMonth = normalizedMonth(month)
        let normalizedDay = normalizedYearDay(day, month: normalizedMonth)
        var yearOffset = 0
        while yearOffset <= maxInterval(for: .year) + 4 {
            let year = startYear + yearOffset
            if let candidate = date(year: year, month: normalizedMonth, day: normalizedDay, matchingTimeOf: reference, calendar: calendar),
               candidate >= reference {
                return candidate
            }
            yearOffset += interval
        }
        return nil
    }

    private static func date(
        year: Int,
        month: Int,
        day: Int,
        matchingTimeOf reference: Date,
        calendar: Calendar
    ) -> Date? {
        var components = calendar.dateComponents([.hour, .minute], from: reference)
        components.year = year
        components.month = month
        components.day = day
        components.second = 0
        components.nanosecond = 0
        guard let candidate = calendar.date(from: components) else { return nil }
        let resolved = calendar.dateComponents([.year, .month, .day], from: candidate)
        guard resolved.year == year, resolved.month == month, resolved.day == day else {
            return nil
        }
        return candidate
    }

    private static func normalizedAnchor(_ time: Date, calendar: Calendar) -> Date {
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: time)
        return calendar.date(from: components) ?? time
    }

    private static func parseEnglish(_ rawValue: String) -> (interval: Int, unit: BackupScheduleUnit)? {
        let value = normalizeASCII(rawValue)
        switch value {
        case "daily", "everyday", "every day", "once a day":
            return (1, .day)
        case "weekly", "every week", "once a week":
            return (1, .week)
        case "monthly", "every month", "once a month":
            return (1, .month)
        case "yearly", "annually", "every year", "once a year":
            return (1, .year)
        case "hourly", "every hour", "once an hour":
            return (1, .hour)
        default:
            break
        }

        let compact = value
            .replacingOccurrences(of: "every", with: "")
            .replacingOccurrences(of: "once", with: "")
            .replacingOccurrences(of: "per", with: "")
            .replacingOccurrences(of: " ", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !compact.isEmpty else { return nil }

        for unit in englishUnits {
            guard compact.hasSuffix(unit.suffix) else { continue }
            let rawNumber = String(compact.dropLast(unit.suffix.count))
            let count = rawNumber.isEmpty ? 1 : Int(rawNumber)
            guard let count else { return nil }
            return (count, unit.unit)
        }
        return nil
    }

    private static func parseChinese(_ rawValue: String) -> (interval: Int, unit: BackupScheduleUnit)? {
        var value = normalizeChinese(rawValue)
        for prefix in ["每隔", "每个", "每"] {
            if value.hasPrefix(prefix) {
                value.removeFirst(prefix.count)
                break
            }
        }
        for suffix in ["备份一次", "一次", "备份"] {
            if value.hasSuffix(suffix) {
                value.removeLast(suffix.count)
                break
            }
        }

        if value == "半小时" {
            return (30, .minute)
        }

        for unit in chineseUnits {
            guard value.hasSuffix(unit.suffix) else { continue }
            let rawNumber = String(value.dropLast(unit.suffix.count))
            let count = rawNumber.isEmpty ? 1 : chineseInteger(rawNumber)
            guard let count else { return nil }
            return (count, unit.unit)
        }
        return nil
    }

    private static func normalizeASCII(_ value: String) -> String {
        value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "２", with: "2")
            .replacingOccurrences(of: "１", with: "1")
            .replacingOccurrences(of: "３", with: "3")
            .replacingOccurrences(of: "４", with: "4")
            .replacingOccurrences(of: "５", with: "5")
            .replacingOccurrences(of: "６", with: "6")
            .replacingOccurrences(of: "７", with: "7")
            .replacingOccurrences(of: "８", with: "8")
            .replacingOccurrences(of: "９", with: "9")
            .replacingOccurrences(of: "０", with: "0")
    }

    private static func normalizeChinese(_ value: String) -> String {
        normalizeASCII(value)
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "，", with: "")
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "個", with: "个")
            .replacingOccurrences(of: "分鐘", with: "分钟")
            .replacingOccurrences(of: "小時", with: "小时")
            .replacingOccurrences(of: "禮拜", with: "礼拜")
    }

    private static func chineseInteger(_ value: String) -> Int? {
        let normalized = value.replacingOccurrences(of: "个", with: "")
        if let intValue = Int(normalized) {
            return intValue
        }
        if normalized == "两" {
            return 2
        }
        if let digit = chineseDigit(normalized) {
            return digit
        }
        guard normalized.contains("十") else { return nil }
        let parts = normalized.split(separator: "十", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let tensPart = String(parts[0])
        let onesPart = String(parts[1])
        let tens = tensPart.isEmpty ? 1 : chineseDigit(tensPart)
        let ones = onesPart.isEmpty ? 0 : chineseDigit(onesPart)
        guard let tens, let ones else { return nil }
        return tens * 10 + ones
    }

    private static func chineseDigit(_ value: String) -> Int? {
        switch value {
        case "零", "〇":
            return 0
        case "一":
            return 1
        case "二", "两":
            return 2
        case "三":
            return 3
        case "四":
            return 4
        case "五":
            return 5
        case "六":
            return 6
        case "七":
            return 7
        case "八":
            return 8
        case "九":
            return 9
        default:
            return nil
        }
    }

    private static let chineseUnits: [(suffix: String, unit: BackupScheduleUnit)] = [
        ("分钟", .minute),
        ("分", .minute),
        ("小时", .hour),
        ("钟头", .hour),
        ("天", .day),
        ("日", .day),
        ("周", .week),
        ("星期", .week),
        ("礼拜", .week),
        ("个月", .month),
        ("月", .month),
        ("年", .year),
    ]

    private static let englishUnits: [(suffix: String, unit: BackupScheduleUnit)] = [
        ("minutes", .minute),
        ("minute", .minute),
        ("mins", .minute),
        ("min", .minute),
        ("m", .minute),
        ("hours", .hour),
        ("hour", .hour),
        ("hrs", .hour),
        ("hr", .hour),
        ("h", .hour),
        ("days", .day),
        ("day", .day),
        ("d", .day),
        ("weeks", .week),
        ("week", .week),
        ("w", .week),
        ("months", .month),
        ("month", .month),
        ("mos", .month),
        ("mo", .month),
        ("years", .year),
        ("year", .year),
        ("yrs", .year),
        ("yr", .year),
        ("y", .year),
    ]
}
