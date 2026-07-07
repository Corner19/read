import Foundation

public enum ReaderPresentationMode: String, Codable, Equatable, Sendable {
    case paged
    case verticalScroll
}

public enum ReaderPageTurnStyle: String, Codable, CaseIterable, Equatable, Sendable {
    case simulation
    case cover
    case slide
    case none
}

public enum ReaderProgressBarBehavior: String, Codable, CaseIterable, Equatable, Sendable {
    case page
    case chapter
}

public enum ReaderChapterProgressJumpDecision: Equatable, Sendable {
    case ignore
    case confirm(targetIndex: Int)
    case jump(targetIndex: Int)
}

public struct ReaderPageProgressCommitPolicy: Sendable {
    public init() {}

    public func targetIndex(rawTargetIndex: Int, currentIndex: Int, pageCount: Int) -> Int? {
        guard pageCount > 0 else {
            return nil
        }
        let targetIndex = min(max(rawTargetIndex, 0), pageCount - 1)
        guard targetIndex != currentIndex else {
            return nil
        }
        return targetIndex
    }
}

public struct ReaderChapterProgressJumpPolicy: Sendable {
    public init() {}

    public func decision(
        rawTargetIndex: Int,
        currentIndex: Int?,
        chapterCount: Int,
        canUseChapterProgress: Bool,
        hasConfirmedChapterJump: Bool
    ) -> ReaderChapterProgressJumpDecision {
        guard canUseChapterProgress, chapterCount > 0 else {
            return .ignore
        }
        let targetIndex = min(max(rawTargetIndex, 0), chapterCount - 1)
        guard targetIndex != currentIndex else {
            return .ignore
        }
        return hasConfirmedChapterJump ? .jump(targetIndex: targetIndex) : .confirm(targetIndex: targetIndex)
    }
}

public enum ReaderChapterLinkOpenAction: Equatable, Sendable {
    case inAppWebView
    case externalBrowser
    case inspectOnly
}

public struct ReaderChapterLinkOpenPolicy: Sendable {
    public init() {}

    public func action(readUrlInBrowser: Bool, hasWebURL: Bool) -> ReaderChapterLinkOpenAction {
        guard hasWebURL else {
            return .inspectOnly
        }
        return readUrlInBrowser ? .externalBrowser : .inAppWebView
    }
}

public enum ReaderScreenOrientation: String, Codable, CaseIterable, Equatable, Sendable {
    case unspecified = "0"
    case portrait = "1"
    case landscape = "2"
    case sensor = "3"
    case reversePortrait = "4"
    case reverseLandscape = "5"

    public init(androidValue: String?) {
        guard let normalized = androidValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !normalized.isEmpty,
              let orientation = Self(rawValue: normalized)
        else {
            self = .unspecified
            return
        }
        self = orientation
    }
}

public enum ReaderImageClickMode: String, Codable, CaseIterable, Equatable, Sendable {
    case `default` = "0"
    case preview = "1"
    case compatibleLegacy = "2"
    case disabled = "3"
    case doubleTap = "4"

    public init(androidValue: String?) {
        guard let normalized = androidValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !normalized.isEmpty,
              let mode = Self(rawValue: normalized)
        else {
            self = .default
            return
        }
        self = mode
    }
}

public enum ReaderImageClickAction: Equatable, Sendable {
    case passThrough
    case consumeOnly
    case preview
    case openURL
}

public struct ReaderImageClickPolicy: Sendable {
    public init() {}

    public func singleTapAction(
        mode: ReaderImageClickMode,
        canOpenURL: Bool = true
    ) -> ReaderImageClickAction {
        singleTapAction(
            mode: mode,
            hasClickURL: canOpenURL,
            canOpenLegacyImageURL: canOpenURL
        )
    }

    public func singleTapAction(
        mode: ReaderImageClickMode,
        hasClickURL: Bool,
        canOpenLegacyImageURL: Bool = false
    ) -> ReaderImageClickAction {
        switch mode {
        case .default:
            return hasClickURL ? .openURL : .passThrough
        case .disabled:
            return .passThrough
        case .preview:
            return .preview
        case .compatibleLegacy:
            return hasClickURL || canOpenLegacyImageURL ? .openURL : .passThrough
        case .doubleTap:
            return .consumeOnly
        }
    }

    public func doubleTapAction(
        mode: ReaderImageClickMode,
        hasClickURL: Bool = true
    ) -> ReaderImageClickAction {
        mode == .doubleTap && hasClickURL ? .openURL : .passThrough
    }
}

public enum ReaderDoublePageMode: String, Codable, CaseIterable, Equatable, Sendable {
    case single = "0"
    case double = "1"
    case landscape = "2"
    case tabletOrLandscape = "3"

    public init(androidValue: String?) {
        guard let normalized = androidValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !normalized.isEmpty,
              let mode = Self(rawValue: normalized)
        else {
            self = .single
            return
        }
        self = mode
    }
}

public struct ReaderDoublePageLayoutPolicy: Sendable {
    public init() {}

    public func isDoublePage(
        settings: ReaderInteractionSettings,
        viewportWidth: Double,
        viewportHeight: Double,
        isTablet: Bool = false
    ) -> Bool {
        guard settings.mode != .verticalScroll else {
            return false
        }
        switch settings.doublePageMode {
        case .single:
            return false
        case .double:
            return true
        case .landscape:
            return viewportWidth > viewportHeight
        case .tabletOrLandscape:
            return viewportWidth > viewportHeight || isTablet
        }
    }
}

public struct ReaderSafeAreaInsets: Codable, Equatable, Sendable {
    public var top: Double
    public var leading: Double
    public var bottom: Double
    public var trailing: Double

    public init(top: Double = 0, leading: Double = 0, bottom: Double = 0, trailing: Double = 0) {
        self.top = max(top, 0)
        self.leading = max(leading, 0)
        self.bottom = max(bottom, 0)
        self.trailing = max(trailing, 0)
    }

    public static let zero = ReaderSafeAreaInsets()
}

public struct ReaderDisplayCutoutPaddingPolicy: Sendable {
    public init() {}

    public func additionalInsets(
        safeAreaInsets: ReaderSafeAreaInsets,
        settings: ReaderInteractionSettings
    ) -> ReaderSafeAreaInsets {
        guard settings.readBodyToDisplayCutout else {
            return safeAreaInsets
        }
        guard settings.paddingDisplayCutouts else {
            return .zero
        }
        return ReaderSafeAreaInsets(
            top: settings.hideStatusBar ? safeAreaInsets.top : 0,
            leading: safeAreaInsets.leading,
            bottom: safeAreaInsets.bottom,
            trailing: safeAreaInsets.trailing
        )
    }
}

public struct ReaderBarStyle: Codable, Equatable, Sendable {
    public var followsPage: Bool
    public var textColorHex: String?
    public var backgroundColorHex: String?

    public init(followsPage: Bool, textColorHex: String? = nil, backgroundColorHex: String? = nil) {
        self.followsPage = followsPage
        self.textColorHex = textColorHex
        self.backgroundColorHex = backgroundColorHex
    }
}

