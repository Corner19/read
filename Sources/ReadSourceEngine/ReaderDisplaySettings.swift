import Foundation

public enum ReaderTextWeightStyle: Int, Codable, CaseIterable, Hashable, Sendable {
    case normal = 0
    case bold = 1
    case thin = 2
}

public enum ReaderTitleAlignmentStyle: Int, Codable, CaseIterable, Hashable, Sendable {
    case leading = 0
    case center = 1
}

public enum ReaderChineseConversionMode: Int, Codable, CaseIterable, Hashable, Sendable {
    case none = 0
    case simplified = 1
    case traditional = 2
}

public enum ReaderUnderlineMode: Int, Codable, CaseIterable, Hashable, Sendable {
    case none = 0
    case solid = 1
    case dashed = 2
}

public enum ReaderBackgroundType: Int, Codable, CaseIterable, Hashable, Sendable {
    case color = 0
    case bundledImage = 1
    case image = 2
}

public struct ReaderDisplayThemeVariant: Codable, Equatable, Sendable {
    public var textColorHex: String
    public var textAccentColorHex: String
    public var backgroundColorHex: String
    public var backgroundImage: String?
    public var backgroundType: ReaderBackgroundType
    public var backgroundBlur: Double
    public var darkStatusIcon: Bool

    public init(
        textColorHex: String,
        textAccentColorHex: String,
        backgroundColorHex: String,
        backgroundImage: String? = nil,
        backgroundType: ReaderBackgroundType = .color,
        backgroundBlur: Double = 0,
        darkStatusIcon: Bool = true
    ) {
        self.textColorHex = textColorHex
        self.textAccentColorHex = textAccentColorHex
        self.backgroundColorHex = backgroundColorHex
        let normalizedBackgroundImage = Self.normalizedString(backgroundImage)
        self.backgroundImage = normalizedBackgroundImage
        self.backgroundType = normalizedBackgroundImage == nil ? .color : backgroundType
        self.backgroundBlur = normalizedBackgroundImage == nil ? 0 : Self.clampedBackgroundBlur(backgroundBlur)
        self.darkStatusIcon = darkStatusIcon
    }

    private enum CodingKeys: String, CodingKey {
        case textColorHex
        case textAccentColorHex
        case backgroundColorHex
        case backgroundImage
        case backgroundType
        case backgroundBlur
        case darkStatusIcon
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            textColorHex: try container.decode(String.self, forKey: .textColorHex),
            textAccentColorHex: try container.decode(String.self, forKey: .textAccentColorHex),
            backgroundColorHex: try container.decode(String.self, forKey: .backgroundColorHex),
            backgroundImage: try container.decodeIfPresent(String.self, forKey: .backgroundImage),
            backgroundType: try container.decodeIfPresent(ReaderBackgroundType.self, forKey: .backgroundType) ?? .color,
            backgroundBlur: try container.decodeIfPresent(Double.self, forKey: .backgroundBlur) ?? 0,
            darkStatusIcon: try container.decodeIfPresent(Bool.self, forKey: .darkStatusIcon) ?? true
        )
    }

    private static func normalizedString(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func clampedBackgroundBlur(_ value: Double) -> Double {
        min(max(value, 0), 25)
    }
}

public struct ReaderDisplaySettings: Codable, Equatable, Sendable {
    public static let dayThemeTextColorHex = "#3E3D3B"
    public static let dayThemeTextAccentColorHex = "#E53935"
    public static let dayThemeBackgroundColorHex = "#F2EEDB"
    public static let nightThemeTextColorHex = "#ADADAD"
    public static let nightThemeTextAccentColorHex = "#FE4D55"
    public static let nightThemeBackgroundColorHex = "#111111"

