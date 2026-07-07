import Combine
#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if canImport(CoreText)
import CoreText
#endif
import Foundation
import ReadCompatibility
import ReadData
import ReadPurify
import ReadSourceEngine
import ReadSpeech
import SwiftUI
import UniformTypeIdentifiers
#if canImport(WebKit)
import WebKit
#endif
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

public struct TextReaderView: View {
    @Environment(\.openURL) var openURL
    @Environment(\.scenePhase) var scenePhase
    @ObservedObject var viewModel: TextReaderViewModel
    let isChangingChapterSource: Bool
    let onChangeChapterSource: (() -> Void)?
    let isChangingBookSource: Bool
    let onChangeBookSource: (() -> Void)?
    let isRestoringBookSource: Bool
    let onRestoreBookSource: (() -> Void)?
    let showsCustomButton: Bool
    let onCustomButton: (() -> Void)?
    let onLongCustomButton: (() -> Void)?
    let onBoundaryNavigation: ((ReaderNavigationAction) -> Void)?
    let previousBoundaryPreviewPage: ReaderPage?
    let nextBoundaryPreviewPage: ReaderPage?
    let isChapterNavigationBusy: Bool
    let isRefreshingReaderContent: Bool
    let isCurrentChapterPaginationCompleted: Bool
    let chapters: [SourceChapter]
    let currentChapter: SourceChapter?
    let currentBookURL: String?
    let bookInfo: ReaderBookInfo?
    let onBookInfoSourceAction: ((SourceCallbackEvent, String, @escaping () -> Void) -> Void)?
    let sourceActionInfo: ReaderSourceActionInfo?
    let onSourceLogin: (() -> Void)?
    let onPayCurrentChapter: (() -> Void)?
    let onEditSource: (() -> Void)?
    let onDisableSource: (() -> Void)?
    let onSelectChapter: ((SourceChapter) -> Void)?
    let onRefreshCurrentChapter: (() -> Void)?
    let onRefreshRemainingChapters: (() -> Void)?
    let onRefreshAllChapters: (() -> Void)?
    let onUpdateChapterList: (() -> Void)?
    let autoSourceSwitchEnabled: Bool
    let onAutoSourceSwitchEnabledChange: ((Bool) -> Void)?
    let onRebuildTextTocRule: (() -> Void)?
    let localTextCharset: String?
    let onSetLocalTextCharset: ((String) -> Void)?
    let isChapterCacheEnqueueing: Bool
    let onCacheChapterRange: ((ClosedRange<Int>) -> Void)?
    let onDisplaySettingsChange: ((ReaderDisplaySettings) -> Void)?
    let readerAppearancePresets: [ReaderAppearanceEnvelope]
    let readerFontAssets: [ReaderFontAsset]
    let ttsEngines: [TtsEngineConfig]
    let nextReadAloudPreloadSegments: [ReaderReadAloudPreloadSegment]
    let onInteractionSettingsChange: ((ReaderInteractionSettings) -> Void)?
    let onDefaultPageAnimationChange: ((ReaderBookPageAnimation) -> Void)?
    let onBookPageAnimationChange: ((ReaderBookPageAnimation) -> Void)?
    let bookSearchResults: [ReaderContentSearchResult]
    let isBookSearching: Bool
    let onSearchBookContent: ((String, Bool) -> Void)?
    let onCancelBookSearch: (() -> Void)?
    let onSelectBookSearchResult: ((ReaderContentSearchResult) -> Void)?
    let onRestoreReaderJumpStartPosition: ((ReaderPositionSnapshot) -> Void)?
    let onAddBookmark: (() -> ReaderBookmarkEditorDraft?)?
    let onAddSelectionBookmark: ((String, Int) -> ReaderBookmarkEditorDraft?)?
    let bookmarks: [ReaderBookmarkEnvelope]
    let onSelectBookmark: ((ReaderBookmarkEnvelope) -> Void)?
    let onSaveBookmark: ((ReaderBookmarkEditorDraft) -> Void)?
    let onDeleteBookmark: ((ReaderBookmarkEnvelope) -> Void)?
    let dictionaryLookupState: ReaderDictionaryLookupState?
    let onLookupDictionary: ((String) -> Void)?
    let onSyncProgress: (() -> Void)?
    let onRestoreProgress: (() -> Void)?
    let onCoverProgress: (() -> Void)?
    let onShowReaderLog: (() -> Void)?
    let simulatedReadingSettings: ReaderSimulatedReadingSettings
    let simulatedReadingTotalChapterCount: Int
    let onSimulatedReadingSettingsChange: ((ReaderSimulatedReadingSettings) -> Void)?
    let replaceRules: [ReaderReplaceRuleState]
    let isReplaceEnabled: Bool
    let onReplaceEnabledChange: ((Bool) -> Void)?
    let onReplaceRuleEnabledChange: ((String, Bool) -> Void)?
    let onSaveEditedContent: ((SourceChapterContent) -> Void)?
    let onSaveEditedChapterTitle: ((String) -> Void)?
    let onCreateReplaceRule: ((ReplaceRule) -> Void)?
    let onContentResegmentChange: ((Bool) -> Void)?
    let onImageStyleChange: ((ReaderImageStyle) -> Void)?
    let onClose: (() -> Void)?
    @State var activePanel: ReaderControlPanel?
    @State var brightness: Double
    @State var brightnessFollowsSystem: Bool
    @State var showBrightnessView: Bool
    @State var screenOrientation: ReaderScreenOrientation
    @State var hideStatusBar: Bool
    @State var hideNavigationBar: Bool
    @State var keepLightSeconds: Int
    @State var readBodyToDisplayCutout: Bool
    @State var paddingDisplayCutouts: Bool
    @State var readBarStyleFollowPage: Bool
    @State var showReadTitleAddition: Bool
    @State var readUrlInBrowser: Bool
    @State var pageTouchSlop: Int
    @State var pageTouchClick: Int
    @State var imageClickMode: ReaderImageClickMode
    @State var brightnessViewOnTrailing: Bool
    @State var doublePageMode: ReaderDoublePageMode
    @State var noAnimScrollPage: Bool
    @State var regularPageMode: ReaderPresentationMode
    @State var regularTurnStyle: ReaderPageTurnStyle
    @State var eInkPageMode: ReaderPresentationMode?
    @State var eInkTurnStyle: ReaderPageTurnStyle?
    @State var keepLightDeadline: Date?
    @State var autoPageEnabled: Bool
    @State var autoPageInterval: Double
    @State var nextAutoPageDate = Date()
    @State var lastAutoPageTickDate: Date?
    @State var autoPageProgress = 0.0
    @State var verticalAutoPageOffset = 0.0
    @State var skipsNextVerticalScrollToPage = false
    @State var tapActions: ReaderTapActionMap
    @State var tipSettings: ReaderTipSettings
    @State var progressBarBehavior: ReaderProgressBarBehavior
    @State var defaultPageAnimation: ReaderBookPageAnimation
    @State var bookPageAnimation: ReaderBookPageAnimation
    @State var textSelectionEnabled: Bool
    @State var pendingLineSelectionHit: ReaderLineSelectionHit?
    @State var readerDragIsActive = false
    @State var readerDragStartedWithTextSelection = false
    @State var expandTextMenu: Bool
    @State var contentSelectSpeakMode: ReaderContentSelectSpeakMode
    @State var textSelectionMenuShowsMore: Bool
    @State var mouseWheelPageEnabled: Bool
    @State var volumeKeyPageEnabled: Bool
    @State var volumeKeyPageDuringReadAloud: Bool
    @State var keyPageOnLongPress: Bool
    @State var customPreviousPageKeys: String
    @State var customNextPageKeys: String
    @State var disableReturnKey: Bool
    @State var lastHardwarePreviousPageDate: Date?
    @State var lastHardwareNextPageDate: Date?
    @State var pendingPageProgressIndex: Double?
    @State var pendingChapterProgressIndex: Double?
    @State var pendingConfirmedChapterProgressIndex: Int?
    @State var hasConfirmedChapterProgressJump: Bool
    @State var showsChapterProgressJumpPrompt: Bool
    @State var showsChapterLinkOpenModePrompt = false
    @State var chapterCacheStartNumber = 1
    @State var chapterCacheEndNumber = 1
    @State var localTextCharsetDraft: String
    @State var simulatedReadingEnabled: Bool
    @State var simulatedReadingStartDate: Date
    @State var simulatedReadingStartChapter: Int
    @State var simulatedReadingDailyChapters: Int
    @State var imageStyle: ReaderImageStyle
    @State var imagePreview: ReaderImagePreview?
    @State var lastImageTap: ReaderImageTap?
    @State var imageTapSuppressionDeadline: Date?
    @State var optimizeRender: Bool
    @State var tipDate = Date()
    @State var editedChapterTitle = ""
    @State var editedContentText = ""
    @State var skipsNextContentEditAutosave = false
    @State var quickReplaceRuleName = ""
    @State var quickReplaceRulePattern = ""
    @State var quickReplaceRuleReplacement = ""
    @State var quickReplaceRuleIsRegex = false
    @State var quickReplaceRuleIsEnabled = true
    @State var editingBookmarkDraft = ReaderBookmarkEditorDraft()
    @State var showsBookmarkEditor = false
    @State var chapterListSearchText = ""
    @State var bookmarkSearchText = ""
    @State var bookmarkJSONExportDocument = ReaderBookmarkExportDocument()
    @State var bookmarkMarkdownExportDocument = ReaderBookmarkExportDocument()
    @State var isExportingBookmarkJSON = false
    @State var isExportingBookmarkMarkdown = false
    @State var bookmarkExportErrorMessage: String?
    @State var showsBookmarkExportError = false
    @State var bookSearchUsesRegex = false
    @State var selectedBookSearchResultID: String?
    @State var searchRestoreCoordinator: ReaderSearchRestoreCoordinator
    @State var showsSearchRestorePrompt = false
    @State var dragPreview: ReaderPageDragPreview?
    @State var previousDragTranslationX: Double?
    @State var lastDragTranslationX: Double?
    @State var readAloudRate: Double
    @State var readAloudByPage: Bool
    @State var streamReadAloudAudio: Bool
    @State var readAloudFollowsSystemRate: Bool
    @State var readAloudByMediaButton: Bool
    @State var mediaButtonPerNext: Bool
    @State var readAloudWakeLock: Bool
    @State var ignoreAudioFocus: Bool
    @State var pauseReadAloudWhilePhoneCalls: Bool
    @State var readAloudInterruptionState = ReaderReadAloudInterruptionState()
    @State var activeReadAloudScope: ReaderReadAloudScope?
    @State var pendingReadAloudContinuationRevision: Int?
    @State var pendingReadAloudChapterNavigationRevision: Int?
    @State var readerViewportSize: CGSize = .zero
    @State var registeredReaderFontNames: [String: String] = [:]
    @StateObject var readAloudController: ReaderReadAloudController
    let dragTurnResolver = ReaderPageDragTurnResolver()
    let inputNavigationPolicy = ReaderInputNavigationPolicy()
    let hardwareInputDebouncePolicy = ReaderHardwareInputDebouncePolicy()
    let closeActionPolicy = ReaderCloseActionPolicy()
    let bottomJustifyPolicy = ReaderBottomJustifyLayoutPolicy()
    let lineLayoutPolicy = ReaderLineLayoutPolicy()
    let displayCutoutPaddingPolicy = ReaderDisplayCutoutPaddingPolicy()
    let barStylePolicy = ReaderBarStylePolicy()
    let chapterLinkOpenPolicy = ReaderChapterLinkOpenPolicy()
    let touchThresholdPolicy = ReaderTouchThresholdPolicy()
    let imageClickPolicy = ReaderImageClickPolicy()
    let doublePageLayoutPolicy = ReaderDoublePageLayoutPolicy()
    let pageAdjacencyResolver = ReaderPageAdjacencyResolver()
    let scrollPageAnimationPolicy = ReaderScrollPageAnimationPolicy()
    let textSelectionMenuPolicy = ReaderTextSelectionMenuPolicy()
    let textSelectionAvailabilityPolicy = ReaderTextSelectionAvailabilityPolicy()
    let textSelectionDismissalPolicy = ReaderTextSelectionDismissalPolicy()
    let hardwareSelectionCancellationPolicy = ReaderHardwareSelectionCancellationPolicy()
    let mouseWheelPagePolicy = ReaderMouseWheelPagePolicy()
    let hardwareCloseKeyPolicy = ReaderHardwareCloseKeyPolicy()
    let lifecyclePolicy = ReaderLifecyclePolicy()
    let autoPageVisualPolicy = ReaderAutoPageVisualPolicy()
    let autoPageTickPolicy = ReaderAutoPageTickPolicy()
    let autoPagePauseSchedulePolicy = ReaderAutoPagePauseSchedulePolicy()
    let autoPageIntervalUpdatePolicy = ReaderAutoPageIntervalUpdatePolicy()
    let screenIdlePolicy = ReaderScreenIdlePolicy()
    let tipVisibilityPolicy = ReaderTipVisibilityPolicy()
    let readAloudRemoteCommandPolicy = ReaderReadAloudRemoteCommandPolicy()
    let readAloudTapTogglePolicy = ReaderReadAloudTapTogglePolicy()
    let readAloudParagraphNavigationPolicy = ReaderReadAloudParagraphNavigationPolicy()
    let readAloudStopDismissalPolicy = ReaderReadAloudStopDismissalPolicy()
    let readAloudConfigurationReloadPolicy = ReaderReadAloudConfigurationReloadPolicy()
    let readAloudInterruptionPolicy = ReaderReadAloudInterruptionPolicy()
    let tipProgressFormatter = ReaderTipProgressFormatter()
    let tipBatteryFormatter = ReaderTipBatteryFormatter()
    let bookSearchMenuNavigationPolicy = ReaderContentSearchMenuNavigationPolicy()
    let simulationCurlPolicy = ReaderSimulationPageCurlPolicy()
    let pageProgressCommitPolicy = ReaderPageProgressCommitPolicy()
    let chapterProgressJumpPolicy = ReaderChapterProgressJumpPolicy()
    let contentEditClosePolicy = ReaderContentEditClosePolicy()
    let autoPageTimer = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()
    static let keepLightOptions = [0, 60, 300, 600, -1]
    static let localTextCharsetOptions = LocalTextCharsetUpdateResolver.commonCharsets
    static let systemSerifFontName = "system:serif"
    static let systemMonospacedFontName = "system:monospaced"