public struct ReaderBarStylePolicy: Sendable {
    public init() {}

    public func style(
        displaySettings: ReaderDisplaySettings,
        interactionSettings: ReaderInteractionSettings
    ) -> ReaderBarStyle {
        guard interactionSettings.readBarStyleFollowPage,
              displaySettings.backgroundType == .color
        else {
            return ReaderBarStyle(followsPage: false)
        }
        let resolvedBackground = ReaderPageBackgroundResolver.resolve(settings: displaySettings)
        return ReaderBarStyle(
            followsPage: true,
            textColorHex: displaySettings.textColorHex,
            backgroundColorHex: resolvedBackground.baseColorHex
        )
    }
}

public struct ReaderTouchThresholdPolicy: Sendable {
    public static let defaultDragSlop: Double = 18
    public static let defaultSwipeSlop: Double = 24

    public init() {}

    public func dragSlop(settings: ReaderInteractionSettings) -> Double {
        effectiveSlop(settings: settings, defaultValue: Self.defaultDragSlop)
    }

    public func swipeSlop(settings: ReaderInteractionSettings) -> Double {
        effectiveSlop(settings: settings, defaultValue: Self.defaultSwipeSlop)
    }

    public func clickEdgeInset(settings: ReaderInteractionSettings) -> Double {
        Double(min(max(settings.pageTouchClick, 0), 399))
    }

    private func effectiveSlop(settings: ReaderInteractionSettings, defaultValue: Double) -> Double {
        let configured = settings.pageTouchSlop
        guard configured > 0 else {
            return defaultValue
        }
        return Double(min(configured, 9_999))
    }
}

public struct ReaderScrollPageAnimationPolicy: Sendable {
    public init() {}

    public func shouldAnimate(action: ReaderNavigationAction, settings: ReaderInteractionSettings) -> Bool {
        guard action == .previousPage || action == .nextPage else {
            return true
        }
        return !(settings.mode == .verticalScroll && settings.noAnimScrollPage)
    }
}

public enum ReaderAutoPageVisualStyle: String, Codable, Equatable, Sendable {
    case none
    case nextPageReveal
    case progressOverlay
}

public enum ReaderSimulationPageCurlEdge: String, Codable, Equatable, Sendable {
    case leading
    case trailing
}

public struct ReaderSimulationPageCurlPolicy: Sendable {
    public init() {}

    public func curlEdge(for action: ReaderNavigationAction) -> ReaderSimulationPageCurlEdge {
        switch action {
        case .previousPage:
            return .leading
        case .nextPage:
            return .trailing
        case .toggleControls, .none:
            return .trailing
        }
    }
}

public enum ReaderLifecyclePhase: String, Codable, Equatable, Sendable {
    case active
    case inactive
    case background
}

public struct ReaderLifecyclePolicy: Sendable {
    public init() {}

    public func shouldStopAutoPage(
        phase: ReaderLifecyclePhase,
        isAutoPageEnabled: Bool
    ) -> Bool {
        isAutoPageEnabled && phase != .active
    }
}

public struct ReaderScreenIdleDecision: Equatable, Sendable {
    public var disablesIdleTimer: Bool
    public var deadline: Date?

    public init(disablesIdleTimer: Bool, deadline: Date? = nil) {
        self.disablesIdleTimer = disablesIdleTimer
        self.deadline = deadline
    }
}

public struct ReaderScreenIdlePolicy: Sendable {
    public init() {}

    public func decision(
        isAutoPageEnabled: Bool,
        readAloudWakeLock: Bool,
        isReadAloudPlaying: Bool,
        keepLightSeconds: Int,
        now: Date
    ) -> ReaderScreenIdleDecision {
        if isAutoPageEnabled || (readAloudWakeLock && isReadAloudPlaying) {
            return ReaderScreenIdleDecision(disablesIdleTimer: true)
        }
        if keepLightSeconds < 0 {
            return ReaderScreenIdleDecision(disablesIdleTimer: true)
        }
        if keepLightSeconds > 0 {
            return ReaderScreenIdleDecision(
                disablesIdleTimer: true,
                deadline: now.addingTimeInterval(TimeInterval(keepLightSeconds))
            )
        }
        return ReaderScreenIdleDecision(disablesIdleTimer: false)
    }
}

public struct ReaderAutoPageVisualPolicy: Sendable {
    public init() {}

    public func style(
        mode: ReaderPresentationMode,
        isDoublePage: Bool = false,
        usesEInkTheme: Bool = false,
        isAutoPageEnabled: Bool,
        controlsVisible: Bool,
        hasActivePanel: Bool,
        progress: Double
    ) -> ReaderAutoPageVisualStyle {
        guard isAutoPageEnabled,
              !usesEInkTheme,
              !controlsVisible,
              !hasActivePanel,
              progress > 0 else {
            return .none
        }
        if mode == .verticalScroll {
            return .progressOverlay
        }
        return isDoublePage ? .progressOverlay : .nextPageReveal
    }
}

public struct ReaderAutoPageTickDecision: Equatable, Sendable {
    public var progress: Double
    public var scrollOffset: Double
    public var shouldAdvancePage: Bool
    public var isPaused: Bool
    public var isActive: Bool

    public init(
        progress: Double,
        scrollOffset: Double,
        shouldAdvancePage: Bool,
        isPaused: Bool,
        isActive: Bool
    ) {
        self.progress = min(max(progress, 0), 1)
        self.scrollOffset = max(scrollOffset, 0)
        self.shouldAdvancePage = shouldAdvancePage
        self.isPaused = isPaused
        self.isActive = isActive
    }

    public static let inactive = ReaderAutoPageTickDecision(
        progress: 0,
        scrollOffset: 0,
        shouldAdvancePage: false,
        isPaused: false,
        isActive: false
    )

    public static let paused = ReaderAutoPageTickDecision(
        progress: 0,
        scrollOffset: 0,
        shouldAdvancePage: false,
        isPaused: true,
        isActive: true
    )
}

public struct ReaderAutoPageTickPolicy: Sendable {
    public init() {}

    public func decision(
        mode: ReaderPresentationMode,
        isAutoPageEnabled: Bool,
        controlsVisible: Bool,
        hasActivePanel: Bool,
        isUserInteracting: Bool = false,
        elapsedSinceSchedule: Double,
        elapsedSinceLastTick: Double,
        interval: Double,
        viewportHeight: Double,
        currentProgress: Double = 0
    ) -> ReaderAutoPageTickDecision {
        guard isAutoPageEnabled else {
            return .inactive
        }
        guard !controlsVisible, !hasActivePanel, !isUserInteracting else {
            return ReaderAutoPageTickDecision(
                progress: currentProgress,
                scrollOffset: 0,
                shouldAdvancePage: false,
                isPaused: true,
                isActive: true
            )
        }

        let safeInterval = max(interval, 1)
        let progress = min(max(elapsedSinceSchedule / safeInterval, 0), 1)
        let shouldAdvancePage = progress >= 1
        switch mode {
        case .paged:
            return ReaderAutoPageTickDecision(
                progress: progress,
                scrollOffset: 0,
                shouldAdvancePage: shouldAdvancePage,
                isPaused: false,
                isActive: true
            )
        case .verticalScroll:
            return ReaderAutoPageTickDecision(
                progress: progress,
                scrollOffset: max(viewportHeight, 0) * max(elapsedSinceLastTick, 0) / safeInterval,
                shouldAdvancePage: shouldAdvancePage,
                isPaused: false,
                isActive: true
            )
        }
    }
}

