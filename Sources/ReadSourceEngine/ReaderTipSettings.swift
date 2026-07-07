import Foundation

public enum ReaderTipItem: Int, Codable, CaseIterable, Equatable, Sendable {
    case none = 0
    case chapterTitle = 1
    case time = 2
    case battery = 3
    case page = 4
    case totalProgress = 5
    case pageAndTotal = 6
    case bookName = 7
    case timeBattery = 8
    case timeBatteryPercentage = 9
    case batteryPercentage = 10
    case chapterProgress = 11
}

public enum ReaderTipHeaderMode: Int, Codable, CaseIterable, Equatable, Sendable {
    case hideWhenControlsVisible = 0
    case show = 1
    case hide = 2
}

public enum ReaderTipFooterMode: Int, Codable, CaseIterable, Equatable, Sendable {
    case show = 0
    case hide = 1
}

public enum ReaderTipPosition: String, Codable, CaseIterable, Equatable, Sendable {
    case headerLeft
    case headerMiddle
    case headerRight
    case footerLeft
    case footerMiddle
    case footerRight
}

public struct ReaderTipVisibilityPolicy: Sendable {
    public init() {}

    public func isHeaderVisible(
        settings: ReaderTipSettings,
        hasHeaderTip: Bool,
        isStatusBarHidden: Bool
    ) -> Bool {
        guard hasHeaderTip else {
            return false
        }
        switch settings.headerMode {
        case .hideWhenControlsVisible:
            return isStatusBarHidden
        case .show:
            return true
        case .hide:
            return false
        }
    }

    public func isFooterVisible(settings: ReaderTipSettings, hasFooterTip: Bool) -> Bool {
        settings.footerMode == .show && hasFooterTip
    }
}

public struct ReaderTipProgressFormatter: Sendable {
    public init() {}

    public func pageText(
        pageIndex: Int,
        pageCount: Int,
        isChapterCompleted: Bool
    ) -> String {
        let displayIndex = max(pageIndex, 0) + 1
        let displayCount: String
        if isChapterCompleted {
            displayCount = "\(max(pageCount, 1))"
        } else if pageCount <= 0 {
            displayCount = "-"
        } else {
            displayCount = "~\(pageCount)"
        }
        return "\(displayIndex)/\(displayCount)"
    }

    public func pageAndTotalText(
        pageIndex: Int,
        pageCount: Int,
        isChapterCompleted: Bool,
        progressText: String
    ) -> String {
        "\(pageText(pageIndex: pageIndex, pageCount: pageCount, isChapterCompleted: isChapterCompleted))  \(progressText)"
    }

    public func progressText(
        chapterIndex: Int?,
        chapterCount: Int?,
        pageIndex: Int,
        pageCount: Int,
        fallbackProgress: Double
    ) -> String {
        guard let chapterIndex,
              let chapterCount,
              chapterCount > 0 else {
            return percentString(fallbackProgress, isFinalPosition: fallbackProgress >= 1)
        }

        let resolvedChapterIndex = max(chapterIndex, 0)
        let resolvedPageIndex = max(pageIndex, 0)
        if pageCount <= 0 && resolvedChapterIndex == 0 {
            return "0.0%"
        }
        if pageCount <= 0 {
            return percentString(
                Double(resolvedChapterIndex + 1) / Double(chapterCount),
                isFinalPosition: resolvedChapterIndex + 1 >= chapterCount
            )
        }

        let progress = Double(resolvedChapterIndex) / Double(chapterCount)
            + (Double(resolvedPageIndex + 1) / Double(pageCount)) / Double(chapterCount)
        let isFinalPosition = resolvedChapterIndex + 1 >= chapterCount
            && resolvedPageIndex + 1 >= pageCount
        return percentString(progress, isFinalPosition: isFinalPosition)
    }

    public func percentString(_ progress: Double, isFinalPosition: Bool) -> String {
        let percent = min(max(progress, 0), 1) * 100
        let text = String(format: "%.1f%%", percent)
        if text == "100.0%" && !isFinalPosition {
            return "99.9%"
        }
        return text
    }
}

public struct ReaderTipBatteryFormatter: Sendable {
    public init() {}

