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

extension TextReaderView {
    func transition(for action: ReaderNavigationAction) -> AnyTransition {
        let edge: Edge = action == .previousPage ? .leading : .trailing
        switch viewModel.turnStyle {
        case .simulation:
            return .asymmetric(
                insertion: .modifier(
                    active: ReaderPageCurlTransitionModifier(
                        action: action,
                        phase: 1,
                        isRemoval: false,
                        pageBackBackground: readerPageCurlBackground
                    ),
                    identity: ReaderPageCurlTransitionModifier(
                        action: action,
                        phase: 0,
                        isRemoval: false,
                        pageBackBackground: readerPageCurlBackground
                    )
                ),
                removal: .modifier(
                    active: ReaderPageCurlTransitionModifier(
                        action: action,
                        phase: 1,
                        isRemoval: true,
                        pageBackBackground: readerPageCurlBackground
                    ),
                    identity: ReaderPageCurlTransitionModifier(
                        action: action,
                        phase: 0,
                        isRemoval: true,
                        pageBackBackground: readerPageCurlBackground
                    )
                )
            )
        case .cover:
            return .move(edge: edge).combined(with: .opacity)
        case .slide:
            return .slide
        case .none:
            return .identity
        }
    }

    func animation(for style: ReaderPageTurnStyle) -> Animation? {
        switch style {
        case .simulation:
            return .linear(duration: 0.30)
        case .cover, .slide:
            return .easeOut(duration: 0.22)
        case .none:
            return nil
        }
    }

    func navigationAnimation(for action: ReaderNavigationAction) -> Animation? {
        let settings = currentInteractionSettings()
        guard scrollPageAnimationPolicy.shouldAnimate(action: action, settings: settings) else {
            return nil
        }
        return animation(for: viewModel.turnStyle)
    }

    var effectivePageAnimation: ReaderBookPageAnimation {
        bookPageAnimation.effectiveAnimation(default: defaultPageAnimation)
    }

    static var defaultPageAnimationOptions: [ReaderBookPageAnimation] {
        ReaderBookPageAnimation.allCases.filter { $0 != .followDefault }
    }

    func pageAnimationTitle(_ animation: ReaderBookPageAnimation) -> String {
        switch animation {
        case .followDefault:
            return "跟随默认"
        case .cover:
            return "覆盖"
        case .slide:
            return "滑动"
        case .simulation:
            return "仿真"
        case .scroll:
            return "滚动"
        case .none:
            return "无动画"
        }
    }

    func pageAnimationIcon(_ animation: ReaderBookPageAnimation) -> String {
        switch animation {
        case .followDefault:
            return "checkmark.circle"
        case .cover:
            return "rectangle.on.rectangle"
        case .slide:
            return "arrow.left.and.right"
        case .simulation:
            return "book.pages"
        case .scroll:
            return "arrow.up.and.down"
        case .none:
            return "pause"
        }
    }

    func applyPageAnimation(_ animation: ReaderBookPageAnimation) {
        let next = animation.effectiveSettings(default: currentInteractionSettings())
        applyActivePageTurn(mode: next.mode, turnStyle: next.turnStyle)
    }

    func applyActivePageTurn(mode: ReaderPresentationMode, turnStyle: ReaderPageTurnStyle) {
        if viewModel.displaySettings.usesEInkTheme {
            eInkPageMode = mode
            eInkTurnStyle = turnStyle
        } else {
            regularPageMode = mode
            regularTurnStyle = turnStyle
        }
        viewModel.mode = mode
        viewModel.turnStyle = turnStyle
        scheduleNextAutoPage()
    }

    func applyStoredPageTurn(usesEInkTheme: Bool) {
        let settings = storedInteractionSettings().effectivePageTurnSettings(usesEInkTheme: usesEInkTheme)
        viewModel.mode = settings.mode
        viewModel.turnStyle = settings.turnStyle
        scheduleNextAutoPage()
    }

    func updateBookPageAnimation(
        _ animation: ReaderBookPageAnimation,
        closesPanel: Bool = true
    ) {
        bookPageAnimation = animation
        onBookPageAnimationChange?(animation)
        applyPageAnimation(animation.effectiveAnimation(default: defaultPageAnimation))
        if closesPanel {
            activePanel = nil
        }
    }

    func updateDefaultPageAnimation(_ animation: ReaderBookPageAnimation) {
        let resolved = animation.resolvedDefault
        defaultPageAnimation = resolved
        bookPageAnimation = .followDefault
        onDefaultPageAnimationChange?(resolved)
        applyPageAnimation(resolved)
        activePanel = nil
    }

    func currentInteractionSettings() -> ReaderInteractionSettings {
        storedInteractionSettings().effectivePageTurnSettings(
            usesEInkTheme: viewModel.displaySettings.usesEInkTheme
        )
    }

    func storedInteractionSettings() -> ReaderInteractionSettings {
        ReaderInteractionSettings(
            mode: regularPageMode,
            turnStyle: regularTurnStyle,
            eInkMode: eInkPageMode,
            eInkTurnStyle: eInkTurnStyle,
            autoPageEnabled: autoPageEnabled,
            autoPageInterval: autoPageInterval,
            readAloudRate: readAloudRate,
            readAloudSleepTimerMinutes: readAloudController.sleepTimerMinutes,
            readAloudByPage: readAloudByPage,
            streamReadAloudAudio: streamReadAloudAudio,
            readAloudFollowsSystemRate: readAloudFollowsSystemRate,
            readAloudByMediaButton: readAloudByMediaButton,
            mediaButtonPerNext: mediaButtonPerNext,
            readAloudWakeLock: readAloudWakeLock,
            ignoreAudioFocus: ignoreAudioFocus,
            pauseReadAloudWhilePhoneCalls: pauseReadAloudWhilePhoneCalls,
            contentSelectSpeakMode: contentSelectSpeakMode,
            textSelectionEnabled: textSelectionEnabled,
            expandTextMenu: expandTextMenu,
            mouseWheelPageEnabled: mouseWheelPageEnabled,
            volumeKeyPageEnabled: volumeKeyPageEnabled,
            volumeKeyPageDuringReadAloud: volumeKeyPageDuringReadAloud,
            keyPageOnLongPress: keyPageOnLongPress,
            customPreviousPageKeys: customPreviousPageKeys,
            customNextPageKeys: customNextPageKeys,
            disableReturnKey: disableReturnKey,
            tapActions: tapActions,
            tipSettings: tipSettings,
            progressBarBehavior: progressBarBehavior,
            brightnessFollowsSystem: brightnessFollowsSystem || !showBrightnessView,
            readBrightness: brightness,
            screenOrientation: screenOrientation,
            hideStatusBar: hideStatusBar,
            hideNavigationBar: hideNavigationBar,
            keepLightSeconds: keepLightSeconds,
            readBodyToDisplayCutout: readBodyToDisplayCutout,
            paddingDisplayCutouts: paddingDisplayCutouts,
            readBarStyleFollowPage: readBarStyleFollowPage,
            showReadTitleAddition: showReadTitleAddition,
            readUrlInBrowser: readUrlInBrowser,
            pageTouchSlop: pageTouchSlop,
            pageTouchClick: pageTouchClick,
            showBrightnessView: showBrightnessView,
            brightnessViewOnTrailing: brightnessViewOnTrailing,
            imageClickMode: imageClickMode,
            doublePageMode: doublePageMode,
            noAnimScrollPage: noAnimScrollPage,
            optimizeRender: optimizeRender
        )
    }

    func imageStyleTitle(_ style: ReaderImageStyle) -> String {
        switch style {
        case .default:
            return "默认"
        case .full:
            return "宽屏"
        case .text:
            return "文字"
        case .single:
            return "单图"
        }
    }

    func screenOrientationTitle(_ orientation: ReaderScreenOrientation) -> String {
        switch orientation {
        case .unspecified:
            return "跟随系统"
        case .portrait:
            return "竖屏"
        case .landscape:
            return "横屏"
        case .sensor:
            return "自动旋转"
        case .reversePortrait:
            return "反向竖屏"
        case .reverseLandscape:
            return "反向横屏"
        }
    }

    func updateImageStyle(_ style: ReaderImageStyle) {
        imageStyle = style
        onImageStyleChange?(style)
        if style == .single && bookPageAnimation != .cover {
            updateBookPageAnimation(.cover, closesPanel: false)
        }
    }

    func imageClickModeTitle(_ mode: ReaderImageClickMode) -> String {
        switch mode {
        case .default:
            return "默认行为"
        case .preview:
            return "预览图片"
        case .compatibleLegacy:
            return "兼容旧版"
        case .disabled:
            return "关闭点击"
        case .doubleTap:
            return "双击生效"
        }
    }

    func updateImageClickMode(_ mode: ReaderImageClickMode) {
        imageClickMode = mode
        onInteractionSettingsChange?(storedInteractionSettings())
    }

    func doublePageModeTitle(_ mode: ReaderDoublePageMode) -> String {
        switch mode {
        case .single:
            return "全局单页"
        case .double:
            return "全局双页"
        case .landscape:
            return "横屏双页"
        case .tabletOrLandscape:
            return "平板/横屏双页"
        }
    }

    func updateDoublePageMode(_ mode: ReaderDoublePageMode) {
        doublePageMode = mode
        persistInteractionSettings()
    }

    func tapZoneTitle(_ zone: ReaderTapZone) -> String {
        switch zone {
        case .topLeft: return "左上"
        case .topCenter: return "上方"
        case .topRight: return "右上"
        case .middleLeft: return "左侧"
        case .middleCenter: return "中间"
        case .middleRight: return "右侧"
        case .bottomLeft: return "左下"
        case .bottomCenter: return "下方"
        case .bottomRight: return "右下"
        }
    }

    func tapActionTitle(_ action: ReaderTapAction) -> String {
        switch action {
        case .none: return "无动作"
        case .menu: return "菜单"
        case .nextPage: return "下一页"
        case .previousPage: return "上一页"
        case .nextChapter: return "下一章"
        case .previousChapter: return "上一章"
        case .readAloudPreviousParagraph: return "朗读上一段"
        case .readAloudNextParagraph: return "朗读下一段"
        case .addBookmark: return "添加书签"
        case .editContent: return "编辑正文"
        case .toggleReplace: return "切换净化"
        case .chapterList: return "目录"
        case .search: return "搜索"
        case .syncProgress: return "同步进度"
        case .toggleReadAloud: return "朗读开关"
        }
    }

    func tapActionIcon(_ action: ReaderTapAction) -> String {
        switch action {
        case .none: return "minus.circle"
        case .menu: return "menucard"
        case .nextPage: return "chevron.right"
        case .previousPage: return "chevron.left"
        case .nextChapter: return "forward.end"
        case .previousChapter: return "backward.end"
        case .readAloudPreviousParagraph: return "backward.end.circle"
        case .readAloudNextParagraph: return "forward.end.circle"
        case .addBookmark: return "bookmark"
        case .editContent: return "square.and.pencil"
        case .toggleReplace: return "wand.and.stars"
        case .chapterList: return "list.bullet.rectangle"
        case .search: return "magnifyingglass"
        case .syncProgress: return "arrow.triangle.2.circlepath"
        case .toggleReadAloud: return "speaker.wave.2"
        }
    }

    func updateTapAction(_ action: ReaderTapAction, for zone: ReaderTapZone) {
        tapActions[zone] = action
        persistInteractionSettings()
    }