public struct ReaderAutoPagePauseSchedulePolicy: Sendable {
    public init() {}

    public func nextDateAfterPauseTick(
        currentNextDate: Date,
        elapsedSinceLastTick: Double
    ) -> Date {
        currentNextDate.addingTimeInterval(max(elapsedSinceLastTick, 0))
    }
}

public struct ReaderAutoPageIntervalUpdatePolicy: Sendable {
    public init() {}

    public func clampedInterval(_ value: Double) -> Double {
        min(max(value, 1), 30)
    }

    public func nextDateAfterIntervalChange(
        progress: Double,
        newInterval: Double,
        now: Date
    ) -> Date {
        let clampedProgress = min(max(progress, 0), 1)
        return now.addingTimeInterval((1 - clampedProgress) * clampedInterval(newInterval))
    }
}

public struct ReaderTextSelectionAvailabilityPolicy: Sendable {
    public init() {}

    public func isSelectionEnabled(userEnabled: Bool, isAutoPageEnabled: Bool) -> Bool {
        userEnabled && !isAutoPageEnabled
    }
}

public struct ReaderTextSelectionDismissalPolicy: Sendable {
    public init() {}

    public func shouldConsumePageTap(
        startedWithSelection: Bool,
        deltaX: Double,
        deltaY: Double,
        swipeSlop: Double
    ) -> Bool {
        startedWithSelection && abs(deltaX) < swipeSlop && abs(deltaY) < swipeSlop
    }
}

public struct ReaderTextSelectionMenuPolicy: Sendable {
    public init() {}

    public func showsAllActions(settings: ReaderInteractionSettings, transientExpanded: Bool = false) -> Bool {
        settings.expandTextMenu || transientExpanded
    }

    public func showsMoreToggle(settings: ReaderInteractionSettings, transientExpanded: Bool = false) -> Bool {
        !showsAllActions(settings: settings, transientExpanded: transientExpanded)
    }

    public func clearsSelectionAfterAction() -> Bool {
        true
    }
}

public enum ReaderContentSelectSpeakMode: Int, Codable, CaseIterable, Equatable, Sendable {
    case selection = 0
    case fromSelection = 1

    public init(androidValue: Int?) {
        self = androidValue.flatMap(Self.init(rawValue:)) ?? .selection
    }

    public var toggled: ReaderContentSelectSpeakMode {
        switch self {
        case .selection:
            return .fromSelection
        case .fromSelection:
            return .selection
        }
    }
}

public enum ReaderTapAction: Int, Codable, CaseIterable, Equatable, Sendable {
    case none = -1
    case menu = 0
    case nextPage = 1
    case previousPage = 2
    case nextChapter = 3
    case previousChapter = 4
    case readAloudPreviousParagraph = 5
    case readAloudNextParagraph = 6
    case addBookmark = 7
    case editContent = 8
    case toggleReplace = 9
    case chapterList = 10
    case search = 11
    case syncProgress = 12
    case toggleReadAloud = 13

    public var navigationAction: ReaderNavigationAction {
        switch self {
        case .nextPage:
            return .nextPage
        case .previousPage:
            return .previousPage
        case .menu:
            return .toggleControls
        case .none,
             .nextChapter,
             .previousChapter,
             .readAloudPreviousParagraph,
             .readAloudNextParagraph,
             .addBookmark,
             .editContent,
             .toggleReplace,
             .chapterList,
             .search,
             .syncProgress,
             .toggleReadAloud:
            return .none
        }
    }
}

public enum ReaderTapZone: String, Codable, CaseIterable, Equatable, Sendable {
    case topLeft
    case topCenter
    case topRight
    case middleLeft
    case middleCenter
    case middleRight
    case bottomLeft
    case bottomCenter
    case bottomRight
}

public struct ReaderTapActionMap: Codable, Equatable, Sendable {
    public var topLeft: ReaderTapAction
    public var topCenter: ReaderTapAction
    public var topRight: ReaderTapAction
    public var middleLeft: ReaderTapAction
    public var middleCenter: ReaderTapAction
    public var middleRight: ReaderTapAction
    public var bottomLeft: ReaderTapAction
    public var bottomCenter: ReaderTapAction
    public var bottomRight: ReaderTapAction

    public init(
        topLeft: ReaderTapAction = .previousPage,
        topCenter: ReaderTapAction = .previousPage,
        topRight: ReaderTapAction = .nextPage,
        middleLeft: ReaderTapAction = .previousPage,
        middleCenter: ReaderTapAction = .menu,
        middleRight: ReaderTapAction = .nextPage,
        bottomLeft: ReaderTapAction = .previousPage,
        bottomCenter: ReaderTapAction = .nextPage,
        bottomRight: ReaderTapAction = .nextPage
    ) {
        self.topLeft = topLeft
        self.topCenter = topCenter
        self.topRight = topRight
        self.middleLeft = middleLeft
        self.middleCenter = middleCenter
        self.middleRight = middleRight
        self.bottomLeft = bottomLeft
        self.bottomCenter = bottomCenter
        self.bottomRight = bottomRight
    }

    public static let androidDefault = ReaderTapActionMap()

    private enum CodingKeys: String, CodingKey {
        case topLeft
        case topCenter
        case topRight
        case middleLeft
        case middleCenter
        case middleRight
        case bottomLeft
        case bottomCenter
        case bottomRight
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            topLeft: try container.decodeIfPresent(ReaderTapAction.self, forKey: .topLeft) ?? .previousPage,
            topCenter: try container.decodeIfPresent(ReaderTapAction.self, forKey: .topCenter) ?? .previousPage,
            topRight: try container.decodeIfPresent(ReaderTapAction.self, forKey: .topRight) ?? .nextPage,
            middleLeft: try container.decodeIfPresent(ReaderTapAction.self, forKey: .middleLeft) ?? .previousPage,
            middleCenter: try container.decodeIfPresent(ReaderTapAction.self, forKey: .middleCenter) ?? .menu,
            middleRight: try container.decodeIfPresent(ReaderTapAction.self, forKey: .middleRight) ?? .nextPage,
            bottomLeft: try container.decodeIfPresent(ReaderTapAction.self, forKey: .bottomLeft) ?? .previousPage,
            bottomCenter: try container.decodeIfPresent(ReaderTapAction.self, forKey: .bottomCenter) ?? .nextPage,
            bottomRight: try container.decodeIfPresent(ReaderTapAction.self, forKey: .bottomRight) ?? .nextPage
        )
    }

    public subscript(zone: ReaderTapZone) -> ReaderTapAction {
        get {
            switch zone {
            case .topLeft: return topLeft
            case .topCenter: return topCenter
            case .topRight: return topRight
            case .middleLeft: return middleLeft
            case .middleCenter: return middleCenter
            case .middleRight: return middleRight
            case .bottomLeft: return bottomLeft
            case .bottomCenter: return bottomCenter
            case .bottomRight: return bottomRight
            }
        }
        set {
            switch zone {
            case .topLeft: topLeft = newValue
            case .topCenter: topCenter = newValue
            case .topRight: topRight = newValue
            case .middleLeft: middleLeft = newValue
            case .middleCenter: middleCenter = newValue
            case .middleRight: middleRight = newValue
            case .bottomLeft: bottomLeft = newValue
            case .bottomCenter: bottomCenter = newValue
            case .bottomRight: bottomRight = newValue
            }
        }
    }
}

