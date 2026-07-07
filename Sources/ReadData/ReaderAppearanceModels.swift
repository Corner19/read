import Foundation
import ReadCompatibility
import ReadSourceEngine

public enum ReaderAppearanceKind: String, Codable, Equatable, Sendable {
    case theme
    case layout
    case font
}

public enum ReaderFontFormat: String, Codable, Equatable, Sendable {
    case ttf
    case otf
    case woff
    case woff2
    case unknown
}

public struct ReaderFontAsset: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var displayName: String
    public var fileName: String
    public var format: ReaderFontFormat
    public var contentType: String?
    public var data: Data
    public var byteCount: Int
    public var raw: [String: JSONValue]

    public init(
        id: String,
        displayName: String,
        fileName: String,
        format: ReaderFontFormat,
        contentType: String? = nil,
        data: Data,
        byteCount: Int? = nil,
        raw: [String: JSONValue] = [:]
    ) {
        self.id = id
        self.displayName = displayName
        self.fileName = fileName
        self.format = format
        self.contentType = contentType
        self.data = data
        self.byteCount = byteCount ?? data.count
        self.raw = raw
    }

    public init?(
        path: String,
        data: Data,
        displayName: String? = nil,
        contentType: String? = nil,
        raw: [String: JSONValue] = [:]
    ) {
        let normalizedFileName = Self.normalizedFileName(path)
        let format = Self.format(path: normalizedFileName, contentType: contentType)
        guard format != .unknown else {
            return nil
        }
        let displayName = displayName ?? (normalizedFileName as NSString).deletingPathExtension
        self.init(
            id: Self.stableID(fileName: normalizedFileName, data: data),
            displayName: displayName.isEmpty ? normalizedFileName : displayName,
            fileName: normalizedFileName,
            format: format,
            contentType: contentType ?? Self.contentType(for: format),
            data: data,
            raw: raw
        )
    }

    public init?(resource: LocalFolderResource, displayName: String? = nil, raw: [String: JSONValue] = [:]) {
        self.init(
            path: resource.path,
            data: resource.data,
            displayName: displayName,
            contentType: resource.contentType,
            raw: raw
        )
    }

    public var appearanceEnvelope: ReaderAppearanceEnvelope {
        var metadata = raw
        metadata["id"] = metadata["id"] ?? .string(id)
        metadata["kind"] = metadata["kind"] ?? .string(ReaderAppearanceKind.font.rawValue)
        metadata["name"] = metadata["name"] ?? .string(displayName)
        metadata["fontName"] = metadata["fontName"] ?? .string(displayName)
        metadata["fileName"] = metadata["fileName"] ?? .string(fileName)
        metadata["fontFormat"] = metadata["fontFormat"] ?? .string(format.rawValue)
        return ReaderAppearanceEnvelope(raw: metadata, kind: .font)
    }

    private static func normalizedFileName(_ path: String) -> String {
        let normalized = path.replacingOccurrences(of: "\\", with: "/")
        return (normalized as NSString).lastPathComponent
    }

    private static func format(path: String, contentType: String?) -> ReaderFontFormat {
        switch (path as NSString).pathExtension.lowercased() {
        case "ttf":
            return .ttf
        case "otf":
            return .otf
        case "woff":
            return .woff
        case "woff2":
            return .woff2
        default:
            switch contentType?.lowercased() {
            case "font/ttf", "application/x-font-ttf":
                return .ttf
            case "font/otf", "application/x-font-otf":
                return .otf
            case "font/woff", "application/font-woff":
                return .woff
            case "font/woff2":
                return .woff2
            default:
                return .unknown
            }
        }
    }

    private static func contentType(for format: ReaderFontFormat) -> String? {
        switch format {
        case .ttf:
            return "font/ttf"
        case .otf:
            return "font/otf"
        case .woff:
            return "font/woff"
        case .woff2:
            return "font/woff2"
        case .unknown:
            return nil
        }
    }

    private static func stableID(fileName: String, data: Data) -> String {
        var hash: UInt64 = 1469598103934665603
        for byte in Data(fileName.utf8) + data {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return "font:\(fileName):\(String(hash, radix: 16))"
    }
}

public struct ReaderAppearanceEnvelope: Codable, Equatable, RawJSONRoundTrippable, Sendable {
    public static let activeReaderAppearanceID = "reader:active"
    public static let iOSBackgroundImageDataURLKey = "iosBackgroundImageDataURL"
    public static let iOSBackgroundImageDataURLNightKey = "iosBackgroundImageDataURLNight"
    public static let iOSBackgroundImageDataURLEInkKey = "iosBackgroundImageDataURLEInk"

    public var raw: [String: JSONValue]
    public var kind: ReaderAppearanceKind

    public init(raw: [String: JSONValue], kind: ReaderAppearanceKind = .theme) {
        self.raw = raw
        self.kind = kind
    }

