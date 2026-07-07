import Foundation
import ReadSourceEngine

public enum ReadDeviceClass: String, Codable, Equatable, Sendable {
    case phone
    case pad
}

public enum ReadNavigationLayout: String, Codable, Equatable, Sendable {
    case stack
    case sidebar
    case threeColumn
}

public struct ReadAdaptiveLayoutPlan: Codable, Equatable, Sendable {
    public var deviceClass: ReadDeviceClass
    public var navigationLayout: ReadNavigationLayout
    public var readerColumnCount: Int
    public var supportsExternalKeyboard: Bool
    public var maxContentWidth: Double

    public init(
        deviceClass: ReadDeviceClass,
        navigationLayout: ReadNavigationLayout,
        readerColumnCount: Int,
        supportsExternalKeyboard: Bool,
        maxContentWidth: Double
    ) {
        self.deviceClass = deviceClass
        self.navigationLayout = navigationLayout
        self.readerColumnCount = readerColumnCount
        self.supportsExternalKeyboard = supportsExternalKeyboard
        self.maxContentWidth = maxContentWidth
    }
}

public struct ReadAdaptiveLayoutPolicy: Sendable {
    public init() {}

    public func plan(deviceClass: ReadDeviceClass, width: Double) -> ReadAdaptiveLayoutPlan {
        switch (deviceClass, width) {
        case (.pad, 1100...):
            return ReadAdaptiveLayoutPlan(
                deviceClass: deviceClass,
                navigationLayout: .threeColumn,
                readerColumnCount: 2,
                supportsExternalKeyboard: true,
                maxContentWidth: 980
            )
        case (.pad, 700...):
            return ReadAdaptiveLayoutPlan(
                deviceClass: deviceClass,
                navigationLayout: .sidebar,
                readerColumnCount: 1,
                supportsExternalKeyboard: true,
                maxContentWidth: 760
            )
        default:
            return ReadAdaptiveLayoutPlan(
                deviceClass: deviceClass,
                navigationLayout: .stack,
                readerColumnCount: 1,
                supportsExternalKeyboard: deviceClass == .pad,
                maxContentWidth: min(width, 560)
            )
        }
    }
}

public struct ReadKeyboardShortcut: Codable, Equatable, Sendable {
    public var key: String
    public var action: ReaderNavigationAction
    public var title: String

    public init(key: String, action: ReaderNavigationAction, title: String) {
        self.key = key
        self.action = action
        self.title = title
    }
}

public struct ReadAccessibilityDescriptor: Codable, Equatable, Sendable {
    public var id: String
    public var label: String
    public var hint: String

    public init(id: String, label: String, hint: String) {
        self.id = id
        self.label = label
        self.hint = hint
    }
}

public struct ReadAccessibilityCatalog: Codable, Equatable, Sendable {
    public var descriptors: [ReadAccessibilityDescriptor]
    public var keyboardShortcuts: [ReadKeyboardShortcut]

    public init(
        descriptors: [ReadAccessibilityDescriptor] = ReadAccessibilityCatalog.defaultDescriptors,
        keyboardShortcuts: [ReadKeyboardShortcut] = ReadAccessibilityCatalog.defaultKeyboardShortcuts
    ) {
        self.descriptors = descriptors
        self.keyboardShortcuts = keyboardShortcuts
    }

    public func descriptor(id: String) -> ReadAccessibilityDescriptor? {
        descriptors.first { $0.id == id }
    }

    public static let defaultDescriptors: [ReadAccessibilityDescriptor] = [
        ReadAccessibilityDescriptor(id: "reader.previous", label: "上一页", hint: "移动到上一阅读页。"),
        ReadAccessibilityDescriptor(id: "reader.next", label: "下一页", hint: "移动到下一阅读页。"),
        ReadAccessibilityDescriptor(id: "reader.toc", label: "目录", hint: "打开章节列表。"),
        ReadAccessibilityDescriptor(id: "reader.bookmark", label: "书签", hint: "为当前位置切换书签。"),
        ReadAccessibilityDescriptor(id: "reader.tts", label: "朗读", hint: "开始或暂停文本朗读。"),
        ReadAccessibilityDescriptor(id: "reader.menu", label: "阅读控制", hint: "显示阅读设置和操作。")
    ]

    public static let defaultKeyboardShortcuts: [ReadKeyboardShortcut] = [
        ReadKeyboardShortcut(key: "ArrowLeft", action: .previousPage, title: "上一页"),
        ReadKeyboardShortcut(key: "ArrowRight", action: .nextPage, title: "下一页"),
        ReadKeyboardShortcut(key: "Space", action: .nextPage, title: "下一页")
    ]
}

public struct ReadPerformanceBudget: Codable, Equatable, Sendable {
    public var maxChapterCharactersForSinglePass: Int
    public var maxRenderedPagesInMemory: Int
    public var imagePreloadWindow: Int
    public var maxCacheBytes: Int

    public init(
        maxChapterCharactersForSinglePass: Int = 200_000,
        maxRenderedPagesInMemory: Int = 400,
        imagePreloadWindow: Int = 3,
        maxCacheBytes: Int = 150 * 1024 * 1024
    ) {
        self.maxChapterCharactersForSinglePass = maxChapterCharactersForSinglePass
        self.maxRenderedPagesInMemory = maxRenderedPagesInMemory
        self.imagePreloadWindow = imagePreloadWindow
        self.maxCacheBytes = maxCacheBytes
    }
}

public struct ReadPerformanceFinding: Codable, Equatable, Sendable {
    public var id: String
    public var message: String

    public init(id: String, message: String) {
        self.id = id
        self.message = message
    }
}

public struct ReadPerformanceBudgetChecker: Sendable {
    public var budget: ReadPerformanceBudget

    public init(budget: ReadPerformanceBudget = ReadPerformanceBudget()) {
        self.budget = budget
    }

    public func findings(
        chapterCharacters: Int,
        renderedPages: Int,
        cacheBytes: Int
    ) -> [ReadPerformanceFinding] {
        var findings = [ReadPerformanceFinding]()
        if chapterCharacters > budget.maxChapterCharactersForSinglePass {
            findings.append(ReadPerformanceFinding(id: "chapter.characters", message: "渲染前应先拆分章节。"))
        }
        if renderedPages > budget.maxRenderedPagesInMemory {
            findings.append(ReadPerformanceFinding(id: "reader.pages", message: "已渲染页面应分页释放或重新计算。"))
        }
        if cacheBytes > budget.maxCacheBytes {
            findings.append(ReadPerformanceFinding(id: "cache.bytes", message: "继续下载前应先清理缓存。"))
        }
        return findings
    }
}