public struct ReaderInteractionSettings: Codable, Equatable, Sendable {
    public var mode: ReaderPresentationMode
    public var turnStyle: ReaderPageTurnStyle
    public var eInkMode: ReaderPresentationMode?
    public var eInkTurnStyle: ReaderPageTurnStyle?
    public var autoPageEnabled: Bool
    public var autoPageInterval: Double
    public var readAloudRate: Double
    public var readAloudSleepTimerMinutes: Int
    public var readAloudByPage: Bool
    public var streamReadAloudAudio: Bool
    public var readAloudFollowsSystemRate: Bool
    public var readAloudByMediaButton: Bool
    public var mediaButtonPerNext: Bool
    public var readAloudWakeLock: Bool
    public var ignoreAudioFocus: Bool
    public var pauseReadAloudWhilePhoneCalls: Bool
    public var contentSelectSpeakMode: ReaderContentSelectSpeakMode
    public var textSelectionEnabled: Bool
    public var expandTextMenu: Bool
    public var mouseWheelPageEnabled: Bool
    public var volumeKeyPageEnabled: Bool
    public var volumeKeyPageDuringReadAloud: Bool
    public var keyPageOnLongPress: Bool
    public var customPreviousPageKeys: String
    public var customNextPageKeys: String
    public var disableReturnKey: Bool
    public var tapActions: ReaderTapActionMap
    public var tipSettings: ReaderTipSettings
    public var progressBarBehavior: ReaderProgressBarBehavior
    public var brightnessFollowsSystem: Bool
    public var readBrightness: Double
    public var screenOrientation: ReaderScreenOrientation
    public var hideStatusBar: Bool
    public var hideNavigationBar: Bool
    public var keepLightSeconds: Int
    public var readBodyToDisplayCutout: Bool
    public var paddingDisplayCutouts: Bool
    public var readBarStyleFollowPage: Bool
    public var showReadTitleAddition: Bool
    public var readUrlInBrowser: Bool
    public var pageTouchSlop: Int
    public var pageTouchClick: Int
    public var showBrightnessView: Bool
    public var brightnessViewOnTrailing: Bool
    public var imageClickMode: ReaderImageClickMode
    public var doublePageMode: ReaderDoublePageMode
    public var noAnimScrollPage: Bool
    public var optimizeRender: Bool

    public init(
        mode: ReaderPresentationMode = .paged,
        turnStyle: ReaderPageTurnStyle = .simulation,
        eInkMode: ReaderPresentationMode? = nil,
        eInkTurnStyle: ReaderPageTurnStyle? = nil,
        autoPageEnabled: Bool = false,
        autoPageInterval: Double = 8,
        readAloudRate: Double = 1,
        readAloudSleepTimerMinutes: Int = 0,
        readAloudByPage: Bool = false,
        streamReadAloudAudio: Bool = false,
        readAloudFollowsSystemRate: Bool = true,
        readAloudByMediaButton: Bool = false,
        mediaButtonPerNext: Bool = false,
        readAloudWakeLock: Bool = false,
        ignoreAudioFocus: Bool = false,
        pauseReadAloudWhilePhoneCalls: Bool = false,
        contentSelectSpeakMode: ReaderContentSelectSpeakMode = .selection,
        textSelectionEnabled: Bool = true,
        expandTextMenu: Bool = false,
        mouseWheelPageEnabled: Bool = true,
        volumeKeyPageEnabled: Bool = true,
        volumeKeyPageDuringReadAloud: Bool = true,
        keyPageOnLongPress: Bool = false,
        customPreviousPageKeys: String = "",
        customNextPageKeys: String = "",
        disableReturnKey: Bool = false,
        tapActions: ReaderTapActionMap = .androidDefault,
        tipSettings: ReaderTipSettings = .androidDefault,
        progressBarBehavior: ReaderProgressBarBehavior = .page,
        brightnessFollowsSystem: Bool = true,
        readBrightness: Double = 1,
        screenOrientation: ReaderScreenOrientation = .unspecified,
        hideStatusBar: Bool = false,
        hideNavigationBar: Bool = false,
        keepLightSeconds: Int = 0,
        readBodyToDisplayCutout: Bool = true,
        paddingDisplayCutouts: Bool = false,
        readBarStyleFollowPage: Bool = false,
        showReadTitleAddition: Bool = true,
        readUrlInBrowser: Bool = false,
        pageTouchSlop: Int = 0,
        pageTouchClick: Int = 0,
        showBrightnessView: Bool = true,
        brightnessViewOnTrailing: Bool = false,
        imageClickMode: ReaderImageClickMode = .default,
        doublePageMode: ReaderDoublePageMode = .single,
        noAnimScrollPage: Bool = false,
        optimizeRender: Bool = false
    ) {
        self.mode = mode
        self.turnStyle = turnStyle
        self.eInkMode = eInkMode
        self.eInkTurnStyle = eInkTurnStyle
        self.autoPageEnabled = autoPageEnabled
        self.autoPageInterval = min(max(autoPageInterval, 1), 30)
        self.readAloudRate = min(max(readAloudRate, 0.5), 2)
        self.readAloudSleepTimerMinutes = min(max(readAloudSleepTimerMinutes, 0), 180)
        self.readAloudByPage = readAloudByPage
        self.streamReadAloudAudio = streamReadAloudAudio
        self.readAloudFollowsSystemRate = readAloudFollowsSystemRate
        self.readAloudByMediaButton = readAloudByMediaButton
        self.mediaButtonPerNext = mediaButtonPerNext
        self.readAloudWakeLock = readAloudWakeLock
        self.ignoreAudioFocus = ignoreAudioFocus
        self.pauseReadAloudWhilePhoneCalls = pauseReadAloudWhilePhoneCalls
        self.contentSelectSpeakMode = contentSelectSpeakMode
        self.textSelectionEnabled = textSelectionEnabled
        self.expandTextMenu = expandTextMenu
        self.mouseWheelPageEnabled = mouseWheelPageEnabled
        self.volumeKeyPageEnabled = volumeKeyPageEnabled
        self.volumeKeyPageDuringReadAloud = volumeKeyPageDuringReadAloud
        self.keyPageOnLongPress = keyPageOnLongPress
        self.customPreviousPageKeys = Self.normalizedKeyList(customPreviousPageKeys)
        self.customNextPageKeys = Self.normalizedKeyList(customNextPageKeys)
        self.disableReturnKey = disableReturnKey
        self.tapActions = tapActions
        self.tipSettings = tipSettings
        self.progressBarBehavior = progressBarBehavior
        self.brightnessFollowsSystem = brightnessFollowsSystem
        self.readBrightness = min(max(readBrightness, 0.004), 1)
        self.screenOrientation = screenOrientation
        self.hideStatusBar = hideStatusBar
        self.hideNavigationBar = hideNavigationBar
        self.keepLightSeconds = keepLightSeconds < 0 ? -1 : keepLightSeconds
        self.readBodyToDisplayCutout = readBodyToDisplayCutout
        self.paddingDisplayCutouts = paddingDisplayCutouts
        self.readBarStyleFollowPage = readBarStyleFollowPage
        self.showReadTitleAddition = showReadTitleAddition
        self.readUrlInBrowser = readUrlInBrowser
        self.pageTouchSlop = min(max(pageTouchSlop, 0), 9_999)
        self.pageTouchClick = min(max(pageTouchClick, 0), 399)
        self.showBrightnessView = showBrightnessView
        self.brightnessViewOnTrailing = brightnessViewOnTrailing
        self.imageClickMode = imageClickMode
        self.doublePageMode = doublePageMode
        self.noAnimScrollPage = noAnimScrollPage
        self.optimizeRender = optimizeRender
    }