    public init(
        displaySettings: ReaderDisplaySettings,
        interactionSettings: ReaderInteractionSettings = .default
    ) {
        var raw: [String: JSONValue] = [
            "id": .string(Self.activeReaderAppearanceID),
            "kind": .string(ReaderAppearanceKind.layout.rawValue),
            "name": .string("当前阅读配置"),
            "fontSize": .number(displaySettings.fontSize),
            "lineSpacing": .number(displaySettings.lineSpacing),
            "lineSpacingExtra": .number(displaySettings.lineSpacing),
            "letterSpacing": .number(displaySettings.letterSpacing),
            "paragraphSpacing": .number(displaySettings.paragraphSpacing),
            "paragraphIndent": .string(String(repeating: "　", count: displaySettings.paragraphIndent)),
            "paragraphIndentCount": .number(Double(displaySettings.paragraphIndent)),
            "textBold": .number(Double(displaySettings.textWeight.rawValue)),
            "underlineMode": .number(Double(displaySettings.underlineMode.rawValue)),
            "pagePadding": .number(displaySettings.pagePadding),
            "paddingTop": .number(displaySettings.pagePaddingTop),
            "paddingBottom": .number(displaySettings.pagePaddingBottom),
            "paddingLeft": .number(displaySettings.pagePaddingLeading),
            "paddingRight": .number(displaySettings.pagePaddingTrailing),
            "textColor": .string(displaySettings.textColorHex),
            "textAccentColor": .string(displaySettings.textAccentColorHex),
            "backgroundColor": .string(displaySettings.backgroundColorHex),
            "backgroundAlpha": .number(displaySettings.backgroundAlpha),
            "bgAlpha": .number((displaySettings.backgroundAlpha * 100).rounded()),
            "backgroundBlur": .number(displaySettings.backgroundBlur),
            "backgroundImgBlur": .number(displaySettings.backgroundBlur),
            "bgStr": .string(displaySettings.backgroundImage ?? displaySettings.backgroundColorHex),
            "bgType": .number(Double(displaySettings.backgroundType.rawValue)),
            "darkStatusIcon": .bool(displaySettings.darkStatusIcon),
            "showsTitle": .bool(displaySettings.showsTitle),
            "titleAlignment": .number(Double(displaySettings.titleAlignment.rawValue)),
            "titleMode": .number(Double(Self.androidTitleMode(for: displaySettings))),
            "titleSize": .number(displaySettings.titleSize),
            "titleTopSpacing": .number(displaySettings.titleTopSpacing),
            "titleBottomSpacing": .number(displaySettings.titleBottomSpacing),
            "charactersPerLine": .number(Double(displaySettings.charactersPerLine)),
            "linesPerPage": .number(Double(displaySettings.linesPerPage)),
            "removesRubyAnnotations": .bool(displaySettings.removesRubyAnnotations),
            "removesHeadingTags": .bool(displaySettings.removesHeadingTags),
            "delRubyTag": .bool(displaySettings.removesRubyAnnotations),
            "delHTag": .bool(displaySettings.removesHeadingTags),
            "delTag": .number(Double(Self.androidDelTag(for: displaySettings))),
            "adaptsSpecialStyle": .bool(displaySettings.adaptsSpecialStyle),
            "adaptSpecialStyle": .bool(displaySettings.adaptsSpecialStyle),
            "textFullJustify": .bool(displaySettings.textFullJustify),
            "textBottomJustify": .bool(displaySettings.textBottomJustify),
            "useZhLayout": .bool(displaySettings.useZhLayout),
            "chineseConverterType": .number(Double(displaySettings.chineseConversionMode.rawValue)),
            "chineseConversionMode": .number(Double(displaySettings.chineseConversionMode.rawValue)),
            "shareLayout": .bool(displaySettings.shareLayout),
            "presentationMode": .string(interactionSettings.mode.rawValue),
            "turnStyle": .string(interactionSettings.turnStyle.rawValue),
            "pageAnim": .number(Double(Self.androidPageAnim(for: interactionSettings))),
            "autoPageEnabled": .bool(interactionSettings.autoPageEnabled),
            "autoPageInterval": .number(interactionSettings.autoPageInterval),
            "autoReadSpeed": .number(interactionSettings.autoPageInterval),
            "progressBarBehavior": .string(interactionSettings.progressBarBehavior.rawValue),
            "brightnessFollowsSystem": .bool(interactionSettings.brightnessFollowsSystem),
            "brightnessAuto": .bool(interactionSettings.brightnessFollowsSystem),
            "readBrightness": .number(Double(Self.androidBrightness(for: interactionSettings.readBrightness))),
            "screenOrientation": .string(interactionSettings.screenOrientation.rawValue),
            "hideStatusBar": .bool(interactionSettings.hideStatusBar),
            "hideNavigationBar": .bool(interactionSettings.hideNavigationBar),
            "keepLightSeconds": .number(Double(interactionSettings.keepLightSeconds)),
            "keep_light": .string(String(interactionSettings.keepLightSeconds)),
            "readBodyToLh": .bool(interactionSettings.readBodyToDisplayCutout),
            "paddingDisplayCutouts": .bool(interactionSettings.paddingDisplayCutouts),
            "readBarStyleFollowPage": .bool(interactionSettings.readBarStyleFollowPage),
            "showReadTitleAddition": .bool(interactionSettings.showReadTitleAddition),
            "readUrlInBrowser": .bool(interactionSettings.readUrlInBrowser),
            "pageTouchSlop": .number(Double(interactionSettings.pageTouchSlop)),
            "pageTouchClick": .number(Double(interactionSettings.pageTouchClick)),
            "showBrightnessView": .bool(interactionSettings.showBrightnessView),
            "brightnessVwPos": .bool(interactionSettings.brightnessViewOnTrailing),
            "clickImgWay": .string(interactionSettings.imageClickMode.rawValue),
            "doubleHorizontalPage": .string(interactionSettings.doublePageMode.rawValue),
            "noAnimScrollPage": .bool(interactionSettings.noAnimScrollPage),
            "optimizeRender": .bool(interactionSettings.optimizeRender),
            "readAloudRate": .number(interactionSettings.readAloudRate),
            "ttsSpeechRate": .number(Self.androidTtsSpeechRate(for: interactionSettings.readAloudRate)),
            "readAloudSleepTimerMinutes": .number(Double(interactionSettings.readAloudSleepTimerMinutes)),
            "ttsTimer": .number(Double(interactionSettings.readAloudSleepTimerMinutes)),
            "readAloudByPage": .bool(interactionSettings.readAloudByPage),
            "streamReadAloudAudio": .bool(interactionSettings.streamReadAloudAudio),
            "readAloudFollowsSystemRate": .bool(interactionSettings.readAloudFollowsSystemRate),
            "ttsFollowSys": .bool(interactionSettings.readAloudFollowsSystemRate),
            "readAloudByMediaButton": .bool(interactionSettings.readAloudByMediaButton),
            "mediaButtonPerNext": .bool(interactionSettings.mediaButtonPerNext),
            "readAloudWakeLock": .bool(interactionSettings.readAloudWakeLock),
            "ignoreAudioFocus": .bool(interactionSettings.ignoreAudioFocus),
            "pauseReadAloudWhilePhoneCalls": .bool(interactionSettings.pauseReadAloudWhilePhoneCalls),
            "contentSelectSpeakMode": .number(Double(interactionSettings.contentSelectSpeakMode.rawValue)),
            "contentSelectSpeakMod": .number(Double(interactionSettings.contentSelectSpeakMode.rawValue)),
            "contentReadAloudMod": .number(Double(interactionSettings.contentSelectSpeakMode.rawValue)),
            "textSelectionEnabled": .bool(interactionSettings.textSelectionEnabled),
            "textSelectAble": .bool(interactionSettings.textSelectionEnabled),
            "selectText": .bool(interactionSettings.textSelectionEnabled),
            "expandTextMenu": .bool(interactionSettings.expandTextMenu),
            "mouseWheelPageEnabled": .bool(interactionSettings.mouseWheelPageEnabled),
            "mouseWheelPage": .bool(interactionSettings.mouseWheelPageEnabled),
            "volumeKeyPageEnabled": .bool(interactionSettings.volumeKeyPageEnabled),
            "volumeKeyPage": .bool(interactionSettings.volumeKeyPageEnabled),
            "volumeKeyPageDuringReadAloud": .bool(interactionSettings.volumeKeyPageDuringReadAloud),
            "volumeKeyPageOnPlay": .bool(interactionSettings.volumeKeyPageDuringReadAloud),
            "keyPageOnLongPress": .bool(interactionSettings.keyPageOnLongPress),
            "prevKeyCodes": .string(interactionSettings.customPreviousPageKeys),
            "nextKeyCodes": .string(interactionSettings.customNextPageKeys),
            "disableReturnKey": .bool(interactionSettings.disableReturnKey),
            "tapActions": .object(Self.tapActionObject(interactionSettings.tapActions)),
            "clickActionTopLeft": .number(Double(interactionSettings.tapActions.topLeft.rawValue)),
            "clickActionTopCenter": .number(Double(interactionSettings.tapActions.topCenter.rawValue)),
            "clickActionTopRight": .number(Double(interactionSettings.tapActions.topRight.rawValue)),
            "clickActionMiddleLeft": .number(Double(interactionSettings.tapActions.middleLeft.rawValue)),
            "clickActionMiddleCenter": .number(Double(interactionSettings.tapActions.middleCenter.rawValue)),
            "clickActionMiddleRight": .number(Double(interactionSettings.tapActions.middleRight.rawValue)),
            "clickActionBottomLeft": .number(Double(interactionSettings.tapActions.bottomLeft.rawValue)),
            "clickActionBottomCenter": .number(Double(interactionSettings.tapActions.bottomCenter.rawValue)),
            "clickActionBottomRight": .number(Double(interactionSettings.tapActions.bottomRight.rawValue)),
            "tipSettings": .object(Self.tipSettingsObject(interactionSettings.tipSettings)),
            "tipHeaderLeft": .number(Double(interactionSettings.tipSettings.headerLeft.rawValue)),
            "tipHeaderMiddle": .number(Double(interactionSettings.tipSettings.headerMiddle.rawValue)),
            "tipHeaderRight": .number(Double(interactionSettings.tipSettings.headerRight.rawValue)),
            "tipFooterLeft": .number(Double(interactionSettings.tipSettings.footerLeft.rawValue)),
            "tipFooterMiddle": .number(Double(interactionSettings.tipSettings.footerMiddle.rawValue)),
            "tipFooterRight": .number(Double(interactionSettings.tipSettings.footerRight.rawValue)),
            "headerPaddingTop": .number(interactionSettings.tipSettings.headerPaddingTop),
            "headerPaddingBottom": .number(interactionSettings.tipSettings.headerPaddingBottom),
            "headerPaddingLeft": .number(interactionSettings.tipSettings.headerPaddingLeading),
            "headerPaddingRight": .number(interactionSettings.tipSettings.headerPaddingTrailing),
            "footerPaddingTop": .number(interactionSettings.tipSettings.footerPaddingTop),
            "footerPaddingBottom": .number(interactionSettings.tipSettings.footerPaddingBottom),
            "footerPaddingLeft": .number(interactionSettings.tipSettings.footerPaddingLeading),
            "footerPaddingRight": .number(interactionSettings.tipSettings.footerPaddingTrailing),
            "showHeaderLine": .bool(interactionSettings.tipSettings.showHeaderLine),
            "showFooterLine": .bool(interactionSettings.tipSettings.showFooterLine),
            "tipColor": .number(Double(interactionSettings.tipSettings.tipColor)),
            "tipDividerColor": .number(Double(interactionSettings.tipSettings.tipDividerColor)),
            "headerMode": .number(Double(interactionSettings.tipSettings.headerMode.rawValue)),
            "footerMode": .number(Double(interactionSettings.tipSettings.footerMode.rawValue))
        ]
        if let fontName = displaySettings.fontName {
            raw["fontName"] = .string(fontName)
            raw["textFont"] = .string(fontName)
        }
        if let backgroundImage = displaySettings.backgroundImage {
            raw["backgroundImage"] = .string(backgroundImage)
            raw["backgroundType"] = .number(Double(displaySettings.backgroundType.rawValue))
        }
        if let nightTheme = displaySettings.nightTheme {
            raw["textColorNight"] = .string(nightTheme.textColorHex)
            raw["textAccentColorNight"] = .string(nightTheme.textAccentColorHex)
            raw["bgStrNight"] = .string(nightTheme.backgroundImage ?? nightTheme.backgroundColorHex)
            raw["bgTypeNight"] = .number(Double(nightTheme.backgroundType.rawValue))
            raw["backgroundBlurNight"] = .number(nightTheme.backgroundBlur)
            raw["backgroundImgBlurNight"] = .number(nightTheme.backgroundBlur)
            raw["darkStatusIconNight"] = .bool(nightTheme.darkStatusIcon)
        }
        if let eInkTheme = displaySettings.eInkTheme {
            raw["textColorEInk"] = .string(eInkTheme.textColorHex)
            raw["textAccentColorEInk"] = .string(eInkTheme.textAccentColorHex)
            raw["bgStrEInk"] = .string(eInkTheme.backgroundImage ?? eInkTheme.backgroundColorHex)
            raw["bgTypeEInk"] = .number(Double(eInkTheme.backgroundType.rawValue))
            raw["backgroundBlurEInk"] = .number(eInkTheme.backgroundBlur)
            raw["backgroundImgBlurEInk"] = .number(eInkTheme.backgroundBlur)
            raw["darkStatusIconEInk"] = .bool(eInkTheme.darkStatusIcon)
        }
        if let eInkPageAnim = Self.androidEInkPageAnim(for: interactionSettings) {
            raw["pageAnimEInk"] = .number(Double(eInkPageAnim))
        }
        self.raw = raw
        self.kind = .layout
    }