    public var fontSize: Double
    public var lineSpacing: Double
    public var letterSpacing: Double
    public var paragraphSpacing: Double
    public var paragraphIndent: Int
    public var textWeight: ReaderTextWeightStyle
    public var underlineMode: ReaderUnderlineMode
    public var pagePadding: Double
    public var pagePaddingTop: Double
    public var pagePaddingBottom: Double
    public var pagePaddingLeading: Double
    public var pagePaddingTrailing: Double
    public var textColorHex: String
    public var textAccentColorHex: String
    public var backgroundColorHex: String
    public var backgroundAlpha: Double
    public var backgroundImage: String?
    public var backgroundType: ReaderBackgroundType
    public var backgroundBlur: Double
    public var darkStatusIcon: Bool
    public var fontName: String?
    public var showsTitle: Bool
    public var titleAlignment: ReaderTitleAlignmentStyle
    public var titleSize: Double
    public var titleTopSpacing: Double
    public var titleBottomSpacing: Double
    public var charactersPerLine: Int
    public var linesPerPage: Int
    public var removesRubyAnnotations: Bool
    public var removesHeadingTags: Bool
    public var adaptsSpecialStyle: Bool
    public var textFullJustify: Bool
    public var textBottomJustify: Bool
    public var useZhLayout: Bool
    public var chineseConversionMode: ReaderChineseConversionMode
    public var shareLayout: Bool
    public var dayTheme: ReaderDisplayThemeVariant?
    public var nightTheme: ReaderDisplayThemeVariant?
    public var eInkTheme: ReaderDisplayThemeVariant?

    public init(
        fontSize: Double = 18,
        lineSpacing: Double = 6,
        letterSpacing: Double = 0.1,
        paragraphSpacing: Double = 2,
        paragraphIndent: Int = 2,
        textWeight: ReaderTextWeightStyle = .normal,
        underlineMode: ReaderUnderlineMode = .none,
        pagePadding: Double = 20,
        pagePaddingTop: Double? = nil,
        pagePaddingBottom: Double? = nil,
        pagePaddingLeading: Double? = nil,
        pagePaddingTrailing: Double? = nil,
        textColorHex: String = Self.dayThemeTextColorHex,
        textAccentColorHex: String = Self.dayThemeTextAccentColorHex,
        backgroundColorHex: String = Self.dayThemeBackgroundColorHex,
        backgroundAlpha: Double = 1,
        backgroundImage: String? = nil,
        backgroundType: ReaderBackgroundType = .color,
        backgroundBlur: Double = 0,
        darkStatusIcon: Bool = true,
        fontName: String? = nil,
        showsTitle: Bool = true,
        titleAlignment: ReaderTitleAlignmentStyle = .leading,
        titleSize: Double = 4,
        titleTopSpacing: Double = 0,
        titleBottomSpacing: Double = 0,
        charactersPerLine: Int = 24,
        linesPerPage: Int = 18,
        removesRubyAnnotations: Bool = true,
        removesHeadingTags: Bool = false,
        adaptsSpecialStyle: Bool = true,
        textFullJustify: Bool = true,
        textBottomJustify: Bool = true,
        useZhLayout: Bool = false,
        chineseConversionMode: ReaderChineseConversionMode = .none,
        shareLayout: Bool = false,
        dayTheme: ReaderDisplayThemeVariant? = nil,
        nightTheme: ReaderDisplayThemeVariant? = nil,
        eInkTheme: ReaderDisplayThemeVariant? = nil
    ) {
        self.fontSize = min(max(fontSize, 12), 36)
        self.lineSpacing = min(max(lineSpacing, 0), 18)
        self.letterSpacing = min(max(letterSpacing, -0.5), 0.5)
        self.paragraphSpacing = min(max(paragraphSpacing, 0), 24)
        self.paragraphIndent = min(max(paragraphIndent, 0), 4)
        self.textWeight = textWeight
        self.underlineMode = underlineMode
        let clampedPagePadding = Self.clampedPagePadding(pagePadding)
        self.pagePadding = clampedPagePadding
        self.pagePaddingTop = Self.clampedPagePadding(pagePaddingTop ?? clampedPagePadding)
        self.pagePaddingBottom = Self.clampedPagePadding(pagePaddingBottom ?? clampedPagePadding)
        self.pagePaddingLeading = Self.clampedPagePadding(pagePaddingLeading ?? clampedPagePadding)
        self.pagePaddingTrailing = Self.clampedPagePadding(pagePaddingTrailing ?? clampedPagePadding)
        self.textColorHex = textColorHex
        self.textAccentColorHex = textAccentColorHex
        self.backgroundColorHex = backgroundColorHex
        self.backgroundAlpha = Self.clampedAlpha(backgroundAlpha)
        let normalizedBackgroundImage = Self.normalizedString(backgroundImage)
        self.backgroundImage = normalizedBackgroundImage
        self.backgroundType = normalizedBackgroundImage == nil ? .color : backgroundType
        self.backgroundBlur = normalizedBackgroundImage == nil ? 0 : Self.clampedBackgroundBlur(backgroundBlur)
        self.darkStatusIcon = darkStatusIcon
        self.fontName = Self.normalizedFontName(fontName)
        self.showsTitle = showsTitle
        self.titleAlignment = titleAlignment
        self.titleSize = min(max(titleSize, 0), 20)
        self.titleTopSpacing = min(max(titleTopSpacing, 0), 100)
        self.titleBottomSpacing = min(max(titleBottomSpacing, 0), 100)
        self.charactersPerLine = min(max(charactersPerLine, 10), 60)
        self.linesPerPage = min(max(linesPerPage, 6), 40)
        self.removesRubyAnnotations = removesRubyAnnotations
        self.removesHeadingTags = removesHeadingTags
        self.adaptsSpecialStyle = adaptsSpecialStyle
        self.textFullJustify = textFullJustify
        self.textBottomJustify = textBottomJustify
        self.useZhLayout = useZhLayout
        self.chineseConversionMode = chineseConversionMode
        self.shareLayout = shareLayout
        self.dayTheme = dayTheme
        self.nightTheme = nightTheme
        self.eInkTheme = eInkTheme
    }

