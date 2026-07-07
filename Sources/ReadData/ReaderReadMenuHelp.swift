import Foundation

public struct ReaderHelpDocument: Codable, Equatable, Sendable {
    public var title: String
    public var androidAssetName: String
    public var sections: [ReaderHelpSection]

    public init(title: String, androidAssetName: String, sections: [ReaderHelpSection]) {
        self.title = title
        self.androidAssetName = androidAssetName
        self.sections = sections
    }
}

public struct ReaderHelpSection: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var items: [ReaderHelpItem]

    public init(id: String, title: String, items: [ReaderHelpItem]) {
        self.id = id
        self.title = title
        self.items = items
    }
}

public struct ReaderHelpItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var detail: String

    public init(id: String, title: String, detail: String) {
        self.id = id
        self.title = title
        self.detail = detail
    }
}

public enum ReaderReadMenuHelp {
    public static let androidAssetName = "readMenuHelp"

    public static let document = ReaderHelpDocument(
        title: "阅读界面帮助",
        androidAssetName: androidAssetName,
        sections: [
            ReaderHelpSection(
                id: "main-menu",
                title: "主菜单",
                items: [
                    ReaderHelpItem(
                        id: "top-actions",
                        title: "顶部操作",
                        detail: "在线书籍可换源、刷新和离线缓存；本地 TXT 可重建目录规则和切换编码。"
                    ),
                    ReaderHelpItem(
                        id: "bottom-actions",
                        title: "底部操作",
                        detail: "底部提供目录、搜索、朗读、外观、翻页和更多设置，进度条可在本章或全书范围内跳转。"
                    ),
                    ReaderHelpItem(
                        id: "book-menu",
                        title: "书籍菜单",
                        detail: "更多菜单集中放置书签、编辑正文、反转正文、模拟追读、净化替换、图片样式、进度同步和日志。"
                    )
                ]
            ),
            ReaderHelpSection(
                id: "search",
                title: "全文搜索",
                items: [
                    ReaderHelpItem(
                        id: "search-scope",
                        title: "搜索范围",
                        detail: "优先搜索本地文件或已缓存章节；未缓存的在线章节需要先下载或打开后才有内容可搜。"
                    ),
                    ReaderHelpItem(
                        id: "search-performance",
                        title: "速度影响",
                        detail: "书籍体量、净化替换、分段和本地文件编码都会影响搜索速度。"
                    )
                ]
            ),
            ReaderHelpSection(
                id: "read-aloud",
                title: "朗读",
                items: [
                    ReaderHelpItem(
                        id: "tts-scope",
                        title: "朗读范围",
                        detail: "可朗读当前页、从当前页继续朗读本章，或进入朗读面板调整语速和睡眠定时。"
                    ),
                    ReaderHelpItem(
                        id: "tts-engines",
                        title: "朗读引擎",
                        detail: "系统 TTS 和已导入的在线 TTS 配置会按兼容层规则处理。"
                    )
                ]
            ),
            ReaderHelpSection(
                id: "appearance",
                title: "外观与正文",
                items: [
                    ReaderHelpItem(
                        id: "layout",
                        title: "排版",
                        detail: "外观面板可调整字号、行距、段距、缩进、标题显示、文字颜色和背景颜色。"
                    ),
                    ReaderHelpItem(
                        id: "content-cleanup",
                        title: "正文处理",
                        detail: "更多菜单可移除重复章节标题、重新分段、去除 ruby 注音和 H 标题标签。"
                    ),
                    ReaderHelpItem(
                        id: "image-style",
                        title: "图片样式",
                        detail: "图片章节支持默认、宽屏、文字和单图模式；单图模式会把本书翻页动画切到覆盖。"
                    )
                ]
            ),
            ReaderHelpSection(
                id: "settings",
                title: "更多设置",
                items: [
                    ReaderHelpItem(
                        id: "page-animation",
                        title: "翻页动画",
                        detail: "可设置本书翻页动画，也可修改默认翻页动画；本书选择跟随默认时使用全局设置。"
                    ),
                    ReaderHelpItem(
                        id: "screen",
                        title: "屏幕",
                        detail: "阅读菜单侧边可直接调节亮度，更多面板可配置隐藏状态栏、隐藏底部系统栏和保持亮屏。"
                    ),
                    ReaderHelpItem(
                        id: "tap-actions",
                        title: "点击区域",
                        detail: "翻页面板可配置九宫格点击区域，支持翻页、目录、搜索、书签、净化和朗读开关等动作。"
                    )
                ]
            )
        ]
    )
}
