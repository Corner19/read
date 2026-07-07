import Foundation
import ReadCompatibility

public enum AppSettingsGroup: String, Codable, CaseIterable, Equatable, Sendable {
    case reading
    case bookshelf
    case search
    case network
    case cache
    case tts
    case backup
    case appearance
    case logs
    case privacy
}

public enum AppSettingsParityStatus: String, Codable, Equatable, Sendable {
    case mapped
    case iosOnly
    case androidOnly
    case blocked
}

public struct AppSettingsItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var group: AppSettingsGroup
    public var androidKey: String?
    public var iosKey: String
    public var title: String
    public var parityStatus: AppSettingsParityStatus
    public var migrationNote: String?

    public init(
        id: String,
        group: AppSettingsGroup,
        androidKey: String? = nil,
        iosKey: String,
        title: String,
        parityStatus: AppSettingsParityStatus = .mapped,
        migrationNote: String? = nil
    ) {
        self.id = id
        self.group = group
        self.androidKey = androidKey
        self.iosKey = iosKey
        self.title = title
        self.parityStatus = parityStatus
        self.migrationNote = migrationNote
    }
}

public struct AppSettingsCatalog: Codable, Equatable, Sendable {
    public var items: [AppSettingsItem]

    public init(items: [AppSettingsItem] = AppSettingsCatalog.defaultItems) {
        self.items = items
    }

    public func items(in group: AppSettingsGroup) -> [AppSettingsItem] {
        items.filter { $0.group == group }
    }

