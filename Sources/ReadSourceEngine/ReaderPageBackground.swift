import Foundation

public struct ReaderResolvedPageBackground: Equatable, Sendable {
    public var baseColorHex: String
    public var isDark: Bool
    public var imageSource: String?
    public var imageOpacity: Double
    public var imageBlur: Double
    public var cacheKey: String

    public init(
        baseColorHex: String,
        isDark: Bool = false,
        imageSource: String? = nil,
        imageOpacity: Double,
        imageBlur: Double = 0,
        cacheKey: String
    ) {
        self.baseColorHex = baseColorHex
        self.isDark = isDark
        self.imageSource = imageSource
        self.imageOpacity = min(max(imageOpacity, 0), 1)
        self.imageBlur = min(max(imageBlur, 0), 25)
        self.cacheKey = cacheKey
    }
}

public enum ReaderPageBackgroundResolver {
    public static func resolve(settings: ReaderDisplaySettings) -> ReaderResolvedPageBackground {
        let imageSource = normalizedBackgroundImageSource(settings)
        let baseColorHex = baseColorHex(for: settings, imageSource: imageSource)
        let alpha = String(format: "%.3f", min(max(settings.backgroundAlpha, 0), 1))
        let blur = String(format: "%.1f", min(max(settings.backgroundBlur, 0), 25))
        let cacheKey = [
            baseColorHex,
            String(settings.backgroundType.rawValue),
            imageSource ?? "",
            alpha,
            blur,
            settings.darkStatusIcon ? "dark-icons" : "light-icons"
        ].joined(separator: "|")

        return ReaderResolvedPageBackground(
            baseColorHex: baseColorHex,
            isDark: !isLightColor(baseColorHex),
            imageSource: imageSource,
            imageOpacity: settings.backgroundAlpha,
            imageBlur: settings.backgroundBlur,
            cacheKey: cacheKey
        )
    }

    public static func baseColorHex(for settings: ReaderDisplaySettings, imageSource: String?) -> String {
        let prefersDarkBacking = prefersDarkPageBacking(for: settings, imageSource: imageSource)
        if imageSource != nil && prefersDarkBacking {
            return fallbackBackgroundColorHex(for: settings)
        }
        guard let opaqueBackground = opaqueHexString(settings.backgroundColorHex) else {
            return fallbackBackgroundColorHex(for: settings)
        }
        if prefersDarkBacking, isLightColor(opaqueBackground) {
            return fallbackBackgroundColorHex(for: settings)
        }
        return opaqueBackground
    }

    public static func fallbackBackgroundColorHex(for settings: ReaderDisplaySettings) -> String {
        if prefersDarkPageBacking(for: settings, imageSource: normalizedBackgroundImageSource(settings)) {
            return ReaderDisplaySettings.nightThemeBackgroundColorHex
        }
        return ReaderDisplaySettings.dayThemeBackgroundColorHex
    }

    public static func opaqueHexString(_ value: String) -> String? {
        guard let parsed = colorRawValue(from: value) else {
            return nil
        }
        return String(format: "#%06X", UInt32(parsed.raw & 0x00FF_FFFF))
    }

    private static func normalizedBackgroundImageSource(_ settings: ReaderDisplaySettings) -> String? {
        guard settings.backgroundType != .color else {
            return nil
        }
        let trimmed = settings.backgroundImage?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func prefersDarkPageBacking(
        for settings: ReaderDisplaySettings,
        imageSource: String? = nil
    ) -> Bool {
        settings.usesNightTheme
            || !settings.darkStatusIcon
            || isReadableOnDarkBackground(settings.textColorHex)
            || imageSourceSuggestsDarkBackground(imageSource)
    }

    private static func imageSourceSuggestsDarkBackground(_ source: String?) -> Bool {
        guard let source else {
            return false
        }
        let normalized = (source.removingPercentEncoding ?? source)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard !normalized.isEmpty else {
            return false
        }
        return [
            "night",
            "dark",
            "black",
            "noir",
            "夜",
            "黑",
            "深色",
            "暗色"
        ].contains { normalized.contains($0) }
    }

    private static func isReadableOnDarkBackground(_ value: String) -> Bool {
        guard let luminance = colorLuminance(value) else {
            return false
        }
        return luminance > 0.42
    }

    private static func isLightColor(_ value: String) -> Bool {
        guard let luminance = colorLuminance(value) else {
            return false
        }
        return luminance > 0.58
    }

    private static func colorLuminance(_ value: String) -> Double? {
        guard let parsed = colorRawValue(from: value) else {
            return nil
        }
        let raw = parsed.raw
        let red = Double((raw >> 16) & 0xFF) / 255
        let green = Double((raw >> 8) & 0xFF) / 255
        let blue = Double(raw & 0xFF) / 255
        return red * 0.299 + green * 0.587 + blue * 0.114
    }

    private static func colorRawValue(from value: String) -> (raw: UInt64, componentCount: Int)? {
        var normalized = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if normalized.hasPrefix("#") {
            normalized.removeFirst()
        }
        if normalized.lowercased().hasPrefix("0x") {
            normalized.removeFirst(2)
        }
        if (normalized.hasPrefix("-") || normalized.hasPrefix("+")),
           let signedValue = Int32(normalized) {
            return (UInt64(UInt32(bitPattern: signedValue)), 8)
        }
        if normalized.count == 3 {
            var expanded = ""
            for character in normalized {
                expanded.append(character)
                expanded.append(character)
            }
            normalized = expanded
        }
        if normalized.count == 6 || normalized.count == 8 {
            guard let raw = UInt64(normalized, radix: 16) else {
                return nil
            }
            return (raw, normalized.count)
        }
        if normalized.allSatisfy(\.isNumber),
           let unsignedValue = UInt32(normalized) {
            return (UInt64(unsignedValue), 8)
        }
        return nil
    }
}