    public static let `default` = ReaderDisplaySettings()

    public var renderOptions: ReaderRenderOptions {
        ReaderRenderOptions(
            charactersPerLine: charactersPerLine,
            linesPerPage: linesPerPage,
            removesRubyAnnotations: removesRubyAnnotations,
            removesHeadingTags: removesHeadingTags,
            adaptsSpecialStyle: adaptsSpecialStyle,
            textFullJustify: textFullJustify,
            textBottomJustify: textBottomJustify,
            useZhLayout: useZhLayout,
            chineseConversionMode: chineseConversionMode
        )
    }

    public func applyingTheme(
        textColorHex: String,
        backgroundColorHex: String,
        textAccentColorHex: String? = nil
    ) -> ReaderDisplaySettings {
        var next = self
        next.textColorHex = textColorHex
        next.backgroundColorHex = backgroundColorHex
        next.backgroundImage = nil
        next.backgroundType = .color
        next.backgroundBlur = 0
        if let textAccentColorHex {
            next.textAccentColorHex = textAccentColorHex
        }
        return next
    }

    public var usesNightTheme: Bool {
        currentTheme.matches(nightTheme ?? Self.defaultNightTheme)
    }

    public var usesEInkTheme: Bool {
        currentTheme.matches(eInkTheme ?? Self.defaultEInkTheme)
    }

    public func togglingNightTheme() -> ReaderDisplaySettings {
        if usesNightTheme {
            return applyingThemeVariant(dayTheme ?? Self.defaultDayTheme)
        }
        return applyingThemeVariant(nightTheme ?? Self.defaultNightTheme)
    }

    public func togglingEInkTheme() -> ReaderDisplaySettings {
        if usesEInkTheme {
            return applyingThemeVariant(dayTheme ?? Self.defaultDayTheme)
        }
        return applyingEInkTheme()
    }

    public func applyingEInkTheme() -> ReaderDisplaySettings {
        applyingThemeVariant(eInkTheme ?? Self.defaultEInkTheme)
    }