    public init(data: Data, kind: ReaderAppearanceKind = .theme) throws {
        self.raw = try RoundTrip.decodeObject(data)
        self.kind = kind
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.raw = try container.decode([String: JSONValue].self)
        self.kind = ReaderAppearanceKind(rawValue: raw["kind"]?.stringValue ?? "") ?? .theme
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(raw)
    }

    public var id: String {
        raw["id"]?.textValue ?? "\(kind.rawValue):\(name ?? "default")"
    }

    public var name: String? {
        raw["name"]?.stringValue
            ?? raw["themeName"]?.stringValue
            ?? raw["fontName"]?.stringValue
            ?? raw["layoutName"]?.stringValue
    }

    public var fontName: String? {
        raw["fontName"]?.stringValue ?? raw["fontFamily"]?.stringValue
    }

    public var fontSize: Double? {
        raw["fontSize"]?.numberValue ?? raw["textSize"]?.numberValue
    }

    public var lineSpacing: Double? {
        raw["lineSpacing"]?.numberValue ?? raw["lineHeight"]?.numberValue
    }

    public var paragraphSpacing: Double? {
        raw["paragraphSpacing"]?.numberValue
    }

    public var pagePadding: Double? {
        raw["pagePadding"]?.numberValue ?? raw["padding"]?.numberValue
    }

    public var textColor: String? {
        raw["textColor"]?.stringValue ?? raw["foregroundColor"]?.stringValue
    }

    public var textAccentColor: String? {
        raw["textAccentColor"]?.stringValue
            ?? raw["accentColor"]?.stringValue
            ?? raw["primaryColor"]?.stringValue
    }

    public var backgroundColor: String? {
        raw["backgroundColor"]?.stringValue
            ?? raw["bgColor"]?.stringValue
            ?? backgroundColorFromAndroidBgStr
    }

    public var backgroundImage: String? {
        firstString([Self.iOSBackgroundImageDataURLKey, "backgroundImageDataURL", "backgroundImage", "bgImage", "backgroundPath", "bgPath"])
            .flatMap(Self.nonEmpty)
            ?? backgroundImageFromAndroidBgStr
    }

    private var backgroundTypeValue: ReaderBackgroundType? {
        backgroundTypeValue(keys: ["backgroundType", "bgType"])
    }

    private var effectiveBackgroundType: ReaderBackgroundType {
        if let backgroundTypeValue {
            return backgroundTypeValue
        }
        return backgroundImage == nil ? .color : .image
    }

    private var backgroundColorFromAndroidBgStr: String? {
        backgroundColorFromAndroidBgStr(bgStrKey: "bgStr", backgroundType: backgroundTypeValue)
    }

    private var backgroundImageFromAndroidBgStr: String? {
        backgroundImageFromAndroidBgStr(bgStrKey: "bgStr", backgroundType: backgroundTypeValue)
    }

    private func backgroundTypeValue(keys: [String]) -> ReaderBackgroundType? {
        firstNumber(keys)
            .flatMap { ReaderBackgroundType(rawValue: Int($0)) }
    }

    private func backgroundColorFromAndroidBgStr(bgStrKey: String, backgroundType: ReaderBackgroundType?) -> String? {
        guard (backgroundType ?? .color) == .color,
              let bgStr = firstString([bgStrKey]).flatMap(Self.nonEmpty),
              Self.isColorString(bgStr) else {
            return nil
        }
        return bgStr
    }

    private func backgroundImageFromAndroidBgStr(bgStrKey: String, backgroundType: ReaderBackgroundType?) -> String? {
        guard let backgroundType,
              backgroundType != .color,
              let bgStr = firstString([bgStrKey]).flatMap(Self.nonEmpty) else {
            return nil
        }
        return bgStr
    }

    private var backgroundAlphaValue: Double? {
        if let value = firstNumber(["backgroundAlpha"]) {
            return Self.clampedAlpha(value)
        }
        if let value = firstNumber(["bgAlpha"]) {
            return Self.clampedAlpha(value / 100)
        }
        return nil
    }

    private var backgroundBlurValue: Double? {
        firstNumber(["backgroundBlur", "backgroundImgBlur", "bgImageBlurring", "bgImageBlur"])
            .map(Self.clampedBackgroundBlur)
    }

    private var dayThemeVariant: ReaderDisplayThemeVariant? {
        guard hasAnyValue([
            "textColor", "foregroundColor", "textAccentColor", "accentColor", "primaryColor",
            "backgroundColor", "bgColor", "backgroundImage", "bgImage", "backgroundPath", "bgPath", "bgStr", "bgType",
            "backgroundBlur", "backgroundImgBlur", "bgImageBlurring", "bgImageBlur", "darkStatusIcon"
        ]) else {
            return nil
        }
        return ReaderDisplayThemeVariant(
            textColorHex: textColor ?? ReaderDisplaySettings.dayThemeTextColorHex,
            textAccentColorHex: textAccentColor ?? ReaderDisplaySettings.dayThemeTextAccentColorHex,
            backgroundColorHex: backgroundColor ?? ReaderDisplaySettings.dayThemeBackgroundColorHex,
            backgroundImage: backgroundImage,
            backgroundType: effectiveBackgroundType,
            backgroundBlur: backgroundBlurValue ?? 0,
            darkStatusIcon: firstBool(["darkStatusIcon"]) ?? true
        )
    }

    private var nightThemeVariant: ReaderDisplayThemeVariant? {
        themeVariant(
            textKeys: ["textColorNight", "nightTextColor"],
            accentKeys: ["textAccentColorNight", "nightTextAccentColor"],
            colorKeys: ["backgroundColorNight", "bgColorNight", "nightBackgroundColor"],
            imageKeys: [Self.iOSBackgroundImageDataURLNightKey, "backgroundImageNight", "bgImageNight", "nightBackgroundImage"],
            bgStrKey: "bgStrNight",
            bgTypeKeys: ["bgTypeNight", "backgroundTypeNight"],
            blurKeys: [
                "backgroundBlurNight", "backgroundImgBlurNight", "nightBackgroundBlur",
                "nightBackgroundImgBlur", "bgImageNBlurring", "bgImageNightBlurring"
            ],
            statusIconKeys: ["darkStatusIconNight", "nightDarkStatusIcon"],
            defaultText: ReaderDisplaySettings.nightThemeTextColorHex,
            defaultAccent: ReaderDisplaySettings.nightThemeTextAccentColorHex,
            defaultBackground: ReaderDisplaySettings.nightThemeBackgroundColorHex,
            defaultDarkStatusIcon: false
        )
    }