    public static var `default`: ReaderInteractionSettings {
        ReaderInteractionSettings()
    }

    public var hasEInkPageTurnSettings: Bool {
        eInkMode != nil || eInkTurnStyle != nil
    }

    public func effectivePageTurnSettings(usesEInkTheme: Bool) -> ReaderInteractionSettings {
        guard usesEInkTheme, hasEInkPageTurnSettings else {
            return self
        }
        var next = self
        next.mode = eInkMode ?? mode
        next.turnStyle = eInkTurnStyle ?? turnStyle
        return next
    }

    private enum CodingKeys: String, CodingKey {
        case mode
        case turnStyle
        case eInkMode
        case eInkTurnStyle
        case autoPageEnabled
        case autoPageInterval
        case readAloudRate
        case readAloudSleepTimerMinutes
        case readAloudByPage
        case streamReadAloudAudio
        case readAloudFollowsSystemRate
        case readAloudByMediaButton
        case mediaButtonPerNext
        case readAloudWakeLock
        case ignoreAudioFocus
        case pauseReadAloudWhilePhoneCalls
        case contentSelectSpeakMode
        case textSelectionEnabled
        case expandTextMenu
        case mouseWheelPageEnabled
        case volumeKeyPageEnabled
        case volumeKeyPageDuringReadAloud
        case keyPageOnLongPress
        case customPreviousPageKeys
        case customNextPageKeys
        case disableReturnKey
        case tapActions
        case tipSettings
        case progressBarBehavior
        case brightnessFollowsSystem
        case readBrightness
        case screenOrientation
        case hideStatusBar
        case hideNavigationBar
        case keepLightSeconds
        case readBodyToDisplayCutout
        case paddingDisplayCutouts
        case readBarStyleFollowPage
        case showReadTitleAddition
        case readUrlInBrowser
        case pageTouchSlop
        case pageTouchClick
        case showBrightnessView
        case brightnessViewOnTrailing
        case imageClickMode
        case doublePageMode
        case noAnimScrollPage
        case optimizeRender
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            mode: try container.decodeIfPresent(ReaderPresentationMode.self, forKey: .mode) ?? .paged,
            turnStyle: try container.decodeIfPresent(ReaderPageTurnStyle.self, forKey: .turnStyle) ?? .simulation,
            eInkMode: try container.decodeIfPresent(ReaderPresentationMode.self, forKey: .eInkMode),
            eInkTurnStyle: try container.decodeIfPresent(ReaderPageTurnStyle.self, forKey: .eInkTurnStyle),
            autoPageEnabled: try container.decodeIfPresent(Bool.self, forKey: .autoPageEnabled) ?? false,
            autoPageInterval: try container.decodeIfPresent(Double.self, forKey: .autoPageInterval) ?? 8,
            readAloudRate: try container.decodeIfPresent(Double.self, forKey: .readAloudRate) ?? 1,
            readAloudSleepTimerMinutes: try container.decodeIfPresent(Int.self, forKey: .readAloudSleepTimerMinutes) ?? 0,
            readAloudByPage: try container.decodeIfPresent(Bool.self, forKey: .readAloudByPage) ?? false,
            streamReadAloudAudio: try container.decodeIfPresent(Bool.self, forKey: .streamReadAloudAudio) ?? false,
            readAloudFollowsSystemRate: try container.decodeIfPresent(Bool.self, forKey: .readAloudFollowsSystemRate) ?? true,
            readAloudByMediaButton: try container.decodeIfPresent(Bool.self, forKey: .readAloudByMediaButton) ?? false,
            mediaButtonPerNext: try container.decodeIfPresent(Bool.self, forKey: .mediaButtonPerNext) ?? false,
            readAloudWakeLock: try container.decodeIfPresent(Bool.self, forKey: .readAloudWakeLock) ?? false,
            ignoreAudioFocus: try container.decodeIfPresent(Bool.self, forKey: .ignoreAudioFocus) ?? false,
            pauseReadAloudWhilePhoneCalls: try container.decodeIfPresent(
                Bool.self,
                forKey: .pauseReadAloudWhilePhoneCalls
            ) ?? false,
            contentSelectSpeakMode: try container.decodeIfPresent(
                ReaderContentSelectSpeakMode.self,
                forKey: .contentSelectSpeakMode
            ) ?? .selection,
            textSelectionEnabled: try container.decodeIfPresent(Bool.self, forKey: .textSelectionEnabled) ?? true,
            expandTextMenu: try container.decodeIfPresent(Bool.self, forKey: .expandTextMenu) ?? false,
            mouseWheelPageEnabled: try container.decodeIfPresent(Bool.self, forKey: .mouseWheelPageEnabled) ?? true,
            volumeKeyPageEnabled: try container.decodeIfPresent(Bool.self, forKey: .volumeKeyPageEnabled) ?? true,
            volumeKeyPageDuringReadAloud: try container.decodeIfPresent(Bool.self, forKey: .volumeKeyPageDuringReadAloud) ?? true,
            keyPageOnLongPress: try container.decodeIfPresent(Bool.self, forKey: .keyPageOnLongPress) ?? false,
            customPreviousPageKeys: try container.decodeIfPresent(String.self, forKey: .customPreviousPageKeys) ?? "",
            customNextPageKeys: try container.decodeIfPresent(String.self, forKey: .customNextPageKeys) ?? "",
            disableReturnKey: try container.decodeIfPresent(Bool.self, forKey: .disableReturnKey) ?? false,
            tapActions: try container.decodeIfPresent(ReaderTapActionMap.self, forKey: .tapActions) ?? .androidDefault,
            tipSettings: try container.decodeIfPresent(ReaderTipSettings.self, forKey: .tipSettings) ?? .androidDefault,
            progressBarBehavior: try container.decodeIfPresent(ReaderProgressBarBehavior.self, forKey: .progressBarBehavior) ?? .page,
            brightnessFollowsSystem: try container.decodeIfPresent(Bool.self, forKey: .brightnessFollowsSystem) ?? true,
            readBrightness: try container.decodeIfPresent(Double.self, forKey: .readBrightness) ?? 1,
            screenOrientation: try container.decodeIfPresent(ReaderScreenOrientation.self, forKey: .screenOrientation) ?? .unspecified,
            hideStatusBar: try container.decodeIfPresent(Bool.self, forKey: .hideStatusBar) ?? false,
            hideNavigationBar: try container.decodeIfPresent(Bool.self, forKey: .hideNavigationBar) ?? false,
            keepLightSeconds: try container.decodeIfPresent(Int.self, forKey: .keepLightSeconds) ?? 0,
            readBodyToDisplayCutout: try container.decodeIfPresent(Bool.self, forKey: .readBodyToDisplayCutout) ?? true,
            paddingDisplayCutouts: try container.decodeIfPresent(Bool.self, forKey: .paddingDisplayCutouts) ?? false,
            readBarStyleFollowPage: try container.decodeIfPresent(Bool.self, forKey: .readBarStyleFollowPage) ?? false,
            showReadTitleAddition: try container.decodeIfPresent(Bool.self, forKey: .showReadTitleAddition) ?? true,
            readUrlInBrowser: try container.decodeIfPresent(Bool.self, forKey: .readUrlInBrowser) ?? false,
            pageTouchSlop: try container.decodeIfPresent(Int.self, forKey: .pageTouchSlop) ?? 0,
            pageTouchClick: try container.decodeIfPresent(Int.self, forKey: .pageTouchClick) ?? 0,
            showBrightnessView: try container.decodeIfPresent(Bool.self, forKey: .showBrightnessView) ?? true,
            brightnessViewOnTrailing: try container.decodeIfPresent(Bool.self, forKey: .brightnessViewOnTrailing) ?? false,
            imageClickMode: try container.decodeIfPresent(ReaderImageClickMode.self, forKey: .imageClickMode) ?? .default,
            doublePageMode: try container.decodeIfPresent(ReaderDoublePageMode.self, forKey: .doublePageMode) ?? .single,
            noAnimScrollPage: try container.decodeIfPresent(Bool.self, forKey: .noAnimScrollPage) ?? false,
            optimizeRender: try container.decodeIfPresent(Bool.self, forKey: .optimizeRender) ?? false
        )
    }

    private static func normalizedKeyList(_ value: String) -> String {
        value
            .split { character in
                character == "," || character == ";" || character == "\n" || character == "\t"
            }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: ",")
    }
}