    func keepLightTitle(_ seconds: Int) -> String {
        switch seconds {
        case -1: return "常亮"
        case 60: return "1 分钟"
        case 300: return "5 分钟"
        case 600: return "10 分钟"
        default: return "跟随系统"
        }
    }

    func textWeightTitle(_ weight: ReaderTextWeightStyle) -> String {
        switch weight {
        case .normal: return "常规"
        case .bold: return "粗体"
        case .thin: return "细体"
        }
    }

    func underlineModeTitle(_ mode: ReaderUnderlineMode) -> String {
        switch mode {
        case .none: return "关闭"
        case .solid: return "实线"
        case .dashed: return "虚线"
        }
    }

    func underlineModeIcon(_ mode: ReaderUnderlineMode) -> String {
        switch mode {
        case .none: return "textformat"
        case .solid: return "underline"
        case .dashed: return "ellipsis"
        }
    }

    func chineseConversionTitle(_ mode: ReaderChineseConversionMode) -> String {
        switch mode {
        case .none: return "关闭"
        case .simplified: return "繁转简"
        case .traditional: return "简转繁"
        }
    }

    func chineseConversionIcon(_ mode: ReaderChineseConversionMode) -> String {
        switch mode {
        case .none: return "minus.circle"
        case .simplified: return "textformat"
        case .traditional: return "textformat.alt"
        }
    }

    func titleAlignmentTitle(_ alignment: ReaderTitleAlignmentStyle) -> String {
        switch alignment {
        case .leading: return "居左"
        case .center: return "居中"
        }
    }

    func tipPositionTitle(_ position: ReaderTipPosition) -> String {
        switch position {
        case .headerLeft: return "页眉左"
        case .headerMiddle: return "页眉中"
        case .headerRight: return "页眉右"
        case .footerLeft: return "页脚左"
        case .footerMiddle: return "页脚中"
        case .footerRight: return "页脚右"
        }
    }

    func tipItemTitle(_ item: ReaderTipItem) -> String {
        switch item {
        case .none: return "无"
        case .chapterTitle: return "章节名"
        case .time: return "时间"
        case .battery: return "电量"
        case .page: return "页码"
        case .totalProgress: return "总进度"
        case .pageAndTotal: return "页码+进度"
        case .bookName: return "书名"
        case .timeBattery: return "时间+电量"
        case .timeBatteryPercentage: return "时间+电量百分比"
        case .batteryPercentage: return "电量百分比"
        case .chapterProgress: return "章节进度"
        }
    }

    func tipItemIcon(_ item: ReaderTipItem) -> String {
        switch item {
        case .none: return "minus.circle"
        case .chapterTitle: return "text.book.closed"
        case .time: return "clock"
        case .battery: return "battery.75"
        case .page: return "doc.text"
        case .totalProgress: return "percent"
        case .pageAndTotal: return "number"
        case .bookName: return "book.closed"
        case .timeBattery: return "clock.badge"
        case .timeBatteryPercentage: return "battery.100percent"
        case .batteryPercentage: return "battery.100percent"
        case .chapterProgress: return "list.number"
        }
    }

    func updateTipItem(_ item: ReaderTipItem, for position: ReaderTipPosition) {
        updateTipSettings { settings in
            settings[position] = item
        }
    }

    func updateTipSettings(_ update: (inout ReaderTipSettings) -> Void) {
        var next = tipSettings
        update(&next)
        tipSettings = next
        persistInteractionSettings(tipSettings: next)
    }

    func headerModeTitle(_ mode: ReaderTipHeaderMode) -> String {
        switch mode {
        case .hideWhenControlsVisible: return "状态栏显示时隐藏"
        case .show: return "始终显示"
        case .hide: return "隐藏"
        }
    }

    func footerModeTitle(_ mode: ReaderTipFooterMode) -> String {
        switch mode {
        case .show: return "显示"
        case .hide: return "隐藏"
        }
    }

    func progressBarBehaviorTitle(_ behavior: ReaderProgressBarBehavior) -> String {
        switch behavior {
        case .page: return "按页跳转"
        case .chapter: return "按章节跳转"
        }
    }

    func progressBarBehaviorIcon(_ behavior: ReaderProgressBarBehavior) -> String {
        switch behavior {
        case .page: return "doc.text"
        case .chapter: return "list.number"
        }
    }

    var readAloudIcon: String {
        switch readAloudController.status {
        case .playing:
            return "pause.circle"
        case .paused:
            return "play.circle"
        case .idle, .finished:
            return "speaker.wave.2"
        }
    }

    var autoPageButtonTitle: String {
        autoPageEnabled ? "停止" : "自动"
    }

    var autoPageButtonIcon: String {
        autoPageEnabled ? "pause.circle" : "play.circle"
    }

    var nightThemeButtonTitle: String {
        viewModel.displaySettings.usesNightTheme ? "日间" : "夜间"
    }

    var nightThemeButtonIcon: String {
        viewModel.displaySettings.usesNightTheme ? "sun.max" : "moon"
    }

    var eInkThemeButtonTitle: String {
        viewModel.displaySettings.usesEInkTheme ? "日间" : "墨屏"
    }

    var eInkThemeButtonIcon: String {
        viewModel.displaySettings.usesEInkTheme ? "sun.max" : "rectangle.on.rectangle"
    }

    var readerTipsOverlay: some View {
        VStack(spacing: 0) {
            if isHeaderTipVisible {
                tipRow(
                    left: tipPayload(for: tipSettings.headerLeft),
                    middle: tipPayload(for: tipSettings.headerMiddle),
                    right: tipPayload(for: tipSettings.headerRight),
                    isHeader: true
                )
            }
            Spacer(minLength: 0)
            if isFooterTipVisible {
                tipRow(
                    left: tipPayload(for: tipSettings.footerLeft),
                    middle: tipPayload(for: tipSettings.footerMiddle),
                    right: tipPayload(for: tipSettings.footerRight),
                    isHeader: false
                )
            }
        }
        .allowsHitTesting(false)
    }

    var isHeaderTipVisible: Bool {
        tipVisibilityPolicy.isHeaderVisible(
            settings: tipSettings,
            hasHeaderTip: hasHeaderTip,
            isStatusBarHidden: hideStatusBar && shouldHideReaderSystemChrome
        )
    }

    var isFooterTipVisible: Bool {
        tipVisibilityPolicy.isFooterVisible(settings: tipSettings, hasFooterTip: hasFooterTip)
    }

    var hasHeaderTip: Bool {
        tipSettings.headerLeft != .none || tipSettings.headerMiddle != .none || tipSettings.headerRight != .none
    }

    var hasFooterTip: Bool {
        tipSettings.footerLeft != .none || tipSettings.footerMiddle != .none || tipSettings.footerRight != .none
    }

    var readerAccentColor: Color {
        ReaderColor.color(viewModel.displaySettings.textAccentColorHex)
    }

    var tipTextColor: Color {
        if tipSettings.tipColor == 0 {
            return ReaderColor.color(viewModel.displaySettings.textColorHex)
        }
        return ReaderColor.androidColor(tipSettings.tipColor)
    }

    var tipDividerColor: Color {
        switch tipSettings.tipDividerColor {
        case -1:
            return ReaderColor.androidColor(0x66666666)
        case 0:
            return ReaderColor.color(viewModel.displaySettings.textColorHex)
        default:
            return ReaderColor.androidColor(tipSettings.tipDividerColor)
        }
    }

    var headerTipReservedHeight: Double {
        guard isHeaderTipVisible else {
            return 0
        }
        return 22 + tipSettings.headerPaddingTop + tipSettings.headerPaddingBottom + (tipSettings.showHeaderLine ? 1 : 0)
    }

    var footerTipReservedHeight: Double {
        guard isFooterTipVisible else {
            return 0
        }
        return 22 + tipSettings.footerPaddingTop + tipSettings.footerPaddingBottom + (tipSettings.showFooterLine ? 1 : 0)
    }