    private var eInkThemeVariant: ReaderDisplayThemeVariant? {
        themeVariant(
            textKeys: ["textColorEInk", "eInkTextColor", "textColorEink"],
            accentKeys: ["textAccentColorEInk", "eInkTextAccentColor", "textAccentColorEink"],
            colorKeys: ["backgroundColorEInk", "bgColorEInk", "eInkBackgroundColor", "backgroundColorEink"],
            imageKeys: [Self.iOSBackgroundImageDataURLEInkKey, "backgroundImageEInk", "bgImageEInk", "eInkBackgroundImage", "backgroundImageEink"],
            bgStrKey: "bgStrEInk",
            bgTypeKeys: ["bgTypeEInk", "backgroundTypeEInk", "bgTypeEink"],
            blurKeys: [
                "backgroundBlurEInk", "backgroundBlurEink", "backgroundImgBlurEInk",
                "backgroundImgBlurEink", "eInkBackgroundBlur", "einkBackgroundBlur",
                "bgImageEInkBlurring", "bgImageEinkBlurring"
            ],
            statusIconKeys: ["darkStatusIconEInk", "darkStatusIconEink", "eInkDarkStatusIcon", "einkDarkStatusIcon"],
            defaultText: "#000000",
            defaultAccent: "#000000",
            defaultBackground: "#FFFFFF",
            defaultDarkStatusIcon: true
        )
    }

    private func themeVariant(
        textKeys: [String],
        accentKeys: [String],
        colorKeys: [String],
        imageKeys: [String],
        bgStrKey: String,
        bgTypeKeys: [String],
        blurKeys: [String],
        statusIconKeys: [String],
        defaultText: String,
        defaultAccent: String,
        defaultBackground: String,
        defaultDarkStatusIcon: Bool
    ) -> ReaderDisplayThemeVariant? {
        let allKeys = textKeys + accentKeys + colorKeys + imageKeys + [bgStrKey] + bgTypeKeys + blurKeys + statusIconKeys
        guard hasAnyValue(allKeys) else {
            return nil
        }
        let type = backgroundTypeValue(keys: bgTypeKeys)
        let color = firstString(colorKeys).flatMap(Self.nonEmpty)
            ?? backgroundColorFromAndroidBgStr(bgStrKey: bgStrKey, backgroundType: type)
            ?? defaultBackground
        let image = firstString(imageKeys).flatMap(Self.nonEmpty)
            ?? backgroundImageFromAndroidBgStr(bgStrKey: bgStrKey, backgroundType: type)
        return ReaderDisplayThemeVariant(
            textColorHex: firstString(textKeys).flatMap(Self.nonEmpty) ?? defaultText,
            textAccentColorHex: firstString(accentKeys).flatMap(Self.nonEmpty) ?? defaultAccent,
            backgroundColorHex: color,
            backgroundImage: image,
            backgroundType: type ?? (image == nil ? .color : .image),
            backgroundBlur: firstNumber(blurKeys).map(Self.clampedBackgroundBlur) ?? 0,
            darkStatusIcon: firstBool(statusIconKeys) ?? defaultDarkStatusIcon
        )
    }

    public var renderOptions: ReaderRenderOptions {
        ReaderRenderOptions(
            charactersPerLine: Int(raw["charactersPerLine"]?.numberValue ?? 24),
            linesPerPage: Int(raw["linesPerPage"]?.numberValue ?? 18),
            trimsTrailingWhitespace: raw["trimsTrailingWhitespace"]?.boolValue ?? true,
            preservesBlankLines: raw["preservesBlankLines"]?.boolValue ?? true,
            removesRubyAnnotations: Self.removesRubyAnnotations(
                rawBool: firstBool(["removesRubyAnnotations", "removeRubyTag", "delRubyTag"]),
                delTag: firstNumber(["delTag"]).map(Int.init)
            ),
            removesHeadingTags: Self.removesHeadingTags(
                rawBool: firstBool(["removesHeadingTags", "removeHeadingTags", "delHTag"]),
                delTag: firstNumber(["delTag"]).map(Int.init)
            ),
            adaptsSpecialStyle: firstBool(["adaptsSpecialStyle", "adaptSpecialStyle"]) ?? true,
            textFullJustify: firstBool(["textFullJustify"]) ?? true,
            textBottomJustify: firstBool(["textBottomJustify"]) ?? true,
            useZhLayout: firstBool(["useZhLayout"]) ?? false
        )
    }

    public var displaySettings: ReaderDisplaySettings {
        ReaderDisplaySettings(
            fontSize: raw["fontSize"]?.numberValue ?? raw["textSize"]?.numberValue ?? 18,
            lineSpacing: raw["lineSpacing"]?.numberValue
                ?? raw["lineHeight"]?.numberValue
                ?? raw["lineSpacingExtra"]?.numberValue
                ?? 6,
            letterSpacing: raw["letterSpacing"]?.numberValue ?? 0.1,
            paragraphSpacing: raw["paragraphSpacing"]?.numberValue ?? 2,
            paragraphIndent: Self.paragraphIndent(
                rawNumber: raw["paragraphIndentCount"]?.numberValue,
                rawString: raw["paragraphIndent"]?.stringValue
            ),
            textWeight: raw["textBold"]?.numberValue
                .map { ReaderTextWeightStyle(rawValue: Int($0)) ?? .normal } ?? .normal,
            underlineMode: raw["underlineMode"]?.numberValue
                .map { ReaderUnderlineMode(rawValue: Int($0)) ?? .none } ?? .none,
            pagePadding: raw["pagePadding"]?.numberValue
                ?? raw["padding"]?.numberValue
                ?? raw["paddingLeft"]?.numberValue
                ?? 20,
            pagePaddingTop: firstNumber(["pagePaddingTop", "paddingTop"]),
            pagePaddingBottom: firstNumber(["pagePaddingBottom", "paddingBottom"]),
            pagePaddingLeading: firstNumber(["pagePaddingLeading", "paddingLeft"]),
            pagePaddingTrailing: firstNumber(["pagePaddingTrailing", "paddingRight"]),
            textColorHex: textColor ?? "#3E3D3B",
            textAccentColorHex: textAccentColor ?? "#E53935",
            backgroundColorHex: backgroundColor ?? "#F2EEDB",
            backgroundAlpha: backgroundAlphaValue ?? 1,
            backgroundImage: backgroundImage,
            backgroundType: effectiveBackgroundType,
            backgroundBlur: backgroundBlurValue ?? 0,
            darkStatusIcon: firstBool(["darkStatusIcon"]) ?? true,
            fontName: firstString(["textFont", "fontName", "fontFamily"]),
            showsTitle: Self.showsTitle(
                rawShowsTitle: raw["showsTitle"]?.boolValue ?? raw["showTitle"]?.boolValue,
                titleMode: raw["titleMode"]?.numberValue.map(Int.init)
            ),
            titleAlignment: Self.titleAlignment(
                rawValue: raw["titleAlignment"]?.numberValue.map { Int($0) },
                titleMode: raw["titleMode"]?.numberValue.map { Int($0) }
            ),
            titleSize: raw["titleSize"]?.numberValue ?? ReaderDisplaySettings.default.titleSize,
            titleTopSpacing: raw["titleTopSpacing"]?.numberValue ?? ReaderDisplaySettings.default.titleTopSpacing,
            titleBottomSpacing: raw["titleBottomSpacing"]?.numberValue ?? ReaderDisplaySettings.default.titleBottomSpacing,
            charactersPerLine: Int(raw["charactersPerLine"]?.numberValue ?? 24),
            linesPerPage: Int(raw["linesPerPage"]?.numberValue ?? 18),
            removesRubyAnnotations: Self.removesRubyAnnotations(
                rawBool: firstBool(["removesRubyAnnotations", "removeRubyTag", "delRubyTag"]),
                delTag: firstNumber(["delTag"]).map(Int.init)
            ),
            removesHeadingTags: Self.removesHeadingTags(
                rawBool: firstBool(["removesHeadingTags", "removeHeadingTags", "delHTag"]),
                delTag: firstNumber(["delTag"]).map(Int.init)
            ),
            adaptsSpecialStyle: firstBool(["adaptsSpecialStyle", "adaptSpecialStyle"]) ?? true,
            textFullJustify: firstBool(["textFullJustify"]) ?? true,
            textBottomJustify: firstBool(["textBottomJustify"]) ?? true,
            useZhLayout: firstBool(["useZhLayout"]) ?? false,
            chineseConversionMode: Self.chineseConversionMode(
                rawNumber: firstNumber(["chineseConversionMode", "chineseConverterType"])
            ),
            shareLayout: firstBool(["shareLayout"]) ?? false,
            dayTheme: dayThemeVariant,
            nightTheme: nightThemeVariant,
            eInkTheme: eInkThemeVariant
        )
    }