public enum ReaderNavigationAction: String, Codable, Equatable, Sendable {
    case previousPage
    case nextPage
    case toggleControls
    case none
}

public enum ReaderVolumeKeyDirection: String, Codable, Equatable, Sendable {
    case up
    case down
}

public enum ReaderHardwareInputKind: String, Codable, Equatable, Sendable {
    case key
    case mouseWheel
}

public struct ReaderHardwareSelectionCancellationPolicy: Sendable {
    public init() {}

    public func allowsAction(
        _ action: ReaderNavigationAction,
        hasActivePanel: Bool,
        activePanelIsTextSelection: Bool
    ) -> Bool {
        guard hasActivePanel else {
            return true
        }
        return activePanelIsTextSelection && isPageAction(action)
    }

    public func shouldClearSelectionBeforeAction(_ action: ReaderNavigationAction) -> Bool {
        isPageAction(action)
    }

    public func isPageAction(_ action: ReaderNavigationAction) -> Bool {
        action == .previousPage || action == .nextPage
    }
}

public struct ReaderMouseWheelPagePolicy: Sendable {
    public init() {}

    public func shouldTurnPage(mode: ReaderPresentationMode) -> Bool {
        mode == .paged
    }
}

public struct ReaderHardwareCloseKeyPolicy: Sendable {
    public init() {}

    public func shouldUseReaderCloseAction(key: String, action: ReaderNavigationAction) -> Bool {
        action == .toggleControls && isCloseKey(key)
    }

    public func isCloseKey(_ key: String) -> Bool {
        let normalized = key
            .lowercased()
            .filter { $0.isLetter || $0.isNumber }
        return normalized == "escape" || normalized == "esc" || normalized == "back"
    }
}

public struct ReaderHardwareInputDebouncePolicy: Sendable {
    public static let keyPageDebounceInterval: TimeInterval = 0.6
    public static let mouseWheelDebounceInterval: TimeInterval = 0.2

    public init() {}

    public func accepts(
        action: ReaderNavigationAction,
        kind: ReaderHardwareInputKind,
        settings: ReaderInteractionSettings,
        lastAcceptedAt: Date?,
        now: Date
    ) -> Bool {
        guard action == .previousPage || action == .nextPage else {
            return true
        }
        if kind == .key, settings.keyPageOnLongPress {
            return true
        }
        guard let lastAcceptedAt else {
            return true
        }
        return now.timeIntervalSince(lastAcceptedAt) >= debounceInterval(for: kind)
    }

    public func debounceInterval(for kind: ReaderHardwareInputKind) -> TimeInterval {
        switch kind {
        case .key:
            return Self.keyPageDebounceInterval
        case .mouseWheel:
            return Self.mouseWheelDebounceInterval
        }
    }
}

public struct ReaderInputNavigationPolicy: Sendable {
    public init() {}

    public func keyboardAction(
        forKey key: String,
        isRepeat: Bool = false,
        settings: ReaderInteractionSettings = .default,
        controlsVisible: Bool = false,
        hasVisibleReaderMenu: Bool = false,
        hasPendingReaderCloseAction: Bool = false
    ) -> ReaderNavigationAction {
        let normalized = normalizedKey(key)
        let isCloseKey = isHardwareCloseKey(normalized)
        guard !controlsVisible || isCloseKey else {
            return .none
        }
        if isCloseKey {
            return settings.disableReturnKey && !hasVisibleReaderMenu && !hasPendingReaderCloseAction
                ? .none
                : .toggleControls
        }
        if customKeySet(settings.customPreviousPageKeys).contains(normalized) {
            return action(.previousPage, isRepeat: isRepeat, settings: settings)
        }
        if customKeySet(settings.customNextPageKeys).contains(normalized) {
            return action(.nextPage, isRepeat: isRepeat, settings: settings)
        }
        switch normalized {
        case "arrowleft", "left", "pageup":
            return action(.previousPage, isRepeat: isRepeat, settings: settings)
        case "arrowright", "right", "pagedown", "space":
            return action(.nextPage, isRepeat: isRepeat, settings: settings)
        case "enter", "return":
            return .toggleControls
        default:
            return .none
        }
    }