    func tipRow(left: ReaderTipPayload?, middle: ReaderTipPayload?, right: ReaderTipPayload?, isHeader: Bool) -> some View {
        VStack(spacing: 0) {
            if !isHeader && tipSettings.showFooterLine {
                tipDivider
            }
            HStack(spacing: 8) {
                tipPayloadView(left, alignment: .leading)
                tipPayloadView(middle, alignment: .center)
                tipPayloadView(right, alignment: .trailing)
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(tipTextColor)
            .frame(height: 22)
            .padding(tipRowInsets(isHeader: isHeader))
            if isHeader && tipSettings.showHeaderLine {
                tipDivider
            }
        }
    }

    var tipDivider: some View {
        Rectangle()
            .fill(tipDividerColor)
            .frame(height: 1)
    }

    func tipRowInsets(isHeader: Bool) -> EdgeInsets {
        if isHeader {
            return EdgeInsets(
                top: tipSettings.headerPaddingTop,
                leading: tipSettings.headerPaddingLeading,
                bottom: tipSettings.headerPaddingBottom,
                trailing: tipSettings.headerPaddingTrailing
            )
        }
        return EdgeInsets(
            top: tipSettings.footerPaddingTop,
            leading: tipSettings.footerPaddingLeading,
            bottom: tipSettings.footerPaddingBottom,
            trailing: tipSettings.footerPaddingTrailing
        )
    }

    @ViewBuilder
    func tipPayloadView(_ payload: ReaderTipPayload?, alignment: Alignment) -> some View {
        Group {
            switch payload {
            case .text(let text):
                Text(text)
                    .lineLimit(1)
                    .truncationMode(.middle)
            case .battery(let prefix, let percentage):
                ReaderBatteryTipView(prefix: prefix, percentage: percentage)
            case .none:
                Text("")
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: alignment)
    }

    func tipPayload(for item: ReaderTipItem) -> ReaderTipPayload? {
        switch item {
        case .battery:
            guard let battery = ReaderDeviceStatus.batteryPercentageValue() else {
                return nil
            }
            return .battery(prefix: nil, percentage: tipBatteryFormatter.clampedPercentage(battery))
        case .timeBattery:
            guard let battery = ReaderDeviceStatus.batteryPercentageValue() else {
                return tipBatteryFormatter.timeBatteryIconText(
                    time: ReaderTipFormatter.timeString(tipDate),
                    batteryPercentage: nil
                ).map(ReaderTipPayload.text)
            }
            return .battery(
                prefix: ReaderTipFormatter.timeString(tipDate),
                percentage: tipBatteryFormatter.clampedPercentage(battery)
            )
        default:
            return tipText(for: item).map(ReaderTipPayload.text)
        }
    }

    func tipText(for item: ReaderTipItem) -> String? {
        switch item {
        case .none:
            return nil
        case .chapterTitle:
            return currentChapter?.title ?? viewModel.currentPage.chapterTitle ?? viewModel.result.chapterTitle
        case .time:
            return ReaderTipFormatter.timeString(tipDate)
        case .battery:
            return tipBatteryFormatter.batteryIconText(ReaderDeviceStatus.batteryPercentageValue())
        case .page:
            return readerPageTipText
        case .totalProgress:
            return readerTotalProgressTipText
        case .pageAndTotal:
            return readerPageAndTotalTipText
        case .bookName:
            return viewModel.result.bookTitle
        case .timeBattery:
            return tipBatteryFormatter.timeBatteryIconText(
                time: ReaderTipFormatter.timeString(tipDate),
                batteryPercentage: ReaderDeviceStatus.batteryPercentageValue()
            )
        case .timeBatteryPercentage:
            return tipBatteryFormatter.timeBatteryPercentageText(
                time: ReaderTipFormatter.timeString(tipDate),
                batteryPercentage: ReaderDeviceStatus.batteryPercentageValue()
            )
        case .batteryPercentage:
            return tipBatteryFormatter.batteryPercentageText(ReaderDeviceStatus.batteryPercentageValue())
        case .chapterProgress:
            guard let chapterProgressText else {
                return nil
            }
            return chapterProgressText
        }
    }

    var readerPageTipText: String {
        tipProgressFormatter.pageText(
            pageIndex: viewModel.pagingState.pageIndex,
            pageCount: viewModel.pagingState.pageCount,
            isChapterCompleted: isCurrentChapterPaginationCompleted
        )
    }

    var readerTotalProgressTipText: String {
        tipProgressFormatter.progressText(
            chapterIndex: currentReaderChapterIndex,
            chapterCount: chapters.isEmpty ? nil : chapters.count,
            pageIndex: viewModel.pagingState.pageIndex,
            pageCount: viewModel.pagingState.pageCount,
            fallbackProgress: totalReadingProgress
        )
    }

    var readerPageAndTotalTipText: String {
        tipProgressFormatter.pageAndTotalText(
            pageIndex: viewModel.pagingState.pageIndex,
            pageCount: viewModel.pagingState.pageCount,
            isChapterCompleted: isCurrentChapterPaginationCompleted,
            progressText: readerTotalProgressTipText
        )
    }

    var currentReaderChapterIndex: Int? {
        if let index = chapters.firstIndex(where: isCurrentChapter) {
            return index
        }
        guard let currentChapter else {
            return nil
        }
        let order = currentChapter.order
        guard order >= 0, order < chapters.count else {
            return nil
        }
        return order
    }

    var chapterProgressText: String? {
        guard let currentReaderChapterIndex, !chapters.isEmpty else {
            return nil
        }
        return "\(currentReaderChapterIndex + 1)/\(chapters.count)"
    }

    var normalizedChapterCacheStartNumber: Int {
        clampedChapterNumber(chapterCacheStartNumber)
    }

    var normalizedChapterCacheEndNumber: Int {
        clampedChapterNumber(chapterCacheEndNumber)
    }

    var offlineCacheSelectionCount: Int {
        guard !chapters.isEmpty else {
            return 0
        }
        return max(normalizedChapterCacheEndNumber - normalizedChapterCacheStartNumber + 1, 0)
    }

    func prepareOfflineCachePanel() {
        let start = clampedChapterNumber((currentReaderChapterIndex ?? 0) + 1)
        chapterCacheStartNumber = start
        chapterCacheEndNumber = max(start, chapters.count)
    }

    func enqueueOfflineCacheRange() {
        guard offlineCacheSelectionCount > 0 else {
            return
        }
        activePanel = nil
        onCacheChapterRange?(ClosedRange(
            uncheckedBounds: (
                lower: normalizedChapterCacheStartNumber - 1,
                upper: normalizedChapterCacheEndNumber - 1
            )
        ))
    }

    func prepareLocalTextCharsetPanel() {
        localTextCharsetDraft = Self.normalizedCharset(localTextCharset)
    }

    func setLocalTextCharset() {
        let charset = localTextCharsetDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !charset.isEmpty else {
            return
        }
        activePanel = nil
        onSetLocalTextCharset?(charset)
    }

    func clampedChapterNumber(_ value: Int) -> Int {
        guard !chapters.isEmpty else {
            return 1
        }
        return min(max(value, 1), chapters.count)
    }

    var simulatedReadingStartChapterUpperBound: Int {
        max(simulatedReadingTotalChapterCount - 1, 0)
    }

    var simulatedReadingDailyChapterUpperBound: Int {
        max(simulatedReadingTotalChapterCount, 999)
    }

    var simulatedReadingDraft: ReaderSimulatedReadingSettings {
        ReaderSimulatedReadingSettings(
            isEnabled: simulatedReadingEnabled,
            startDate: ReaderSimulatedReadingSettings.dateString(from: simulatedReadingStartDate),
            startChapter: min(max(simulatedReadingStartChapter, 0), simulatedReadingStartChapterUpperBound),
            dailyChapters: min(max(simulatedReadingDailyChapters, 0), simulatedReadingDailyChapterUpperBound)
        )
    }

    func prepareSimulatedReadingPanel() {
        simulatedReadingEnabled = simulatedReadingSettings.isEnabled
        simulatedReadingStartDate = ReaderSimulatedReadingSettings.date(from: simulatedReadingSettings.startDate) ?? Date()
        simulatedReadingStartChapter = min(max(simulatedReadingSettings.startChapter, 0), simulatedReadingStartChapterUpperBound)
        simulatedReadingDailyChapters = min(max(simulatedReadingSettings.dailyChapters, 0), simulatedReadingDailyChapterUpperBound)
    }

    var totalReadingProgress: Double {
        guard let currentReaderChapterIndex, !chapters.isEmpty else {
            return viewModel.currentPage.progress
        }
        let pageProgress = Double(viewModel.pagingState.pageIndex + 1) / Double(max(viewModel.pagingState.pageCount, 1))
        return (Double(currentReaderChapterIndex) + pageProgress) / Double(max(chapters.count, 1))
    }

    func commitPendingChapterProgress() {
        let target = Int((pendingChapterProgressIndex ?? Double(currentReaderChapterIndex ?? 0)).rounded())
        pendingChapterProgressIndex = nil
        let decision = chapterProgressJumpPolicy.decision(
            rawTargetIndex: target,
            currentIndex: currentReaderChapterIndex,
            chapterCount: chapters.count,
            canUseChapterProgress: canUseChapterProgress,
            hasConfirmedChapterJump: hasConfirmedChapterProgressJump
        )
        switch decision {
        case .ignore:
            return
        case .confirm(let targetIndex):
            pendingConfirmedChapterProgressIndex = targetIndex
            showsChapterProgressJumpPrompt = true
        case .jump(let targetIndex):
            skipToChapterIndex(targetIndex)
        }
    }

    func commitPendingPageProgress() {
        let target = Int((pendingPageProgressIndex ?? Double(viewModel.pagingState.pageIndex)).rounded())
        pendingPageProgressIndex = nil
        guard let targetIndex = pageProgressCommitPolicy.targetIndex(
            rawTargetIndex: target,
            currentIndex: viewModel.pagingState.pageIndex,
            pageCount: viewModel.pagingState.pageCount
        ) else {
            return
        }
        setPageProgressIndex(targetIndex)
    }

    func confirmPendingChapterProgressJump() {
        hasConfirmedChapterProgressJump = true
        defer {
            pendingConfirmedChapterProgressIndex = nil
        }
        guard let targetIndex = pendingConfirmedChapterProgressIndex else {
            return
        }
        skipToChapterIndex(targetIndex)
    }

    func cancelPendingChapterProgressJump() {
        pendingConfirmedChapterProgressIndex = nil
    }

    func skipChapterByOffset(_ offset: Int) {
        guard let currentReaderChapterIndex else {
            return
        }
        skipToChapterIndex(currentReaderChapterIndex + offset)
    }

    func skipToChapterIndex(_ rawIndex: Int) {
        guard canUseChapterProgress else {
            return
        }
        let targetIndex = min(max(rawIndex, 0), chapters.count - 1)
        guard targetIndex != currentReaderChapterIndex else {
            return
        }
        saveReaderJumpStartPositionIfNeeded()
        onSelectChapter?(chapters[targetIndex])
        scheduleNextAutoPage()
    }

    func updateTipDate(_ now: Date) {
        let oldMinute = Int(tipDate.timeIntervalSince1970 / 60)
        let newMinute = Int(now.timeIntervalSince1970 / 60)
        if oldMinute != newMinute {
            tipDate = now
        }
    }

    var readerChrome: some View {
        VStack(spacing: 0) {
            topBar
            Spacer(minLength: 0)
            bottomMenu
        }
        .ignoresSafeArea(.container, edges: [.top, .bottom])
    }

    var topBar: some View {
        HStack(spacing: 10) {
            topBarTitleContent
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)

            topBarActionButtons

            Text("\(viewModel.pagingState.pageIndex + 1)/\(viewModel.pagingState.pageCount)")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(readerChromeSecondaryTextColor)

            if isChapterNavigationBusy {
                ProgressView()
                    .controlSize(.small)
            }

            if onClose != nil {
                Button(action: handleReaderCloseAction) {
                    Label("关闭", systemImage: "xmark")
                        .labelStyle(.iconOnly)
                }
                .accessibilityLabel("关闭阅读")
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .foregroundStyle(readerChromeTextColor)
        .background {
            readerChromeBackground
        }
    }

    @ViewBuilder
    var topBarActionButtons: some View {
        if showsCustomButton, onCustomButton != nil {
            topBarCustomButton
        }

        if sourceActionInfo != nil {
            topBarSourceActionButton
        }
    }

    var topBarCustomButton: some View {
        Label("自定义按钮", systemImage: "wand.and.stars")
            .labelStyle(.iconOnly)
            .font(.system(size: 15, weight: .semibold))
            .frame(width: 32, height: 32)
            .background(
                Circle()
                    .fill(readerChromeTextColor.opacity(0.10))
            )
            .contentShape(Circle())
            .gesture(
                TapGesture()
                    .exclusively(before: LongPressGesture(minimumDuration: 0.45))
                    .onEnded { value in
                        switch value {
                        case .first:
                            onCustomButton?()
                        case .second:
                            onLongCustomButton?()
                        }
                    }
            )
        .accessibilityLabel("自定义按钮")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            onCustomButton?()
        }
    }

    var topBarSourceActionButton: some View {
        Menu {
            if let info = sourceActionInfo {
                topBarSourceActionMenuItems(info)
            }
        } label: {
            Label(topBarSourceActionTitle, systemImage: "books.vertical")
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .padding(.horizontal, 9)
                .frame(height: 32)
                .frame(maxWidth: 120)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(readerAccentColor.opacity(0.24))
                )
                .contentShape(Rectangle())
        }
        .accessibilityLabel("书源操作")
    }

    @ViewBuilder
    func topBarSourceActionMenuItems(_ info: ReaderSourceActionInfo) -> some View {
        if info.canLogin {
            Button {
                onSourceLogin?()
            } label: {
                Label("登录", systemImage: "person.crop.circle.badge.key")
            }
            .disabled(onSourceLogin == nil)
        }

        if info.shouldShowChapterPay {
            Button {
                onPayCurrentChapter?()
            } label: {
                Label("购买当前章节", systemImage: "creditcard")
            }
            .disabled(onPayCurrentChapter == nil)
        }

        Button {
            onEditSource?()
        } label: {
            Label("编辑书源", systemImage: "pencil")
        }
        .disabled(!info.canEditSource || onEditSource == nil)

        Button(role: .destructive) {
            onDisableSource?()
        } label: {
            Label("禁用书源", systemImage: "slash.circle")
        }
        .disabled(!info.canDisableSource || onDisableSource == nil)
    }

    var topBarSourceActionTitle: String {
        let name = sourceActionInfo?.sourceName.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? "书源" : name
    }

    var readerChromeStyle: ReaderBarStyle {
        barStylePolicy.style(
            displaySettings: viewModel.displaySettings,
            interactionSettings: currentInteractionSettings()
        )
    }

    var readerChromeTextColor: Color {
        guard readerChromeStyle.followsPage,
              let textColorHex = readerChromeStyle.textColorHex
        else {
            return .primary
        }
        return ReaderColor.color(textColorHex)
    }

    var readerChromeSecondaryTextColor: Color {
        guard readerChromeStyle.followsPage,
              let textColorHex = readerChromeStyle.textColorHex
        else {
            return .secondary
        }
        return ReaderColor.color(textColorHex).opacity(0.68)
    }

    @ViewBuilder
    var readerChromeBackground: some View {
        if readerChromeStyle.followsPage,
           let backgroundColorHex = readerChromeStyle.backgroundColorHex {
            ReaderColor.color(backgroundColorHex)
        } else {
            Rectangle().fill(.thinMaterial)
        }
    }

    var topBarTitleContent: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let bookInfo {
                Button {
                    activePanel = .bookInfo
                } label: {
                    HStack(spacing: 4) {
                        Text(bookInfo.title)
                            .font(.headline)
                            .lineLimit(1)
                        Image(systemName: "info.circle")
                            .font(.caption2)
                            .foregroundStyle(readerChromeSecondaryTextColor)
                    }
                }
                .buttonStyle(.plain)
                .contextMenu {
                    bookInfoContextMenu(bookInfo)
                }
            } else {
                Text(viewModel.result.bookTitle ?? "阅读")
                    .font(.headline)
                    .lineLimit(1)
            }

            if showReadTitleAddition {
                if let link = currentChapterLink {
                    Button {
                        openCurrentChapterLink(link)
                    } label: {
                        topBarChapterLink(link)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        currentChapterLinkContextMenu(link)
                    }
                    .onLongPressGesture(minimumDuration: 0.45) {
                        presentChapterLinkOpenModePrompt(link)
                    }
                } else {
                    topBarChapterTitle(currentChapter?.title ?? viewModel.result.chapterTitle ?? "", hasLink: false)
                }
            }
        }
        .contentShape(Rectangle())
    }

    func topBarChapterLink(_ link: ReaderChapterLink) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            topBarChapterTitle(link.title, hasLink: true)
            HStack(spacing: 4) {
                Image(systemName: "link")
                    .font(.caption2)
                    .foregroundStyle(readerChromeSecondaryTextColor)
                Text(link.openURL?.absoluteString ?? link.displayURL)
                    .font(.caption2)
                    .foregroundStyle(readerChromeSecondaryTextColor)
                    .lineLimit(1)
            }
        }
    }

    func topBarChapterTitle(_ title: String, hasLink: Bool) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(readerChromeSecondaryTextColor)
                .lineLimit(1)
            if hasLink {
                Image(systemName: "link")
                    .font(.caption2)
                    .foregroundStyle(readerChromeSecondaryTextColor)
            }
        }
    }

    @ViewBuilder
    func bookInfoContextMenu(_ info: ReaderBookInfo) -> some View {
        Button {
            activePanel = .bookInfo
        } label: {
            Label("查看书籍信息", systemImage: "book")
        }
        if let url = info.openBookURL {
            Button {
                openURL(url)
            } label: {
                Label("打开书籍链接", systemImage: "safari")
            }
        }
        if let bookURL = info.bookURL {
            Button {
                copyBookInfoValue(bookURL, event: .clickCopyBookUrl)
            } label: {
                Label("复制书籍链接", systemImage: "doc.on.doc")
            }
        }
        if let tocURL = info.tocURL {
            Button {
                copyBookInfoValue(tocURL, event: .clickCopyTocUrl)
            } label: {
                Label("复制目录链接", systemImage: "list.bullet.rectangle")
            }
        }
        if let shareText = info.shareText {
            Button {
                copyBookInfoValue(shareText, event: .clickShareBook)
            } label: {
                Label("复制分享文本", systemImage: "square.and.arrow.up")
            }
        }
    }

    func copyBookInfoValue(_ value: String, event: SourceCallbackEvent?) {
        guard let event, let onBookInfoSourceAction else {
            ReaderClipboard.copy(value)
            return
        }
        onBookInfoSourceAction(event, value) {
            ReaderClipboard.copy(value)
        }
    }

    @ViewBuilder
    func currentChapterLinkContextMenu(_ link: ReaderChapterLink) -> some View {
        if let url = link.openURL {
            Button {
                activePanel = .currentChapterWeb
            } label: {
                Label("应用内打开章节链接", systemImage: "safari")
            }
            Button {
                openURL(url)
            } label: {
                Label("用浏览器打开章节链接", systemImage: "globe")
            }
        }
        Button {
            ReaderClipboard.copy(link.displayURL)
        } label: {
            Label("复制章节链接", systemImage: "doc.on.doc")
        }
        Button {
            activePanel = .currentChapterLink
        } label: {
            Label("查看章节链接", systemImage: "link")
        }
        if link.openURL != nil {
            Button {
                presentChapterLinkOpenModePrompt(link)
            } label: {
                Label(
                    "设置默认打开方式",
                    systemImage: "arrow.up.forward.app"
                )
            }
        }
    }

    var currentChapterLink: ReaderChapterLink? {
        ReaderChapterLink(
            chapter: currentChapter,
            fallbackTitle: viewModel.result.chapterTitle,
            bases: [currentBookURL]
        )
    }

    func openCurrentChapterLink(_ link: ReaderChapterLink) {
        switch chapterLinkOpenPolicy.action(
            readUrlInBrowser: readUrlInBrowser,
            hasWebURL: link.openURL != nil
        ) {
        case .inAppWebView:
            activePanel = .currentChapterWeb
        case .externalBrowser:
            guard let url = link.openURL else {
                activePanel = .currentChapterLink
                return
            }
            openURL(url)
        case .inspectOnly:
            activePanel = .currentChapterLink
        }
    }

    func setReadUrlInBrowser(_ enabled: Bool) {
        readUrlInBrowser = enabled
        persistInteractionSettings()
    }

    func presentChapterLinkOpenModePrompt(_ link: ReaderChapterLink) {
        guard link.openURL != nil else {
            activePanel = .currentChapterLink
            return
        }
        showsChapterLinkOpenModePrompt = true
    }

    var bottomMenu: some View {
        VStack(spacing: 12) {
            pageProgressControl

            quickActionsRow

            HStack(spacing: 12) {
                chromeButton(title: "目录", systemImage: "list.bullet.rectangle") {
                    activePanel = .chapters
                }
                .disabled(chapters.isEmpty || onSelectChapter == nil)

                readAloudChromeButton

                chromeButton(title: "外观", systemImage: "textformat.size") {
                    activePanel = .style
                }

                chromeButton(title: "翻页", systemImage: pageAnimationIcon(effectivePageAnimation)) {
                    activePanel = .pageTurn
                }

                chromeButton(title: "更多", systemImage: "ellipsis.circle") {
                    activePanel = .more
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 16)
        .foregroundStyle(readerChromeTextColor)
        .background {
            readerChromeBackground
        }
    }

    var quickActionsRow: some View {
        HStack(spacing: 10) {
            readerQuickActionButton(title: "搜索", systemImage: "magnifyingglass") {
                activePanel = .search
            }

            readerQuickActionButton(title: autoPageButtonTitle, systemImage: autoPageButtonIcon) {
                toggleAutoPage()
            }

            readerQuickActionButton(title: "替换", systemImage: "wand.and.stars") {
                activePanel = .replaces
            }

            readerQuickActionButton(title: nightThemeButtonTitle, systemImage: nightThemeButtonIcon) {
                toggleNightTheme()
            }

            readerQuickActionButton(title: eInkThemeButtonTitle, systemImage: eInkThemeButtonIcon) {
                toggleEInkTheme()
            }
        }
    }

    func readerBrightnessOverlay(safeAreaInsets: EdgeInsets) -> some View {
        VStack(spacing: 0) {
            Spacer()
                .frame(height: safeAreaInsets.top + 72)

            HStack {
                if brightnessViewOnTrailing {
                    Spacer(minLength: 0)
                }

                readerBrightnessRail

                if !brightnessViewOnTrailing {
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 16)

            Spacer(minLength: safeAreaInsets.bottom + 150)
        }
        .allowsHitTesting(true)
        .transition(.opacity.combined(with: .move(edge: brightnessViewOnTrailing ? .trailing : .leading)))
    }

    var readerBrightnessRail: some View {
        VStack(spacing: 10) {
            Button {
                toggleBrightnessFollowsSystemFromOverlay()
            } label: {
                Image(systemName: brightnessFollowsSystem ? "sun.max.fill" : "sun.max")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .foregroundStyle(brightnessFollowsSystem ? readerAccentColor : readerChromeTextColor)
            .accessibilityLabel("跟随系统亮度")

            ReaderVerticalBrightnessSlider(
                value: Binding(
                    get: { brightness },
                    set: { setBrightnessFromOverlay($0) }
                ),
                isEnabled: !brightnessFollowsSystem,
                trackColor: readerChromeSecondaryTextColor.opacity(0.24),
                fillColor: readerAccentColor
            )

            Button {
                toggleBrightnessPositionFromOverlay()
            } label: {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .foregroundStyle(readerChromeTextColor)
            .accessibilityLabel("调整亮度条位置")
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 10)
        .frame(width: 46)
        .frame(minHeight: 232)
        .background {
            RoundedRectangle(cornerRadius: 6)
                .fill(readerChromeOverlayBackgroundColor)
        }
        .contentShape(RoundedRectangle(cornerRadius: 6))
    }

    var readerChromeOverlayBackgroundColor: Color {
        if readerChromeStyle.followsPage,
           let backgroundColorHex = readerChromeStyle.backgroundColorHex {
            return ReaderColor.color(backgroundColorHex).opacity(0.72)
        }
        return Color.black.opacity(0.28)
    }

    func toggleBrightnessFollowsSystemFromOverlay() {
        brightnessFollowsSystem.toggle()
        applyScreenBrightnessPreference()
        persistInteractionSettings()
    }

    func setBrightnessFromOverlay(_ value: Double) {
        brightness = min(max(value, 0.004), 1)
        if !brightnessFollowsSystem {
            ReaderScreenBrightness.set(brightness)
        }
        persistInteractionSettings()
    }

    func toggleBrightnessPositionFromOverlay() {
        brightnessViewOnTrailing.toggle()
        persistInteractionSettings()
    }

    var pageProgressControl: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                progressChapterButton(title: "上一章", systemImage: "backward.end", action: .previousPage)

                if progressBarBehavior == .chapter, canUseChapterProgress {
                    chapterProgressSlider
                } else {
                    pageProgressSlider
                }

                progressChapterButton(title: "下一章", systemImage: "forward.end", action: .nextPage)
            }

            HStack {
                Text(progressBarBehavior == .chapter ? "章节" : "页码")
                Spacer()
                Text(progressSummary)
                    .monospacedDigit()
            }
            .font(.caption2)
            .foregroundStyle(readerChromeSecondaryTextColor)
        }
    }

    func progressChapterButton(
        title: String,
        systemImage: String,
        action: ReaderNavigationAction
    ) -> some View {
        Button {
            navigateChapterBoundary(action)
        } label: {
            Label(title, systemImage: systemImage)
                .labelStyle(.titleAndIcon)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .buttonStyle(.plain)
        .font(.caption.weight(.semibold))
        .frame(minWidth: 58, alignment: action == .previousPage ? .leading : .trailing)
        .disabled(!canNavigateChapterBoundary(action))
    }

    var pageProgressSlider: some View {
        Slider(
            value: Binding(
                get: { pendingPageProgressIndex ?? Double(viewModel.pagingState.pageIndex) },
                set: { pendingPageProgressIndex = $0 }
            ),
            in: 0...Double(max(viewModel.pagingState.pageCount - 1, 0)),
            step: 1,
            onEditingChanged: { isEditing in
                if !isEditing {
                    commitPendingPageProgress()
                }
            }
        )
    }

    var chapterProgressSlider: some View {
        Slider(
            value: Binding(
                get: { pendingChapterProgressIndex ?? Double(currentReaderChapterIndex ?? 0) },
                set: { pendingChapterProgressIndex = $0 }
            ),
            in: 0...Double(max(chapters.count - 1, 0)),
            step: 1,
            onEditingChanged: { isEditing in
                if !isEditing {
                    commitPendingChapterProgress()
                }
            }
        )
    }

    var canUseChapterProgress: Bool {
        !chapters.isEmpty && onSelectChapter != nil
    }

    var progressSummary: String {
        if progressBarBehavior == .chapter, canUseChapterProgress {
            let index = Int((pendingChapterProgressIndex ?? Double(currentReaderChapterIndex ?? 0)).rounded())
            let clamped = min(max(index, 0), max(chapters.count - 1, 0))
            return "\(clamped + 1)/\(chapters.count)"
        }
        let index = Int((pendingPageProgressIndex ?? Double(viewModel.pagingState.pageIndex)).rounded())
        let clamped = min(max(index, 0), max(viewModel.pagingState.pageCount - 1, 0))
        return "\(clamped + 1)/\(viewModel.pagingState.pageCount)"
    }

    func chromeButton(
        title: String,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            chromeButtonLabel(title: title, systemImage: systemImage)
        }
        .buttonStyle(.plain)
    }

    var readAloudChromeButton: some View {
        chromeButtonLabel(title: "朗读", systemImage: readAloudIcon)
            .foregroundStyle(readerChromeTextColor)
            .gesture(
                LongPressGesture(minimumDuration: 0.45)
                    .exclusively(before: TapGesture())
                    .onEnded { value in
                        switch value {
                        case .first(let completed):
                            if completed {
                                activePanel = .readAloud
                            }
                        case .second(_):
                            toggleReadAloud()
                        }
                    }
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("朗读")
            .accessibilityHint("轻点开始、暂停或继续朗读，长按打开朗读设置")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction {
                toggleReadAloud()
            }
            .accessibilityAction(named: Text("朗读设置")) {
                activePanel = .readAloud
            }
    }

    func chromeButtonLabel(title: String, systemImage: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .semibold))
                .frame(height: 22)
            Text(title)
                .font(.caption2.weight(.semibold))
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }

    func readerQuickActionButton(
        title: String,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .frame(maxWidth: .infinity, minHeight: 34)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(readerChromeTextColor.opacity(0.10))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    func bookSearchResultMenu(safeAreaInsets: EdgeInsets) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)

            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    bookSearchMenuIconButton(
                        title: "上一条",
                        systemImage: "chevron.up",
                        disabled: isPreviousBookSearchResultDisabled
                    ) {
                        navigateBookSearchResult(offset: -1)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(bookSearchMenuInfo)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                        Text(bookSearchMenuResultInfo)
                            .font(.caption2)
                            .foregroundStyle(readerChromeSecondaryTextColor)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    bookSearchMenuIconButton(
                        title: "下一条",
                        systemImage: "chevron.down",
                        disabled: isNextBookSearchResultDisabled
                    ) {
                        navigateBookSearchResult(offset: 1)
                    }
                }

                HStack(spacing: 10) {
                    bookSearchMenuTextButton(title: "结果", systemImage: "list.bullet") {
                        activePanel = .search
                    }
                    bookSearchMenuTextButton(title: "主菜单", systemImage: "menucard") {
                        openMainMenuFromBookSearch()
                    }
                    bookSearchMenuTextButton(title: "退出", systemImage: "xmark.circle") {
                        exitBookSearchMenu()
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, max(safeAreaInsets.bottom, 10))
            .foregroundStyle(readerChromeTextColor)
            .background {
                readerChromeBackground
            }
        }
        .ignoresSafeArea(.container, edges: .bottom)
    }

    func bookSearchMenuIconButton(
        title: String,
        systemImage: String,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .font(.system(size: 16, weight: .bold))
                .frame(width: 34, height: 34)
                .background(
                    Circle()
                        .fill(readerChromeTextColor.opacity(disabled ? 0.05 : 0.12))
                )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityLabel(title)
    }

    func bookSearchMenuTextButton(
        title: String,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .frame(maxWidth: .infinity, minHeight: 32)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(readerChromeTextColor.opacity(0.10))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    func panelContent(_ panel: ReaderControlPanel) -> some View {
        switch panel {
        case .bookInfo:
            bookInfoPanel
        case .sourceActions:
            sourceActionsPanel
        case .chapters:
            chapterListPanel
        case .search:
            searchPanel
        case .textSelection:
            textSelectionPanel
        case .readAloud:
            readAloudPanel
        case .autoPage:
            autoPagePanel
        case .bookmarks:
            bookmarksPanel
        case .offlineCache:
            offlineCachePanel
        case .currentChapterLink:
            currentChapterLinkPanel
        case .currentChapterWeb:
            currentChapterWebPanel
        case .localTextCharset:
            localTextCharsetPanel
        case .simulatedReading:
            simulatedReadingPanel
        case .dictionary:
            dictionaryPanel
        case .replaces:
            replacePanel
        case .contentEdit:
            contentEditPanel
        case .quickReplaceRule:
            quickReplaceRulePanel
        case .style:
            stylePanel
        case .pageTurn:
            pageTurnPanel
        case .help:
            readerHelpPanel
        case .more:
            morePanel
        }
    }

    var searchPanel: some View {
        Form {
            Section("当前章节") {
                TextField("搜索关键词", text: Binding(
                    get: { viewModel.searchQuery },
                    set: { query in
                        updateSearchQuery(query)
                    }
                ))
                .disableAutocorrection(true)

                HStack(spacing: 12) {
                    Button {
                        viewModel.selectPreviousSearchMatch()
                    } label: {
                        Label("上一条", systemImage: "chevron.up")
                    }
                    .disabled(viewModel.searchMatches.isEmpty)

                    Button {
                        viewModel.selectNextSearchMatch()
                    } label: {
                        Label("下一条", systemImage: "chevron.down")
                    }
                    .disabled(viewModel.searchMatches.isEmpty)

                    Spacer()

                    Button("清除") {
                        viewModel.clearSearch()
                    }
                    .disabled(viewModel.searchQuery.isEmpty)
                }

                Text(searchSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("书内搜索") {
                Toggle("正则表达式", isOn: $bookSearchUsesRegex)
                    .disabled(isBookSearching)

                Button {
                    saveReaderJumpStartPositionIfNeeded()
                    onSearchBookContent?(searchQueryText, bookSearchUsesRegex)
                } label: {
                    Label(isBookSearching ? "正在搜索整本书" : "搜索整本书", systemImage: "text.magnifyingglass")
                }
                .disabled(searchQueryText.isEmpty || isBookSearching || onSearchBookContent == nil)

                if isBookSearching {
                    Button(role: .cancel) {
                        onCancelBookSearch?()
                    } label: {
                        Label("停止搜索", systemImage: "stop.circle")
                    }
                    .disabled(onCancelBookSearch == nil)
                }

                if searchRestoreCoordinator.canRestore {
                    Button {
                        restoreReaderJumpStartPosition()
                    } label: {
                        Label("恢复跳转前位置", systemImage: "arrow.uturn.backward")
                    }
                }

                HStack(spacing: 8) {
                    if isBookSearching {
                        ProgressView()
                    }
                    Text(bookSearchSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("当前章节结果") {
                if searchQueryText.isEmpty {
                    Text("输入关键词后显示当前章节命中。")
                        .foregroundStyle(.secondary)
                } else if viewModel.searchMatches.isEmpty {
                    Text("未找到结果")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(viewModel.searchMatches.enumerated()), id: \.element.id) { index, match in
                        Button {
                            selectCurrentChapterSearchMatch(index: index)
                        } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(match.preview)
                                        .foregroundStyle(.primary)
                                        .lineLimit(2)
                                    Text("第 \(match.pageIndex + 1) 页 · 位置 \(match.characterOffset)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if viewModel.selectedSearchMatchIndex == index {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(.tint)
                                }
                            }
                        }
                    }
                }
            }

            Section("书内结果") {
                if searchQueryText.isEmpty {
                    Text("输入关键词后可搜索已缓存章节。")
                        .foregroundStyle(.secondary)
                } else if visibleBookSearchResults.isEmpty {
                    Text(isBookSearching ? "正在查找..." : "暂无书内结果")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(visibleBookSearchResults) { result in
                        Button {
                            selectBookSearchResult(result)
                        } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(result.preview)
                                        .foregroundStyle(.primary)
                                        .lineLimit(2)
                                    Text("\(result.chapterTitle) · 位置 \(result.characterOffset)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if selectedBookSearchResultID == result.id {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(.tint)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    var searchQueryText: String {
        viewModel.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var visibleBookSearchResults: [ReaderContentSearchResult] {
        bookSearchResults.filter { $0.query == searchQueryText && $0.isRegex == bookSearchUsesRegex }
    }

    var selectedBookSearchResultIndex: Int? {
        bookSearchMenuNavigationPolicy.selectedIndex(
            selectedID: selectedBookSearchResultID,
            results: visibleBookSearchResults
        )
    }

    var selectedBookSearchResult: ReaderContentSearchResult? {
        guard let selectedBookSearchResultIndex,
              visibleBookSearchResults.indices.contains(selectedBookSearchResultIndex) else {
            return nil
        }
        return visibleBookSearchResults[selectedBookSearchResultIndex]
    }

    var showsBookSearchMenu: Bool {
        !searchQueryText.isEmpty
            && activePanel == nil
            && !viewModel.pagingState.isControlsVisible
            && selectedBookSearchResult != nil
    }

    var isPreviousBookSearchResultDisabled: Bool {
        (selectedBookSearchResultIndex ?? 0) <= 0
    }

    var isNextBookSearchResultDisabled: Bool {
        guard let selectedBookSearchResultIndex else {
            return true
        }
        return selectedBookSearchResultIndex >= visibleBookSearchResults.count - 1
    }

    var bookSearchMenuInfo: String {
        let currentTitle = currentChapter?.title
            ?? viewModel.result.chapterTitle
            ?? "当前章节"
        let searchingSuffix = isBookSearching ? " · 搜索中" : ""
        return "搜索结果: \(visibleBookSearchResults.count) / 当前章节: \(currentTitle)\(searchingSuffix)"
    }

    var bookSearchMenuResultInfo: String {
        guard let selectedBookSearchResult,
              let selectedBookSearchResultIndex else {
            return bookSearchSummary
        }
        return "\(selectedBookSearchResultIndex + 1)/\(visibleBookSearchResults.count) · \(selectedBookSearchResult.chapterTitle) · 位置 \(selectedBookSearchResult.characterOffset)"
    }

    var searchSummary: String {
        guard !searchQueryText.isEmpty else {
            return "搜索范围：当前章节"
        }
        guard !viewModel.searchMatches.isEmpty else {
            return "0 个结果"
        }
        let selected = (viewModel.selectedSearchMatchIndex ?? 0) + 1
        return "\(selected)/\(viewModel.searchMatches.count) · 当前章节"
    }

    var bookSearchSummary: String {
        guard !searchQueryText.isEmpty else {
            return "搜索范围：已缓存章节"
        }
        let count = visibleBookSearchResults.count
        let modeSuffix = bookSearchUsesRegex ? " · 正则" : ""
        if isBookSearching {
            return count == 0 ? "正在逐章搜索\(modeSuffix)" : "已找到 \(count) 个结果，继续搜索中\(modeSuffix)"
        }
        return count == 0 ? "未搜索或无结果\(modeSuffix)" : "\(count) 个书内结果\(modeSuffix)"
    }

    func searchSelectedTextInBook() {
        guard let selection = viewModel.selectedTextSelection else {
            return
        }
        let query = ReaderSelectedTextNormalizer.normalized(selection.text)
        guard !query.isEmpty else {
            return
        }
        saveReaderJumpStartPositionIfNeeded()
        viewModel.updateSearch(query: query)
        onSearchBookContent?(query, bookSearchUsesRegex)
        finishTextSelectionMenuAction(nextPanel: .search)
    }

    func closeActivePanel() {
        if activePanel == .contentEdit {
            autosaveContentEditIfNeeded()
        }
        guard activePanel == .search, searchRestoreCoordinator.canRestore else {
            activePanel = nil
            return
        }
        showsSearchRestorePrompt = true
    }

    func updateSearchQuery(_ query: String) {
        let previousQuery = searchQueryText
        if previousQuery.isEmpty && !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            saveReaderJumpStartPositionIfNeeded()
        }
        viewModel.updateSearch(query: query)
    }

    func setPageProgressIndex(_ pageIndex: Int) {
        pendingPageProgressIndex = nil
        guard pageIndex != viewModel.pagingState.pageIndex else {
            return
        }
        saveReaderJumpStartPositionIfNeeded()
        viewModel.setPageIndex(pageIndex)
    }

    func handleReaderCloseAction() {
        switch closeActionPolicy.action(
            hasJumpRestorePoint: searchRestoreCoordinator.canRestore,
            isReadAloudPlaying: readAloudController.status == .playing,
            isAutoPageEnabled: autoPageEnabled
        ) {
        case .promptRestore:
            showsSearchRestorePrompt = true
        case .pauseReadAloud:
            readAloudController.pause()
        case .stopAutoPage:
            stopAutoPage()
        case .close:
            onClose?()
        }
    }

    func saveReaderJumpStartPositionIfNeeded() {
        guard let currentReaderChapterIndex else {
            return
        }
        searchRestoreCoordinator.saveStartPositionIfNeeded(
            viewModel.positionSnapshot(
                chapterIndex: currentReaderChapterIndex,
                bookAuthor: bookInfo?.author
            )
        )
    }

    func selectCurrentChapterSearchMatch(index: Int) {
        saveReaderJumpStartPositionIfNeeded()
        viewModel.selectSearchMatch(index: index)
        activePanel = nil
    }

    func refreshSelectedBookSearchResult() {
        selectedBookSearchResultID = bookSearchMenuNavigationPolicy.selectedID(
            previousID: selectedBookSearchResultID,
            results: visibleBookSearchResults
        )
    }

    func selectBookSearchResult(
        _ result: ReaderContentSearchResult,
        keepsSearchMenuVisible: Bool = true
    ) {
        saveReaderJumpStartPositionIfNeeded()
        selectedBookSearchResultID = keepsSearchMenuVisible ? result.id : nil
        onSelectBookSearchResult?(result)
        if isBookSearchResultInCurrentReaderChapter(result) {
            viewModel.setCharacterOffset(result.characterOffset)
        }
        activePanel = nil
    }

    func navigateBookSearchResult(offset: Int) {
        guard let index = bookSearchMenuNavigationPolicy.navigationIndex(
            selectedID: selectedBookSearchResultID,
            results: visibleBookSearchResults,
            offset: offset
        ),
              visibleBookSearchResults.indices.contains(index) else {
            return
        }
        selectBookSearchResult(visibleBookSearchResults[index])
    }

    func openMainMenuFromBookSearch() {
        activePanel = nil
        viewModel.clearTextSelection()
        if !viewModel.pagingState.isControlsVisible {
            _ = navigate(.toggleControls)
        }
    }

    func exitBookSearchMenu() {
        discardReaderJumpStartPosition()
    }

    func restoreReaderJumpStartPosition() {
        guard let snapshot = searchRestoreCoordinator.restore() else {
            return
        }
        onCancelBookSearch?()
        selectedBookSearchResultID = nil
        viewModel.clearSearch()
        if snapshot.chapterIndex == currentReaderChapterIndex {
            viewModel.setCharacterOffset(snapshot.chapterPosition)
        } else if let onRestoreReaderJumpStartPosition {
            onRestoreReaderJumpStartPosition(snapshot)
        } else if chapters.indices.contains(snapshot.chapterIndex), let onSelectChapter {
            onSelectChapter(chapters[snapshot.chapterIndex])
        }
        activePanel = nil
    }

    func discardReaderJumpStartPosition() {
        searchRestoreCoordinator.discard()
        onCancelBookSearch?()
        selectedBookSearchResultID = nil
        viewModel.clearSearch()
        activePanel = nil
    }

    func isBookSearchResultInCurrentReaderChapter(_ result: ReaderContentSearchResult) -> Bool {
        if let resultURL = result.chapterURL?.trimmingCharacters(in: .whitespacesAndNewlines),
           let currentURL = currentChapter?.url?.trimmingCharacters(in: .whitespacesAndNewlines),
           !resultURL.isEmpty,
           resultURL == currentURL {
            return true
        }
        if result.chapterIndex == currentReaderChapterIndex || result.chapterIndex == currentChapter?.order {
            return true
        }
        return result.chapterTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            == currentChapter?.title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var textSelectionPanel: some View {
        Form {
            Section("选中文本") {
                if let selection = viewModel.selectedTextSelection {
                    Text(selection.text)
                        .lineLimit(4)
                    Text("第 \(selection.pageIndex + 1) 页 · 位置 \(selection.characterOffset)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("长按正文行后可操作选中文本。")
                        .foregroundStyle(.secondary)
                }
            }

            Section("操作") {
                textSelectionPrimaryActions
            }

            if textSelectionMenuPolicy.showsAllActions(
                settings: currentInteractionSettings(),
                transientExpanded: textSelectionMenuShowsMore
            ) {
                Section("更多操作") {
                    textSelectionMoreActions
                }
            } else {
                Section("更多") {
                    Button {
                        textSelectionMenuShowsMore = true
                    } label: {
                        Label("更多操作", systemImage: "ellipsis.circle")
                    }
                    .disabled(viewModel.selectedTextSelection == nil)
                }
            }
        }
        .onDisappear {
            if !expandTextMenu {
                textSelectionMenuShowsMore = false
            }
        }
    }

    func finishTextSelectionMenuAction(nextPanel: ReaderControlPanel? = nil) {
        if textSelectionMenuPolicy.clearsSelectionAfterAction() {
            viewModel.clearTextSelection()
        }
        textSelectionMenuShowsMore = false
        activePanel = nextPanel
    }

    func openBookmarkEditor(draft: ReaderBookmarkEditorDraft?) {
        guard let draft else {
            return
        }
        editingBookmarkDraft = draft
        showsBookmarkEditor = true
    }

    @ViewBuilder
    var textSelectionPrimaryActions: some View {
        Button {
            guard let selection = viewModel.selectedTextSelection else {
                return
            }
            openQuickReplaceRule(pattern: selection.text)
            finishTextSelectionMenuAction(nextPanel: .quickReplaceRule)
        } label: {
            Label("创建净化规则", systemImage: "wand.and.stars")
        }
        .disabled(viewModel.selectedTextSelection == nil || onCreateReplaceRule == nil)

        Button {
            guard let selection = viewModel.selectedTextSelection else {
                return
            }
            ReaderClipboard.copy(selection.text)
            finishTextSelectionMenuAction()
        } label: {
            Label("复制", systemImage: "doc.on.doc")
        }
        .disabled(viewModel.selectedTextSelection == nil)

        Button {
            guard let selection = viewModel.selectedTextSelection else {
                return
            }
            openBookmarkEditor(draft: onAddSelectionBookmark?(selection.text, selection.characterOffset))
            finishTextSelectionMenuAction()
        } label: {
            Label("添加选文书签", systemImage: "bookmark")
        }
        .disabled(viewModel.selectedTextSelection == nil || onAddSelectionBookmark == nil)

        Button {
            guard let selection = viewModel.selectedTextSelection else {
                return
            }
            startReadAloudForSelectedText(selection)
            finishTextSelectionMenuAction()
        } label: {
            Label(contentSelectSpeakModeActionTitle, systemImage: "speaker.wave.2")
        }
        .disabled(viewModel.selectedTextSelection == nil)

        Button {
            guard let selection = viewModel.selectedTextSelection else {
                return
            }
            onLookupDictionary?(selection.text)
            finishTextSelectionMenuAction(nextPanel: .dictionary)
        } label: {
            Label("词典查询", systemImage: "book")
        }
        .disabled(viewModel.selectedTextSelection == nil || onLookupDictionary == nil)
    }

    @ViewBuilder
    var textSelectionMoreActions: some View {
        Button {
            guard let selection = viewModel.selectedTextSelection else {
                return
            }
            updateSearchQuery(ReaderSelectedTextNormalizer.normalized(selection.text))
            finishTextSelectionMenuAction(nextPanel: .search)
        } label: {
            Label("在本章搜索", systemImage: "magnifyingglass")
        }
        .disabled(viewModel.selectedTextSelection == nil)

        Button {
            searchSelectedTextInBook()
        } label: {
            Label("搜索整本书", systemImage: "text.magnifyingglass")
        }
        .disabled(
            viewModel.selectedTextSelection == nil
                || onSearchBookContent == nil
                || isBookSearching
        )

        if let selection = viewModel.selectedTextSelection {
            Button {
                openSelectionExternally(selection.text)
                finishTextSelectionMenuAction()
            } label: {
                Label(selectionExternalActionTitle(for: selection.text), systemImage: "safari")
            }

            ShareLink(item: selection.text) {
                Label("分享", systemImage: "square.and.arrow.up")
            }
            .simultaneousGesture(TapGesture().onEnded {
                finishTextSelectionMenuAction()
            })
        } else {
            Label("网页搜索", systemImage: "safari")
                .foregroundStyle(.secondary)
            Label("分享", systemImage: "square.and.arrow.up")
                .foregroundStyle(.secondary)
        }

        Button {
            updateContentSelectSpeakMode(contentSelectSpeakMode.toggled)
        } label: {
            Label("切换为\(contentSelectSpeakModeTitle(contentSelectSpeakMode.toggled))", systemImage: "arrow.triangle.2.circlepath")
        }
        .disabled(!textSelectionEnabled)

        Button {
            guard let selection = viewModel.selectedTextSelection else {
                return
            }
            startReadAloudFromSelection(selection)
            finishTextSelectionMenuAction()
        } label: {
            Label("从此处朗读", systemImage: "play.circle")
        }
        .disabled(viewModel.selectedTextSelection == nil)

        Button(role: .cancel) {
            viewModel.clearTextSelection()
            activePanel = nil
        } label: {
            Label("取消选择", systemImage: "xmark")
        }
        .disabled(viewModel.selectedTextSelection == nil)
    }

    var readAloudPanel: some View {
        Form {
            Section("状态") {
                HStack {
                    Label(readAloudController.statusTitle, systemImage: readAloudIcon)
                    Spacer()
                    Text(readAloudProgressText)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                if let current = readAloudController.queue.currentUtterance {
                    Text(current.text)
                        .font(.body)
                        .lineLimit(3)
                }
                if let plan = readAloudController.currentTtsAudioPlaybackPlan {
                    HStack {
                        Label("HTTP TTS", systemImage: "dot.radiowaves.left.and.right")
                        Spacer()
                        Text(readAloudTtsPlanStatusText(plan))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                if let error = readAloudController.lastErrorMessage {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                if !readAloudController.isAvailable {
                    Text("当前平台不支持系统朗读。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("控制") {
                HStack(spacing: 18) {
                    Button {
                        readAloudNavigateChapter(offset: -1)
                    } label: {
                        Label("上一章", systemImage: "backward.end.circle")
                    }
                    .disabled(!canReadAloudNavigatePreviousChapter)

                    Spacer(minLength: 8)

                    Button {
                        readAloudNavigateChapter(offset: 1)
                    } label: {
                        Label("下一章", systemImage: "forward.end.circle")
                    }
                    .disabled(!canReadAloudNavigateNextChapter)
                }

                HStack(spacing: 18) {
                    Button {
                        readAloudController.previous()
                    } label: {
                        Label("上一段", systemImage: "backward.end")
                    }
                    .disabled(readAloudController.queue.currentIndex == nil)

                    Button {
                        toggleReadAloud()
                    } label: {
                        Label(readAloudPrimaryTitle, systemImage: readAloudIcon)
                    }

                    Button {
                        readAloudController.next()
                    } label: {
                        Label("下一段", systemImage: "forward.end")
                    }
                    .disabled(readAloudController.queue.currentIndex == nil)

                    Button(role: .destructive) {
                        stopReadAloud(trigger: .panel)
                    } label: {
                        Label("停止", systemImage: "stop.circle")
                    }
                    .disabled(readAloudController.status == .idle)
                }
                .labelStyle(.iconOnly)

                Button {
                    startReadAloud(scope: .currentPage)
                } label: {
                    Label("朗读当前页", systemImage: "doc.text")
                }

                Button {
                    startReadAloud(scope: .chapterFromCurrentPage)
                } label: {
                    Label("从当前页朗读本章", systemImage: "text.book.closed")
                }
            }

            Section("导航") {
                Button {
                    activePanel = .chapters
                } label: {
                    Label("目录", systemImage: "list.bullet.rectangle")
                }
                .disabled(chapters.isEmpty || onSelectChapter == nil)

                Button {
                    activePanel = nil
                    if !viewModel.pagingState.isControlsVisible {
                        _ = navigate(.toggleControls)
                    }
                } label: {
                    Label("主菜单", systemImage: "menucard")
                }
            }

            Section("设置") {
                Toggle(isOn: Binding(
                    get: { readAloudByPage },
                    set: { enabled in
                        updateReadAloudByPage(enabled)
                    }
                )) {
                    Label("按页朗读", systemImage: "doc.text")
                }

                Toggle(isOn: Binding(
                    get: { streamReadAloudAudio },
                    set: { enabled in
                        updateStreamReadAloudAudio(enabled)
                    }
                )) {
                    Label("边下边播 HTTP TTS", systemImage: "dot.radiowaves.left.and.right")
                }

                Toggle(isOn: Binding(
                    get: { readAloudByMediaButton },
                    set: { enabled in
                        updateReadAloudByMediaButton(enabled)
                    }
                )) {
                    Label("耳机按键启动朗读", systemImage: "headphones")
                }

                Toggle(isOn: Binding(
                    get: { mediaButtonPerNext },
                    set: { enabled in
                        updateMediaButtonPerNext(enabled)
                    }
                )) {
                    Label("媒体上一首/下一首切换章节", systemImage: "forward.end.alt")
                }

                Toggle(isOn: Binding(
                    get: { readAloudWakeLock },
                    set: { enabled in
                        updateReadAloudWakeLock(enabled)
                    }
                )) {
                    Label("朗读时保持亮屏", systemImage: "lock.display")
                }

                Toggle(isOn: Binding(
                    get: { ignoreAudioFocus },
                    set: { enabled in
                        updateIgnoreAudioFocus(enabled)
                    }
                )) {
                    Label("忽略音频焦点", systemImage: "speaker.slash")
                }

                Toggle(isOn: Binding(
                    get: { pauseReadAloudWhilePhoneCalls },
                    set: { enabled in
                        updatePauseReadAloudWhilePhoneCalls(enabled)
                    }
                )) {
                    Label("来电时暂停朗读", systemImage: "phone.down")
                }
                .disabled(!ignoreAudioFocus)
            }

            Section("语速") {
                Toggle(isOn: Binding(
                    get: { readAloudFollowsSystemRate },
                    set: { enabled in
                        updateReadAloudFollowsSystemRate(enabled)
                    }
                )) {
                    Label("跟随系统语速", systemImage: "speaker.wave.2")
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("语速")
                        Spacer()
                        Text(readAloudRateText)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: Binding(
                        get: { readAloudRate },
                        set: { value in
                            updateReadAloudRate(value)
                        }
                    ), in: 0.5...2, step: 0.1)
                    .disabled(readAloudFollowsSystemRate)
                }
            }

            Section("定时") {
                Stepper(
                    value: Binding(
                        get: { readAloudController.sleepTimerMinutes },
                        set: { value in
                            updateReadAloudSleepTimer(value)
                        }
                    ),
                    in: 0...180,
                    step: 5
                ) {
                    Text(readAloudTimerText)
                }

                Menu {
                    ForEach(ReaderReadAloudTimerPreset.androidOptions, id: \.self) { minutes in
                        Button {
                            updateReadAloudSleepTimer(minutes)
                        } label: {
                            Label(
                                ReaderReadAloudTimerPreset.title(for: minutes),
                                systemImage: readAloudController.sleepTimerMinutes == minutes
                                    ? "checkmark.circle.fill"
                                    : "timer"
                            )
                        }
                    }
                } label: {
                    Label("设定时间", systemImage: "timer")
                }
            }
        }
    }

    var readAloudPrimaryTitle: String {
        switch readAloudController.status {
        case .playing:
            return "暂停"
        case .paused:
            return "继续"
        case .idle, .finished:
            return "播放"
        }
    }

    var readAloudProgressText: String {
        guard let currentIndex = readAloudController.queue.currentIndex else {
            return "0/0"
        }
        return "\(currentIndex + 1)/\(readAloudController.queue.utterances.count)"
    }

    var readAloudTimerText: String {
        readAloudController.sleepTimerMinutes == 0
            ? "不定时"
            : "\(readAloudController.sleepTimerMinutes) 分钟后停止"
    }

    var readAloudRateText: String {
        readAloudFollowsSystemRate ? "系统" : String(format: "%.1fx", readAloudRate)
    }

    func readAloudTtsPlanStatusText(_ plan: TtsAudioPlaybackPlan) -> String {
        let mode = plan.mode == .stream ? "流式" : "缓存"
        return "\(mode) · \(plan.items.count) 段"
    }

    var effectiveReadAloudRate: Double {
        ReaderReadAloudRatePolicy.effectiveRate(
            customRate: readAloudRate,
            followsSystem: readAloudFollowsSystemRate
        )
    }

    func updateReadAloudRate(_ rate: Double) {
        readAloudRate = min(max(rate, 0.5), 2)
        readAloudController.setRate(effectiveReadAloudRate)
        persistInteractionSettings()
    }

    func updateReadAloudFollowsSystemRate(_ enabled: Bool) {
        readAloudFollowsSystemRate = enabled
        readAloudController.setRate(effectiveReadAloudRate)
        persistInteractionSettings()
    }

    func updateReadAloudSleepTimer(_ minutes: Int) {
        readAloudController.setSleepTimerMinutes(minutes)
        persistInteractionSettings()
    }

    func updateReadAloudByPage(_ enabled: Bool) {
        readAloudByPage = enabled
        persistInteractionSettings()
        reloadReadAloudAfterConfigurationChange(
            scope: ReaderReadAloudScope.defaultScope(readAloudByPage: enabled)
        )
    }

    func updateStreamReadAloudAudio(_ enabled: Bool) {
        streamReadAloudAudio = enabled
        persistInteractionSettings()
        reloadReadAloudAfterConfigurationChange(
            scope: activeReadAloudScope ?? ReaderReadAloudScope.defaultScope(readAloudByPage: readAloudByPage)
        )
    }

    func reloadReadAloudAfterConfigurationChange(scope: ReaderReadAloudScope) {
        let status = readAloudController.status
        guard readAloudConfigurationReloadPolicy.shouldReload(status: status) else {
            return
        }
        startReadAloud(
            scope: scope,
            startsPaused: readAloudConfigurationReloadPolicy.startsPaused(afterReloading: status)
        )
    }

    func updateReadAloudByMediaButton(_ enabled: Bool) {
        readAloudByMediaButton = enabled
        persistInteractionSettings()
    }

    func updateMediaButtonPerNext(_ enabled: Bool) {
        mediaButtonPerNext = enabled
        persistInteractionSettings()
    }

    func updateReadAloudWakeLock(_ enabled: Bool) {
        readAloudWakeLock = enabled
        refreshScreenIdleTimer()
        persistInteractionSettings()
    }

    func updateIgnoreAudioFocus(_ enabled: Bool) {
        ignoreAudioFocus = enabled
        readAloudInterruptionState = ReaderReadAloudInterruptionState()
        persistInteractionSettings()
    }

    func updatePauseReadAloudWhilePhoneCalls(_ enabled: Bool) {
        pauseReadAloudWhilePhoneCalls = enabled
        readAloudInterruptionState.shouldResumeOnCallIdle = false
        persistInteractionSettings()
    }

    func handleReadAloudInterruption(_ event: ReaderReadAloudInterruptionEvent) {
        let effectiveEvent = effectiveReadAloudInterruptionEvent(event)
        let decision = readAloudInterruptionPolicy.decision(
            for: effectiveEvent,
            status: readAloudController.status,
            ignoreAudioFocus: ignoreAudioFocus,
            pauseReadAloudWhilePhoneCalls: pauseReadAloudWhilePhoneCalls,
            state: &readAloudInterruptionState
        )
        switch decision {
        case .none:
            break
        case .pause:
            readAloudController.pause()
        case .resume:
            readAloudController.resume()
        }
    }

    func effectiveReadAloudInterruptionEvent(
        _ event: ReaderReadAloudInterruptionEvent
    ) -> ReaderReadAloudInterruptionEvent {
        guard readAloudInterruptionPolicy.observesPhoneCalls(
            ignoreAudioFocus: ignoreAudioFocus,
            pauseReadAloudWhilePhoneCalls: pauseReadAloudWhilePhoneCalls
        ) else {
            return event
        }
        switch event {
        case .audioFocusTransientLoss, .audioFocusLoss:
            return .phoneRinging
        case .audioFocusGain, .audioFocusEnded:
            return .phoneIdle
        case .audioFocusTransientCanDuck, .phoneRinging, .phoneIdle, .phoneOffhook:
            return event
        }
    }

    func handleReadAloudRemoteCommand(_ command: SpeechRemoteCommand) {
        switch command {
        case .play:
            if readAloudController.status == .paused {
                readAloudController.resume()
            } else if readAloudRemoteCommandPolicy.canStartReadAloud(
                command: command,
                status: readAloudController.status,
                readAloudByMediaButton: readAloudByMediaButton
            ) {
                startReadAloud(scope: ReaderReadAloudScope.defaultScope(readAloudByPage: readAloudByPage))
            }
        case .pause:
            readAloudController.pause()
        case .stop:
            stopReadAloud()
        case .previous:
            handleReadAloudRemoteNavigation(offset: -1)
        case .next:
            handleReadAloudRemoteNavigation(offset: 1)
        case .seekBackward:
            readAloudController.previous()
        case .seekForward:
            readAloudController.next()
        }
    }

    func handleReadAloudRemoteNavigation(offset: Int) {
        let command: SpeechRemoteCommand = offset < 0 ? .previous : .next
        switch readAloudRemoteCommandPolicy.navigationTarget(
            for: command,
            mediaButtonPerNext: mediaButtonPerNext
        ) {
        case .chapter:
            readAloudNavigateChapter(offset: offset)
        case .paragraph:
            navigateReadAloudParagraphIfActive(offset: offset)
        case .none:
            break
        }
    }

    func updateTextSelectionEnabled(_ enabled: Bool) {
        textSelectionEnabled = enabled
        if !enabled {
            viewModel.clearTextSelection()
            if activePanel == .textSelection {
                activePanel = nil
            }
        }
        persistInteractionSettings()
    }

    var canReadAloudNavigatePreviousChapter: Bool {
        readAloudTargetChapter(offset: -1) != nil
    }

    var canReadAloudNavigateNextChapter: Bool {
        readAloudTargetChapter(offset: 1) != nil
    }

    func readAloudTargetChapter(offset: Int) -> SourceChapter? {
        guard onSelectChapter != nil,
              !isChapterNavigationBusy,
              let currentReaderChapterIndex,
              !chapters.isEmpty else {
            return nil
        }
        let targetIndex = currentReaderChapterIndex + offset
        guard chapters.indices.contains(targetIndex) else {
            return nil
        }
        return chapters[targetIndex]
    }

    func readAloudNavigateChapter(offset: Int) {
        guard let targetChapter = readAloudTargetChapter(offset: offset),
              let onSelectChapter else {
            return
        }
        let shouldResume = ReaderReadAloudContinuation.shouldResumeAfterChapterNavigation(
            status: readAloudController.status,
            scope: activeReadAloudScope
        )
        pendingReadAloudContinuationRevision = nil
        pendingReadAloudChapterNavigationRevision = shouldResume ? viewModel.documentRevision : nil
        if !shouldResume {
            activeReadAloudScope = nil
        }
        if readAloudController.status != .idle {
            readAloudController.stop()
        }
        onSelectChapter(targetChapter)
        scheduleNextAutoPage()
    }

    func toggleReadAloud() {
        stopAutoPageForReadAloud()
        switch readAloudController.status {
        case .playing:
            readAloudController.pause()
        case .paused:
            readAloudController.resume()
        case .idle, .finished:
            startReadAloud(scope: ReaderReadAloudScope.defaultScope(readAloudByPage: readAloudByPage))
        }
    }

    func toggleReadAloudFromTapAction() {
        switch readAloudTapTogglePolicy.decision(for: readAloudController.status) {
        case .pause:
            readAloudController.pause()
        case .resume:
            readAloudController.resume()
        case .none:
            break
        }
    }

    func navigateReadAloudParagraphIfActive(offset: Int) {
        guard readAloudParagraphNavigationPolicy.canNavigate(status: readAloudController.status) else {
            return
        }
        if offset < 0 {
            readAloudController.previous()
        } else {
            readAloudController.next()
        }
    }

    func startReadAloud(scope: ReaderReadAloudScope, startsPaused: Bool = false) {
        stopAutoPageForReadAloud()
        activeReadAloudScope = scope
        pendingReadAloudContinuationRevision = nil
        pendingReadAloudChapterNavigationRevision = nil
        let utterances = viewModel.readAloudUtterances(
            scope: scope,
            config: readAloudController.config
        )
        readAloudController.play(
            utterances,
            ttsAudioPlaybackPlan: readAloudTtsAudioPlan(
                for: utterances,
                includesNextChapterPreload: scope == .chapterFromCurrentPage
            ),
            startsPaused: startsPaused
        )
    }

    var contentSelectSpeakModeActionTitle: String {
        contentSelectSpeakModeTitle(contentSelectSpeakMode)
    }

    func contentSelectSpeakModeTitle(_ mode: ReaderContentSelectSpeakMode) -> String {
        switch mode {
        case .selection:
            return "朗读选中"
        case .fromSelection:
            return "从此处朗读"
        }
    }

    func startReadAloud(selection: ReaderTextSelection) {
        stopAutoPageForReadAloud()
        activeReadAloudScope = nil
        pendingReadAloudContinuationRevision = nil
        pendingReadAloudChapterNavigationRevision = nil
        let utterances = [
            readAloudController.config.utterance(
                id: "reader-selection:\(selection.pageIndex):\(selection.lineIndex):\(selection.characterOffset)",
                title: currentChapter?.title ?? viewModel.result.chapterTitle,
                text: selection.text
            )
        ]
        readAloudController.play(
            utterances,
            ttsAudioPlaybackPlan: readAloudTtsAudioPlan(for: utterances)
        )
    }

    func startReadAloudForSelectedText(_ selection: ReaderTextSelection) {
        switch contentSelectSpeakMode {
        case .selection:
            startReadAloud(selection: selection)
        case .fromSelection:
            startReadAloudFromSelection(selection)
        }
    }

    func startReadAloudFromSelection(_ selection: ReaderTextSelection) {
        stopAutoPageForReadAloud()
        activeReadAloudScope = .chapterFromCurrentPage
        pendingReadAloudContinuationRevision = nil
        pendingReadAloudChapterNavigationRevision = nil
        let utterances = viewModel.readAloudUtterances(
            from: selection,
            config: readAloudController.config
        )
        readAloudController.play(
            utterances,
            ttsAudioPlaybackPlan: readAloudTtsAudioPlan(
                for: utterances,
                includesNextChapterPreload: true
            )
        )
    }

    func readAloudTtsAudioPlan(
        for utterances: [SpeechUtterance],
        includesNextChapterPreload: Bool = false
    ) -> TtsAudioPlaybackPlan? {
        ReaderReadAloudTtsAudioPlanner().plan(
            engines: ttsEngines,
            utterances: utterances,
            streamReadAloudAudio: streamReadAloudAudio,
            preloadOnlyUtterances: includesNextChapterPreload ? nextReadAloudPreloadUtterances : []
        )
    }

    var nextReadAloudPreloadUtterances: [SpeechUtterance] {
        nextReadAloudPreloadSegments.map { segment in
            readAloudController.config.utterance(
                id: segment.id,
                title: segment.title,
                text: segment.text
            )
        }
    }

    func updateContentSelectSpeakMode(_ mode: ReaderContentSelectSpeakMode) {
        contentSelectSpeakMode = mode
        persistInteractionSettings()
    }

    func stopAutoPageForReadAloud() {
        stopAutoPage()
    }

    func followReadAloudPosition() {
        guard readAloudController.status == .playing || readAloudController.status == .paused else {
            return
        }
        if viewModel.followReadAloudUtteranceID(readAloudController.currentUtteranceID) {
            scheduleNextAutoPage()
        }
    }

    func handleReadAloudStatusChange() {
        refreshScreenIdleTimer()
        switch readAloudController.status {
        case .finished:
            continueReadAloudToNextChapterIfNeeded()
        case .idle:
            if pendingReadAloudChapterNavigationRevision == nil {
                activeReadAloudScope = nil
            }
            pendingReadAloudContinuationRevision = nil
        case .playing, .paused:
            break
        }
    }

    func continueReadAloudToNextChapterIfNeeded() {
        guard ReaderReadAloudContinuation.shouldContinueAfterQueueFinished(
            scope: activeReadAloudScope,
            lastUtteranceID: readAloudController.queue.utterances.last?.id,
            canMoveNextChapter: canNavigateChapterBoundary(.nextPage)
        ) else {
            pendingReadAloudContinuationRevision = nil
            return
        }
        pendingReadAloudContinuationRevision = viewModel.documentRevision
        navigateChapterBoundary(.nextPage)
    }

    func resumePendingReadAloudContinuationIfNeeded() {
        guard let pendingRevision = pendingReadAloudContinuationRevision,
              viewModel.documentRevision != pendingRevision else {
            return
        }
        pendingReadAloudContinuationRevision = nil
        startReadAloud(scope: .chapterFromCurrentPage)
    }

    func resumePendingReadAloudChapterNavigationIfNeeded() {
        guard let pendingRevision = pendingReadAloudChapterNavigationRevision,
              viewModel.documentRevision != pendingRevision else {
            return
        }
        pendingReadAloudChapterNavigationRevision = nil
        startReadAloud(scope: .chapterFromCurrentPage)
    }

    func clearStaleReadAloudContinuationIfNeeded() {
        guard !isChapterNavigationBusy,
              let pendingRevision = pendingReadAloudContinuationRevision,
              viewModel.documentRevision == pendingRevision else {
            return
        }
        pendingReadAloudContinuationRevision = nil
    }

    func clearStaleReadAloudChapterNavigationIfNeeded() {
        guard !isChapterNavigationBusy,
              let pendingRevision = pendingReadAloudChapterNavigationRevision,
              viewModel.documentRevision == pendingRevision else {
            return
        }
        pendingReadAloudChapterNavigationRevision = nil
        activeReadAloudScope = nil
    }

    func stopReadAloud(trigger: ReaderReadAloudStopTrigger = .background) {
        activeReadAloudScope = nil
        pendingReadAloudContinuationRevision = nil
        pendingReadAloudChapterNavigationRevision = nil
        readAloudController.stop()
        if readAloudStopDismissalPolicy.shouldDismissPanel(trigger: trigger),
           activePanel == .readAloud {
            activePanel = nil
        }
    }

    var autoPagePanel: some View {
        Form {
            Section("状态") {
                HStack {
                    Label(autoPageEnabled ? "自动翻页中" : "未开启", systemImage: autoPageButtonIcon)
                    Spacer()
                    Text("\(Int(autoPageInterval.rounded())) 秒/页")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                if autoPageEnabled {
                    ProgressView(value: autoPageProgress)
                }
            }

            Section("速度") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("间隔")
                        Spacer()
                        Text("\(Int(autoPageInterval.rounded())) 秒")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: Binding(
                        get: { autoPageInterval },
                        set: { value in
                            updateAutoPageInterval(value)
                        }
                    ), in: 1...30, step: 1)
                }
            }

            Section("控制") {
                Button {
                    activePanel = .chapters
                } label: {
                    Label("目录", systemImage: "list.bullet.rectangle")
                }
                .disabled(chapters.isEmpty || onSelectChapter == nil)

                Button {
                    activePanel = .pageTurn
                } label: {
                    Label("翻页设置", systemImage: "rectangle.portrait.on.rectangle.portrait")
                }

                Button {
                    activePanel = nil
                    if !viewModel.pagingState.isControlsVisible {
                        _ = navigate(.toggleControls)
                    }
                } label: {
                    Label("主菜单", systemImage: "menucard")
                }

                Button(role: .destructive) {
                    stopAutoPage()
                    activePanel = nil
                } label: {
                    Label("停止自动翻页", systemImage: "stop.circle")
                }
                .disabled(!autoPageEnabled)
            }
        }
    }

    func openSelectionExternally(_ text: String) {
        guard let url = ReaderSelectionExternalAction.targetURL(for: text) else {
            return
        }
        openURL(url)
        activePanel = nil
    }

    func selectionExternalActionTitle(for text: String) -> String {
        ReaderSelectionExternalAction.absoluteURL(for: text) == nil ? "网页搜索" : "打开链接"
    }

}