    public func displaySettings(merging base: ReaderDisplaySettings) -> ReaderDisplaySettings {
        var next = base
        if let value = firstNumber(["fontSize", "textSize"]) {
            next.fontSize = value
        }
        if let value = firstNumber(["lineSpacing", "lineHeight", "lineSpacingExtra"]) {
            next.lineSpacing = value
        }
        if let value = firstNumber(["letterSpacing"]) {
            next.letterSpacing = value
        }
        if let value = firstNumber(["paragraphSpacing"]) {
            next.paragraphSpacing = value
        }
        if raw["paragraphIndentCount"] != nil || raw["paragraphIndent"] != nil {
            next.paragraphIndent = Self.paragraphIndent(
                rawNumber: raw["paragraphIndentCount"]?.numberValue,
                rawString: raw["paragraphIndent"]?.stringValue
            )
        }
        if let value = firstNumber(["textBold"]) {
            next.textWeight = ReaderTextWeightStyle(rawValue: Int(value)) ?? next.textWeight
        }
        if let value = firstNumber(["underlineMode"]) {
            next.underlineMode = ReaderUnderlineMode(rawValue: Int(value)) ?? next.underlineMode
        }
        if let value = firstNumber(["pagePadding", "padding"]) {
            next.pagePadding = value
            if firstNumber(["pagePaddingTop", "paddingTop"]) == nil {
                next.pagePaddingTop = value
            }
            if firstNumber(["pagePaddingBottom", "paddingBottom"]) == nil {
                next.pagePaddingBottom = value
            }
            if firstNumber(["pagePaddingLeading", "paddingLeft"]) == nil {
                next.pagePaddingLeading = value
            }
            if firstNumber(["pagePaddingTrailing", "paddingRight"]) == nil {
                next.pagePaddingTrailing = value
            }
        }
        if let value = firstNumber(["pagePaddingTop", "paddingTop"]) {
            next.pagePaddingTop = value
        }
        if let value = firstNumber(["pagePaddingBottom", "paddingBottom"]) {
            next.pagePaddingBottom = value
        }
        if let value = firstNumber(["pagePaddingLeading", "paddingLeft"]) {
            next.pagePaddingLeading = value
        }
        if let value = firstNumber(["pagePaddingTrailing", "paddingRight"]) {
            next.pagePaddingTrailing = value
        }
        if let value = textColor {
            next.textColorHex = value
        }
        if let value = textAccentColor {
            next.textAccentColorHex = value
        }
        if let value = backgroundColor {
            next.backgroundColorHex = value
            if backgroundImage == nil && backgroundTypeValue == nil {
                next.backgroundImage = nil
                next.backgroundType = .color
            }
        }
        if let value = backgroundAlphaValue {
            next.backgroundAlpha = value
        }
        if let value = backgroundBlurValue {
            next.backgroundBlur = value
        }
        if let value = backgroundImage {
            next.backgroundImage = value
            next.backgroundType = effectiveBackgroundType
        } else if backgroundTypeValue == .color {
            next.backgroundImage = nil
            next.backgroundType = .color
            next.backgroundBlur = 0
        }
        if let value = firstBool(["darkStatusIcon"]) {
            next.darkStatusIcon = value
        }
        if let value = dayThemeVariant {
            next.dayTheme = value
        }
        if let value = nightThemeVariant {
            next.nightTheme = value
        }
        if let value = eInkThemeVariant {
            next.eInkTheme = value
        }
        if let value = firstString(["textFont", "fontName", "fontFamily"]) {
            next.fontName = value
        }
        if raw["showsTitle"] != nil || raw["showTitle"] != nil || raw["titleMode"] != nil {
            next.showsTitle = Self.showsTitle(
                rawShowsTitle: raw["showsTitle"]?.boolValue ?? raw["showTitle"]?.boolValue,
                titleMode: raw["titleMode"]?.numberValue.map(Int.init)
            )
        }
        if raw["titleAlignment"] != nil || raw["titleMode"] != nil {
            next.titleAlignment = Self.titleAlignment(
                rawValue: raw["titleAlignment"]?.numberValue.map { Int($0) },
                titleMode: raw["titleMode"]?.numberValue.map { Int($0) }
            )
        }
        if let value = firstNumber(["titleSize"]) {
            next.titleSize = value
        }
        if let value = firstNumber(["titleTopSpacing"]) {
            next.titleTopSpacing = value
        }
        if let value = firstNumber(["titleBottomSpacing"]) {
            next.titleBottomSpacing = value
        }
        if let value = firstNumber(["charactersPerLine"]) {
            next.charactersPerLine = Int(value)
        }
        if let value = firstNumber(["linesPerPage"]) {
            next.linesPerPage = Int(value)
        }
        if raw["removesRubyAnnotations"] != nil || raw["removeRubyTag"] != nil || raw["delRubyTag"] != nil || raw["delTag"] != nil {
            next.removesRubyAnnotations = Self.removesRubyAnnotations(
                rawBool: firstBool(["removesRubyAnnotations", "removeRubyTag", "delRubyTag"]),
                delTag: firstNumber(["delTag"]).map(Int.init)
            )
        }
        if raw["removesHeadingTags"] != nil || raw["removeHeadingTags"] != nil || raw["delHTag"] != nil || raw["delTag"] != nil {
            next.removesHeadingTags = Self.removesHeadingTags(
                rawBool: firstBool(["removesHeadingTags", "removeHeadingTags", "delHTag"]),
                delTag: firstNumber(["delTag"]).map(Int.init)
            )
        }
        if let value = firstBool(["adaptsSpecialStyle", "adaptSpecialStyle"]) {
            next.adaptsSpecialStyle = value
        }
        if let value = firstBool(["textFullJustify"]) {
            next.textFullJustify = value
        }
        if let value = firstBool(["textBottomJustify"]) {
            next.textBottomJustify = value
        }
        if let value = firstBool(["useZhLayout"]) {
            next.useZhLayout = value
        }
        if firstNumber(["chineseConversionMode", "chineseConverterType"]) != nil {
            next.chineseConversionMode = Self.chineseConversionMode(
                rawNumber: firstNumber(["chineseConversionMode", "chineseConverterType"])
            )
        }
        if let value = firstBool(["shareLayout"]) {
            next.shareLayout = value
        }
        return ReaderDisplaySettings(
            fontSize: next.fontSize,
            lineSpacing: next.lineSpacing,
            letterSpacing: next.letterSpacing,
            paragraphSpacing: next.paragraphSpacing,
            paragraphIndent: next.paragraphIndent,
            textWeight: next.textWeight,
            underlineMode: next.underlineMode,
            pagePadding: next.pagePadding,
            pagePaddingTop: next.pagePaddingTop,
            pagePaddingBottom: next.pagePaddingBottom,
            pagePaddingLeading: next.pagePaddingLeading,
            pagePaddingTrailing: next.pagePaddingTrailing,
            textColorHex: next.textColorHex,
            textAccentColorHex: next.textAccentColorHex,
            backgroundColorHex: next.backgroundColorHex,
            backgroundAlpha: next.backgroundAlpha,
            backgroundImage: next.backgroundImage,
            backgroundType: next.backgroundType,
            backgroundBlur: next.backgroundBlur,
            darkStatusIcon: next.darkStatusIcon,
            fontName: next.fontName,
            showsTitle: next.showsTitle,
            titleAlignment: next.titleAlignment,
            titleSize: next.titleSize,
            titleTopSpacing: next.titleTopSpacing,
            titleBottomSpacing: next.titleBottomSpacing,
            charactersPerLine: next.charactersPerLine,
            linesPerPage: next.linesPerPage,
            removesRubyAnnotations: next.removesRubyAnnotations,
            removesHeadingTags: next.removesHeadingTags,
            adaptsSpecialStyle: next.adaptsSpecialStyle,
            textFullJustify: next.textFullJustify,
            textBottomJustify: next.textBottomJustify,
            useZhLayout: next.useZhLayout,
            chineseConversionMode: next.chineseConversionMode,
            shareLayout: next.shareLayout,
            dayTheme: next.dayTheme,
            nightTheme: next.nightTheme,
            eInkTheme: next.eInkTheme
        )
    }