    public func search(_ keyword: String) -> [AppSettingsItem] {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return items
        }
        return items.filter { item in
            item.title.localizedCaseInsensitiveContains(trimmed)
                || item.iosKey.localizedCaseInsensitiveContains(trimmed)
                || (item.androidKey?.localizedCaseInsensitiveContains(trimmed) ?? false)
                || (item.migrationNote?.localizedCaseInsensitiveContains(trimmed) ?? false)
        }
    }

    public var migrationNotes: [String] {
        items.compactMap { item in
            guard item.parityStatus == .androidOnly || item.parityStatus == .blocked,
                  let note = item.migrationNote
            else {
                return nil
            }
            return "\(item.id): \(note)"
        }
    }

    public static let defaultItems: [AppSettingsItem] = [
        AppSettingsItem(
            id: "reading.screenOrientation",
            group: .reading,
            androidKey: "screenOrientation",
            iosKey: "reader.screenOrientation",
            title: "屏幕方向"
        ),
        AppSettingsItem(
            id: "reading.keepLight",
            group: .reading,
            androidKey: "keep_light",
            iosKey: "reader.keepLightSeconds",
            title: "保持亮屏"
        ),
        AppSettingsItem(
            id: "reading.hideStatusBar",
            group: .reading,
            androidKey: "hideStatusBar",
            iosKey: "reader.hideStatusBar",
            title: "隐藏状态栏"
        ),
        AppSettingsItem(
            id: "reading.hideNavigationBar",
            group: .reading,
            androidKey: "hideNavigationBar",
            iosKey: "reader.hideNavigationBar",
            title: "隐藏底部系统栏"
        ),
        AppSettingsItem(id: "reading.pageMode", group: .reading, androidKey: "pageMode", iosKey: "reader.pageMode", title: "阅读翻页模式"),
        AppSettingsItem(id: "reading.textSize", group: .reading, androidKey: "textSize", iosKey: "reader.textSize", title: "阅读字号"),
        AppSettingsItem(id: "reading.textAccentColor", group: .reading, androidKey: "textAccentColor", iosKey: "reader.textAccentColor", title: "阅读强调色"),
        AppSettingsItem(id: "reading.underlineMode", group: .reading, androidKey: "underlineMode", iosKey: "reader.underlineMode", title: "文字下划线"),
        AppSettingsItem(id: "reading.titleSize", group: .reading, androidKey: "titleSize", iosKey: "reader.titleSize", title: "标题字号增量"),
        AppSettingsItem(id: "reading.titleTopSpacing", group: .reading, androidKey: "titleTopSpacing", iosKey: "reader.titleTopSpacing", title: "标题上间距"),
        AppSettingsItem(id: "reading.titleBottomSpacing", group: .reading, androidKey: "titleBottomSpacing", iosKey: "reader.titleBottomSpacing", title: "标题下间距"),
        AppSettingsItem(id: "reading.paddingTop", group: .reading, androidKey: "paddingTop", iosKey: "reader.paddingTop", title: "正文上边距"),
        AppSettingsItem(id: "reading.paddingBottom", group: .reading, androidKey: "paddingBottom", iosKey: "reader.paddingBottom", title: "正文下边距"),
        AppSettingsItem(id: "reading.paddingLeft", group: .reading, androidKey: "paddingLeft", iosKey: "reader.paddingLeft", title: "正文左边距"),
        AppSettingsItem(id: "reading.paddingRight", group: .reading, androidKey: "paddingRight", iosKey: "reader.paddingRight", title: "正文右边距"),
        AppSettingsItem(id: "reading.headerPaddingTop", group: .reading, androidKey: "headerPaddingTop", iosKey: "reader.headerPaddingTop", title: "页眉上边距"),
        AppSettingsItem(id: "reading.headerPaddingBottom", group: .reading, androidKey: "headerPaddingBottom", iosKey: "reader.headerPaddingBottom", title: "页眉下边距"),
        AppSettingsItem(id: "reading.headerPaddingLeft", group: .reading, androidKey: "headerPaddingLeft", iosKey: "reader.headerPaddingLeft", title: "页眉左边距"),
        AppSettingsItem(id: "reading.headerPaddingRight", group: .reading, androidKey: "headerPaddingRight", iosKey: "reader.headerPaddingRight", title: "页眉右边距"),
        AppSettingsItem(id: "reading.footerPaddingTop", group: .reading, androidKey: "footerPaddingTop", iosKey: "reader.footerPaddingTop", title: "页脚上边距"),
        AppSettingsItem(id: "reading.footerPaddingBottom", group: .reading, androidKey: "footerPaddingBottom", iosKey: "reader.footerPaddingBottom", title: "页脚下边距"),
        AppSettingsItem(id: "reading.footerPaddingLeft", group: .reading, androidKey: "footerPaddingLeft", iosKey: "reader.footerPaddingLeft", title: "页脚左边距"),
        AppSettingsItem(id: "reading.footerPaddingRight", group: .reading, androidKey: "footerPaddingRight", iosKey: "reader.footerPaddingRight", title: "页脚右边距"),
        AppSettingsItem(id: "reading.showHeaderLine", group: .reading, androidKey: "showHeaderLine", iosKey: "reader.showHeaderLine", title: "显示页眉分隔线"),
        AppSettingsItem(id: "reading.showFooterLine", group: .reading, androidKey: "showFooterLine", iosKey: "reader.showFooterLine", title: "显示页脚分隔线"),
        AppSettingsItem(id: "reading.tipColor", group: .reading, androidKey: "tipColor", iosKey: "reader.tipColor", title: "页眉页脚文字颜色"),
        AppSettingsItem(id: "reading.tipDividerColor", group: .reading, androidKey: "tipDividerColor", iosKey: "reader.tipDividerColor", title: "页眉页脚分隔线颜色"),
        AppSettingsItem(
            id: "reading.readBodyToLh",
            group: .reading,
            androidKey: "readBodyToLh",
            iosKey: "reader.readBodyToDisplayCutout",
            title: "扩展到刘海"
        ),
        AppSettingsItem(
            id: "reading.paddingDisplayCutouts",
            group: .reading,
            androidKey: "paddingDisplayCutouts",
            iosKey: "reader.paddingDisplayCutouts",
            title: "避让异形屏区域"
        ),
        AppSettingsItem(
            id: "reading.readBarStyleFollowPage",
            group: .reading,
            androidKey: "readBarStyleFollowPage",
            iosKey: "reader.readBarStyleFollowPage",
            title: "菜单跟随页面样式"
        ),
        AppSettingsItem(
            id: "reading.showReadTitleAddition",
            group: .reading,
            androidKey: "showReadTitleAddition",
            iosKey: "reader.showReadTitleAddition",
            title: "显示顶部附加信息"
        ),
        AppSettingsItem(
            id: "reading.readUrlInBrowser",
            group: .reading,
            androidKey: "readUrlInBrowser",
            iosKey: "reader.readUrlInBrowser",
            title: "使用浏览器打开章节链接"
        ),
        AppSettingsItem(
            id: "reading.pageTouchSlop",
            group: .reading,
            androidKey: "pageTouchSlop",
            iosKey: "reader.pageTouchSlop",
            title: "翻页滑动距离"
        ),
        AppSettingsItem(
            id: "reading.pageTouchClick",
            group: .reading,
            androidKey: "pageTouchClick",
            iosKey: "reader.pageTouchClick",
            title: "边缘点击阈值"
        ),
        AppSettingsItem(
            id: "reading.clickRegionalConfig",
            group: .reading,
            androidKey: "clickRegionalConfig",
            iosKey: "reader.tapActions",
            title: "点击区域设置",
            migrationNote: "Android clickRegionalConfig 是配置入口，实际点击动作通过 clickAction* 字段导入导出。"
        ),
        AppSettingsItem(
            id: "reading.showBrightnessView",
            group: .reading,
            androidKey: "showBrightnessView",
            iosKey: "reader.showBrightnessView",
            title: "显示亮度调节"
        ),
        AppSettingsItem(
            id: "reading.clickImgWay",
            group: .reading,
            androidKey: "clickImgWay",
            iosKey: "reader.imageClickMode",
            title: "点击图片方式"
        ),
        AppSettingsItem(
            id: "reading.optimizeRender",
            group: .reading,
            androidKey: "optimizeRender",
            iosKey: "reader.optimizeRender",
            title: "绘制优化"
        ),
        AppSettingsItem(
            id: "reading.noAnimScrollPage",
            group: .reading,
            androidKey: "noAnimScrollPage",
            iosKey: "reader.noAnimScrollPage",
            title: "滚动翻页无动画"
        ),
        AppSettingsItem(
            id: "reading.expandTextMenu",
            group: .reading,
            androidKey: "expandTextMenu",
            iosKey: "reader.expandTextMenu",
            title: "展开选文菜单"
        ),
        AppSettingsItem(
            id: "reading.contentSelectSpeakMod",
            group: .reading,
            androidKey: "contentReadAloudMod",
            iosKey: "reader.contentSelectSpeakMode",
            title: "选文朗读模式"
        ),
        AppSettingsItem(
            id: "reading.customPageKey",
            group: .reading,
            androidKey: "customPageKey",
            iosKey: "reader.customPageKeys",
            title: "自定义翻页按键",
            migrationNote: "Android customPageKey 是配置入口，实际键值通过 prevKeyCodes/nextKeyCodes 导入导出。"
        ),
        AppSettingsItem(
            id: "reading.doubleHorizontalPage",
            group: .reading,
            androidKey: "doubleHorizontalPage",
            iosKey: "reader.doublePageMode",
            title: "平板/横屏双页"
        ),
        AppSettingsItem(
            id: "reading.progressBarBehavior",
            group: .reading,
            androidKey: "progressBarBehavior",
            iosKey: "reader.progressBarBehavior",
            title: "进度条行为"
        ),
        AppSettingsItem(
            id: "reading.useZhLayout",
            group: .reading,
            androidKey: "useZhLayout",
            iosKey: "reader.useZhLayout",
            title: "中文排版"
        ),
        AppSettingsItem(
            id: "reading.chineseConverterType",
            group: .reading,
            androidKey: "chineseConverterType",
            iosKey: "reader.chineseConversionMode",
            title: "中文简繁体转换"
        ),
        AppSettingsItem(
            id: "reading.textFullJustify",
            group: .reading,
            androidKey: "textFullJustify",
            iosKey: "reader.textFullJustify",
            title: "两端对齐"
        ),
        AppSettingsItem(
            id: "reading.textBottomJustify",
            group: .reading,
            androidKey: "textBottomJustify",
            iosKey: "reader.textBottomJustify",
            title: "底部对齐"
        ),
        AppSettingsItem(
            id: "reading.adaptSpecialStyle",
            group: .reading,
            androidKey: "adaptSpecialStyle",
            iosKey: "reader.adaptsSpecialStyle",
            title: "适配特殊样式"
        ),
        AppSettingsItem(
            id: "reading.mouseWheelPage",
            group: .reading,
            androidKey: "mouseWheelPage",
            iosKey: "reader.mouseWheelPageEnabled",
            title: "鼠标滚轮翻页"
        ),
        AppSettingsItem(
            id: "reading.volumeKeyPage",
            group: .reading,
            androidKey: "volumeKeyPage",
            iosKey: "reader.volumeKeyPageEnabled",
            title: "音量键翻页"
        ),
        AppSettingsItem(
            id: "reading.volumeKeyPageOnPlay",
            group: .reading,
            androidKey: "volumeKeyPageOnPlay",
            iosKey: "reader.volumeKeyPageDuringReadAloud",
            title: "朗读时音量键翻页"
        ),
        AppSettingsItem(
            id: "reading.keyPageOnLongPress",
            group: .reading,
            androidKey: "keyPageOnLongPress",
            iosKey: "reader.keyPageOnLongPress",
            title: "长按按键翻页"
        ),
        AppSettingsItem(
            id: "reading.selectText",
            group: .reading,
            androidKey: "selectText",
            iosKey: "reader.textSelectionEnabled",
            title: "允许选择文本"
        ),
        AppSettingsItem(
            id: "reading.disableReturnKey",
            group: .reading,
            androidKey: "disableReturnKey",
            iosKey: "reader.disableReturnKey",
            title: "禁用返回键"
        ),
        AppSettingsItem(id: "bookshelf.sort", group: .bookshelf, androidKey: "bookSort", iosKey: "bookshelf.sort", title: "书架排序方式"),
        AppSettingsItem(
            id: "sourceSwitch.checkAuthor",
            group: .bookshelf,
            androidKey: "changeSourceCheckAuthor",
            iosKey: "sourceSwitch.checkAuthor",
            title: "换源校验作者"
        ),
        AppSettingsItem(
            id: "sourceSwitch.loadInfo",
            group: .bookshelf,
            androidKey: "changeSourceLoadInfo",
            iosKey: "sourceSwitch.loadInfo",
            title: "换源加载详情"
        ),
        AppSettingsItem(
            id: "sourceSwitch.loadToc",
            group: .bookshelf,
            androidKey: "changeSourceLoadToc",
            iosKey: "sourceSwitch.loadToc",
            title: "换源加载目录"
        ),
        AppSettingsItem(
            id: "sourceSwitch.loadWordCount",
            group: .bookshelf,
            androidKey: "changeSourceLoadWordCount",
            iosKey: "sourceSwitch.loadWordCount",
            title: "换源加载章节字数"
        ),
        AppSettingsItem(
            id: "sourceSwitch.autoChangeSource",
            group: .bookshelf,
            androidKey: "autoChangeSource",
            iosKey: "sourceSwitch.autoChangeSource",
            title: "阅读失败自动换源"
        ),
        AppSettingsItem(
            id: "sourceSwitch.batchDelay",
            group: .bookshelf,
            androidKey: "batchChangeSourceDelay",
            iosKey: "sourceSwitch.batchDelaySeconds",
            title: "批量换源间隔"
        ),
        AppSettingsItem(
            id: "sourceSwitch.searchGroup",
            group: .bookshelf,
            androidKey: "searchGroup",
            iosKey: "sourceSwitch.searchGroup",
            title: "换源搜索分组"
        ),
        AppSettingsItem(
            id: "bookshelf.showAddToShelfAlert",
            group: .bookshelf,
            androidKey: "showAddToShelfAlert",
            iosKey: "bookshelf.showAddToShelfAlert",
            title: "退出阅读提示加入书架"
        ),
        AppSettingsItem(id: "search.concurrent", group: .search, androidKey: "searchConcurrent", iosKey: "search.concurrentLimit", title: "搜索并发数"),
        AppSettingsItem(id: "network.timeout", group: .network, androidKey: "timeout", iosKey: "network.timeout", title: "网络超时"),
        AppSettingsItem(id: "cache.chapterLimit", group: .cache, androidKey: "cacheSize", iosKey: "cache.chapterByteLimit", title: "章节缓存上限"),
        AppSettingsItem(id: "tts.speed", group: .tts, androidKey: "ttsSpeechRate", iosKey: "tts.speed", title: "TTS 语速"),
        AppSettingsItem(
            id: "tts.streamReadAloudAudio",
            group: .tts,
            androidKey: "streamReadAloudAudio",
            iosKey: "reader.streamReadAloudAudio",
            title: "边下边播 HTTP TTS"
        ),
        AppSettingsItem(id: "backup.webdav", group: .backup, androidKey: "webDavConfig", iosKey: "backup.webDAV", title: "WebDAV 备份"),
        AppSettingsItem(
            id: "backup.syncBookProgress",
            group: .backup,
            androidKey: "syncBookProgress",
            iosKey: "backup.syncBookProgress",
            title: "同步阅读进度"
        ),
        AppSettingsItem(
            id: "backup.syncBookProgressPlus",
            group: .backup,
            androidKey: "syncBookProgressPlus",
            iosKey: "backup.syncBookProgressPlus",
            title: "同步增强"
        ),
        AppSettingsItem(id: "appearance.theme", group: .appearance, androidKey: "themeMode", iosKey: "appearance.theme", title: "阅读主题"),
        AppSettingsItem(id: "logs.trace", group: .logs, androidKey: "recordLog", iosKey: "logs.traceEnabled", title: "调试追踪日志"),
        AppSettingsItem(id: "privacy.disclaimer", group: .privacy, androidKey: "disclaimerAccepted", iosKey: "privacy.disclaimerAccepted", title: "免责声明确认"),
        AppSettingsItem(
            id: "android.floatWindow",
            group: .reading,
            androidKey: "floatWindow",
            iosKey: "unsupported.floatWindow",
            title: "Android 悬浮窗",
            parityStatus: .androidOnly,
            migrationNote: "Android floatWindow 悬浮窗权限在 iOS 上没有等价能力；保持隐藏并在迁移报告中说明。"
        )
    ]
}