    public func mouseWheelAction(
        deltaY: Double,
        settings: ReaderInteractionSettings = .default,
        controlsVisible: Bool = false
    ) -> ReaderNavigationAction {
        guard settings.mouseWheelPageEnabled, !controlsVisible else {
            return .none
        }
        if deltaY < 0 {
            return .nextPage
        }
        if deltaY > 0 {
            return .previousPage
        }
        return .none
    }

    public func volumeKeyAction(
        direction: ReaderVolumeKeyDirection,
        isReadAloudPlaying: Bool,
        isRepeat: Bool = false,
        settings: ReaderInteractionSettings = .default,
        controlsVisible: Bool = false
    ) -> ReaderNavigationAction {
        guard settings.volumeKeyPageEnabled, !controlsVisible else {
            return .none
        }
        guard settings.volumeKeyPageDuringReadAloud || !isReadAloudPlaying else {
            return .none
        }
        let action: ReaderNavigationAction = direction == .up ? .previousPage : .nextPage
        return self.action(action, isRepeat: isRepeat, settings: settings)
    }

    private func action(
        _ action: ReaderNavigationAction,
        isRepeat: Bool,
        settings: ReaderInteractionSettings
    ) -> ReaderNavigationAction {
        if isRepeat && !settings.keyPageOnLongPress {
            return .none
        }
        return action
    }

    private func normalizedKey(_ key: String) -> String {
        let normalized = key
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: "-", with: "")
        return Self.androidKeyCodeAliases[normalized] ?? normalized
    }

    private func customKeySet(_ value: String) -> Set<String> {
        Set(value
            .split { character in
                character == "," || character == ";" || character == "\n" || character == "\t" || character == " "
            }
            .map(String.init)
            .map(normalizedKey)
            .filter { !$0.isEmpty })
    }

    private func isHardwareCloseKey(_ normalizedKey: String) -> Bool {
        normalizedKey == "escape" || normalizedKey == "esc" || normalizedKey == "back"
    }

    private static let androidKeyCodeAliases: [String: String] = [
        "4": "back",
        "21": "left",
        "22": "right",
        "23": "enter",
        "61": "tab",
        "62": "space",
        "66": "enter",
        "92": "pageup",
        "93": "pagedown",
        "111": "escape"
    ]
}

public enum ReaderActionMenuDestination: String, Codable, Equatable, Sendable {
    case toggleControls
    case readAloudPanel
    case autoPagePanel
}

public enum ReaderActionMenuRouter: Sendable {
    public static func destination(
        isReadAloudActive: Bool,
        isAutoPageEnabled: Bool,
        isControlsVisible: Bool
    ) -> ReaderActionMenuDestination {
        if isControlsVisible {
            return .toggleControls
        }
        if isReadAloudActive {
            return .readAloudPanel
        }
        if isAutoPageEnabled {
            return .autoPagePanel
        }
        return .toggleControls
    }
}

public enum ReaderCloseAction: String, Codable, Equatable, Sendable {
    case promptRestore
    case pauseReadAloud
    case stopAutoPage
    case close
}

public struct ReaderCloseActionPolicy: Sendable {
    public init() {}

    public func action(
        hasJumpRestorePoint: Bool,
        isReadAloudPlaying: Bool,
        isAutoPageEnabled: Bool
    ) -> ReaderCloseAction {
        if hasJumpRestorePoint {
            return .promptRestore
        }
        if isReadAloudPlaying {
            return .pauseReadAloud
        }
        if isAutoPageEnabled {
            return .stopAutoPage
        }
        return .close
    }
}

public enum ReaderSelectedTextNormalizer: Sendable {
    public static func normalized(_ text: String) -> String {
        text
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public struct ReaderTapPoint: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var normalizedX: Double {
        guard width > 0 else {
            return 0
        }
        return min(max(x / width, 0), 1)
    }

    public var normalizedY: Double {
        guard height > 0 else {
            return 0
        }
        return min(max(y / height, 0), 1)
    }
}

public struct ReaderTapZoneConfiguration: Codable, Equatable, Sendable {
    public var leadingFraction: Double
    public var trailingFraction: Double
    public var topFraction: Double
    public var bottomFraction: Double
    public var edgeInset: Double

    public init(
        leadingFraction: Double = 1.0 / 3.0,
        trailingFraction: Double = 2.0 / 3.0,
        topFraction: Double = 1.0 / 3.0,
        bottomFraction: Double = 2.0 / 3.0,
        edgeInset: Double = 0
    ) {
        self.leadingFraction = leadingFraction
        self.trailingFraction = trailingFraction
        self.topFraction = topFraction
        self.bottomFraction = bottomFraction
        self.edgeInset = max(edgeInset, 0)
    }
}

public struct ReaderInteractionMapper: Sendable {
    public var configuration: ReaderTapZoneConfiguration

    public init(configuration: ReaderTapZoneConfiguration = ReaderTapZoneConfiguration()) {
        self.configuration = configuration
    }

    public func action(for tap: ReaderTapPoint, mode: ReaderPresentationMode) -> ReaderNavigationAction {
        tapAction(for: tap, mode: mode).navigationAction
    }

    public func tapAction(
        for tap: ReaderTapPoint,
        mode: ReaderPresentationMode,
        tapActions: ReaderTapActionMap = .androidDefault
    ) -> ReaderTapAction {
        tapActions[tapZone(for: tap, mode: mode)]
    }

    public func tapZone(for tap: ReaderTapPoint, mode: ReaderPresentationMode) -> ReaderTapZone {
        let column = tapColumn(for: tap)
        switch mode {
        case .paged:
            return zone(row: tapRow(for: tap), column: column)
        case .verticalScroll:
            let row: ReaderTapZoneRow
            if tap.normalizedY < configuration.topFraction {
                row = .top
            } else if tap.normalizedY > configuration.bottomFraction {
                row = .bottom
            } else {
                row = .middle
            }
            return zone(row: row, column: column)
        }
    }

    public func actionForSwipe(
        deltaX: Double,
        deltaY: Double,
        mode: ReaderPresentationMode,
        minimumDistance: Double = ReaderTouchThresholdPolicy.defaultSwipeSlop
    ) -> ReaderNavigationAction {
        let threshold = max(minimumDistance, 1)
        switch mode {
        case .paged:
            guard abs(deltaX) >= abs(deltaY), abs(deltaX) >= threshold else {
                return .none
            }
            return deltaX < 0 ? .nextPage : .previousPage
        case .verticalScroll:
            guard abs(deltaY) >= abs(deltaX), abs(deltaY) >= threshold else {
                return .none
            }
            return deltaY < 0 ? .nextPage : .previousPage
        }
    }

    private enum ReaderTapZoneRow {
        case top
        case middle
        case bottom
    }

    private enum ReaderTapZoneColumn {
        case left
        case center
        case right
    }

    private func tapRow(for tap: ReaderTapPoint) -> ReaderTapZoneRow {
        if tap.normalizedY < 1.0 / 3.0 {
            return .top
        }
        if tap.normalizedY > 2.0 / 3.0 {
            return .bottom
        }
        return .middle
    }