    public func displaySettings(
        merging base: ReaderDisplaySettings,
        preservingSharedLayout: Bool
    ) -> ReaderDisplaySettings {
        let merged = displaySettings(merging: base)
        guard preservingSharedLayout, base.shareLayout, kind != .font else {
            return merged
        }
        return Self.sharedLayoutSettings(from: base, applyingSurfaceFrom: merged)
    }

    private static func sharedLayoutSettings(
        from base: ReaderDisplaySettings,
        applyingSurfaceFrom surface: ReaderDisplaySettings
    ) -> ReaderDisplaySettings {
        ReaderDisplaySettings(
            fontSize: base.fontSize,
            lineSpacing: base.lineSpacing,
            letterSpacing: base.letterSpacing,
            paragraphSpacing: base.paragraphSpacing,
            paragraphIndent: base.paragraphIndent,
            textWeight: base.textWeight,
            underlineMode: base.underlineMode,
            pagePadding: base.pagePadding,
            pagePaddingTop: base.pagePaddingTop,
            pagePaddingBottom: base.pagePaddingBottom,
            pagePaddingLeading: base.pagePaddingLeading,
            pagePaddingTrailing: base.pagePaddingTrailing,
            textColorHex: surface.textColorHex,
            textAccentColorHex: surface.textAccentColorHex,
            backgroundColorHex: surface.backgroundColorHex,
            backgroundAlpha: base.backgroundAlpha,
            backgroundImage: surface.backgroundImage,
            backgroundType: surface.backgroundType,
            backgroundBlur: surface.backgroundBlur,
            darkStatusIcon: surface.darkStatusIcon,
            fontName: base.fontName,
            showsTitle: base.showsTitle,
            titleAlignment: base.titleAlignment,
            titleSize: base.titleSize,
            titleTopSpacing: base.titleTopSpacing,
            titleBottomSpacing: base.titleBottomSpacing,
            charactersPerLine: base.charactersPerLine,
            linesPerPage: base.linesPerPage,
            removesRubyAnnotations: base.removesRubyAnnotations,
            removesHeadingTags: base.removesHeadingTags,
            adaptsSpecialStyle: base.adaptsSpecialStyle,
            textFullJustify: base.textFullJustify,
            textBottomJustify: base.textBottomJustify,
            useZhLayout: base.useZhLayout,
            chineseConversionMode: base.chineseConversionMode,
            shareLayout: base.shareLayout,
            dayTheme: surface.dayTheme,
            nightTheme: surface.nightTheme,
            eInkTheme: surface.eInkTheme
        )
    }

    public var interactionSettings: ReaderInteractionSettings {
        let androidPageAnim = firstNumber(["pageAnim"]).map { Int($0.rounded()) }
        let androidEInkPageAnim = firstNumber(["pageAnimEInk", "pageAnimEink", "eInkPageAnim", "einkPageAnim"])
            .map { Int($0.rounded()) }
        let mode = Self.readerMode(
            rawValue: firstString(["presentationMode", "readerMode", "mode"]),
            androidPageAnim: androidPageAnim
        )
        return ReaderInteractionSettings(
            mode: mode,
            turnStyle: Self.turnStyle(
                rawValue: firstString(["turnStyle", "pageTurnStyle", "pageAnimation"]),
                androidPageAnim: androidPageAnim
            ),
            eInkMode: androidEInkPageAnim.map {
                Self.readerMode(rawValue: nil, androidPageAnim: $0)
            },
            eInkTurnStyle: androidEInkPageAnim.map {
                Self.turnStyle(rawValue: nil, androidPageAnim: $0)
            },
            autoPageEnabled: firstBool(["autoPageEnabled", "autoReadEnabled"]) ?? false,
            autoPageInterval: firstNumber(["autoPageInterval", "autoReadSpeed"]) ?? 8,
            readAloudRate: Self.readAloudRate(
                rawRate: firstNumber(["readAloudRate", "ttsRate", "speechRate"]),
                androidRate: firstNumber(["ttsSpeechRate"])
            ),
            readAloudSleepTimerMinutes: Int(firstNumber(["readAloudSleepTimerMinutes", "ttsTimer"]) ?? 0),
            readAloudByPage: firstBool(["readAloudByPage"]) ?? false,
            streamReadAloudAudio: firstBool(["streamReadAloudAudio"]) ?? false,
            readAloudFollowsSystemRate: firstBool(["readAloudFollowsSystemRate", "ttsFollowSys"]) ?? true,
            readAloudByMediaButton: firstBool(["readAloudByMediaButton"]) ?? false,
            mediaButtonPerNext: firstBool(["mediaButtonPerNext"]) ?? false,
            readAloudWakeLock: firstBool(["readAloudWakeLock"]) ?? false,
            ignoreAudioFocus: firstBool(["ignoreAudioFocus"]) ?? false,
            pauseReadAloudWhilePhoneCalls: firstBool(["pauseReadAloudWhilePhoneCalls"]) ?? false,
            contentSelectSpeakMode: ReaderContentSelectSpeakMode(
                androidValue: firstNumber(["contentSelectSpeakMode", "contentSelectSpeakMod", "contentReadAloudMod"])
                    .map { Int($0.rounded()) }
            ),
            textSelectionEnabled: firstBool(["textSelectionEnabled", "textSelectAble", "selectText"]) ?? true,
            expandTextMenu: firstBool(["expandTextMenu"]) ?? false,
            mouseWheelPageEnabled: firstBool(["mouseWheelPageEnabled", "mouseWheelPage"]) ?? true,
            volumeKeyPageEnabled: firstBool(["volumeKeyPageEnabled", "volumeKeyPage"]) ?? true,
            volumeKeyPageDuringReadAloud: firstBool(["volumeKeyPageDuringReadAloud", "volumeKeyPageOnPlay"]) ?? true,
            keyPageOnLongPress: firstBool(["keyPageOnLongPress"]) ?? false,
            customPreviousPageKeys: firstString(["customPreviousPageKeys", "prevKeyCodes", "prevKeys"]) ?? "",
            customNextPageKeys: firstString(["customNextPageKeys", "nextKeyCodes", "nextKeys"]) ?? "",
            disableReturnKey: firstBool(["disableReturnKey"]) ?? false,
            tapActions: tapActionMap(),
            tipSettings: tipSettings(),
            progressBarBehavior: firstString(["progressBarBehavior"])
                .flatMap(ReaderProgressBarBehavior.init(rawValue:)) ?? .page,
            brightnessFollowsSystem: firstBool(["brightnessFollowsSystem", "brightnessAuto"]) ?? true,
            readBrightness: Self.readBrightness(
                rawBrightness: firstNumber(["readBrightnessValue", "screenBrightness"]),
                androidBrightness: firstNumber(["readBrightness", "brightness", "nightBrightness"])
            ),
            screenOrientation: ReaderScreenOrientation(androidValue: firstString(["screenOrientation"])),
            hideStatusBar: firstBool(["hideStatusBar"]) ?? false,
            hideNavigationBar: firstBool(["hideNavigationBar"]) ?? false,
            keepLightSeconds: Self.keepLightSeconds(
                rawNumber: firstNumber(["keepLightSeconds", "keepLight"]),
                rawString: firstString(["keep_light", "keepLight"])
            ),
            readBodyToDisplayCutout: firstBool(["readBodyToDisplayCutout", "readBodyToLh"]) ?? true,
            paddingDisplayCutouts: firstBool(["paddingDisplayCutouts"]) ?? false,
            readBarStyleFollowPage: firstBool(["readBarStyleFollowPage"]) ?? false,
            showReadTitleAddition: firstBool(["showReadTitleAddition"]) ?? true,
            readUrlInBrowser: firstBool(["readUrlInBrowser"]) ?? false,
            pageTouchSlop: Int(firstNumber(["pageTouchSlop"]) ?? 0),
            pageTouchClick: Int(firstNumber(["pageTouchClick"]) ?? 0),
            showBrightnessView: firstBool(["showBrightnessView"]) ?? true,
            brightnessViewOnTrailing: firstBool(["brightnessViewOnTrailing", "brightnessVwPos"]) ?? false,
            imageClickMode: ReaderImageClickMode(androidValue: firstString(["clickImgWay"])),
            doublePageMode: ReaderDoublePageMode(androidValue: firstString(["doubleHorizontalPage"])),
            noAnimScrollPage: firstBool(["noAnimScrollPage"]) ?? false,
            optimizeRender: firstBool(["optimizeRender"]) ?? false
        )
    }