    static func normalizedCharset(_ charset: String?) -> String {
        let trimmed = charset?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed?.isEmpty == false ? trimmed! : "utf-8"
    }

    public init(
        viewModel: TextReaderViewModel,
        isChangingChapterSource: Bool = false,
        onChangeChapterSource: (() -> Void)? = nil,
        isChangingBookSource: Bool = false,
        onChangeBookSource: (() -> Void)? = nil,
        isRestoringBookSource: Bool = false,
        onRestoreBookSource: (() -> Void)? = nil,
        showsCustomButton: Bool = false,
        onCustomButton: (() -> Void)? = nil,
        onLongCustomButton: (() -> Void)? = nil,
        onBoundaryNavigation: ((ReaderNavigationAction) -> Void)? = nil,
        previousBoundaryPreviewPage: ReaderPage? = nil,
        nextBoundaryPreviewPage: ReaderPage? = nil,
        isChapterNavigationBusy: Bool = false,
        isRefreshingReaderContent: Bool = false,
        isCurrentChapterPaginationCompleted: Bool = true,
        chapters: [SourceChapter] = [],
        currentChapter: SourceChapter? = nil,
        currentBookURL: String? = nil,
        bookInfo: ReaderBookInfo? = nil,
        onBookInfoSourceAction: ((SourceCallbackEvent, String, @escaping () -> Void) -> Void)? = nil,
        sourceActionInfo: ReaderSourceActionInfo? = nil,
        onSourceLogin: (() -> Void)? = nil,
        onPayCurrentChapter: (() -> Void)? = nil,
        onEditSource: (() -> Void)? = nil,
        onDisableSource: (() -> Void)? = nil,
        onSelectChapter: ((SourceChapter) -> Void)? = nil,
        onRefreshCurrentChapter: (() -> Void)? = nil,
        onRefreshRemainingChapters: (() -> Void)? = nil,
        onRefreshAllChapters: (() -> Void)? = nil,
        onUpdateChapterList: (() -> Void)? = nil,
        autoSourceSwitchEnabled: Bool = true,
        onAutoSourceSwitchEnabledChange: ((Bool) -> Void)? = nil,
        onRebuildTextTocRule: (() -> Void)? = nil,
        localTextCharset: String? = nil,
        onSetLocalTextCharset: ((String) -> Void)? = nil,
        isChapterCacheEnqueueing: Bool = false,
        onCacheChapterRange: ((ClosedRange<Int>) -> Void)? = nil,
        onDisplaySettingsChange: ((ReaderDisplaySettings) -> Void)? = nil,
        readerAppearancePresets: [ReaderAppearanceEnvelope] = [],
        readerFontAssets: [ReaderFontAsset] = [],
        ttsEngines: [TtsEngineConfig] = [],
        nextReadAloudPreloadSegments: [ReaderReadAloudPreloadSegment] = [],
        initialInteractionSettings: ReaderInteractionSettings = .default,
        onInteractionSettingsChange: ((ReaderInteractionSettings) -> Void)? = nil,
        defaultPageAnimation: ReaderBookPageAnimation = .simulation,
        bookPageAnimation: ReaderBookPageAnimation = .followDefault,
        onDefaultPageAnimationChange: ((ReaderBookPageAnimation) -> Void)? = nil,
        onBookPageAnimationChange: ((ReaderBookPageAnimation) -> Void)? = nil,
        bookSearchResults: [ReaderContentSearchResult] = [],
        isBookSearching: Bool = false,
        onSearchBookContent: ((String, Bool) -> Void)? = nil,
        onCancelBookSearch: (() -> Void)? = nil,
        onSelectBookSearchResult: ((ReaderContentSearchResult) -> Void)? = nil,
        onRestoreReaderJumpStartPosition: ((ReaderPositionSnapshot) -> Void)? = nil,
        onAddBookmark: (() -> ReaderBookmarkEditorDraft?)? = nil,
        onAddSelectionBookmark: ((String, Int) -> ReaderBookmarkEditorDraft?)? = nil,
        bookmarks: [ReaderBookmarkEnvelope] = [],
        onSelectBookmark: ((ReaderBookmarkEnvelope) -> Void)? = nil,
        onSaveBookmark: ((ReaderBookmarkEditorDraft) -> Void)? = nil,
        onDeleteBookmark: ((ReaderBookmarkEnvelope) -> Void)? = nil,
        dictionaryLookupState: ReaderDictionaryLookupState? = nil,
        onLookupDictionary: ((String) -> Void)? = nil,
        onSyncProgress: (() -> Void)? = nil,
        onRestoreProgress: (() -> Void)? = nil,
        onCoverProgress: (() -> Void)? = nil,
        onShowReaderLog: (() -> Void)? = nil,
        simulatedReadingSettings: ReaderSimulatedReadingSettings = ReaderSimulatedReadingSettings(readConfig: nil),
        simulatedReadingTotalChapterCount: Int = 0,
        onSimulatedReadingSettingsChange: ((ReaderSimulatedReadingSettings) -> Void)? = nil,
        replaceRules: [ReaderReplaceRuleState] = [],
        isReplaceEnabled: Bool = true,
        onReplaceEnabledChange: ((Bool) -> Void)? = nil,
        onReplaceRuleEnabledChange: ((String, Bool) -> Void)? = nil,
        onSaveEditedContent: ((SourceChapterContent) -> Void)? = nil,
        onSaveEditedChapterTitle: ((String) -> Void)? = nil,
        onCreateReplaceRule: ((ReplaceRule) -> Void)? = nil,
        onContentResegmentChange: ((Bool) -> Void)? = nil,
        initialImageStyle: ReaderImageStyle = .default,
        onImageStyleChange: ((ReaderImageStyle) -> Void)? = nil,
        onClose: (() -> Void)? = nil
    ) {
        self.viewModel = viewModel
        self.isChangingChapterSource = isChangingChapterSource
        self.onChangeChapterSource = onChangeChapterSource
        self.isChangingBookSource = isChangingBookSource
        self.onChangeBookSource = onChangeBookSource
        self.isRestoringBookSource = isRestoringBookSource
        self.onRestoreBookSource = onRestoreBookSource
        self.showsCustomButton = showsCustomButton
        self.onCustomButton = onCustomButton
        self.onLongCustomButton = onLongCustomButton
        self.onBoundaryNavigation = onBoundaryNavigation
        self.previousBoundaryPreviewPage = previousBoundaryPreviewPage
        self.nextBoundaryPreviewPage = nextBoundaryPreviewPage
        self.isChapterNavigationBusy = isChapterNavigationBusy
        self.isRefreshingReaderContent = isRefreshingReaderContent
        self.isCurrentChapterPaginationCompleted = isCurrentChapterPaginationCompleted
        self.chapters = chapters
        self.currentChapter = currentChapter
        self.currentBookURL = currentBookURL
        self.bookInfo = bookInfo
        self.onBookInfoSourceAction = onBookInfoSourceAction
        self.sourceActionInfo = sourceActionInfo
        self.onSourceLogin = onSourceLogin
        self.onPayCurrentChapter = onPayCurrentChapter
        self.onEditSource = onEditSource
        self.onDisableSource = onDisableSource
        self.onSelectChapter = onSelectChapter
        self.onRefreshCurrentChapter = onRefreshCurrentChapter
        self.onRefreshRemainingChapters = onRefreshRemainingChapters
        self.onRefreshAllChapters = onRefreshAllChapters
        self.onUpdateChapterList = onUpdateChapterList
        self.autoSourceSwitchEnabled = autoSourceSwitchEnabled
        self.onAutoSourceSwitchEnabledChange = onAutoSourceSwitchEnabledChange
        self.onRebuildTextTocRule = onRebuildTextTocRule
        self.localTextCharset = localTextCharset
        self.onSetLocalTextCharset = onSetLocalTextCharset
        self.isChapterCacheEnqueueing = isChapterCacheEnqueueing
        self.onCacheChapterRange = onCacheChapterRange
        self.onDisplaySettingsChange = onDisplaySettingsChange
        self.readerAppearancePresets = readerAppearancePresets
        self.readerFontAssets = readerFontAssets
        self.ttsEngines = ttsEngines
        self.nextReadAloudPreloadSegments = nextReadAloudPreloadSegments
        self.onInteractionSettingsChange = onInteractionSettingsChange
        self.onDefaultPageAnimationChange = onDefaultPageAnimationChange
        self.onBookPageAnimationChange = onBookPageAnimationChange
        self.bookSearchResults = bookSearchResults
        self.isBookSearching = isBookSearching
        self.onSearchBookContent = onSearchBookContent
        self.onCancelBookSearch = onCancelBookSearch
        self.onSelectBookSearchResult = onSelectBookSearchResult
        self.onRestoreReaderJumpStartPosition = onRestoreReaderJumpStartPosition
        self.onAddBookmark = onAddBookmark
        self.onAddSelectionBookmark = onAddSelectionBookmark
        self.bookmarks = bookmarks
        self.onSelectBookmark = onSelectBookmark
        self.onSaveBookmark = onSaveBookmark
        self.onDeleteBookmark = onDeleteBookmark
        self.dictionaryLookupState = dictionaryLookupState
        self.onLookupDictionary = onLookupDictionary
        self.onSyncProgress = onSyncProgress
        self.onRestoreProgress = onRestoreProgress
        self.onCoverProgress = onCoverProgress
        self.onShowReaderLog = onShowReaderLog
        self.simulatedReadingSettings = simulatedReadingSettings
        self.simulatedReadingTotalChapterCount = simulatedReadingTotalChapterCount
        self.onSimulatedReadingSettingsChange = onSimulatedReadingSettingsChange
        self.replaceRules = replaceRules
        self.isReplaceEnabled = isReplaceEnabled
        self.onReplaceEnabledChange = onReplaceEnabledChange
        self.onReplaceRuleEnabledChange = onReplaceRuleEnabledChange
        self.onSaveEditedContent = onSaveEditedContent
        self.onSaveEditedChapterTitle = onSaveEditedChapterTitle
        self.onCreateReplaceRule = onCreateReplaceRule
        self.onContentResegmentChange = onContentResegmentChange
        self.onImageStyleChange = onImageStyleChange
        self.onClose = onClose
        _brightness = State(initialValue: initialInteractionSettings.readBrightness)
        _brightnessFollowsSystem = State(initialValue: initialInteractionSettings.brightnessFollowsSystem)
        _showBrightnessView = State(initialValue: initialInteractionSettings.showBrightnessView)
        _screenOrientation = State(initialValue: initialInteractionSettings.screenOrientation)
        _hideStatusBar = State(initialValue: initialInteractionSettings.hideStatusBar)
        _hideNavigationBar = State(initialValue: initialInteractionSettings.hideNavigationBar)
        _keepLightSeconds = State(initialValue: initialInteractionSettings.keepLightSeconds)
        _readBodyToDisplayCutout = State(initialValue: initialInteractionSettings.readBodyToDisplayCutout)
        _paddingDisplayCutouts = State(initialValue: initialInteractionSettings.paddingDisplayCutouts)
        _readBarStyleFollowPage = State(initialValue: initialInteractionSettings.readBarStyleFollowPage)
        _showReadTitleAddition = State(initialValue: initialInteractionSettings.showReadTitleAddition)
        _readUrlInBrowser = State(initialValue: initialInteractionSettings.readUrlInBrowser)
        _pageTouchSlop = State(initialValue: initialInteractionSettings.pageTouchSlop)
        _pageTouchClick = State(initialValue: initialInteractionSettings.pageTouchClick)
        _imageClickMode = State(initialValue: initialInteractionSettings.imageClickMode)
        _brightnessViewOnTrailing = State(initialValue: initialInteractionSettings.brightnessViewOnTrailing)
        _doublePageMode = State(initialValue: initialInteractionSettings.doublePageMode)
        _noAnimScrollPage = State(initialValue: initialInteractionSettings.noAnimScrollPage)
        _regularPageMode = State(initialValue: initialInteractionSettings.mode)
        _regularTurnStyle = State(initialValue: initialInteractionSettings.turnStyle)
        _eInkPageMode = State(initialValue: initialInteractionSettings.eInkMode)
        _eInkTurnStyle = State(initialValue: initialInteractionSettings.eInkTurnStyle)
        _keepLightDeadline = State(initialValue: nil)
        _autoPageEnabled = State(initialValue: initialInteractionSettings.autoPageEnabled)
        _autoPageInterval = State(initialValue: initialInteractionSettings.autoPageInterval)
        _nextAutoPageDate = State(initialValue: Date().addingTimeInterval(initialInteractionSettings.autoPageInterval))
        _tapActions = State(initialValue: initialInteractionSettings.tapActions)
        _tipSettings = State(initialValue: initialInteractionSettings.tipSettings)
        _progressBarBehavior = State(initialValue: initialInteractionSettings.progressBarBehavior)
        _defaultPageAnimation = State(initialValue: defaultPageAnimation.resolvedDefault)
        _bookPageAnimation = State(initialValue: bookPageAnimation)
        _textSelectionEnabled = State(initialValue: initialInteractionSettings.textSelectionEnabled)
        _expandTextMenu = State(initialValue: initialInteractionSettings.expandTextMenu)
        _contentSelectSpeakMode = State(initialValue: initialInteractionSettings.contentSelectSpeakMode)
        _textSelectionMenuShowsMore = State(initialValue: false)
        _mouseWheelPageEnabled = State(initialValue: initialInteractionSettings.mouseWheelPageEnabled)
        _volumeKeyPageEnabled = State(initialValue: initialInteractionSettings.volumeKeyPageEnabled)
        _volumeKeyPageDuringReadAloud = State(initialValue: initialInteractionSettings.volumeKeyPageDuringReadAloud)
        _keyPageOnLongPress = State(initialValue: initialInteractionSettings.keyPageOnLongPress)
        _customPreviousPageKeys = State(initialValue: initialInteractionSettings.customPreviousPageKeys)
        _customNextPageKeys = State(initialValue: initialInteractionSettings.customNextPageKeys)
        _disableReturnKey = State(initialValue: initialInteractionSettings.disableReturnKey)
        _lastHardwarePreviousPageDate = State(initialValue: nil)
        _lastHardwareNextPageDate = State(initialValue: nil)
        _pendingPageProgressIndex = State(initialValue: nil)
        _pendingChapterProgressIndex = State(initialValue: nil)
        _pendingConfirmedChapterProgressIndex = State(initialValue: nil)
        _hasConfirmedChapterProgressJump = State(initialValue: false)
        _showsChapterProgressJumpPrompt = State(initialValue: false)
        _localTextCharsetDraft = State(initialValue: Self.normalizedCharset(localTextCharset))
        _simulatedReadingEnabled = State(initialValue: simulatedReadingSettings.isEnabled)
        _simulatedReadingStartDate = State(initialValue: ReaderSimulatedReadingSettings.date(from: simulatedReadingSettings.startDate) ?? Date())
        _simulatedReadingStartChapter = State(initialValue: simulatedReadingSettings.startChapter)
        _simulatedReadingDailyChapters = State(initialValue: simulatedReadingSettings.dailyChapters)
        _imageStyle = State(initialValue: initialImageStyle)
        _imagePreview = State(initialValue: nil)
        _lastImageTap = State(initialValue: nil)
        _imageTapSuppressionDeadline = State(initialValue: nil)
        _optimizeRender = State(initialValue: initialInteractionSettings.optimizeRender)
        _searchRestoreCoordinator = State(initialValue: ReaderSearchRestoreCoordinator())
        _showsSearchRestorePrompt = State(initialValue: false)
        let initialReadAloudRate = initialInteractionSettings.readAloudRate
        let initialReadAloudFollowsSystemRate = initialInteractionSettings.readAloudFollowsSystemRate
        _readAloudRate = State(initialValue: initialReadAloudRate)
        _readAloudByPage = State(initialValue: initialInteractionSettings.readAloudByPage)
        _streamReadAloudAudio = State(initialValue: initialInteractionSettings.streamReadAloudAudio)
        _readAloudFollowsSystemRate = State(initialValue: initialReadAloudFollowsSystemRate)
        _readAloudByMediaButton = State(initialValue: initialInteractionSettings.readAloudByMediaButton)
        _mediaButtonPerNext = State(initialValue: initialInteractionSettings.mediaButtonPerNext)
        _readAloudWakeLock = State(initialValue: initialInteractionSettings.readAloudWakeLock)
        _ignoreAudioFocus = State(initialValue: initialInteractionSettings.ignoreAudioFocus)
        _pauseReadAloudWhilePhoneCalls = State(initialValue: initialInteractionSettings.pauseReadAloudWhilePhoneCalls)
        _readAloudController = StateObject(wrappedValue: ReaderReadAloudController(
            config: SystemSpeechConfig(
                languageCode: "zh-CN",
                rate: ReaderReadAloudRatePolicy.effectiveRate(
                    customRate: initialReadAloudRate,
                    followsSystem: initialReadAloudFollowsSystemRate
                )
            ),
            sleepTimerMinutes: initialInteractionSettings.readAloudSleepTimerMinutes
        ))
    }