public struct AppSettingsEnvelope: Codable, Equatable, RawJSONRoundTrippable, Sendable {
    public var raw: [String: JSONValue]

    public init(raw: [String: JSONValue]) {
        self.raw = raw
    }

    public init(data: Data) throws {
        self.raw = try RoundTrip.decodeObject(data)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.raw = try container.decode([String: JSONValue].self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(raw)
    }

    public var id: String {
        raw["id"]?.textValue ?? raw["name"]?.textValue ?? "default"
    }

    public var name: String? {
        raw["name"]?.stringValue
    }

    public var groups: [AppSettingsGroup] {
        if let array = raw["groups"]?.arrayValue {
            let decoded = array.compactMap { value in
                value.stringValue.flatMap(AppSettingsGroup.init(rawValue:))
            }
            if !decoded.isEmpty {
                return decoded
            }
        }
        return AppSettingsGroup.allCases
    }

    public var catalog: AppSettingsCatalog {
        guard let value = raw["items"],
              let data = try? RoundTrip.encodeValue(value),
              let items = try? JSONDecoder().decode([AppSettingsItem].self, from: data)
        else {
            return AppSettingsCatalog()
        }
        return AppSettingsCatalog(items: items)
    }

    public func exportedData() throws -> Data {
        try RoundTrip.encodeObject(raw)
    }

    public static func defaultEnvelope(id: String = "default") -> AppSettingsEnvelope {
        let itemsValue = (try? RoundTrip.decodeValue(JSONEncoder.sorted.encode(AppSettingsCatalog.defaultItems))) ?? .array([])
        return AppSettingsEnvelope(raw: [
            "id": .string(id),
            "name": .string("Default Settings"),
            "groups": .array(AppSettingsGroup.allCases.map { .string($0.rawValue) }),
            "items": itemsValue,
            "unknownCompatibilityField": .string("preserve-me")
        ])
    }
}

private extension JSONEncoder {
    static var sorted: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }
}