    public func exportedData() throws -> Data {
        try RoundTrip.encodeObject(raw)
    }

    private func firstString(_ keys: [String]) -> String? {
        keys.lazy.compactMap { raw[$0]?.stringValue }.first
    }

    private func firstBool(_ keys: [String]) -> Bool? {
        keys.lazy.compactMap { raw[$0]?.boolValue }.first
    }

    private func firstNumber(_ keys: [String]) -> Double? {
        keys.lazy.compactMap { key in
            if let number = raw[key]?.numberValue {
                return number
            }
            if let text = raw[key]?.textValue {
                return Double(text)
            }
            return nil
        }.first
    }

    private func hasAnyValue(_ keys: [String]) -> Bool {
        keys.contains { key in
            guard let value = raw[key] else {
                return false
            }
            if case .null = value {
                return false
            }
            return true
        }
    }

    private func tapActionMap() -> ReaderTapActionMap {
        let object = raw["tapActions"]?.objectValue ?? [:]
        return ReaderTapActionMap(
            topLeft: tapAction(keys: ["clickActionTopLeft", "topLeft"], object: object, fallback: .previousPage),
            topCenter: tapAction(keys: ["clickActionTopCenter", "topCenter"], object: object, fallback: .previousPage),
            topRight: tapAction(keys: ["clickActionTopRight", "topRight"], object: object, fallback: .nextPage),
            middleLeft: tapAction(keys: ["clickActionMiddleLeft", "middleLeft"], object: object, fallback: .previousPage),
            middleCenter: tapAction(keys: ["clickActionMiddleCenter", "middleCenter"], object: object, fallback: .menu),
            middleRight: tapAction(keys: ["clickActionMiddleRight", "middleRight"], object: object, fallback: .nextPage),
            bottomLeft: tapAction(keys: ["clickActionBottomLeft", "bottomLeft"], object: object, fallback: .previousPage),
            bottomCenter: tapAction(keys: ["clickActionBottomCenter", "bottomCenter"], object: object, fallback: .nextPage),
            bottomRight: tapAction(keys: ["clickActionBottomRight", "bottomRight"], object: object, fallback: .nextPage)
        )
    }