    fileprivate static func normalizedHex(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: CharacterSet(charactersIn: "# \n\t\r")).uppercased()
        return "#\(trimmed)"
    }

    public static var defaultDayTheme: ReaderDisplayThemeVariant {
        ReaderDisplayThemeVariant(
            textColorHex: dayThemeTextColorHex,
            textAccentColorHex: dayThemeTextAccentColorHex,
            backgroundColorHex: dayThemeBackgroundColorHex
        )
    }

    public static var defaultNightTheme: ReaderDisplayThemeVariant {
        ReaderDisplayThemeVariant(
            textColorHex: nightThemeTextColorHex,
            textAccentColorHex: nightThemeTextAccentColorHex,
            backgroundColorHex: nightThemeBackgroundColorHex,
            darkStatusIcon: false
        )
    }

    public static var defaultEInkTheme: ReaderDisplayThemeVariant {
        ReaderDisplayThemeVariant(
            textColorHex: "#000000",
            textAccentColorHex: "#000000",
            backgroundColorHex: "#FFFFFF",
            darkStatusIcon: true
        )
    }

    private var currentTheme: ReaderDisplayThemeVariant {
        ReaderDisplayThemeVariant(
            textColorHex: textColorHex,
            textAccentColorHex: textAccentColorHex,
            backgroundColorHex: backgroundColorHex,
            backgroundImage: backgroundImage,
            backgroundType: backgroundType,
            backgroundBlur: backgroundBlur,
            darkStatusIcon: darkStatusIcon
        )
    }

    public func applyingThemeVariant(_ variant: ReaderDisplayThemeVariant) -> ReaderDisplaySettings {
        var next = self
        next.textColorHex = variant.textColorHex
        next.textAccentColorHex = variant.textAccentColorHex
        next.backgroundColorHex = variant.backgroundColorHex
        next.backgroundImage = variant.backgroundImage
        next.backgroundType = variant.backgroundType
        next.backgroundBlur = variant.backgroundBlur
        next.darkStatusIcon = variant.darkStatusIcon
        return next
    }

    private static func clampedPagePadding(_ value: Double) -> Double {
        min(max(value, 0), 100)
    }

    private static func clampedAlpha(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }

    private static func clampedBackgroundBlur(_ value: Double) -> Double {
        min(max(value, 0), 25)
    }

    private static func normalizedFontName(_ value: String?) -> String? {
        normalizedString(value)
    }

    private static func normalizedString(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    private enum CodingKeys: String, CodingKey {
        case fontSize
        case lineSpacing
        case letterSpacing
        case paragraphSpacing
        case paragraphIndent
        case textWeight
        case underlineMode
        case pagePadding
        case pagePaddingTop
        case pagePaddingBottom
        case pagePaddingLeading
        case pagePaddingTrailing
        case textColorHex
        case textAccentColorHex
        case backgroundColorHex
        case backgroundAlpha
        case backgroundImage
        case backgroundType
        case backgroundBlur
        case darkStatusIcon
        case fontName
        case showsTitle
        case titleAlignment
        case titleSize
        case titleTopSpacing
        case titleBottomSpacing
        case charactersPerLine
        case linesPerPage
        case removesRubyAnnotations
        case removesHeadingTags
        case adaptsSpecialStyle
        case textFullJustify
        case textBottomJustify
        case useZhLayout
        case chineseConversionMode
        case shareLayout
        case dayTheme
        case nightTheme
        case eInkTheme
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            fontSize: try container.decodeIfPresent(Double.self, forKey: .fontSize) ?? Self.default.fontSize,
            lineSpacing: try container.decodeIfPresent(Double.self, forKey: .lineSpacing) ?? Self.default.lineSpacing,
            letterSpacing: try container.decodeIfPresent(Double.self, forKey: .letterSpacing) ?? Self.default.letterSpacing,
            paragraphSpacing: try container.decodeIfPresent(Double.self, forKey: .paragraphSpacing) ?? Self.default.paragraphSpacing,
            paragraphIndent: try container.decodeIfPresent(Int.self, forKey: .paragraphIndent) ?? Self.default.paragraphIndent,
            textWeight: try container.decodeIfPresent(ReaderTextWeightStyle.self, forKey: .textWeight) ?? Self.default.textWeight,
            underlineMode: try container.decodeIfPresent(ReaderUnderlineMode.self, forKey: .underlineMode) ?? Self.default.underlineMode,
            pagePadding: try container.decodeIfPresent(Double.self, forKey: .pagePadding) ?? Self.default.pagePadding,
            pagePaddingTop: try container.decodeIfPresent(Double.self, forKey: .pagePaddingTop),
            pagePaddingBottom: try container.decodeIfPresent(Double.self, forKey: .pagePaddingBottom),
            pagePaddingLeading: try container.decodeIfPresent(Double.self, forKey: .pagePaddingLeading),
            pagePaddingTrailing: try container.decodeIfPresent(Double.self, forKey: .pagePaddingTrailing),
            textColorHex: try container.decodeIfPresent(String.self, forKey: .textColorHex) ?? Self.default.textColorHex,
            textAccentColorHex: try container.decodeIfPresent(String.self, forKey: .textAccentColorHex) ?? Self.default.textAccentColorHex,
            backgroundColorHex: try container.decodeIfPresent(String.self, forKey: .backgroundColorHex) ?? Self.default.backgroundColorHex,
            backgroundAlpha: try container.decodeIfPresent(Double.self, forKey: .backgroundAlpha) ?? Self.default.backgroundAlpha,
            backgroundImage: try container.decodeIfPresent(String.self, forKey: .backgroundImage),
            backgroundType: try container.decodeIfPresent(ReaderBackgroundType.self, forKey: .backgroundType) ?? Self.default.backgroundType,
            backgroundBlur: try container.decodeIfPresent(Double.self, forKey: .backgroundBlur) ?? Self.default.backgroundBlur,
            darkStatusIcon: try container.decodeIfPresent(Bool.self, forKey: .darkStatusIcon) ?? Self.default.darkStatusIcon,
            fontName: try container.decodeIfPresent(String.self, forKey: .fontName),
            showsTitle: try container.decodeIfPresent(Bool.self, forKey: .showsTitle) ?? Self.default.showsTitle,
            titleAlignment: try container.decodeIfPresent(ReaderTitleAlignmentStyle.self, forKey: .titleAlignment) ?? Self.default.titleAlignment,
            titleSize: try container.decodeIfPresent(Double.self, forKey: .titleSize) ?? Self.default.titleSize,
            titleTopSpacing: try container.decodeIfPresent(Double.self, forKey: .titleTopSpacing) ?? Self.default.titleTopSpacing,
            titleBottomSpacing: try container.decodeIfPresent(Double.self, forKey: .titleBottomSpacing) ?? Self.default.titleBottomSpacing,
            charactersPerLine: try container.decodeIfPresent(Int.self, forKey: .charactersPerLine) ?? Self.default.charactersPerLine,
            linesPerPage: try container.decodeIfPresent(Int.self, forKey: .linesPerPage) ?? Self.default.linesPerPage,
            removesRubyAnnotations: try container.decodeIfPresent(Bool.self, forKey: .removesRubyAnnotations) ?? Self.default.removesRubyAnnotations,
            removesHeadingTags: try container.decodeIfPresent(Bool.self, forKey: .removesHeadingTags) ?? Self.default.removesHeadingTags,
            adaptsSpecialStyle: try container.decodeIfPresent(Bool.self, forKey: .adaptsSpecialStyle) ?? Self.default.adaptsSpecialStyle,
            textFullJustify: try container.decodeIfPresent(Bool.self, forKey: .textFullJustify) ?? Self.default.textFullJustify,
            textBottomJustify: try container.decodeIfPresent(Bool.self, forKey: .textBottomJustify) ?? Self.default.textBottomJustify,
            useZhLayout: try container.decodeIfPresent(Bool.self, forKey: .useZhLayout) ?? Self.default.useZhLayout,
            chineseConversionMode: try container.decodeIfPresent(ReaderChineseConversionMode.self, forKey: .chineseConversionMode) ?? Self.default.chineseConversionMode,
            shareLayout: try container.decodeIfPresent(Bool.self, forKey: .shareLayout) ?? Self.default.shareLayout,
            dayTheme: try container.decodeIfPresent(ReaderDisplayThemeVariant.self, forKey: .dayTheme),
            nightTheme: try container.decodeIfPresent(ReaderDisplayThemeVariant.self, forKey: .nightTheme),
            eInkTheme: try container.decodeIfPresent(ReaderDisplayThemeVariant.self, forKey: .eInkTheme)
        )
    }
}

private extension ReaderDisplayThemeVariant {
    func matches(_ other: ReaderDisplayThemeVariant) -> Bool {
        ReaderDisplaySettings.normalizedHex(textColorHex) == ReaderDisplaySettings.normalizedHex(other.textColorHex)
            && ReaderDisplaySettings.normalizedHex(textAccentColorHex) == ReaderDisplaySettings.normalizedHex(other.textAccentColorHex)
            && ReaderDisplaySettings.normalizedHex(backgroundColorHex) == ReaderDisplaySettings.normalizedHex(other.backgroundColorHex)
            && normalizedImage(backgroundImage) == normalizedImage(other.backgroundImage)
            && backgroundType == other.backgroundType
            && backgroundBlur == other.backgroundBlur
    }

    private func normalizedImage(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}
