import Foundation
import ReadCompatibility
import ReadSourceEngine

public struct ReaderSimulatedReadingSettings: Codable, Equatable, Sendable {
    public var isEnabled: Bool
    public var startDate: String
    public var startChapter: Int
    public var dailyChapters: Int

    public init(
        isEnabled: Bool = false,
        startDate: String,
        startChapter: Int = 0,
        dailyChapters: Int = 3
    ) {
        self.isEnabled = isEnabled
        self.startDate = Self.normalizedDateString(startDate) ?? Self.dateString(from: Date())
        self.startChapter = max(startChapter, 0)
        self.dailyChapters = max(dailyChapters, 0)
    }

    public init(
        readConfig: JSONValue?,
        fallbackStartChapter: Int = 0,
        today: Date = Date()
    ) {
        let object = readConfig?.objectValue ?? [:]
        let enabled = Self.boolValue(object["readSimulating"]) ?? false
        let startDate = Self.normalizedDateString(object["startDate"]?.textValue)
            ?? Self.dateString(from: today)
        let startChapter: Int
        if enabled {
            startChapter = Self.intValue(object["startChapter"]) ?? 0
        } else {
            startChapter = fallbackStartChapter
        }
        let dailyChapters = Self.intValue(object["dailyChapters"]) ?? 3
        self.init(
            isEnabled: enabled,
            startDate: startDate,
            startChapter: startChapter,
            dailyChapters: dailyChapters
        )
    }

    public func applying(to readConfig: JSONValue?) -> JSONValue {
        var object = readConfig?.objectValue ?? [:]
        object["readSimulating"] = .bool(isEnabled)
        object["startDate"] = .string(startDate)
        object["startChapter"] = .number(Double(startChapter))
        object["dailyChapters"] = .number(Double(dailyChapters))
        return .object(object)
    }

    public func availableChapterCount(
        totalChapterCount: Int,
        today: Date = Date(),
        calendar: Calendar = Self.calendar
    ) -> Int {
        guard isEnabled else {
            return max(totalChapterCount, 0)
        }
        guard totalChapterCount > 0 else {
            return 0
        }
        let start = Self.date(from: startDate) ?? today
        let startDay = calendar.startOfDay(for: start)
        let currentDay = calendar.startOfDay(for: today)
        let components = calendar.dateComponents([.year, .month, .day], from: startDay, to: currentDay)
        let androidPeriodDayComponent = components.day ?? 0
        let daysPassed = androidPeriodDayComponent + 1
        let chaptersToUnlock = max(0, startChapter + daysPassed * dailyChapters)
        return min(totalChapterCount, chaptersToUnlock)
    }

    public func limitedChapters(
        _ chapters: [SourceChapter],
        today: Date = Date(),
        calendar: Calendar = Self.calendar
    ) -> [SourceChapter] {
        let count = availableChapterCount(
            totalChapterCount: chapters.count,
            today: today,
            calendar: calendar
        )
        return Array(chapters.prefix(count))
    }

    public static func dateString(from date: Date, calendar: Calendar = Self.calendar) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        let year = components.year ?? 1970
        let month = components.month ?? 1
        let day = components.day ?? 1
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    public static func date(from string: String, calendar: Calendar = Self.calendar) -> Date? {
        let parts = string.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else {
            return nil
        }
        var components = DateComponents()
        components.calendar = calendar
        components.year = parts[0]
        components.month = parts[1]
        components.day = parts[2]
        return calendar.date(from: components)
    }

    public static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private static func normalizedDateString(_ value: String?) -> String? {
        guard let value else {
            return nil
        }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if date(from: trimmed) != nil {
            return trimmed
        }
        return nil
    }

    private static func intValue(_ value: JSONValue?) -> Int? {
        if let number = value?.numberValue {
            return Int(number)
        }
        if let text = value?.textValue?.trimmingCharacters(in: .whitespacesAndNewlines),
           let int = Int(text) {
            return int
        }
        return nil
    }

    private static func boolValue(_ value: JSONValue?) -> Bool? {
        switch value {
        case .bool(let bool):
            return bool
        case .number(let number):
            return number != 0
        case .string(let text):
            switch text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "true", "1", "yes", "on":
                return true
            case "false", "0", "no", "off":
                return false
            default:
                return nil
            }
        case .object, .array, .null, .none:
            return nil
        }
    }
}