    private func tapAction(
        keys: [String],
        object: [String: JSONValue],
        fallback: ReaderTapAction
    ) -> ReaderTapAction {
        for key in keys {
            let value = raw[key] ?? object[key]
            if let rawValue = value?.numberValue.map(Int.init),
               let action = ReaderTapAction(rawValue: rawValue) {
                return action
            }
            if let text = value?.textValue,
               let rawValue = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)),
               let action = ReaderTapAction(rawValue: rawValue) {
                return action
            }
            if let text = value?.stringValue,
               let action = ReaderTapAction.allCases.first(where: { String(describing: $0) == text }) {
                return action
            }
        }
        return fallback
    }

    private func tipSettings() -> ReaderTipSettings {
        let object = raw["tipSettings"]?.objectValue ?? [:]
        return ReaderTipSettings(
            headerLeft: tipItem(keys: ["tipHeaderLeft", "headerLeft"], object: object, fallback: .time),
            headerMiddle: tipItem(keys: ["tipHeaderMiddle", "headerMiddle"], object: object, fallback: .none),
            headerRight: tipItem(keys: ["tipHeaderRight", "headerRight"], object: object, fallback: .battery),
            footerLeft: tipItem(keys: ["tipFooterLeft", "footerLeft"], object: object, fallback: .chapterTitle),
            footerMiddle: tipItem(keys: ["tipFooterMiddle", "footerMiddle"], object: object, fallback: .none),
            footerRight: tipItem(keys: ["tipFooterRight", "footerRight"], object: object, fallback: .pageAndTotal),
            headerMode: tipHeaderMode(keys: ["headerMode"], object: object),
            footerMode: tipFooterMode(keys: ["footerMode"], object: object),
            headerPaddingTop: tipNumber(keys: ["headerPaddingTop"], object: object, fallback: ReaderTipSettings.androidDefault.headerPaddingTop),
            headerPaddingBottom: tipNumber(keys: ["headerPaddingBottom"], object: object, fallback: ReaderTipSettings.androidDefault.headerPaddingBottom),
            headerPaddingLeading: tipNumber(keys: ["headerPaddingLeft", "headerPaddingLeading"], object: object, fallback: ReaderTipSettings.androidDefault.headerPaddingLeading),
            headerPaddingTrailing: tipNumber(keys: ["headerPaddingRight", "headerPaddingTrailing"], object: object, fallback: ReaderTipSettings.androidDefault.headerPaddingTrailing),
            footerPaddingTop: tipNumber(keys: ["footerPaddingTop"], object: object, fallback: ReaderTipSettings.androidDefault.footerPaddingTop),
            footerPaddingBottom: tipNumber(keys: ["footerPaddingBottom"], object: object, fallback: ReaderTipSettings.androidDefault.footerPaddingBottom),
            footerPaddingLeading: tipNumber(keys: ["footerPaddingLeft", "footerPaddingLeading"], object: object, fallback: ReaderTipSettings.androidDefault.footerPaddingLeading),
            footerPaddingTrailing: tipNumber(keys: ["footerPaddingRight", "footerPaddingTrailing"], object: object, fallback: ReaderTipSettings.androidDefault.footerPaddingTrailing),
            showHeaderLine: tipBool(keys: ["showHeaderLine"], object: object, fallback: ReaderTipSettings.androidDefault.showHeaderLine),
            showFooterLine: tipBool(keys: ["showFooterLine"], object: object, fallback: ReaderTipSettings.androidDefault.showFooterLine),
            tipColor: tipInt(keys: ["tipColor"], object: object, fallback: ReaderTipSettings.androidDefault.tipColor),
            tipDividerColor: tipInt(keys: ["tipDividerColor"], object: object, fallback: ReaderTipSettings.androidDefault.tipDividerColor)
        )
    }

    private func tipInt(
        keys: [String],
        object: [String: JSONValue],
        fallback: Int
    ) -> Int {
        for key in keys {
            let value = raw[key] ?? object[key]
            if let number = value?.numberValue {
                return Int(number.rounded())
            }
            if let text = value?.textValue,
               let number = Double(text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                return Int(number.rounded())
            }
        }
        return fallback
    }

    private func tipNumber(
        keys: [String],
        object: [String: JSONValue],
        fallback: Double
    ) -> Double {
        for key in keys {
            let value = raw[key] ?? object[key]
            if let number = value?.numberValue {
                return number
            }
            if let text = value?.textValue,
               let number = Double(text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                return number
            }
        }
        return fallback
    }

    private func tipBool(
        keys: [String],
        object: [String: JSONValue],
        fallback: Bool
    ) -> Bool {
        for key in keys {
            let value = raw[key] ?? object[key]
            if let bool = value?.boolValue {
                return bool
            }
            if let text = value?.textValue {
                switch text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
                case "true", "1":
                    return true
                case "false", "0":
                    return false
                default:
                    break
                }
            }
        }
        return fallback
    }

    private func tipItem(
        keys: [String],
        object: [String: JSONValue],
        fallback: ReaderTipItem
    ) -> ReaderTipItem {
        for key in keys {
            let value = raw[key] ?? object[key]
            if let rawValue = value?.numberValue.map(Int.init),
               let item = ReaderTipItem(rawValue: rawValue) {
                return item
            }
            if let text = value?.textValue,
               let rawValue = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)),
               let item = ReaderTipItem(rawValue: rawValue) {
                return item
            }
            if let text = value?.stringValue,
               let item = ReaderTipItem.allCases.first(where: { String(describing: $0) == text }) {
                return item
            }
        }
        return fallback
    }

    private func tipHeaderMode(keys: [String], object: [String: JSONValue]) -> ReaderTipHeaderMode {
        for key in keys {
            let value = raw[key] ?? object[key]
            if let rawValue = value?.numberValue.map(Int.init),
               let mode = ReaderTipHeaderMode(rawValue: rawValue) {
                return mode
            }
            if let text = value?.textValue,
               let rawValue = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)),
               let mode = ReaderTipHeaderMode(rawValue: rawValue) {
                return mode
            }
        }
        return .hideWhenControlsVisible
    }

    private func tipFooterMode(keys: [String], object: [String: JSONValue]) -> ReaderTipFooterMode {
        for key in keys {
            let value = raw[key] ?? object[key]
            if let rawValue = value?.numberValue.map(Int.init),
               let mode = ReaderTipFooterMode(rawValue: rawValue) {
                return mode
            }
            if let text = value?.textValue,
               let rawValue = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)),
               let mode = ReaderTipFooterMode(rawValue: rawValue) {
                return mode
            }
        }
        return .show
    }

    private static func readerMode(rawValue: String?, androidPageAnim: Int?) -> ReaderPresentationMode {
        if androidPageAnim == 3 {
            return .verticalScroll
        }
        return rawValue.flatMap(ReaderPresentationMode.init(rawValue:)) ?? .paged
    }

    private static func turnStyle(rawValue: String?, androidPageAnim: Int?) -> ReaderPageTurnStyle {
        if let rawValue, let style = ReaderPageTurnStyle(rawValue: rawValue) {
            return style
        }
        switch androidPageAnim {
        case 0:
            return .cover
        case 1:
            return .slide
        case 2, 3:
            return .simulation
        case 4:
            return .none
        default:
            return .simulation
        }
    }

    private static func androidPageAnim(for settings: ReaderInteractionSettings) -> Int {
        if settings.mode == .verticalScroll {
            return 3
        }
        switch settings.turnStyle {
        case .cover:
            return 0
        case .slide:
            return 1
        case .simulation:
            return 2
        case .none:
            return 4
        }
    }

    private static func androidEInkPageAnim(for settings: ReaderInteractionSettings) -> Int? {
        guard settings.hasEInkPageTurnSettings else {
            return nil
        }
        var eInkSettings = settings
        eInkSettings.mode = settings.eInkMode ?? settings.mode
        eInkSettings.turnStyle = settings.eInkTurnStyle ?? settings.turnStyle
        return androidPageAnim(for: eInkSettings)
    }

    private static func androidTitleMode(for settings: ReaderDisplaySettings) -> Int {
        guard settings.showsTitle else {
            return 2
        }
        return settings.titleAlignment.rawValue
    }

    private static func chineseConversionMode(rawNumber: Double?) -> ReaderChineseConversionMode {
        guard let rawNumber else {
            return .none
        }
        return ReaderChineseConversionMode(rawValue: Int(rawNumber.rounded())) ?? .none
    }

    private static func androidDelTag(for settings: ReaderDisplaySettings) -> Int {
        var value = 0
        if settings.removesHeadingTags {
            value |= 2
        }
        if settings.removesRubyAnnotations {
            value |= 4
        }
        return value
    }

    private static func removesRubyAnnotations(rawBool: Bool?, delTag: Int?) -> Bool {
        if let rawBool {
            return rawBool
        }
        if let delTag {
            return delTag & 4 == 4
        }
        return ReaderDisplaySettings.default.removesRubyAnnotations
    }

    private static func removesHeadingTags(rawBool: Bool?, delTag: Int?) -> Bool {
        if let rawBool {
            return rawBool
        }
        if let delTag {
            return delTag & 2 == 2
        }
        return ReaderDisplaySettings.default.removesHeadingTags
    }

    private static func showsTitle(rawShowsTitle: Bool?, titleMode: Int?) -> Bool {
        if titleMode == 2 {
            return false
        }
        return rawShowsTitle ?? true
    }

    private static func titleAlignment(rawValue: Int?, titleMode: Int?) -> ReaderTitleAlignmentStyle {
        if let rawValue, let style = ReaderTitleAlignmentStyle(rawValue: rawValue) {
            return style
        }
        return titleMode == 1 ? .center : .leading
    }

    private static func tapActionObject(_ tapActions: ReaderTapActionMap) -> [String: JSONValue] {
        [
            "topLeft": .number(Double(tapActions.topLeft.rawValue)),
            "topCenter": .number(Double(tapActions.topCenter.rawValue)),
            "topRight": .number(Double(tapActions.topRight.rawValue)),
            "middleLeft": .number(Double(tapActions.middleLeft.rawValue)),
            "middleCenter": .number(Double(tapActions.middleCenter.rawValue)),
            "middleRight": .number(Double(tapActions.middleRight.rawValue)),
            "bottomLeft": .number(Double(tapActions.bottomLeft.rawValue)),
            "bottomCenter": .number(Double(tapActions.bottomCenter.rawValue)),
            "bottomRight": .number(Double(tapActions.bottomRight.rawValue))
        ]
    }

    private static func tipSettingsObject(_ tipSettings: ReaderTipSettings) -> [String: JSONValue] {
        [
            "headerLeft": .number(Double(tipSettings.headerLeft.rawValue)),
            "headerMiddle": .number(Double(tipSettings.headerMiddle.rawValue)),
            "headerRight": .number(Double(tipSettings.headerRight.rawValue)),
            "footerLeft": .number(Double(tipSettings.footerLeft.rawValue)),
            "footerMiddle": .number(Double(tipSettings.footerMiddle.rawValue)),
            "footerRight": .number(Double(tipSettings.footerRight.rawValue)),
            "headerMode": .number(Double(tipSettings.headerMode.rawValue)),
            "footerMode": .number(Double(tipSettings.footerMode.rawValue)),
            "headerPaddingTop": .number(tipSettings.headerPaddingTop),
            "headerPaddingBottom": .number(tipSettings.headerPaddingBottom),
            "headerPaddingLeft": .number(tipSettings.headerPaddingLeading),
            "headerPaddingRight": .number(tipSettings.headerPaddingTrailing),
            "footerPaddingTop": .number(tipSettings.footerPaddingTop),
            "footerPaddingBottom": .number(tipSettings.footerPaddingBottom),
            "footerPaddingLeft": .number(tipSettings.footerPaddingLeading),
            "footerPaddingRight": .number(tipSettings.footerPaddingTrailing),
            "showHeaderLine": .bool(tipSettings.showHeaderLine),
            "showFooterLine": .bool(tipSettings.showFooterLine),
            "tipColor": .number(Double(tipSettings.tipColor)),
            "tipDividerColor": .number(Double(tipSettings.tipDividerColor))
        ]
    }

    private static func readAloudRate(rawRate: Double?, androidRate: Double?) -> Double {
        if let rawRate {
            return rawRate
        }
        guard let androidRate else {
            return 1
        }
        return (androidRate + 5) / 10
    }

    private static func androidTtsSpeechRate(for rate: Double) -> Double {
        min(max(rate, 0.5), 2) * 10 - 5
    }

    private static func readBrightness(rawBrightness: Double?, androidBrightness: Double?) -> Double {
        if let rawBrightness {
            return min(max(rawBrightness, 0.004), 1)
        }
        guard let androidBrightness else {
            return 1
        }
        return min(max(androidBrightness, 1), 255) / 255
    }

    private static func androidBrightness(for brightness: Double) -> Int {
        Int((min(max(brightness, 0.004), 1) * 255).rounded())
    }

    private static func clampedAlpha(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }

    private static func clampedBackgroundBlur(_ value: Double) -> Double {
        min(max(value, 0), 25)
    }

    private static func nonEmpty(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func isColorString(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("#") else {
            return false
        }
        let hex = trimmed.dropFirst()
        guard hex.count == 6 || hex.count == 8 else {
            return false
        }
        return hex.allSatisfy(\.isHexDigit)
    }

    private static func paragraphIndent(rawNumber: Double?, rawString: String?) -> Int {
        if let rawNumber {
            return min(max(Int(rawNumber.rounded()), 0), 4)
        }
        guard let rawString else {
            return 2
        }
        return min(max(rawString.filter { $0 == "　" }.count, 0), 4)
    }

    private static func keepLightSeconds(rawNumber: Double?, rawString: String?) -> Int {
        if let rawNumber {
            return normalizeKeepLightSeconds(Int(rawNumber.rounded()))
        }
        if let rawString, let value = Int(rawString.trimmingCharacters(in: .whitespacesAndNewlines)) {
            return normalizeKeepLightSeconds(value)
        }
        return 0
    }

    private static func normalizeKeepLightSeconds(_ seconds: Int) -> Int {
        seconds < 0 ? -1 : seconds
    }
}