    public var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                readerResolvedBackgroundLayer

                content(size: proxy.size, safeAreaInsets: proxy.safeAreaInsets)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                handleReaderDragChanged(value, size: proxy.size)
                            }
                            .onEnded { value in
                                handleReaderDragEnded(value, size: proxy.size)
                            }
                    )

                readerMouseWheelLayer
                    .frame(width: proxy.size.width, height: proxy.size.height)

                self.readerTipsOverlay

                if shouldShowAutoPageProgress {
                    ReaderAutoPageProgressOverlay(
                        progress: autoPageProgress,
                        color: .accentColor,
                        mode: viewModel.mode
                    )
                    .allowsHitTesting(false)
                }

                if showsBookSearchMenu {
                    bookSearchResultMenu(safeAreaInsets: proxy.safeAreaInsets)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .zIndex(2)
                }

                if viewModel.pagingState.isControlsVisible {
                    if showBrightnessView {
                        readerBrightnessOverlay(safeAreaInsets: proxy.safeAreaInsets)
                            .zIndex(1)
                    }
                    readerChrome
                }
            }
            .onAppear {
                readerViewportSize = proxy.size
            }
            .onChange(of: proxy.size) { size in
                readerViewportSize = size
            }
        }
        .navigationTitle(viewModel.result.chapterTitle ?? viewModel.result.bookTitle ?? "")
        .readerSystemChrome(
            hidesStatusBar: hideStatusBar && shouldHideReaderSystemChrome,
            hidesNavigationBar: hideNavigationBar && shouldHideReaderSystemChrome,
            darkStatusIcon: viewModel.displaySettings.darkStatusIcon
        )
        .background {
            ZStack {
                readerResolvedBackgroundLayer
                readerKeyboardShortcutLayer
            }
        }
        .modifier(ReaderReadAloudSystemInterruptionModifier { event in
            self.handleReadAloudInterruption(event)
        })
        .onReceive(autoPageTimer) { now in
            self.updateTipDate(now)
            self.handleAutoPageTick(now)
            self.updateScreenIdleTimer(now)
        }
        .onAppear {
            ReaderDeviceStatus.enableBatteryMonitoring()
            registerReaderFontAssets()
            applyScreenBrightnessPreference()
            refreshScreenIdleTimer()
            updateAutoPageProgress(Date())
            self.applyReplaceRulesToReader()
        }
        .onChange(of: readerFontAssets) { _ in
            registerReaderFontAssets()
        }
        .onChange(of: replaceRules) { _ in
            self.applyReplaceRulesToReader()
        }
        .onChange(of: isReplaceEnabled) { _ in
            self.applyReplaceRulesToReader()
        }
        .onChange(of: readAloudController.currentUtteranceID) { _ in
            self.followReadAloudPosition()
        }
        .onChange(of: readAloudController.status) { _ in
            self.handleReadAloudStatusChange()
        }
        .onChange(of: viewModel.documentRevision) { _ in
            self.resumePendingReadAloudContinuationIfNeeded()
            self.resumePendingReadAloudChapterNavigationIfNeeded()
        }
        .onChange(of: isChapterNavigationBusy) { _ in
            self.clearStaleReadAloudContinuationIfNeeded()
            self.clearStaleReadAloudChapterNavigationIfNeeded()
        }
        .onChange(of: bookSearchResults) { _ in
            self.refreshSelectedBookSearchResult()
        }
        .onChange(of: bookSearchUsesRegex) { _ in
            self.refreshSelectedBookSearchResult()
        }
        .onChange(of: viewModel.searchQuery) { _ in
            self.refreshSelectedBookSearchResult()
        }
        .onChange(of: scenePhase) { phase in
            self.handleReaderLifecyclePhaseChange(phase)
        }
        .onDisappear {
            ReaderScreenIdleTimer.restore()
            ReaderScreenBrightness.followSystem()
            stopAutoPage()
            stopReadAloud()
        }
        .sheet(item: $activePanel) { panel in
            NavigationStack {
                panelContent(panel)
                    .navigationTitle(panel.title)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("关闭") {
                                closeActivePanel()
                            }
                        }
                    }
            }
            .interactiveDismissDisabled(panel == .search && searchRestoreCoordinator.canRestore)
            .onDisappear {
                if panel == .contentEdit {
                    autosaveContentEditIfNeeded()
                }
            }
        }
        .confirmationDialog(
            "恢复跳转前位置？",
            isPresented: $showsSearchRestorePrompt,
            titleVisibility: .visible
        ) {
            Button("恢复跳转前位置") {
                restoreReaderJumpStartPosition()
            }
            Button("不恢复", role: .destructive) {
                discardReaderJumpStartPosition()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("可回到进入搜索或进度跳转前的阅读位置。")
        }
        .confirmationDialog(
            "章节跳转确认",
            isPresented: $showsChapterProgressJumpPrompt,
            titleVisibility: .visible
        ) {
            Button("跳转") {
                confirmPendingChapterProgressJump()
            }
            Button("取消", role: .cancel) {
                cancelPendingChapterProgressJump()
            }
        } message: {
            Text("确定要跳转章节吗？")
        }
        .confirmationDialog(
            "打开方式",
            isPresented: $showsChapterLinkOpenModePrompt,
            titleVisibility: .visible
        ) {
            Button("用浏览器打开") {
                setReadUrlInBrowser(true)
            }
            Button("应用内打开") {
                setReadUrlInBrowser(false)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("是否使用外部浏览器打开章节链接？")
        }
        .sheet(isPresented: $showsBookmarkEditor) {
            ReaderBookmarkEditorView(
                draft: $editingBookmarkDraft,
                onCancel: { showsBookmarkEditor = false },
                onSave: { draft in
                    onSaveBookmark?(draft)
                    showsBookmarkEditor = false
                }
            )
        }
        .fileExporter(
            isPresented: $isExportingBookmarkJSON,
            document: bookmarkJSONExportDocument,
            contentType: .json,
            defaultFilename: bookmarkExportFilename(fileExtension: "json")
        ) { result in
            if case .failure(let error) = result {
                showBookmarkExportError(error.localizedDescription)
            }
        }
        .fileExporter(
            isPresented: $isExportingBookmarkMarkdown,
            document: bookmarkMarkdownExportDocument,
            contentType: ReaderBookmarkExportDocument.markdownContentType,
            defaultFilename: bookmarkExportFilename(fileExtension: "md")
        ) { result in
            if case .failure(let error) = result {
                showBookmarkExportError(error.localizedDescription)
            }
        }
        .alert("导出书签失败", isPresented: $showsBookmarkExportError) {
            Button("确定") {
                bookmarkExportErrorMessage = nil
            }
        } message: {
            Text(bookmarkExportErrorMessage ?? "")
        }
        .sheet(item: $imagePreview) { preview in
            NavigationStack {
                imagePreviewPanel(preview)
                    .navigationTitle("图片预览")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("关闭") {
                                imagePreview = nil
                            }
                        }
                    }
            }
        }
    }
}