    public func batteryIconText(_ batteryPercentage: Int?) -> String? {
        batteryPercentage.map { "\(clampedPercentage($0))" }
    }

    public func batteryPercentageText(_ batteryPercentage: Int?) -> String? {
        batteryPercentage.map { "\(clampedPercentage($0))%" }
    }

    public func timeBatteryIconText(time: String, batteryPercentage: Int?) -> String? {
        guard let batteryText = batteryIconText(batteryPercentage) else {
            return nonEmpty(time)
        }
        guard let time = nonEmpty(time) else {
            return batteryText
        }
        return "\(time)  \(batteryText)"
    }

    public func timeBatteryPercentageText(time: String, batteryPercentage: Int?) -> String? {
        guard let batteryText = batteryPercentageText(batteryPercentage) else {
            return nonEmpty(time)
        }
        guard let time = nonEmpty(time) else {
            return batteryText
        }
        return "\(time) \(batteryText)"
    }

    public func clampedPercentage(_ value: Int) -> Int {
        min(max(value, 0), 100)
    }

    private func nonEmpty(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

public struct ReaderTipSettings: Codable, Equatable, Sendable {
    public var headerLeft: ReaderTipItem
    public var headerMiddle: ReaderTipItem
    public var headerRight: ReaderTipItem
    public var footerLeft: ReaderTipItem
    public var footerMiddle: ReaderTipItem
    public var footerRight: ReaderTipItem
    public var headerMode: ReaderTipHeaderMode
    public var footerMode: ReaderTipFooterMode
    public var headerPaddingTop: Double
    public var headerPaddingBottom: Double
    public var headerPaddingLeading: Double
    public var headerPaddingTrailing: Double
    public var footerPaddingTop: Double
    public var footerPaddingBottom: Double
    public var footerPaddingLeading: Double
    public var footerPaddingTrailing: Double
    public var showHeaderLine: Bool
    public var showFooterLine: Bool
    public var tipColor: Int
    public var tipDividerColor: Int

    public init(
        headerLeft: ReaderTipItem = .time,
        headerMiddle: ReaderTipItem = .none,
        headerRight: ReaderTipItem = .battery,
        footerLeft: ReaderTipItem = .chapterTitle,
        footerMiddle: ReaderTipItem = .none,
        footerRight: ReaderTipItem = .pageAndTotal,
        headerMode: ReaderTipHeaderMode = .hideWhenControlsVisible,
        footerMode: ReaderTipFooterMode = .show,
        headerPaddingTop: Double = 0,
        headerPaddingBottom: Double = 0,
        headerPaddingLeading: Double = 16,
        headerPaddingTrailing: Double = 16,
        footerPaddingTop: Double = 6,
        footerPaddingBottom: Double = 6,
        footerPaddingLeading: Double = 16,
        footerPaddingTrailing: Double = 16,
        showHeaderLine: Bool = false,
        showFooterLine: Bool = true,
        tipColor: Int = 0,
        tipDividerColor: Int = -1
    ) {
        self.headerLeft = headerLeft
        self.headerMiddle = headerMiddle
        self.headerRight = headerRight
        self.footerLeft = footerLeft
        self.footerMiddle = footerMiddle
        self.footerRight = footerRight
        self.headerMode = headerMode
        self.footerMode = footerMode
        self.headerPaddingTop = Self.clampedPadding(headerPaddingTop)
        self.headerPaddingBottom = Self.clampedPadding(headerPaddingBottom)
        self.headerPaddingLeading = Self.clampedPadding(headerPaddingLeading)
        self.headerPaddingTrailing = Self.clampedPadding(headerPaddingTrailing)
        self.footerPaddingTop = Self.clampedPadding(footerPaddingTop)
        self.footerPaddingBottom = Self.clampedPadding(footerPaddingBottom)
        self.footerPaddingLeading = Self.clampedPadding(footerPaddingLeading)
        self.footerPaddingTrailing = Self.clampedPadding(footerPaddingTrailing)
        self.showHeaderLine = showHeaderLine
        self.showFooterLine = showFooterLine
        self.tipColor = tipColor
        self.tipDividerColor = tipDividerColor
    }

    public static let androidDefault = ReaderTipSettings()

    private static func clampedPadding(_ value: Double) -> Double {
        min(max(value, 0), 100)
    }

    private enum CodingKeys: String, CodingKey {
        case headerLeft
        case headerMiddle
        case headerRight
        case footerLeft
        case footerMiddle
        case footerRight
        case headerMode
        case footerMode
        case headerPaddingTop
        case headerPaddingBottom
        case headerPaddingLeading
        case headerPaddingTrailing
        case footerPaddingTop
        case footerPaddingBottom
        case footerPaddingLeading
        case footerPaddingTrailing
        case showHeaderLine
        case showFooterLine
        case tipColor
        case tipDividerColor
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = Self.androidDefault
        self.init(
            headerLeft: try container.decodeIfPresent(ReaderTipItem.self, forKey: .headerLeft) ?? defaults.headerLeft,
            headerMiddle: try container.decodeIfPresent(ReaderTipItem.self, forKey: .headerMiddle) ?? defaults.headerMiddle,
            headerRight: try container.decodeIfPresent(ReaderTipItem.self, forKey: .headerRight) ?? defaults.headerRight,
            footerLeft: try container.decodeIfPresent(ReaderTipItem.self, forKey: .footerLeft) ?? defaults.footerLeft,
            footerMiddle: try container.decodeIfPresent(ReaderTipItem.self, forKey: .footerMiddle) ?? defaults.footerMiddle,
            footerRight: try container.decodeIfPresent(ReaderTipItem.self, forKey: .footerRight) ?? defaults.footerRight,
            headerMode: try container.decodeIfPresent(ReaderTipHeaderMode.self, forKey: .headerMode) ?? defaults.headerMode,
            footerMode: try container.decodeIfPresent(ReaderTipFooterMode.self, forKey: .footerMode) ?? defaults.footerMode,
            headerPaddingTop: try container.decodeIfPresent(Double.self, forKey: .headerPaddingTop) ?? defaults.headerPaddingTop,
            headerPaddingBottom: try container.decodeIfPresent(Double.self, forKey: .headerPaddingBottom) ?? defaults.headerPaddingBottom,
            headerPaddingLeading: try container.decodeIfPresent(Double.self, forKey: .headerPaddingLeading) ?? defaults.headerPaddingLeading,
            headerPaddingTrailing: try container.decodeIfPresent(Double.self, forKey: .headerPaddingTrailing) ?? defaults.headerPaddingTrailing,
            footerPaddingTop: try container.decodeIfPresent(Double.self, forKey: .footerPaddingTop) ?? defaults.footerPaddingTop,
            footerPaddingBottom: try container.decodeIfPresent(Double.self, forKey: .footerPaddingBottom) ?? defaults.footerPaddingBottom,
            footerPaddingLeading: try container.decodeIfPresent(Double.self, forKey: .footerPaddingLeading) ?? defaults.footerPaddingLeading,
            footerPaddingTrailing: try container.decodeIfPresent(Double.self, forKey: .footerPaddingTrailing) ?? defaults.footerPaddingTrailing,
            showHeaderLine: try container.decodeIfPresent(Bool.self, forKey: .showHeaderLine) ?? defaults.showHeaderLine,
            showFooterLine: try container.decodeIfPresent(Bool.self, forKey: .showFooterLine) ?? defaults.showFooterLine,
            tipColor: try container.decodeIfPresent(Int.self, forKey: .tipColor) ?? defaults.tipColor,
            tipDividerColor: try container.decodeIfPresent(Int.self, forKey: .tipDividerColor) ?? defaults.tipDividerColor
        )
    }

    public subscript(position: ReaderTipPosition) -> ReaderTipItem {
        get {
            switch position {
            case .headerLeft: return headerLeft
            case .headerMiddle: return headerMiddle
            case .headerRight: return headerRight
            case .footerLeft: return footerLeft
            case .footerMiddle: return footerMiddle
            case .footerRight: return footerRight
            }
        }
        set {
            switch position {
            case .headerLeft: headerLeft = newValue
            case .headerMiddle: headerMiddle = newValue
            case .headerRight: headerRight = newValue
            case .footerLeft: footerLeft = newValue
            case .footerMiddle: footerMiddle = newValue
            case .footerRight: footerRight = newValue
            }
        }
    }
}