    private func tapColumn(for tap: ReaderTapPoint) -> ReaderTapZoneColumn {
        if tap.x < configuration.edgeInset || tap.x > tap.width - configuration.edgeInset {
            return .center
        }
        if tap.normalizedX < configuration.leadingFraction {
            return .left
        }
        if tap.normalizedX > configuration.trailingFraction {
            return .right
        }
        return .center
    }

    private func zone(row: ReaderTapZoneRow, column: ReaderTapZoneColumn) -> ReaderTapZone {
        switch (row, column) {
        case (.top, .left): return .topLeft
        case (.top, .center): return .topCenter
        case (.top, .right): return .topRight
        case (.middle, .left): return .middleLeft
        case (.middle, .center): return .middleCenter
        case (.middle, .right): return .middleRight
        case (.bottom, .left): return .bottomLeft
        case (.bottom, .center): return .bottomCenter
        case (.bottom, .right): return .bottomRight
        }
    }
}

public struct ReaderPageDragPreview: Codable, Equatable, Sendable {
    public var action: ReaderNavigationAction
    public var progress: Double
    public var verticalAnchor: Double
    public var touchXRatio: Double?
    public var touchYRatio: Double?

    public init(
        action: ReaderNavigationAction,
        progress: Double,
        verticalAnchor: Double = 1,
        touchXRatio: Double? = nil,
        touchYRatio: Double? = nil
    ) {
        self.action = action
        self.progress = min(max(progress, 0), 1)
        self.verticalAnchor = min(max(verticalAnchor, 0), 1)
        self.touchXRatio = touchXRatio.map { min(max($0, 0.001), 0.999) }
        self.touchYRatio = touchYRatio.map { min(max($0, 0.001), 0.999) }
    }
}

public struct ReaderVerticalScrollPageOffset: Equatable, Sendable {
    public var pageIndex: Int
    public var minY: Double

    public init(pageIndex: Int, minY: Double) {
        self.pageIndex = pageIndex
        self.minY = minY
    }
}

public struct ReaderVerticalScrollPositionResolver: Sendable {
    public init() {}

    public func visiblePageIndex(
        offsets: [ReaderVerticalScrollPageOffset],
        viewportTop: Double = 0,
        currentPageIndex: Int? = nil
    ) -> Int? {
        guard !offsets.isEmpty else {
            return currentPageIndex
        }

        let sorted = offsets.sorted {
            if $0.minY == $1.minY {
                return $0.pageIndex < $1.pageIndex
            }
            return $0.minY < $1.minY
        }
        if let passedTop = sorted.last(where: { $0.minY <= viewportTop + 1 }) {
            return passedTop.pageIndex
        }
        return sorted.min {
            abs($0.minY - viewportTop) < abs($1.minY - viewportTop)
        }?.pageIndex ?? currentPageIndex
    }
}

public struct ReaderPageDragTurnResolver: Sendable {
    public var minimumDistance: Double
    public var completionFraction: Double

    public init(minimumDistance: Double = 18, completionFraction: Double = 0.22) {
        self.minimumDistance = max(minimumDistance, 1)
        self.completionFraction = min(max(completionFraction, 0.05), 0.8)
    }

    public func preview(
        deltaX: Double,
        deltaY: Double,
        width: Double,
        canMovePrevious: Bool,
        canMoveNext: Bool,
        startX: Double? = nil,
        startY: Double? = nil,
        height: Double? = nil
    ) -> ReaderPageDragPreview? {
        guard width > 0, abs(deltaX) >= minimumDistance else {
            return nil
        }
        let action: ReaderNavigationAction = deltaX < 0 ? .nextPage : .previousPage
        guard action == .nextPage ? canMoveNext : canMovePrevious else {
            return nil
        }
        let verticalAnchor: Double
        if action == .nextPage, let startY, let height, height > 0 {
            verticalAnchor = startY / height <= 0.5 ? 0 : 1
        } else {
            verticalAnchor = 1
        }
        let touchRatio = androidSimulationTouchRatio(
            action: action,
            deltaX: deltaX,
            deltaY: deltaY,
            width: width,
            startX: startX,
            startY: startY,
            height: height
        )
        return ReaderPageDragPreview(
            action: action,
            progress: min(abs(deltaX) / width, 1),
            verticalAnchor: verticalAnchor,
            touchXRatio: touchRatio.x,
            touchYRatio: touchRatio.y
        )
    }

    private func androidSimulationTouchRatio(
        action: ReaderNavigationAction,
        deltaX: Double,
        deltaY: Double,
        width: Double,
        startX: Double?,
        startY: Double?,
        height: Double?
    ) -> (x: Double?, y: Double?) {
        let xRatio = startX.map { ($0 + deltaX) / width }
        guard let startY, let height, height > 0 else {
            return (xRatio, nil)
        }
        let startRatio = startY / height
        let rawTouchY = startY + deltaY
        let touchY: Double
        if action == .previousPage {
            touchY = height
        } else if startRatio > 1.0 / 3.0 && startRatio < 0.5 {
            touchY = 1
        } else if startRatio > 1.0 / 3.0 && startRatio < 2.0 / 3.0 {
            touchY = height
        } else {
            touchY = rawTouchY
        }
        return (xRatio, touchY / height)
    }

    public func completedAction(for preview: ReaderPageDragPreview?) -> ReaderNavigationAction {
        guard let preview, preview.progress >= completionFraction else {
            return .none
        }
        return preview.action
    }

    public func completedAction(
        for preview: ReaderPageDragPreview?,
        previousDeltaX: Double?,
        currentDeltaX: Double
    ) -> ReaderNavigationAction {
        guard let preview else {
            return .none
        }
        if let previousDeltaX, isAndroidCancelGesture(
            action: preview.action,
            previousDeltaX: previousDeltaX,
            currentDeltaX: currentDeltaX
        ) {
            return .none
        }
        return completedAction(for: preview)
    }

    private func isAndroidCancelGesture(
        action: ReaderNavigationAction,
        previousDeltaX: Double,
        currentDeltaX: Double
    ) -> Bool {
        switch action {
        case .nextPage:
            return currentDeltaX > previousDeltaX
        case .previousPage:
            return currentDeltaX < previousDeltaX
        case .toggleControls, .none:
            return false
        }
    }
}

public struct ReaderPagingState: Codable, Equatable, Sendable {
    public var pageIndex: Int
    public var pageCount: Int
    public var isControlsVisible: Bool

    public init(pageIndex: Int = 0, pageCount: Int, isControlsVisible: Bool = false) {
        self.pageCount = max(pageCount, 1)
        self.pageIndex = min(max(pageIndex, 0), self.pageCount - 1)
        self.isControlsVisible = isControlsVisible
    }

    public mutating func apply(_ action: ReaderNavigationAction) {
        apply(action, step: 1)
    }

    public mutating func apply(_ action: ReaderNavigationAction, step: Int) {
        let step = max(step, 1)
        switch action {
        case .previousPage:
            pageIndex = max(pageIndex - step, 0)
        case .nextPage:
            pageIndex = min(pageIndex + step, pageCount - 1)
        case .toggleControls:
            isControlsVisible.toggle()
        case .none:
            break
        }
    }
}
