import Foundation
import ReadCompatibility
import ReadData
import ReadPurify
import ReadShareImport
import ReadSourceEngine
import ReadSpeech
import ReadUI
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

private struct PendingBookSearchTextSelection: Equatable {
    var chapterTitle: String
    var chapterURL: String?
    var chapterIndex: Int
    var characterOffset: Int
    var matchLength: Int

    init(result: ReaderContentSearchResult) {
        self.chapterTitle = result.chapterTitle
        self.chapterURL = result.chapterURL
        self.chapterIndex = result.chapterIndex
        self.characterOffset = result.characterOffset
        self.matchLength = result.matchLength
    }
}

struct HomeTextReaderContainer: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    private let destination: HomeBookReaderDestination
    private let repository: CompatibilityRepository
    private let showsCustomButton: Bool
    @ObservedObject private var traceStore: ReadSourceTraceStore
    @StateObject private var readerViewModel: TextReaderViewModel
    @State private var sourceSwitchSheet: HomeBookSourceSwitchSheet?
    @State private var replacementSheet: HomeChapterSourceReplacementSheet?
    @State private var isPreparingSourceSwitch = false
    @State private var isRestoringSource = false
    @State private var isPreparingReplacement = false
    @State private var errorMessage: String?
    @State private var showsError = false
    @State private var addToShelfPromptPlan: BookshelfAddToShelfPromptPlan?
    @State private var showsAddToShelfPrompt = false
    @State private var showsReaderLog = false
    @State private var webLoginSheet: HomeWebLoginSheet?
    @State private var sourceEditor: HomeBookSourceEditor?
    @State private var sourceActionRevision = 0
    @State private var didStartRead = false
    @State private var didEndRead = false
    @State private var lastSavedPageIndex: Int?
    @State private var currentBook: ShelfBook
    @State private var currentChapter: SourceChapter?
    @State private var isLoadingAdjacentChapter = false
    @State private var isRefreshingReaderContent = false
    @State private var isChapterCacheEnqueueing = false
    @State private var allChapters: [SourceChapter] = []
    @State private var chapters: [SourceChapter] = []
    @State private var previousBoundaryPreviewPage: ReaderPage?
    @State private var nextBoundaryPreviewPage: ReaderPage?
    @State private var nextReadAloudPreloadSegments: [ReaderReadAloudPreloadSegment] = []
    @State private var boundaryPreviewPrefetchTask: Task<Void, Never>?
    @State private var boundaryPreviewPrefetchKeys: Set<String> = []
    @State private var bookmarks: [ReaderBookmarkEnvelope] = []
    @State private var dictionaryLookupState: ReaderDictionaryLookupState?
    @State private var replaceRules: [ReaderReplaceRuleState] = []
    @State private var isReplaceEnabled: Bool
    @State private var simulatedReadingSettings: ReaderSimulatedReadingSettings
    @State private var imageStyle: ReaderImageStyle
    @State private var defaultInteractionSettings: ReaderInteractionSettings
    @State private var bookPageAnimation: ReaderBookPageAnimation
    @State private var interactionSettings: ReaderInteractionSettings
    @State private var dictionaryLookupTask: Task<Void, Never>?
    @State private var bookSearchResults: [ReaderContentSearchResult] = []
    @State private var isBookSearching = false
    @State private var bookSearchTask: Task<Void, Never>?
    @State private var bookSearchSession = ReaderContentSearchSessionGuard()
    @State private var pendingBookSearchTextSelection: PendingBookSearchTextSelection?
    @State private var readerAppearancePresets: [ReaderAppearanceEnvelope]
    @State private var readerFontAssets: [ReaderFontAsset]
    @State private var readerTtsEngines: [TtsEngineConfig]
    @State private var autoSourceSwitchEnabled: Bool

    init(
        destination: HomeBookReaderDestination,
        repository: CompatibilityRepository,
        traceStore: ReadSourceTraceStore
    ) {
        self.destination = destination
        self.repository = repository
        self.showsCustomButton = Self.sourceHasCustomButton(book: destination.book, repository: repository)
        self.traceStore = traceStore
        let displaySettings = Self.readerDisplaySettings(repository: repository)
        let defaultInteractionSettings = Self.readerInteractionSettings(repository: repository)
        let readerAppearancePresets = Self.readerAppearancePresets(repository: repository)
        let readerFontAssets = Self.readerFontAssets(repository: repository)
        let readerTtsEngines = Self.loadReaderTtsEngines(repository: repository)
        let autoSourceSwitchEnabled = Self.readerAutoSourceSwitchEnabled(repository: repository)
        let bookPageAnimation = ReaderBookPageAnimation(book: destination.book)
        let interactionSettings = bookPageAnimation.effectiveSettings(default: defaultInteractionSettings)
        let activeInteractionSettings = interactionSettings.effectivePageTurnSettings(
            usesEInkTheme: displaySettings.usesEInkTheme
        )
        _readerViewModel = StateObject(wrappedValue: TextReaderViewModel(
            document: destination.document,
            options: displaySettings.renderOptions,
            displaySettings: displaySettings,
            mode: activeInteractionSettings.mode,
            turnStyle: activeInteractionSettings.turnStyle,
            reSegmentsContent: Self.readerReSegmentEnabled(book: destination.book)
        ))
        _currentBook = State(initialValue: destination.book)
        _currentChapter = State(initialValue: destination.currentChapter)
        _isReplaceEnabled = State(initialValue: Self.readerReplaceEnabled(book: destination.book))
        _simulatedReadingSettings = State(initialValue: ReaderSimulatedReadingSettings(
            readConfig: destination.book.readConfig,
            fallbackStartChapter: destination.currentChapter?.order ?? 0
        ))
        _imageStyle = State(initialValue: ReaderImageStyle(readConfig: destination.book.readConfig))
        _defaultInteractionSettings = State(initialValue: defaultInteractionSettings)
        _bookPageAnimation = State(initialValue: bookPageAnimation)
        _interactionSettings = State(initialValue: interactionSettings)
        _readerAppearancePresets = State(initialValue: readerAppearancePresets)
        _readerFontAssets = State(initialValue: readerFontAssets)
        _readerTtsEngines = State(initialValue: readerTtsEngines)
        _autoSourceSwitchEnabled = State(initialValue: autoSourceSwitchEnabled)
    }

    private var readerView: TextReaderView {
        return TextReaderView(
            viewModel: readerViewModel,
            isChangingChapterSource: isPreparingReplacement,
            onChangeChapterSource: isLocalTextBook ? nil : { prepareChapterSourceReplacement() },
            isChangingBookSource: isPreparingSourceSwitch,
            onChangeBookSource: isLocalTextBook ? nil : { prepareBookSourceSwitch() },
            isRestoringBookSource: isRestoringSource,
            onRestoreBookSource: isLocalTextBook ? nil : { restoreBookSource() },
            showsCustomButton: showsCustomButton,
            onCustomButton: {
                handleCustomButton(longPress: false)
            },
            onLongCustomButton: {
                handleCustomButton(longPress: true)
            },
            onBoundaryNavigation: { action in
                loadAdjacentChapter(action)
            },
            previousBoundaryPreviewPage: previousBoundaryPreviewPage,
            nextBoundaryPreviewPage: nextBoundaryPreviewPage,
            isChapterNavigationBusy: isLoadingAdjacentChapter,
            isRefreshingReaderContent: isRefreshingReaderContent,
            chapters: chapters,
            currentChapter: currentChapter,
            currentBookURL: currentBook.bookURL,
            bookInfo: ReaderBookInfo(book: currentBook, currentChapter: currentChapter),
            onBookInfoSourceAction: isLocalTextBook ? nil : { event, result, defaultAction in
                handleReaderBookInfoSourceAction(event: event, result: result, defaultAction: defaultAction)
            },
            sourceActionInfo: currentSourceActionInfo,
            onSourceLogin: startCurrentSourceLogin,
            onPayCurrentChapter: payCurrentChapter,
            onEditSource: editCurrentSource,
            onDisableSource: disableCurrentSource,
            onSelectChapter: loadSelectedChapter,
            onRefreshCurrentChapter: isLocalTextBook ? nil : { refreshCurrentChapter() },
            onRefreshRemainingChapters: isLocalTextBook ? nil : { refreshRemainingChapters() },
            onRefreshAllChapters: isLocalTextBook ? nil : { refreshAllChapters() },
            onUpdateChapterList: isLocalTextBook ? nil : { updateReaderChapterList() },
            autoSourceSwitchEnabled: autoSourceSwitchEnabled,
            onAutoSourceSwitchEnabledChange: isLocalTextBook ? nil : { saveAutoSourceSwitchEnabled($0) },
            onRebuildTextTocRule: isLocalTextBook ? { rebuildLocalTextTocRule() } : nil,
            localTextCharset: currentBookLocalTextCharset,
            onSetLocalTextCharset: isLocalTextBook ? { setLocalTextCharset($0) } : nil,
            isChapterCacheEnqueueing: isChapterCacheEnqueueing,
            onCacheChapterRange: isLocalTextBook ? nil : { enqueueChapterCacheRange($0) },
            onDisplaySettingsChange: saveDisplaySettings,
            readerAppearancePresets: readerAppearancePresets,
            readerFontAssets: readerFontAssets,
            ttsEngines: readerTtsEngines,
            nextReadAloudPreloadSegments: nextReadAloudPreloadSegments,
            initialInteractionSettings: interactionSettings,
            onInteractionSettingsChange: saveInteractionSettings,
            defaultPageAnimation: ReaderBookPageAnimation(interactionSettings: defaultInteractionSettings),
            bookPageAnimation: bookPageAnimation,
            onDefaultPageAnimationChange: saveDefaultPageAnimation,
            onBookPageAnimationChange: saveBookPageAnimation,
            bookSearchResults: bookSearchResults,
            isBookSearching: isBookSearching,
            onSearchBookContent: searchBookContent,
            onCancelBookSearch: cancelBookSearch,
            onSelectBookSearchResult: selectBookSearchResult,
            onRestoreReaderJumpStartPosition: restoreReaderJumpStartPosition,
            onAddBookmark: { addBookmark() },
            onAddSelectionBookmark: { text, characterOffset in
                addSelectionBookmark(text: text, characterOffset: characterOffset)
            },
            bookmarks: bookmarks,
            onSelectBookmark: loadBookmark,
            onSaveBookmark: saveBookmarkDraft,
            onDeleteBookmark: deleteBookmark,
            dictionaryLookupState: dictionaryLookupState,
            onLookupDictionary: lookupDictionary,
            onSyncProgress: syncReadingProgress,
            onRestoreProgress: restoreReadingProgress,
            onCoverProgress: coverReadingProgress,
            onShowReaderLog: {
                showsReaderLog = true
            },
            simulatedReadingSettings: simulatedReadingSettings,
            simulatedReadingTotalChapterCount: allChapters.count,
            onSimulatedReadingSettingsChange: saveSimulatedReadingSettings,
            replaceRules: replaceRules,
            isReplaceEnabled: isReplaceEnabled,
            onReplaceEnabledChange: saveReplaceEnabled,
            onReplaceRuleEnabledChange: saveReplaceRuleEnabled,
            onSaveEditedContent: saveEditedChapterContent,
            onSaveEditedChapterTitle: saveEditedChapterTitle,
            onCreateReplaceRule: saveReaderReplaceRule,
            onContentResegmentChange: saveReSegmentEnabled,
            initialImageStyle: imageStyle,
            onImageStyleChange: saveImageStyle,
            onClose: {
                requestCloseReader()
            }
        )
    }

    var body: some View {
        readerView
        .sheet(item: $sourceSwitchSheet, onDismiss: refreshAfterBookSourceSwitch) { sheet in
            NavigationStack {
                SourceSwitchConfirmationView(
                    viewModel: sheet.viewModel,
                    onSourceTrace: { trace, title in
                        traceStore.append(trace, title: title)
                    }
                )
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("关闭") {
                            sourceSwitchSheet = nil
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showsReaderLog) {
            NavigationStack {
                SourceTraceViewer(rows: traceStore.rows, snapshots: traceStore.snapshots)
                    .toolbar {
                        ToolbarItem(placement: .primaryAction) {
                            Button {
                                traceStore.clear()
                            } label: {
                                Label("清空", systemImage: "trash")
                            }
                            .disabled(traceStore.isEmpty)
                        }
                        ToolbarItem(placement: .cancellationAction) {
                            Button("关闭") {
                                showsReaderLog = false
                            }
                        }
                }
            }
        }
        .sheet(item: $webLoginSheet) { sheet in
            NavigationStack {
                #if canImport(WebKit)
                HomeWebLoginContainer(
                    sheet: sheet,
                    repository: repository,
                    traceStore: traceStore,
                    onClose: {
                        webLoginSheet = nil
                    }
                )
                #else
                ReadEmptyState(
                    title: "当前平台不支持网页登录",
                    message: "请在支持 WebKit 的 iOS 或 macOS 环境中使用书源登录。",
                    systemImage: "network.slash"
                )
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("关闭") {
                            webLoginSheet = nil
                        }
                    }
                }
                #endif
            }
        }
        .sheet(item: $sourceEditor) { editor in
            NavigationStack {
                HomeBookSourceEditorView(
                    draft: editor.draft,
                    onCancel: {
                        sourceEditor = nil
                    },
                    onSave: { draft in
                        saveCurrentSourceDraft(draft)
                    }
                )
            }
        }
        .sheet(item: $replacementSheet) { sheet in
            NavigationStack {
                HomeChapterSourceReplacementView(
                    sheet: sheet,
                    repository: repository,
                    onReplaced: handleChapterSourceReplacement
                )
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("关闭") {
                            replacementSheet = nil
                        }
                    }
                }
            }
        }
        .onChange(of: errorMessage) { message in
            showsError = message != nil
        }
        .onChange(of: readerViewModel.pagingState.pageIndex) { pageIndex in
            saveReadingProgressIfNeeded(pageIndex: pageIndex)
        }
        .onChange(of: currentChapter) { _ in
            boundaryPreviewPrefetchTask?.cancel()
            refreshBoundaryPreviewPages()
        }
        .onChange(of: interactionSettings.screenOrientation) { orientation in
            applyReaderScreenOrientation(orientation)
        }
        .onChange(of: scenePhase) { phase in
            handleReaderScenePhaseChange(phase)
        }
        .onAppear {
            applyReaderScreenOrientation(interactionSettings.screenOrientation)
            startReadingLifecycleIfNeeded()
            refreshChapterList()
            refreshBookmarks()
            refreshReplaceRules()
            refreshReaderAppearancePresets()
            refreshReaderFontAssets()
            refreshReaderTtsEngines()
        }
        .onDisappear {
            dictionaryLookupTask?.cancel()
            bookSearchTask?.cancel()
            boundaryPreviewPrefetchTask?.cancel()
            resetReaderScreenOrientation()
            endReadingLifecycleIfNeeded()
        }
        .alert("阅读", isPresented: $showsError) {
            Button("确定", role: .cancel) {
                errorMessage = nil
            }
        } message: {
            Text(errorMessage ?? "")
        }
        .alert(addToShelfPromptPlan?.title ?? "放入书架", isPresented: $showsAddToShelfPrompt) {
            Button("放入书架") {
                confirmAddToShelfAndClose()
            }
            Button("不加入", role: .destructive) {
                declineAddToShelfAndClose()
            }
            Button("取消", role: .cancel) {
                addToShelfPromptPlan = nil
            }
        } message: {
            Text(addToShelfPromptPlan?.message ?? "")
        }
    }

    private var isLocalTextBook: Bool {
        LocalTextBookResolver.isLocalTextBook(currentBook)
    }

    private func applyReaderScreenOrientation(_ orientation: ReaderScreenOrientation) {
        #if canImport(UIKit)
        ReadIOSOrientationDelegate.apply(readerOrientation: orientation)
        #endif
    }

    private func resetReaderScreenOrientation() {
        #if canImport(UIKit)
        ReadIOSOrientationDelegate.reset()
        #endif
    }

    private var currentBookLocalTextCharset: String? {
        currentBook.rawAndroidJSON?.objectValue?["charset"]?.textValue
    }

    private var currentSourceActionInfo: ReaderSourceActionInfo? {
        _ = sourceActionRevision
        return ReaderSourceActionInfo(
            book: currentBook,
            sourceRecord: try? currentBookSourceRecord(),
            currentChapter: currentChapter
        )
    }

    private func currentBookSourceRecord() throws -> CompatibilityRepository.StoredBookSource? {
        let records = try repository.bookSourceRecords()
        return BookshelfSourceCallbackPlanner().sourceRecord(for: currentBook, in: records)
    }

    private func startCurrentSourceLogin() {
        do {
            guard let sourceRecord = try currentBookSourceRecord(),
                  let loginURL = Self.resolvedLoginURL(for: sourceRecord) else {
                errorMessage = "书源未配置可打开的登录地址。"
                return
            }
            webLoginSheet = HomeWebLoginSheet(
                title: sourceRecord.source.name?.homeTrimmedNilIfEmpty ?? currentBook.title,
                request: WebLoginRequest(
                    sourceID: sourceRecord.source.sourceURL?.homeTrimmedNilIfEmpty ?? sourceRecord.storageID,
                    loginURL: loginURL
                ),
                cookieStore: (try? repository.cookieStore()) ?? SourceCookieStore()
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func editCurrentSource() {
        do {
            guard let sourceRecord = try currentBookSourceRecord() else {
                errorMessage = "书源不存在"
                return
            }
            sourceEditor = HomeBookSourceEditor(
                sourceID: sourceRecord.storageID,
                draft: BookSourceEditorDraft(source: sourceRecord.source, storageID: sourceRecord.storageID)
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func saveCurrentSourceDraft(_ draft: BookSourceEditorDraft) {
        do {
            let source = draft.makeSource()
            let storageID = try repository.saveBookSource(source, storageID: draft.id)
            sourceEditor = nil
            sourceActionRevision += 1
            var trace = SourceTrace()
            trace.recordDebug(
                sourceID: source.sourceURL?.homeTrimmedNilIfEmpty ?? storageID,
                message: "保存书源:\(source.name?.homeTrimmedNilIfEmpty ?? storageID)",
                state: 1000
            )
            traceStore.append(trace, title: "≡ 编辑书源：\(source.name?.homeTrimmedNilIfEmpty ?? storageID)")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func disableCurrentSource() {
        do {
            guard let sourceRecord = try currentBookSourceRecord() else {
                errorMessage = "书源不存在"
                return
            }
            let sourceID = sourceRecord.source.sourceURL?.homeTrimmedNilIfEmpty ?? sourceRecord.storageID
            try repository.setBookSourceEnabled(id: sourceID, enabled: false)
            sourceActionRevision += 1
            var trace = SourceTrace()
            let sourceName = sourceRecord.source.name?.homeTrimmedNilIfEmpty ?? sourceID
            trace.recordDebug(
                sourceID: sourceID,
                message: "⇒禁用当前书源:\(sourceName)"
            )
            trace.recordDebug(
                sourceID: sourceID,
                message: "└禁用当前书源完成:\(sourceName)",
                state: 1000
            )
            traceStore.append(trace, title: "≡ 禁用书源：\(sourceName)")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func payCurrentChapter() {
        do {
            guard let sourceRecord = try currentBookSourceRecord() else {
                errorMessage = "书源不存在"
                return
            }
            guard let chapter = currentChapter else {
                errorMessage = "当前章节不可购买。"
                return
            }
            let sourceID = sourceRecord.source.sourceURL?.homeTrimmedNilIfEmpty ?? sourceRecord.storageID
            guard let script = ReaderSourceActionInfo.payActionScript(in: sourceRecord.source)?.homeTrimmedNilIfEmpty else {
                var trace = SourceTrace()
                trace.recordDebug(sourceID: sourceID, message: "购买当前章节失败:no pay action", state: -1)
                traceStore.append(trace, title: "≡ 购买章节：\(chapter.title)")
                errorMessage = "书源未配置 payAction。"
                return
            }
            var trace = SourceTrace()
            trace.recordDebug(sourceID: sourceID, message: "⇒购买当前章节:\(chapter.title)")
            let value = try JavaScriptRuleSandbox().evaluateCallback(
                script: script,
                event: "chapterPay",
                book: BookshelfSourceCallbackPlanner.bookPayload(currentBook),
                chapter: BookshelfSourceCallbackPlanner.chapterPayload(chapter, bookURL: currentBook.bookURL),
                result: nil,
                context: RuleContext(variables: payActionVariables(sourceRecord: sourceRecord, chapter: chapter))
            )
            trace.recordDebug(
                sourceID: sourceID,
                message: "└购买动作完成:\(Self.jsonSummary(value))",
                state: 1000
            )
            traceStore.append(trace, title: "≡ 购买章节：\(chapter.title)")
        } catch {
            errorMessage = error.localizedDescription
            var trace = SourceTrace()
            trace.recordDebug(
                sourceID: currentBook.sourceID?.homeTrimmedNilIfEmpty ?? currentBook.id,
                message: "购买当前章节失败:\(error.localizedDescription)",
                state: -1
            )
            traceStore.append(trace, title: "≡ 购买章节：\(currentChapter?.title ?? currentBook.title)")
        }
    }

    private func payActionVariables(
        sourceRecord: CompatibilityRepository.StoredBookSource,
        chapter: SourceChapter
    ) -> [String: String] {
        [
            "title": chapter.title,
            "chapterTitle": chapter.title,
            "baseUrl": chapter.url?.homeTrimmedNilIfEmpty ?? currentBook.bookURL?.homeTrimmedNilIfEmpty ?? "",
            "chapterUrl": chapter.url?.homeTrimmedNilIfEmpty ?? "",
            "bookUrl": currentBook.bookURL?.homeTrimmedNilIfEmpty ?? "",
            "bookURL": currentBook.bookURL?.homeTrimmedNilIfEmpty ?? "",
            "sourceKey": sourceRecord.source.sourceURL?.homeTrimmedNilIfEmpty ?? sourceRecord.storageID,
            "sourceUrl": sourceRecord.source.sourceURL?.homeTrimmedNilIfEmpty ?? sourceRecord.storageID,
            "sourceURL": sourceRecord.source.sourceURL?.homeTrimmedNilIfEmpty ?? sourceRecord.storageID
        ]
    }

    private static func resolvedLoginURL(for sourceRecord: CompatibilityRepository.StoredBookSource) -> URL? {
        guard let loginURL = sourceRecord.source.loginURL?.homeTrimmedNilIfEmpty else {
            return nil
        }
        let resolved = SourceURLResolver.resolve(
            loginURL,
            bases: [sourceRecord.source.sourceURL, sourceRecord.storageID]
        )
        guard let resolved,
              let url = URL(string: resolved),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        return url
    }

    private static func jsonSummary(_ value: JSONValue) -> String {
        guard let data = try? RoundTrip.encodeValue(value),
              let text = String(data: data, encoding: .utf8) else {
            return String(describing: value)
        }
        return text
    }

    private func handleCustomButton(longPress: Bool) {
        let event: SourceCallbackEvent = longPress ? .longClickCustomButton : .clickCustomButton
        do {
            var resolver = BookshelfSourceActionCallbackResolver(repository: repository)
            let result = try resolver.handle(
                event: event,
                book: currentBook,
                chapter: currentChapter
            )
            if !result.trace.events.isEmpty {
                traceStore.append(result.trace, title: "≡ 阅读菜单：\(currentBook.title)")
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func handleReaderBookInfoSourceAction(
        event: SourceCallbackEvent,
        result: String,
        defaultAction: @escaping () -> Void
    ) {
        do {
            var resolver = BookshelfSourceActionCallbackResolver(repository: repository)
            let callbackResult = try resolver.handle(
                event: event,
                book: currentBook,
                chapter: currentChapter,
                result: result
            )
            if callbackResult.shouldRunDefaultAction {
                defaultAction()
            }
            if !callbackResult.trace.events.isEmpty {
                traceStore.append(callbackResult.trace, title: "≡ 阅读书籍信息：\(currentBook.title)")
            }
        } catch {
            errorMessage = error.localizedDescription
            var trace = SourceTrace()
            trace.recordDebug(
                sourceID: currentBook.sourceID?.homeTrimmedNilIfEmpty ?? currentBook.id,
                message: "书源回调失败:\(event.rawValue)，\(error.localizedDescription)",
                state: -1
            )
            traceStore.append(trace, title: "≡ 阅读书籍信息：\(currentBook.title)")
        }
    }

    private func requestCloseReader() {
        let showAddToShelfAlert = (try? repository.showAddToShelfAlert()) ?? true
        let plan = BookshelfAddToShelfPromptResolver().exitPlan(
            book: currentBook,
            showAddToShelfAlert: showAddToShelfAlert
        )
        guard plan.shouldPrompt else {
            if plan.shouldCallEndReadCallbackOnClose {
                endReadingLifecycleIfNeeded()
            }
            if plan.shouldRemoveTemporaryBookOnDecline {
                removeTemporaryShelfBookIfNeeded()
            }
            dismiss()
            return
        }
        addToShelfPromptPlan = plan
        showsAddToShelfPrompt = true
    }

    private func confirmAddToShelfAndClose() {
        let confirmedBook = BookshelfAddToShelfPromptResolver().bookByConfirmingAddToShelf(currentBook)
        do {
            currentBook = confirmedBook
            var resolver = BookshelfReaderLifecycleResolver(repository: repository)
            _ = try resolver.addBookShelf(
                book: confirmedBook,
                chapter: currentChapter,
                chapters: allChapters.isEmpty ? chapters : allChapters
            )
            appendLifecycleTrace(resolver.trace, title: "≡ 加入书架：\(confirmedBook.title)")
            addToShelfPromptPlan = nil
            endReadingLifecycleIfNeeded()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func declineAddToShelfAndClose() {
        addToShelfPromptPlan = nil
        endReadingLifecycleIfNeeded()
        removeTemporaryShelfBookIfNeeded()
        dismiss()
    }

    private func removeTemporaryShelfBookIfNeeded() {
        guard BookshelfAddToShelfPromptResolver().hasNotShelfFlag(currentBook) else {
            return
        }
        do {
            try repository.deleteShelfBooks(ids: [currentBook.id])
            var trace = SourceTrace()
            trace.recordDebug(
                sourceID: currentBook.sourceID?.homeTrimmedNilIfEmpty ?? currentBook.id,
                message: "移除临时未入架书籍:\(currentBook.title)",
                state: 1000
            )
            traceStore.append(trace, title: "≡ 移除临时书：\(currentBook.title)")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func startReadingLifecycleIfNeeded() {
        guard !didStartRead else {
            return
        }
        didStartRead = true
        do {
            var resolver = BookshelfReaderLifecycleResolver(repository: repository)
            _ = try resolver.startRead(book: currentBook, chapter: currentChapter)
            appendLifecycleTrace(resolver.trace, title: "≡ 开始阅读：\(currentBook.title)")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func saveReadingProgressIfNeeded(pageIndex: Int, force: Bool = false) {
        guard force || lastSavedPageIndex != pageIndex else {
            return
        }
        lastSavedPageIndex = pageIndex
        do {
            var resolver = BookshelfReaderLifecycleResolver(repository: repository)
            let result = try resolver.saveRead(
                book: currentBook,
                progress: readerProgress(readAt: String(Int64(Date().timeIntervalSince1970 * 1000))),
                chapter: currentChapter
            )
            appendLifecycleTrace(result.trace, title: "≡ 保存进度：\(currentBook.title)")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func handleReaderScenePhaseChange(_ phase: ScenePhase) {
        let lifecyclePhase = readerLifecyclePhase(from: phase)
        guard BookshelfReaderLifecycleSavePolicy().shouldForceSave(phase: lifecyclePhase) else {
            return
        }
        saveReadingProgressIfNeeded(pageIndex: readerViewModel.pagingState.pageIndex, force: true)
        handleAutoProgressSync(phase: lifecyclePhase)
    }

    private func readerLifecyclePhase(from phase: ScenePhase) -> BookshelfReaderLifecyclePhase {
        switch phase {
        case .active:
            return .active
        case .inactive:
            return .inactive
        case .background:
            return .background
        @unknown default:
            return .inactive
        }
    }

    private func syncReadingProgress() {
        saveReadingProgressIfNeeded(pageIndex: readerViewModel.pagingState.pageIndex, force: true)
    }

    private func restoreReadingProgress() {
        do {
            refreshChapterList()
            let candidateChapters = chapters.isEmpty ? allChapters : chapters
            guard !candidateChapters.isEmpty else {
                errorMessage = "暂无可恢复的目录。"
                return
            }
            guard let plan = ReaderProgressSyncResolver().restorePlan(
                from: try repository.readerProgressRecords(),
                book: currentBook,
                chapters: candidateChapters
            ) else {
                errorMessage = "未找到可恢复的阅读进度。"
                return
            }
            guard let targetChapter = Self.chapter(for: plan, in: candidateChapters) else {
                errorMessage = "未找到进度对应章节。"
                return
            }
            appendProgressTrace(action: "获取进度", plan: plan, title: "≡ 获取进度：\(currentBook.title)")
            if isChapterAvailable(targetChapter, in: [currentChapter].compactMap({ $0 })) {
                readerViewModel.setCharacterOffset(plan.chapterPosition)
                saveReadingProgressIfNeeded(pageIndex: readerViewModel.pagingState.pageIndex, force: true)
                errorMessage = "已恢复阅读进度"
            } else {
                loadChapter(
                    targetChapter,
                    pageIndex: plan.pageIndex,
                    characterOffset: plan.chapterPosition,
                    navigationAction: .none
                )
                errorMessage = "已恢复阅读进度"
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func coverReadingProgress() {
        do {
            let progress = ReaderProgressSyncResolver().coverProgress(
                readerProgress(readAt: String(Int64(Date().timeIntervalSince1970 * 1000))),
                book: currentBook
            )
            var resolver = BookshelfReaderLifecycleResolver(repository: repository)
            let result = try resolver.saveRead(
                book: currentBook,
                progress: progress,
                chapter: currentChapter
            )
            appendLifecycleTrace(result.trace, title: "≡ 覆盖进度：\(currentBook.title)")
            errorMessage = "已覆盖阅读进度"
            lastSavedPageIndex = readerViewModel.pagingState.pageIndex
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func endReadingLifecycleIfNeeded() {
        guard !didEndRead else {
            return
        }
        didEndRead = true
        do {
            saveReadingProgressIfNeeded(pageIndex: readerViewModel.pagingState.pageIndex, force: true)
            var resolver = BookshelfReaderLifecycleResolver(repository: repository)
            _ = try resolver.endRead(book: currentBook, chapter: currentChapter)
            appendLifecycleTrace(resolver.trace, title: "≡ 结束阅读：\(currentBook.title)")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func handleAutoProgressSync(phase: BookshelfReaderLifecyclePhase) {
        let settings = (try? repository.readerProgressSyncSettings()) ?? .androidDefault
        let isInBookshelf = BookshelfAddToShelfPromptResolver().isInBookshelf(currentBook)
        let action = ReaderAutoProgressSyncPolicy().action(
            phase: phase,
            isInBookshelf: isInBookshelf,
            settings: settings
        )
        guard action != .none else {
            return
        }
        appendAutoProgressSyncTrace(action: action)
    }

    private func appendAutoProgressSyncTrace(action: ReaderAutoProgressSyncAction) {
        let sourceID = currentBook.sourceID?.homeTrimmedNilIfEmpty ?? currentBook.title
        let actionTitle: String
        let androidAction: String
        switch action {
        case .none:
            return
        case .uploadLocal:
            actionTitle = "自动上传进度"
            androidAction = "uploadProgress"
        case .syncRemote:
            actionTitle = "自动同步进度"
            androidAction = "syncProgress"
        }
        var trace = SourceTrace()
        trace.recordDebug(sourceID: sourceID, message: "⇒\(actionTitle):\(currentBook.title)")
        trace.recordDebug(sourceID: sourceID, message: "◇Android动作:\(androidAction)")
        trace.recordDebug(sourceID: sourceID, message: "└\(actionTitle)策略完成:\(currentBook.title)", state: 1000)
        traceStore.append(trace, title: "≡ \(actionTitle)：\(currentBook.title)")
    }

    private func readerProgress(readAt: String) -> ReaderProgressEnvelope {
        ReaderProgressEnvelope(
            snapshot: readerViewModel.positionSnapshot(
                chapterIndex: currentChapter?.order ?? 0,
                bookAuthor: currentBook.author,
                readAt: readAt
            ),
            bookURL: currentBook.bookURL
        )
    }

    private func appendLifecycleTrace(_ trace: SourceTrace, title: String) {
        guard !trace.events.isEmpty else {
            return
        }
        traceStore.append(trace, title: title)
    }

    private func appendProgressTrace(action: String, plan: ReaderResumePlan, title: String) {
        var trace = SourceTrace()
        trace.recordDebug(sourceID: currentBook.title, message: "⇒\(action):\(currentBook.title)")
        trace.recordDebug(sourceID: currentBook.title, message: "◇章节:\(plan.chapterIndex):\(plan.chapterTitle ?? "未知章节")")
        trace.recordDebug(sourceID: currentBook.title, message: "◇位置:\(plan.chapterPosition), 页:\(plan.pageIndex + 1)/\(plan.pageCount)")
        trace.recordDebug(sourceID: currentBook.title, message: "└\(action)完成:\(currentBook.title)", state: 1000)
        traceStore.append(trace, title: title)
    }

    private func loadAdjacentChapter(_ action: ReaderNavigationAction) {
        guard !isLoadingAdjacentChapter, action == .previousPage || action == .nextPage else {
            return
        }
        isLoadingAdjacentChapter = true
        errorMessage = nil
        let book = currentBook
        let currentChapter = currentChapter
        let fallbackTitle = readerViewModel.result.chapterTitle
            ?? currentChapter?.title
            ?? currentBook.latestChapterTitle
        let fallbackURL = currentChapter?.url
        let fallbackOrder = currentChapter?.order
        let knownChapters = chapters.isEmpty ? allChapters : chapters
        let repository = repository
        Task {
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try Self.loadAdjacentChapter(
                        book: book,
                        currentChapter: currentChapter,
                        action: action,
                        fallbackTitle: fallbackTitle,
                        fallbackURL: fallbackURL,
                        fallbackOrder: fallbackOrder,
                        knownChapters: knownChapters,
                        repository: repository
                    )
                }.value
                await MainActor.run {
                    self.currentChapter = result.chapter
                    self.readerViewModel.replaceDocument(
                        result.document,
                        pageIndex: action == .previousPage ? Int.max : 0,
                        navigationAction: action
                    )
                    self.refreshBoundaryPreviewPages()
                    self.lastSavedPageIndex = nil
                    self.saveReadingProgressIfNeeded(pageIndex: self.readerViewModel.pagingState.pageIndex, force: true)
                    if !result.trace.events.isEmpty {
                        self.traceStore.append(result.trace, title: "≡ 跨章翻页：\(result.chapter.title)")
                    }
                    self.isLoadingAdjacentChapter = false
                }
            } catch {
                await MainActor.run {
                    self.handleReaderContentLoadFailure(
                        error,
                        book: book,
                        chapter: currentChapter,
                        pageIndex: self.readerViewModel.pagingState.pageIndex,
                        characterOffset: self.readerViewModel.currentPage.startCharacterOffset,
                        navigationAction: action
                    )
                    self.isLoadingAdjacentChapter = false
                }
            }
        }
    }

    private func loadSelectedChapter(_ chapter: SourceChapter) {
        loadChapter(chapter, pageIndex: 0, characterOffset: nil, navigationAction: .none)
    }

    private func loadChapter(
        _ chapter: SourceChapter,
        pageIndex: Int,
        characterOffset: Int? = nil,
        navigationAction: ReaderNavigationAction
    ) {
        guard !isLoadingAdjacentChapter else {
            return
        }
        isLoadingAdjacentChapter = true
        errorMessage = nil
        let book = currentBook
        let repository = repository
        Task {
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try Self.loadChapterContent(
                        book: book,
                        chapter: chapter,
                        action: navigationAction,
                        repository: repository
                    )
                }.value
                await MainActor.run {
                    self.currentChapter = result.chapter
                    self.readerViewModel.replaceDocument(
                        result.document,
                        pageIndex: pageIndex,
                        navigationAction: navigationAction
                    )
                    if let characterOffset {
                        self.readerViewModel.setCharacterOffset(characterOffset)
                    }
                    self.applyPendingBookSearchTextSelectionIfNeeded()
                    self.refreshBoundaryPreviewPages()
                    self.lastSavedPageIndex = nil
                    self.saveReadingProgressIfNeeded(pageIndex: self.readerViewModel.pagingState.pageIndex, force: true)
                    if !result.trace.events.isEmpty {
                        self.traceStore.append(result.trace, title: "≡ 跳转章节：\(result.chapter.title)")
                    }
                    self.isLoadingAdjacentChapter = false
                }
            } catch {
                await MainActor.run {
                    self.handleReaderContentLoadFailure(
                        error,
                        book: book,
                        chapter: chapter,
                        pageIndex: pageIndex,
                        characterOffset: characterOffset,
                        navigationAction: navigationAction
                    )
                    self.pendingBookSearchTextSelection = nil
                    self.isLoadingAdjacentChapter = false
                }
            }
        }
    }

    private func refreshCurrentChapter() {
        refreshChapterContent(scope: .current)
    }

    private func refreshRemainingChapters() {
        refreshChapterContent(scope: .remaining)
    }

    private func refreshAllChapters() {
        refreshChapterContent(scope: .all)
    }

    private func refreshChapterContent(scope: ReaderChapterContentRefreshScope) {
        guard !isRefreshingReaderContent, !isLoadingAdjacentChapter else {
            return
        }
        isRefreshingReaderContent = true
        errorMessage = nil
        let book = currentBook
        let currentChapter = currentChapter
        let knownChapters = chapters
        let fallbackTitle = readerViewModel.result.chapterTitle
            ?? currentChapter?.title
            ?? currentBook.latestChapterTitle
        let fallbackURL = currentChapter?.url
        let fallbackOrder = currentChapter?.order
        let characterOffset = readerViewModel.currentPage.startCharacterOffset
        let repository = repository
        Task {
            do {
                let refresh = try await Task.detached(priority: .userInitiated) {
                    let deletedCount = try Self.deleteCachedChapterContent(
                        book: book,
                        chapters: knownChapters,
                        currentChapter: currentChapter,
                        fallbackURL: fallbackURL,
                        fallbackOrder: fallbackOrder,
                        scope: scope,
                        repository: repository
                    )
                    let result = try Self.refreshCurrentChapterContent(
                        book: book,
                        currentChapter: currentChapter,
                        fallbackTitle: fallbackTitle,
                        fallbackURL: fallbackURL,
                        fallbackOrder: fallbackOrder,
                        repository: repository
                    )
                    return (result: result, deletedCount: deletedCount)
                }.value
                await MainActor.run {
                    self.currentChapter = refresh.result.chapter
                    self.readerViewModel.replaceDocument(
                        refresh.result.document,
                        pageIndex: self.readerViewModel.pagingState.pageIndex,
                        navigationAction: .none
                    )
                    self.readerViewModel.setCharacterOffset(characterOffset)
                    self.refreshBoundaryPreviewPages()
                    self.lastSavedPageIndex = nil
                    self.saveReadingProgressIfNeeded(pageIndex: self.readerViewModel.pagingState.pageIndex, force: true)
                    if !refresh.result.trace.events.isEmpty {
                        self.traceStore.append(
                            refresh.result.trace,
                            title: Self.refreshTraceTitle(
                                scope: scope,
                                chapterTitle: refresh.result.chapter.title,
                                deletedCount: refresh.deletedCount
                            )
                        )
                    }
                    self.isRefreshingReaderContent = false
                }
            } catch {
                await MainActor.run {
                    self.handleReaderContentLoadFailure(
                        error,
                        book: book,
                        chapter: currentChapter,
                        pageIndex: self.readerViewModel.pagingState.pageIndex,
                        characterOffset: characterOffset,
                        navigationAction: .none
                    )
                    self.isRefreshingReaderContent = false
                }
            }
        }
    }

    private func handleReaderContentLoadFailure(
        _ error: Error,
        book: ShelfBook,
        chapter: SourceChapter?,
        pageIndex: Int,
        characterOffset: Int?,
        navigationAction: ReaderNavigationAction
    ) {
        do {
            let attempt = try Self.readerAutoSourceSwitchAttempt(
                for: book,
                failedChapter: chapter,
                error: error,
                repository: repository
            )
            guard let destination = attempt.destination else {
                if !attempt.trace.events.isEmpty {
                    traceStore.append(attempt.trace, title: "≡ 自动换源：\(book.title)")
                }
                errorMessage = error.localizedDescription
                return
            }
            currentBook = destination.book
            currentChapter = destination.currentChapter
            isReplaceEnabled = Self.readerReplaceEnabled(book: destination.book)
            refreshChapterList()
            readerViewModel.replaceDocument(
                destination.document,
                pageIndex: pageIndex,
                navigationAction: navigationAction
            )
            if let characterOffset {
                readerViewModel.setCharacterOffset(characterOffset)
            }
            refreshBoundaryPreviewPages()
            lastSavedPageIndex = nil
            saveReadingProgressIfNeeded(pageIndex: readerViewModel.pagingState.pageIndex, force: true)
            if !attempt.trace.events.isEmpty {
                traceStore.append(attempt.trace, title: "≡ 自动换源：\(destination.book.title)")
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func updateReaderChapterList() {
        guard !isRefreshingReaderContent, !isLoadingAdjacentChapter else {
            return
        }
        isRefreshingReaderContent = true
        errorMessage = nil
        let book = currentBook
        let currentChapter = currentChapter
        let fallbackTitle = readerViewModel.result.chapterTitle
            ?? currentChapter?.title
            ?? currentBook.latestChapterTitle
        let fallbackURL = currentChapter?.url
        let fallbackOrder = currentChapter?.order
        let repository = repository
        Task {
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try Self.updateReaderChapterList(
                        book: book,
                        repository: repository
                    )
                }.value
                await MainActor.run {
                    self.currentBook = result.book
                    self.applyChapterList(result.chapters, for: result.book)
                    let cachedAt = result.book.updatedAt ?? ISO8601DateFormatter().string(from: Date())
                    self.currentChapter = ReaderChapterBoundaryNavigator().currentChapter(
                        chapters: self.chapters.map {
                            ShelfBookChapter(
                                bookID: result.book.id,
                                sourceID: result.book.sourceID,
                                chapter: $0,
                                cachedAt: cachedAt
                            )
                        },
                        current: currentChapter,
                        fallbackTitle: fallbackTitle,
                        fallbackURL: fallbackURL,
                        fallbackOrder: fallbackOrder
                    ) ?? currentChapter
                    if !result.trace.events.isEmpty {
                        self.traceStore.append(
                            result.trace,
                            title: "≡ 更新目录：\(result.savedChapterCount)章"
                        )
                    }
                    self.isRefreshingReaderContent = false
                }
            } catch {
                await MainActor.run {
                    self.errorMessage = error.localizedDescription
                    self.isRefreshingReaderContent = false
                }
            }
        }
    }

    private func rebuildLocalTextTocRule() {
        guard !isRefreshingReaderContent, !isLoadingAdjacentChapter else {
            return
        }
        isRefreshingReaderContent = true
        errorMessage = nil
        let book = currentBook
        let currentChapter = currentChapter
        let repository = repository
        Task {
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try LocalTextTocRuleRebuildResolver().rebuild(book: book, repository: repository)
                }.value
                await MainActor.run {
                    self.currentBook = result.book
                    self.applyChapterList(result.chapters, for: result.book)
                    let targetChapter = Self.chapter(matching: currentChapter, in: result.chapters)
                        ?? result.chapters.first
                    self.currentChapter = targetChapter
                    if let targetChapter,
                       let document = LocalTextBookResolver.readerDocument(
                        bookTitle: result.book.title,
                        localDocument: result.document,
                        chapter: targetChapter
                       ) {
                        self.readerViewModel.replaceDocument(document, pageIndex: 0, navigationAction: .none)
                    }
                    self.lastSavedPageIndex = nil
                    self.saveReadingProgressIfNeeded(pageIndex: self.readerViewModel.pagingState.pageIndex, force: true)
                    if !result.trace.events.isEmpty {
                        self.traceStore.append(result.trace, title: "≡ TXT目录规则：\(result.savedChapterCount)章")
                    }
                    self.errorMessage = Self.localTextTocRebuildMessage(result)
                    self.isRefreshingReaderContent = false
                }
            } catch {
                await MainActor.run {
                    self.errorMessage = error.localizedDescription
                    self.isRefreshingReaderContent = false
                }
            }
        }
    }

    private func setLocalTextCharset(_ charset: String) {
        guard !isRefreshingReaderContent, !isLoadingAdjacentChapter else {
            return
        }
        isRefreshingReaderContent = true
        errorMessage = nil
        let book = currentBook
        let currentChapter = currentChapter
        let repository = repository
        Task {
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try LocalTextCharsetUpdateResolver().update(
                        book: book,
                        charset: charset,
                        repository: repository
                    )
                }.value
                await MainActor.run {
                    self.currentBook = result.book
                    self.applyChapterList(result.chapters, for: result.book)
                    let targetChapter = Self.chapter(matching: currentChapter, in: result.chapters)
                        ?? result.chapters.first
                    self.currentChapter = targetChapter
                    if let targetChapter,
                       let document = LocalTextBookResolver.readerDocument(
                        bookTitle: result.book.title,
                        localDocument: result.document,
                        chapter: targetChapter
                       ) {
                        self.readerViewModel.replaceDocument(document, pageIndex: 0, navigationAction: .none)
                    }
                    self.lastSavedPageIndex = nil
                    self.saveReadingProgressIfNeeded(pageIndex: self.readerViewModel.pagingState.pageIndex, force: true)
                    if !result.trace.events.isEmpty {
                        self.traceStore.append(result.trace, title: "≡ TXT编码：\(result.charset)")
                    }
                    self.errorMessage = Self.localTextCharsetMessage(result)
                    self.isRefreshingReaderContent = false
                }
            } catch {
                await MainActor.run {
                    self.errorMessage = error.localizedDescription
                    self.isRefreshingReaderContent = false
                }
            }
        }
    }

    private func refreshChapterList() {
        guard let sourceID = currentBook.sourceID?.homeTrimmedNilIfEmpty else {
            return
        }
        do {
            let fetchedChapters = try repository.shelfBookChapters(bookID: currentBook.id, sourceID: sourceID)
                .map(\.sourceChapter)
            applyChapterList(fetchedChapters, for: currentBook)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func applyChapterList(_ fetchedChapters: [SourceChapter], for book: ShelfBook) {
        allChapters = fetchedChapters
        simulatedReadingSettings = ReaderSimulatedReadingSettings(
            readConfig: book.readConfig,
            fallbackStartChapter: currentChapter?.order ?? 0
        )
        chapters = simulatedReadingSettings.limitedChapters(fetchedChapters)
        refreshBoundaryPreviewPages()
    }

    private func refreshBoundaryPreviewPages() {
        do {
            let sourceID = currentBook.sourceID?.homeTrimmedNilIfEmpty
            let cachedChapters = try repository.cachedChapters(bookID: currentBook.id, sourceID: sourceID)
                .filter { $0.content.kind != .empty }
            let directory = chapters.isEmpty ? allChapters : chapters
            let cachedAt = currentBook.updatedAt ?? ISO8601DateFormatter().string(from: Date())
            let shelfChapters = directory.map {
                ShelfBookChapter(
                    bookID: currentBook.id,
                    sourceID: sourceID,
                    chapter: $0,
                    cachedAt: cachedAt
                )
            }
            let resolver = ReaderChapterBoundaryPreviewResolver()
            previousBoundaryPreviewPage = resolver.previewPage(
                action: .previousPage,
                book: currentBook,
                currentChapter: currentChapter,
                fallbackTitle: readerViewModel.result.chapterTitle,
                fallbackURL: currentChapter?.url,
                fallbackOrder: currentChapter?.order,
                chapters: shelfChapters,
                cachedChapters: cachedChapters,
                renderOptions: readerViewModel.displaySettings.renderOptions
            )
            nextBoundaryPreviewPage = resolver.previewPage(
                action: .nextPage,
                book: currentBook,
                currentChapter: currentChapter,
                fallbackTitle: readerViewModel.result.chapterTitle,
                fallbackURL: currentChapter?.url,
                fallbackOrder: currentChapter?.order,
                chapters: shelfChapters,
                cachedChapters: cachedChapters,
                renderOptions: readerViewModel.displaySettings.renderOptions
            )
            nextReadAloudPreloadSegments = Self.nextReadAloudPreloadSegments(
                currentChapter: currentChapter,
                fallbackTitle: readerViewModel.result.chapterTitle,
                fallbackURL: currentChapter?.url,
                fallbackOrder: currentChapter?.order,
                chapters: shelfChapters,
                cachedChapters: cachedChapters
            )
            prefetchMissingBoundaryPreviewPages(
                sourceID: sourceID,
                shelfChapters: shelfChapters,
                cachedChapters: cachedChapters
            )
        } catch {
            previousBoundaryPreviewPage = nil
            nextBoundaryPreviewPage = nil
            nextReadAloudPreloadSegments = []
        }
    }

    private static func nextReadAloudPreloadSegments(
        currentChapter: SourceChapter?,
        fallbackTitle: String?,
        fallbackURL: String?,
        fallbackOrder: Int?,
        chapters: [ShelfBookChapter],
        cachedChapters: [CachedChapter],
        limit: Int = 10
    ) -> [ReaderReadAloudPreloadSegment] {
        guard let nextChapter = ReaderChapterBoundaryNavigator().adjacentChapter(
            chapters: chapters,
            current: currentChapter,
            action: .nextPage,
            fallbackTitle: fallbackTitle,
            fallbackURL: fallbackURL,
            fallbackOrder: fallbackOrder,
            allowsURLLessChapters: true
        ),
              let cached = ReaderCachedChapterMatcher().cachedChapter(matching: nextChapter, in: cachedChapters)
        else {
            return []
        }
        return cached.text
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .prefix(max(limit, 0))
            .enumerated()
            .map { index, text in
                ReaderReadAloudPreloadSegment(
                    id: "reader-preload-next:\(nextChapter.order):\(index)",
                    title: nextChapter.title,
                    text: text
                )
            }
    }

    private func prefetchMissingBoundaryPreviewPages(
        sourceID: String?,
        shelfChapters: [ShelfBookChapter],
        cachedChapters: [CachedChapter]
    ) {
        guard !isLocalTextBook, sourceID?.homeTrimmedNilIfEmpty != nil else {
            return
        }
        let entries = ReaderChapterBoundaryPrefetchPlanner().missingPreviewChapters(
            currentChapter: currentChapter,
            fallbackTitle: readerViewModel.result.chapterTitle,
            fallbackURL: currentChapter?.url,
            fallbackOrder: currentChapter?.order,
            chapters: shelfChapters,
            cachedChapters: cachedChapters
        )
        let missingEntries = entries.filter { entry in
            guard let key = boundaryPreviewPrefetchKey(for: entry) else {
                return false
            }
            return !boundaryPreviewPrefetchKeys.contains(key)
        }
        guard !missingEntries.isEmpty else {
            return
        }
        for entry in missingEntries {
            if let key = boundaryPreviewPrefetchKey(for: entry) {
                boundaryPreviewPrefetchKeys.insert(key)
            }
        }

        let book = currentBook
        let repository = repository
        boundaryPreviewPrefetchTask?.cancel()
        boundaryPreviewPrefetchTask = Task {
            let loadedCount = await Task.detached(priority: .utility) {
                var loadedCount = 0
                for entry in missingEntries {
                    guard !Task.isCancelled else {
                        return loadedCount
                    }
                    do {
                        _ = try Self.loadChapterContent(
                            book: book,
                            chapter: entry.chapter,
                            action: entry.action,
                            repository: repository,
                            usesCachedContent: true,
                            traceMessage: "◇预读相邻章:\(entry.chapter.title)"
                        )
                        loadedCount += 1
                    } catch {
                        continue
                    }
                }
                return loadedCount
            }.value
            guard !Task.isCancelled, loadedCount > 0 else {
                return
            }
            await MainActor.run {
                self.refreshBoundaryPreviewPages()
            }
        }
    }

    private func boundaryPreviewPrefetchKey(for entry: ReaderChapterBoundaryPrefetchEntry) -> String? {
        guard let url = entry.chapter.url?.homeTrimmedNilIfEmpty else {
            return nil
        }
        return "\(currentBook.id)|\(entry.action.rawValue)|\(url)"
    }

    private func enqueueChapterCacheRange(_ range: ClosedRange<Int>) {
        guard !isChapterCacheEnqueueing else {
            return
        }
        guard let sourceID = currentBook.sourceID.homeTrimmedNilIfEmpty else {
            errorMessage = "缺少书源，无法离线缓存。"
            return
        }
        guard !chapters.isEmpty else {
            errorMessage = "暂无目录，无法离线缓存。"
            return
        }

        isChapterCacheEnqueueing = true
        errorMessage = nil
        let book = currentBook
        let knownChapters = chapters
        let repository = repository
        Task {
            do {
                let enqueuedCount = try await Task.detached(priority: .userInitiated) {
                    let plan = ReaderChapterCacheRangePlanner().plan(
                        bookID: book.id,
                        sourceID: sourceID,
                        chapters: knownChapters,
                        startIndex: range.lowerBound,
                        endIndex: range.upperBound
                    )
                    let enqueuedAt = ISO8601DateFormatter().string(from: Date())
                    for entry in plan.entries {
                        _ = try repository.enqueueChapterCache(
                            bookID: entry.bookID,
                            sourceID: entry.sourceID,
                            chapterURL: entry.chapterURL,
                            chapterTitle: entry.chapterTitle,
                            priority: entry.priority,
                            enqueuedAt: enqueuedAt
                        )
                    }
                    return plan.entries.count
                }.value
                await MainActor.run {
                    self.errorMessage = enqueuedCount > 0 ? "已加入离线缓存队列：\(enqueuedCount) 章" : "所选范围没有可缓存章节。"
                    self.isChapterCacheEnqueueing = false
                }
            } catch {
                await MainActor.run {
                    self.errorMessage = error.localizedDescription
                    self.isChapterCacheEnqueueing = false
                }
            }
        }
    }

    private func refreshBookmarks() {
        do {
            bookmarks = try repository.readerBookmarks(
                bookTitle: currentBook.title,
                author: currentBook.author
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func searchBookContent(query: String, usesRegex: Bool) {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let searchGeneration = bookSearchSession.begin()
        bookSearchTask?.cancel()
        bookSearchResults = []
        guard !trimmedQuery.isEmpty else {
            isBookSearching = false
            return
        }

        isBookSearching = true
        let book = currentBook
        let sourceID = currentBook.sourceID.homeTrimmedNilIfEmpty
        let currentChapter = currentChapter
        let currentContent = readerViewModel.sourceContent
        let currentTitle = currentChapter?.title.homeTrimmedNilIfEmpty
            ?? readerViewModel.result.chapterTitle?.homeTrimmedNilIfEmpty
            ?? currentBook.latestChapterTitle?.homeTrimmedNilIfEmpty
            ?? "当前章节"
        let currentURL = currentChapter?.url?.homeTrimmedNilIfEmpty
        let currentOrder = currentChapter?.order ?? 0
        let knownChapters = chapters
        let repository = repository
        let replaceRules = replaceRules.map(\.rule)
        let replaceEnabled = isReplaceEnabled
        let renderOptions = readerViewModel.displaySettings.renderOptions
        let engine = ReaderContentSearchEngine()
        let searchMode: ReaderContentSearchMode = usesRegex ? .regularExpression : .literal
        if let currentDocument = Self.bookSearchDocument(
            bookTitle: book.title,
            title: currentTitle,
            url: currentURL,
            order: currentOrder,
            content: currentContent,
            identityPrefix: "current",
            replaceRules: replaceRules,
            replaceEnabled: replaceEnabled,
            renderOptions: renderOptions
        ) {
            bookSearchResults.append(contentsOf: engine.search(
                query: trimmedQuery,
                documents: [currentDocument],
                mode: searchMode
            ))
        }

        bookSearchTask = Task {
            do {
                let documents = try await Task.detached(priority: .userInitiated) {
                    try Self.bookSearchDocuments(
                        book: book,
                        sourceID: sourceID,
                        currentChapter: currentChapter,
                        currentContent: currentContent,
                        currentTitle: currentTitle,
                        currentURL: currentURL,
                        currentOrder: currentOrder,
                        knownChapters: knownChapters,
                        repository: repository,
                        replaceRules: replaceRules,
                        replaceEnabled: replaceEnabled,
                        renderOptions: renderOptions,
                        includesCurrentChapter: false
                    )
                }.value
                for document in documents {
                    guard !Task.isCancelled else {
                        return
                    }
                    let matches = engine.search(query: trimmedQuery, documents: [document], mode: searchMode)
                    guard !matches.isEmpty else {
                        await Task.yield()
                        continue
                    }
                    await MainActor.run {
                        guard self.bookSearchSession.accepts(searchGeneration) else {
                            return
                        }
                        self.bookSearchResults.append(contentsOf: matches)
                    }
                    await Task.yield()
                }
                await MainActor.run {
                    guard self.bookSearchSession.accepts(searchGeneration) else {
                        return
                    }
                    self.isBookSearching = false
                }
            } catch {
                await MainActor.run {
                    guard self.bookSearchSession.accepts(searchGeneration) else {
                        return
                    }
                    self.errorMessage = error.localizedDescription
                    self.isBookSearching = false
                }
            }
        }
    }

    private func cancelBookSearch() {
        bookSearchTask?.cancel()
        bookSearchTask = nil
        bookSearchSession.cancel()
        isBookSearching = false
    }

    private func selectBookSearchResult(_ result: ReaderContentSearchResult) {
        readerViewModel.updateSearch(query: result.query)
        pendingBookSearchTextSelection = PendingBookSearchTextSelection(result: result)
        if isBookSearchResultInCurrentChapter(result) {
            applyBookSearchTextSelection(result)
            saveReadingProgressIfNeeded(pageIndex: readerViewModel.pagingState.pageIndex, force: true)
            return
        }

        guard let targetChapter = chapterForBookSearchResult(result) else {
            pendingBookSearchTextSelection = nil
            errorMessage = "未找到搜索结果对应章节。"
            return
        }
        loadChapter(
            targetChapter,
            pageIndex: 0,
            characterOffset: result.characterOffset,
            navigationAction: .none
        )
    }

    private func applyBookSearchTextSelection(_ result: ReaderContentSearchResult) {
        readerViewModel.setCharacterOffset(result.characterOffset)
        _ = readerViewModel.selectText(
            characterOffset: result.characterOffset,
            length: result.matchLength
        )
        pendingBookSearchTextSelection = nil
    }

    private func applyPendingBookSearchTextSelectionIfNeeded() {
        guard let pendingBookSearchTextSelection,
              isPendingBookSearchTextSelectionInCurrentChapter(pendingBookSearchTextSelection) else {
            return
        }
        readerViewModel.setCharacterOffset(pendingBookSearchTextSelection.characterOffset)
        _ = readerViewModel.selectText(
            characterOffset: pendingBookSearchTextSelection.characterOffset,
            length: pendingBookSearchTextSelection.matchLength
        )
        self.pendingBookSearchTextSelection = nil
    }

    private func isPendingBookSearchTextSelectionInCurrentChapter(_ selection: PendingBookSearchTextSelection) -> Bool {
        if let selectionURL = selection.chapterURL?.homeTrimmedNilIfEmpty,
           let currentURL = currentChapter?.url?.homeTrimmedNilIfEmpty {
            return selectionURL == currentURL
        }
        if currentChapter?.order == selection.chapterIndex {
            return true
        }
        return currentChapter?.title.homeSearchKey == selection.chapterTitle.homeSearchKey
    }

    private func restoreReaderJumpStartPosition(_ snapshot: ReaderPositionSnapshot) {
        if isSearchStartSnapshotInCurrentChapter(snapshot) {
            readerViewModel.setCharacterOffset(snapshot.chapterPosition)
            saveReadingProgressIfNeeded(pageIndex: readerViewModel.pagingState.pageIndex, force: true)
            return
        }

        guard let targetChapter = chapterForSearchStartSnapshot(snapshot) else {
            errorMessage = "未找到搜索前位置对应章节。"
            return
        }
        loadChapter(
            targetChapter,
            pageIndex: snapshot.pageIndex,
            characterOffset: snapshot.chapterPosition,
            navigationAction: .none
        )
    }

    private func isBookSearchResultInCurrentChapter(_ result: ReaderContentSearchResult) -> Bool {
        if let resultURL = result.chapterURL.homeTrimmedNilIfEmpty,
           resultURL == currentChapter?.url?.homeTrimmedNilIfEmpty {
            return true
        }
        if result.chapterIndex == currentChapter?.order {
            return true
        }
        return result.chapterTitle.homeTrimmedNilIfEmpty == currentChapter?.title.homeTrimmedNilIfEmpty
    }

    private func isSearchStartSnapshotInCurrentChapter(_ snapshot: ReaderPositionSnapshot) -> Bool {
        if snapshot.chapterIndex == currentChapter?.order {
            return true
        }
        return (snapshot.chapterTitle?.homeSearchKey ?? "") == currentChapter?.title.homeSearchKey
    }

    private func chapterForBookSearchResult(_ result: ReaderContentSearchResult) -> SourceChapter? {
        if let match = Self.chapter(for: result, in: chapters) {
            return match
        }
        refreshChapterList()
        return Self.chapter(for: result, in: chapters)
    }

    private func chapterForSearchStartSnapshot(_ snapshot: ReaderPositionSnapshot) -> SourceChapter? {
        if let match = Self.chapter(for: snapshot, in: chapters) {
            return match
        }
        refreshChapterList()
        if let match = Self.chapter(for: snapshot, in: chapters) {
            return match
        }
        return Self.chapter(for: snapshot, in: allChapters)
    }

    private func lookupDictionary(_ word: String) {
        let lookupWord = Self.dictionaryLookupWord(from: word)
        guard !lookupWord.isEmpty else {
            return
        }
        dictionaryLookupTask?.cancel()
        dictionaryLookupState = ReaderDictionaryLookupState(word: lookupWord, isLoading: true)
        let repository = repository
        dictionaryLookupTask = Task {
            do {
                let rules = try repository.dictionaryRules(enabledOnly: true)
                let state = try await Task.detached(priority: .userInitiated) {
                    try Self.dictionaryLookupState(word: lookupWord, rules: rules)
                }.value
                await MainActor.run {
                    guard !Task.isCancelled else {
                        return
                    }
                    self.dictionaryLookupState = state
                }
            } catch {
                await MainActor.run {
                    guard !Task.isCancelled else {
                        return
                    }
                    self.dictionaryLookupState = ReaderDictionaryLookupState(
                        word: lookupWord,
                        isLoading: false,
                        failures: [
                            ReaderDictionaryLookupFailure(
                                id: "dictionary",
                                ruleName: "词典",
                                message: error.localizedDescription
                            )
                        ]
                    )
                }
            }
        }
    }

    private func refreshReplaceRules() {
        do {
            replaceRules = try repository.replaceRuleRecords().map { record in
                ReaderReplaceRuleState(id: record.storageID, rule: record.rule)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func refreshReaderAppearancePresets() {
        do {
            readerAppearancePresets = try Self.loadReaderAppearancePresets(repository: repository)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func refreshReaderFontAssets() {
        do {
            readerFontAssets = try repository.readerFontAssets()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func refreshReaderTtsEngines() {
        readerTtsEngines = Self.loadReaderTtsEngines(repository: repository)
    }

    private func saveReplaceEnabled(_ enabled: Bool) {
        isReplaceEnabled = enabled
        do {
            var book = currentBook
            var readConfig = book.readConfig?.objectValue ?? [:]
            readConfig["useReplaceRule"] = .bool(enabled)
            book.readConfig = .object(readConfig)
            try repository.saveShelfBook(book)
            currentBook = book
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func saveAutoSourceSwitchEnabled(_ enabled: Bool) {
        autoSourceSwitchEnabled = enabled
        do {
            try repository.saveAutoSourceSwitchEnabled(enabled)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func saveReSegmentEnabled(_ enabled: Bool) {
        do {
            var book = currentBook
            var readConfig = book.readConfig?.objectValue ?? [:]
            readConfig["reSegment"] = .bool(enabled)
            book.readConfig = .object(readConfig)
            try repository.saveShelfBook(book)
            currentBook = book
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func saveImageStyle(_ style: ReaderImageStyle) {
        do {
            var book = currentBook
            book.readConfig = style.applying(to: book.readConfig)
            try repository.saveShelfBook(book)
            currentBook = book
            imageStyle = style
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func saveBookPageAnimation(_ animation: ReaderBookPageAnimation) {
        do {
            var book = currentBook
            book.readConfig = animation.applying(to: book.readConfig)
            if let rawAndroidJSON = animation.applying(toRawAndroidJSON: book.rawAndroidJSON) {
                book.rawAndroidJSON = rawAndroidJSON
            }
            try repository.saveShelfBook(book)
            currentBook = book
            bookPageAnimation = animation
            interactionSettings = animation.effectiveSettings(default: defaultInteractionSettings)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func saveDefaultPageAnimation(_ animation: ReaderBookPageAnimation) {
        let resolved = animation.resolvedDefault
        defaultInteractionSettings = resolved.effectiveSettings(default: defaultInteractionSettings)
        interactionSettings = defaultInteractionSettings
        saveActiveReaderAppearance(
            displaySettings: readerViewModel.displaySettings,
            interactionSettings: defaultInteractionSettings
        )
        saveBookPageAnimation(.followDefault)
    }

    private func saveSimulatedReadingSettings(_ settings: ReaderSimulatedReadingSettings) {
        do {
            var book = currentBook
            book.readConfig = settings.applying(to: book.readConfig)
            try repository.saveShelfBook(book)
            currentBook = book
            simulatedReadingSettings = settings
            chapters = settings.limitedChapters(allChapters)
            appendSimulatedReadingTrace(settings: settings, book: book)
            if let currentChapter,
               !isChapterAvailable(currentChapter, in: chapters),
               let targetChapter = chapters.last {
                loadChapter(targetChapter, pageIndex: 0, characterOffset: nil, navigationAction: .none)
            } else if chapters.isEmpty && settings.isEnabled {
                errorMessage = "模拟追读当前没有可读章节。"
            } else {
                errorMessage = settings.isEnabled ? "已启用模拟追读" : "已关闭模拟追读"
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func appendSimulatedReadingTrace(settings: ReaderSimulatedReadingSettings, book: ShelfBook) {
        var trace = SourceTrace()
        trace.recordDebug(sourceID: book.title, message: "⇒保存模拟追读:\(book.title)")
        trace.recordDebug(sourceID: book.title, message: "◇启用:\(settings.isEnabled)")
        trace.recordDebug(
            sourceID: book.title,
            message: "◇起始:\(settings.startDate) 第\(settings.startChapter + 1)章 每日\(settings.dailyChapters)章"
        )
        trace.recordDebug(sourceID: book.title, message: "└保存模拟追读完成:\(book.title)", state: 1000)
        traceStore.append(trace, title: "≡ 模拟追读：\(book.title)")
    }

    private func saveReplaceRuleEnabled(ruleID: String, enabled: Bool) {
        do {
            guard var rule = try repository.replaceRule(id: ruleID) else {
                return
            }
            rule.raw["enabled"] = .bool(enabled)
            rule.raw["isEnabled"] = .bool(enabled)
            _ = try repository.saveReplaceRule(rule, storageID: ruleID)
            refreshReplaceRules()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func saveEditedChapterContent(_ content: SourceChapterContent) {
        guard let chapterURL = currentChapter?.url?.homeTrimmedNilIfEmpty
            ?? currentBook.bookURL?.homeTrimmedNilIfEmpty else {
            errorMessage = "当前章节没有可保存的地址。"
            return
        }
        let cachedAt = ISO8601DateFormatter().string(from: Date())
        let cached = CachedChapter(
            id: [currentBook.id, chapterURL].joined(separator: "\u{1F}"),
            bookID: currentBook.id,
            sourceID: currentBook.sourceID?.homeTrimmedNilIfEmpty,
            chapterURL: chapterURL,
            chapterTitle: currentChapter?.title ?? readerViewModel.result.chapterTitle,
            content: content,
            cachedAt: cachedAt
        )
        do {
            try repository.saveCachedChapter(cached)
            refreshBoundaryPreviewPages()
            errorMessage = "已保存正文"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func saveEditedChapterTitle(_ title: String) {
        let normalized = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else {
            return
        }
        let previousChapter = currentChapter
        let cachedAt = ISO8601DateFormatter().string(from: Date())
        do {
            if let sourceID = currentBook.sourceID?.homeTrimmedNilIfEmpty {
                var storedChapters = try repository.shelfBookChapters(bookID: currentBook.id, sourceID: sourceID)
                if let index = storedChapters.firstIndex(where: {
                    Self.matchesChapterRow($0, currentChapter: previousChapter)
                }) {
                    storedChapters[index].chapterTitle = normalized
                    storedChapters[index].cachedAt = cachedAt
                    try repository.saveShelfBookChapters([storedChapters[index]])
                } else if let previousChapter {
                    var renamedChapter = previousChapter
                    renamedChapter.title = normalized
                    try repository.saveShelfBookChapters([
                        ShelfBookChapter(
                            bookID: currentBook.id,
                            sourceID: sourceID,
                            chapter: renamedChapter,
                            cachedAt: cachedAt
                        )
                    ])
                }
                refreshChapterList()
            }

            if var renamedChapter = previousChapter {
                renamedChapter.title = normalized
                currentChapter = renamedChapter
                allChapters = allChapters.map {
                    Self.matchesSourceChapter($0, currentChapter: previousChapter) ? renamedChapter : $0
                }
                chapters = chapters.map {
                    Self.matchesSourceChapter($0, currentChapter: previousChapter) ? renamedChapter : $0
                }
            }

            if let chapterURL = previousChapter?.url?.homeTrimmedNilIfEmpty
                ?? currentBook.bookURL?.homeTrimmedNilIfEmpty,
               var cached = try repository.cachedChapter(bookID: currentBook.id, chapterURL: chapterURL) {
                cached.chapterTitle = normalized
                cached.cachedAt = cachedAt
                try repository.saveCachedChapter(cached)
            }

            errorMessage = "已保存章节标题"
            refreshBoundaryPreviewPages()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    nonisolated private static func matchesChapterRow(
        _ row: ShelfBookChapter,
        currentChapter: SourceChapter?
    ) -> Bool {
        guard let currentChapter else {
            return false
        }
        if let left = row.chapterURL?.homeTrimmedNilIfEmpty,
           let right = currentChapter.url?.homeTrimmedNilIfEmpty {
            return left == right
        }
        return row.order == currentChapter.order
            && row.chapterTitle.homeSearchKey == currentChapter.title.homeSearchKey
    }

    nonisolated private static func matchesSourceChapter(
        _ chapter: SourceChapter,
        currentChapter: SourceChapter?
    ) -> Bool {
        guard let currentChapter else {
            return false
        }
        if let left = chapter.url?.homeTrimmedNilIfEmpty,
           let right = currentChapter.url?.homeTrimmedNilIfEmpty {
            return left == right
        }
        return chapter.order == currentChapter.order
            && chapter.title.homeSearchKey == currentChapter.title.homeSearchKey
    }

    private func saveReaderReplaceRule(_ rule: ReplaceRule) {
        do {
            _ = try repository.saveReplaceRule(rule)
            refreshReplaceRules()
            if !isReplaceEnabled {
                saveReplaceEnabled(true)
            }
            errorMessage = "已保存净化规则"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func saveDisplaySettings(_ settings: ReaderDisplaySettings) {
        saveActiveReaderAppearance(displaySettings: settings, interactionSettings: defaultInteractionSettings)
        refreshBoundaryPreviewPages()
    }

    private func saveInteractionSettings(_ settings: ReaderInteractionSettings) {
        var settingsForDefault = settings
        if bookPageAnimation.isBookOverride {
            settingsForDefault.mode = defaultInteractionSettings.mode
            settingsForDefault.turnStyle = defaultInteractionSettings.turnStyle
        }
        defaultInteractionSettings = settingsForDefault
        interactionSettings = bookPageAnimation.effectiveSettings(default: settingsForDefault)
        saveActiveReaderAppearance(displaySettings: readerViewModel.displaySettings, interactionSettings: settingsForDefault)
    }

    private func saveActiveReaderAppearance(
        displaySettings: ReaderDisplaySettings,
        interactionSettings: ReaderInteractionSettings
    ) {
        do {
            _ = try repository.saveReaderAppearance(ReaderAppearanceEnvelope(
                displaySettings: displaySettings,
                interactionSettings: interactionSettings
            ))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func addBookmark() -> ReaderBookmarkEditorDraft {
        let bookmark = ReaderBookmarkEnvelope(
            snapshot: readerViewModel.positionSnapshot(
                chapterIndex: currentChapter?.order ?? 0,
                bookAuthor: currentBook.author,
                readAt: String(Int64(Date().timeIntervalSince1970 * 1000))
            ),
            bookURL: currentBook.bookURL,
            selectedText: readerViewModel.currentPage.text.trimmingCharacters(in: .whitespacesAndNewlines),
            note: ""
        )
        return ReaderBookmarkEditorDraft(newBookmark: bookmark)
    }

    private func addSelectionBookmark(text: String, characterOffset: Int) -> ReaderBookmarkEditorDraft {
        let selectionSnapshot = readerViewModel.positionSnapshot(
            chapterIndex: currentChapter?.order ?? 0,
            characterOffset: characterOffset,
            bookAuthor: currentBook.author,
            readAt: String(Int64(Date().timeIntervalSince1970 * 1000))
        )
        let bookmark = ReaderBookmarkEnvelope(
            snapshot: selectionSnapshot,
            bookURL: currentBook.bookURL,
            selectedText: text,
            note: ""
        )
        return ReaderBookmarkEditorDraft(newBookmark: bookmark)
    }

    private func saveBookmarkDraft(_ draft: ReaderBookmarkEditorDraft) {
        do {
            let bookmark = draft.makeBookmark()
            let savedID = try repository.saveReaderBookmark(bookmark)
            if let oldID = draft.id, oldID != savedID {
                try repository.deleteReaderBookmarks(ids: [oldID])
            }
            refreshBookmarks()
            appendBookmarkTrace(bookmark, action: "保存书签", title: "≡ 保存书签：\(currentBook.title)")
            errorMessage = "已保存书签"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteBookmark(_ bookmark: ReaderBookmarkEnvelope) {
        do {
            try repository.deleteReaderBookmarks(ids: [bookmark.id])
            refreshBookmarks()
            appendBookmarkTrace(bookmark, action: "删除书签", title: "≡ 删除书签：\(currentBook.title)")
            errorMessage = "已删除书签"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func appendBookmarkTrace(_ bookmark: ReaderBookmarkEnvelope, action: String, title: String) {
        var trace = SourceTrace()
        let sourceID = bookmark.bookTitle ?? currentBook.title
        trace.recordDebug(sourceID: sourceID, message: "⇒\(action):\(bookmark.chapterName ?? "未知章节")")
        trace.recordDebug(sourceID: sourceID, message: "◇位置:\(bookmark.chapterIndex):\(bookmark.chapterPosition)")
        if let text = bookmark.bookText?.homeTrimmedNilIfEmpty {
            trace.recordDebug(sourceID: sourceID, message: "◇选文:\(String(text.prefix(40)))")
        }
        trace.recordDebug(sourceID: sourceID, message: "└\(action)完成:\(bookmark.id)", state: 1000)
        traceStore.append(trace, title: title)
    }

    private func loadBookmark(_ bookmark: ReaderBookmarkEnvelope) {
        if isBookmarkInCurrentChapter(bookmark) {
            readerViewModel.setCharacterOffset(bookmark.chapterPosition)
            saveReadingProgressIfNeeded(pageIndex: readerViewModel.pagingState.pageIndex, force: true)
            return
        }

        let targetChapter = chapterForBookmark(bookmark)
        guard let targetChapter else {
            errorMessage = "未找到书签对应章节。"
            return
        }
        loadChapter(
            targetChapter,
            pageIndex: 0,
            characterOffset: bookmark.chapterPosition,
            navigationAction: .none
        )
    }

    private func isBookmarkInCurrentChapter(_ bookmark: ReaderBookmarkEnvelope) -> Bool {
        if bookmark.chapterIndex == currentChapter?.order {
            return true
        }
        let bookmarkTitle = bookmark.chapterName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let currentTitle = currentChapter?.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return bookmarkTitle?.isEmpty == false && bookmarkTitle == currentTitle
    }

    private func chapterForBookmark(_ bookmark: ReaderBookmarkEnvelope) -> SourceChapter? {
        if let match = chapters.first(where: { $0.order == bookmark.chapterIndex }) {
            return match
        }
        if let bookmarkTitle = bookmark.chapterName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !bookmarkTitle.isEmpty,
           let match = chapters.first(where: { $0.title.trimmingCharacters(in: .whitespacesAndNewlines) == bookmarkTitle }) {
            return match
        }
        refreshChapterList()
        if let match = chapters.first(where: { $0.order == bookmark.chapterIndex }) {
            return match
        }
        if let bookmarkTitle = bookmark.chapterName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !bookmarkTitle.isEmpty {
            return chapters.first { $0.title.trimmingCharacters(in: .whitespacesAndNewlines) == bookmarkTitle }
        }
        return nil
    }

    private func isChapterAvailable(_ chapter: SourceChapter, in chapters: [SourceChapter]) -> Bool {
        if let url = chapter.url.homeTrimmedNilIfEmpty {
            return chapters.contains { $0.url.homeTrimmedNilIfEmpty == url }
        }
        return chapters.contains {
            $0.order == chapter.order
                || $0.title.homeSearchKey == chapter.title.homeSearchKey
        }
    }

    private func prepareBookSourceSwitch() {
        guard !isPreparingSourceSwitch else {
            return
        }
        isPreparingSourceSwitch = true
        errorMessage = nil
        let book = currentBook
        let currentChapter = currentChapter
        let repository = repository
        Task {
            do {
                let preparation = try await Task.detached(priority: .userInitiated) {
                    try homeBookSourceSwitchPreparation(
                        for: book,
                        currentChapter: currentChapter,
                        repository: repository
                    )
                }.value
                await MainActor.run {
                    if !preparation.trace.events.isEmpty {
                        traceStore.append(preparation.trace, title: "≡ 整本换源：\(currentBook.title)")
                    }
                    sourceSwitchSheet = HomeBookSourceSwitchSheet(
                        id: [preparation.book.id, UUID().uuidString].joined(separator: "\u{1F}"),
                        viewModel: SourceSwitchConfirmationViewModel(
                            repository: repository,
                            book: preparation.book,
                            batch: preparation.batch,
                            currentChapter: currentChapter ?? preparation.currentChapter
                        )
                    )
                    isPreparingSourceSwitch = false
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    isPreparingSourceSwitch = false
                }
            }
        }
    }

    private func refreshAfterBookSourceSwitch() {
        do {
            guard let storedBook = try repository.shelfBooks().first(where: { $0.id == currentBook.id }),
                  storedBook != currentBook else {
                return
            }
            currentBook = storedBook
            isReplaceEnabled = Self.readerReplaceEnabled(book: storedBook)
            refreshChapterList()

            guard let sourceID = storedBook.sourceID.homeTrimmedNilIfEmpty else {
                return
            }
            let savedChapters = try repository.shelfBookChapters(bookID: storedBook.id, sourceID: sourceID)
            let progress = ReaderProgressResumeResolver().latestProgress(
                from: try repository.readerProgressRecords(),
                bookTitle: storedBook.title,
                author: storedBook.author
            )
            let targetChapter = ShelfBookChapterResolver().currentChapter(
                chapters: savedChapters,
                progress: progress
            ) ?? chapters.first
            if let targetChapter {
                loadChapter(targetChapter, pageIndex: 0, characterOffset: progress?.chapterPosition, navigationAction: .none)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func restoreBookSource() {
        guard !isRestoringSource else {
            return
        }
        isRestoringSource = true
        errorMessage = nil
        let book = currentBook
        let repository = repository
        Task {
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try BookshelfSourceRestoreResolver(repository: repository).restoreLatest(book: book)
                }.value
                await MainActor.run {
                    traceStore.append(result.trace, title: "≡ 还源：\(book.title)")
                    applyRestoredBookSource(result.rollbackPlan)
                    errorMessage = "已还源"
                    isRestoringSource = false
                }
            } catch let failure as BookshelfSourceRestoreFailure {
                await MainActor.run {
                    if !failure.trace.events.isEmpty {
                        traceStore.append(failure.trace, title: "≡ 还源：\(book.title)")
                    }
                    errorMessage = failure.localizedDescription
                    isRestoringSource = false
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    isRestoringSource = false
                }
            }
        }
    }

    private func applyRestoredBookSource(_ plan: SourceSwitchRollbackPlan) {
        do {
            guard let storedBook = try repository.shelfBooks().first(where: { $0.id == plan.bookID }) else {
                refreshAfterBookSourceSwitch()
                return
            }
            currentBook = storedBook
            isReplaceEnabled = Self.readerReplaceEnabled(book: storedBook)
            refreshChapterList()
            if let targetChapter = restoredChapter(from: plan) {
                loadChapter(targetChapter, pageIndex: 0, characterOffset: nil, navigationAction: .none)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func restoredChapter(from plan: SourceSwitchRollbackPlan) -> SourceChapter? {
        let restored = plan.restored
        if let url = restored.chapterURL?.homeTrimmedNilIfEmpty,
           let match = chapters.first(where: { $0.url?.homeTrimmedNilIfEmpty == url }) {
            return match
        }
        if let index = restored.chapterIndex,
           let match = chapters.first(where: { $0.order == index }) {
            return match
        }
        if let titleKey = restored.chapterTitle?.homeSearchKey,
           !titleKey.isEmpty,
           let match = chapters.first(where: { $0.title.homeSearchKey == titleKey }) {
            return match
        }
        return chapters.first
    }

    private func prepareChapterSourceReplacement() {
        guard !isPreparingReplacement else {
            return
        }
        isPreparingReplacement = true
        errorMessage = nil
        var destination = destination
        destination.book = currentBook
        let currentChapter = currentChapter
        let repository = repository
        Task {
            do {
                let preparation = try await Task.detached(priority: .userInitiated) {
                    try Self.chapterSourceReplacementPreparation(
                        destination: destination,
                        currentChapter: currentChapter,
                        repository: repository
                    )
                }.value
                await MainActor.run {
                    if !preparation.trace.events.isEmpty {
                        traceStore.append(preparation.trace, title: "≡ 单章换源：\(currentBook.title)")
                    }
                    replacementSheet = preparation.sheet
                    isPreparingReplacement = false
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    isPreparingReplacement = false
                }
            }
        }
    }

    private func handleChapterSourceReplacement(_ result: ChapterSourceReplacementResult) {
        currentChapter = result.chapter
        readerViewModel.replaceDocument(ReaderTextDocument(
            bookTitle: currentBook.title,
            chapterTitle: result.chapter.title,
            content: result.content
        ), pageIndex: 0)
        refreshBoundaryPreviewPages()
        if !result.trace.events.isEmpty {
            traceStore.append(result.trace, title: "≡ 单章替换：\(result.chapter.title)")
        }
        replacementSheet = nil
    }

    nonisolated private static func loadAdjacentChapter(
        book: ShelfBook,
        currentChapter: SourceChapter?,
        action: ReaderNavigationAction,
        fallbackTitle: String? = nil,
        fallbackURL: String? = nil,
        fallbackOrder: Int? = nil,
        knownChapters: [SourceChapter] = [],
        repository: CompatibilityRepository
    ) throws -> HomeAdjacentChapterLoadResult {
        let sourceID = book.sourceID.homeTrimmedNilIfEmpty
        let storedChapters = try repository.shelfBookChapters(bookID: book.id, sourceID: sourceID)
        let allChapters = mergedShelfChapters(
            storedChapters: storedChapters,
            knownChapters: knownChapters,
            book: book,
            sourceID: sourceID
        )
        let progress = ReaderProgressResumeResolver().latestProgress(
            from: try repository.readerProgressRecords(),
            bookTitle: book.title,
            author: book.author
        )
        let simulatedSettings = ReaderSimulatedReadingSettings(
            readConfig: book.readConfig,
            fallbackStartChapter: fallbackOrder ?? progress?.chapterIndex ?? currentChapter?.order ?? 0
        )
        let chapters = simulatedSettings.limitedChapters(allChapters.map(\.sourceChapter)).map {
            ShelfBookChapter(
                bookID: book.id,
                sourceID: sourceID,
                chapter: $0,
                cachedAt: book.updatedAt ?? ISO8601DateFormatter().string(from: Date())
            )
        }
        let navigator = ReaderChapterBoundaryNavigator()
        let targetChapter = try navigator.adjacentChapter(
            chapters: chapters,
            current: currentChapter,
            action: action,
            fallbackTitle: fallbackTitle ?? book.latestChapterTitle,
            fallbackURL: fallbackURL,
            fallbackOrder: fallbackOrder ?? progress?.chapterIndex
        ) ?? cachedReadableAdjacentChapter(
            navigator: navigator,
            chapters: chapters,
            currentChapter: currentChapter,
            action: action,
            fallbackTitle: fallbackTitle ?? book.latestChapterTitle,
            fallbackURL: fallbackURL,
            fallbackOrder: fallbackOrder ?? progress?.chapterIndex,
            book: book,
            sourceID: sourceID,
            repository: repository
        )
        guard let targetChapter else {
            throw HomeBookOpenError.noAdjacentChapter(action)
        }

        return try loadChapterContent(
            book: book,
            chapter: targetChapter,
            action: action,
            repository: repository
        )
    }

    nonisolated private static func cachedReadableAdjacentChapter(
        navigator: ReaderChapterBoundaryNavigator,
        chapters: [ShelfBookChapter],
        currentChapter: SourceChapter?,
        action: ReaderNavigationAction,
        fallbackTitle: String?,
        fallbackURL: String?,
        fallbackOrder: Int?,
        book: ShelfBook,
        sourceID: String?,
        repository: CompatibilityRepository
    ) throws -> SourceChapter? {
        guard let candidate = navigator.adjacentChapter(
            chapters: chapters,
            current: currentChapter,
            action: action,
            fallbackTitle: fallbackTitle,
            fallbackURL: fallbackURL,
            fallbackOrder: fallbackOrder,
            allowsURLLessChapters: true
        ) else {
            return nil
        }
        if candidate.url?.homeTrimmedNilIfEmpty != nil {
            return candidate
        }
        return try cachedReaderChapter(
            book: book,
            targetChapter: candidate,
            sourceID: sourceID,
            repository: repository
        ) == nil ? nil : candidate
    }

    nonisolated private static func mergedShelfChapters(
        storedChapters: [ShelfBookChapter],
        knownChapters: [SourceChapter],
        book: ShelfBook,
        sourceID: String?
    ) -> [ShelfBookChapter] {
        let cachedAt = book.updatedAt ?? ISO8601DateFormatter().string(from: Date())
        var merged = storedChapters
        var identities = Set(storedChapters.map(chapterIdentity))
        for chapter in knownChapters {
            let row = ShelfBookChapter(
                bookID: book.id,
                sourceID: sourceID,
                chapter: chapter,
                cachedAt: cachedAt
            )
            guard identities.insert(chapterIdentity(row)).inserted else {
                continue
            }
            merged.append(row)
        }
        return merged
    }

    nonisolated private static func chapterIdentity(_ chapter: ShelfBookChapter) -> String {
        if let url = chapter.chapterURL.homeTrimmedNilIfEmpty {
            return "url:\(url)"
        }
        let title = chapter.chapterTitle.homeSearchKey
        if !title.isEmpty {
            return "title:\(title)"
        }
        return "order:\(chapter.order)"
    }

    nonisolated private static func refreshCurrentChapterContent(
        book: ShelfBook,
        currentChapter: SourceChapter?,
        fallbackTitle: String?,
        fallbackURL: String?,
        fallbackOrder: Int?,
        repository: CompatibilityRepository
    ) throws -> HomeAdjacentChapterLoadResult {
        guard let sourceID = book.sourceID.homeTrimmedNilIfEmpty else {
            throw HomeBookOpenError.missingSourceOrURL
        }
        let chapters = try repository.shelfBookChapters(bookID: book.id, sourceID: sourceID)
        let progress = ReaderProgressResumeResolver().latestProgress(
            from: try repository.readerProgressRecords(),
            bookTitle: book.title,
            author: book.author
        )
        let matchedChapter = ReaderChapterBoundaryNavigator().currentChapter(
            chapters: chapters,
            current: currentChapter,
            fallbackTitle: fallbackTitle ?? book.latestChapterTitle,
            fallbackURL: fallbackURL,
            fallbackOrder: fallbackOrder ?? progress?.chapterIndex
        )
        let fallbackChapter: SourceChapter?
        if let fallbackURL = fallbackURL?.homeTrimmedNilIfEmpty {
            fallbackChapter = SourceChapter(
                title: fallbackTitle?.homeTrimmedNilIfEmpty ?? currentChapter?.title ?? "",
                url: fallbackURL,
                order: fallbackOrder ?? progress?.chapterIndex ?? currentChapter?.order ?? 0
            )
        } else {
            fallbackChapter = nil
        }
        let currentReadableChapter = currentChapter?.url?.homeTrimmedNilIfEmpty == nil ? nil : currentChapter
        guard let targetChapter = matchedChapter ?? currentReadableChapter ?? fallbackChapter ?? currentChapter else {
            throw HomeBookOpenError.missingCurrentChapter
        }
        return try loadChapterContent(
            book: book,
            chapter: targetChapter,
            action: .none,
            repository: repository,
            usesCachedContent: false,
            traceMessage: "◇刷新本章:\(targetChapter.title)"
        )
    }

    nonisolated private static func deleteCachedChapterContent(
        book: ShelfBook,
        chapters: [SourceChapter],
        currentChapter: SourceChapter?,
        fallbackURL: String?,
        fallbackOrder: Int?,
        scope: ReaderChapterContentRefreshScope,
        repository: CompatibilityRepository
    ) throws -> Int {
        let sourceID = book.sourceID.homeTrimmedNilIfEmpty
        let plan = ReaderChapterContentRefreshPlanner().plan(
            chapters: chapters,
            currentChapter: currentChapter,
            fallbackURL: fallbackURL,
            fallbackOrder: fallbackOrder,
            scope: scope
        )
        if plan.includesEntireBook {
            return try repository.deleteCachedChapters(bookID: book.id, sourceID: sourceID)
        }

        let targetURLs = Set(plan.chapterURLs)
        guard !targetURLs.isEmpty else {
            return 0
        }
        let cachedIDs = try repository.cachedChapters(bookID: book.id, sourceID: sourceID)
            .filter { targetURLs.contains($0.chapterURL) }
            .map(\.id)
        return try repository.deleteCachedChapters(ids: Set(cachedIDs))
    }

    nonisolated private static func refreshTraceTitle(
        scope: ReaderChapterContentRefreshScope,
        chapterTitle: String,
        deletedCount: Int
    ) -> String {
        switch scope {
        case .current:
            return "≡ 刷新本章：\(chapterTitle)"
        case .remaining:
            return "≡ 刷新后续章节：\(deletedCount)章缓存"
        case .all:
            return "≡ 刷新全部章节：\(deletedCount)章缓存"
        }
    }

    nonisolated private static func updateReaderChapterList(
        book: ShelfBook,
        repository: CompatibilityRepository
    ) throws -> HomeReaderChapterListRefreshResult {
        var resolver = BookshelfBookUpdateResolver(
            repository: repository,
            transport: URLSessionSourceTransport(
                configuration: URLSessionSourceTransportConfiguration(
                    timeoutIntervalForRequest: 10,
                    timeoutIntervalForResource: 18
                )
            )
        )
        let result = try resolver.updateBook(book)
        let chapters = try repository.shelfBookChapters(
            bookID: result.book.id,
            sourceID: result.book.sourceID
        ).map(\.sourceChapter)
        return HomeReaderChapterListRefreshResult(
            book: result.book,
            chapters: chapters,
            savedChapterCount: result.savedChapterCount,
            trace: result.trace
        )
    }

    nonisolated private static func loadChapterContent(
        book: ShelfBook,
        chapter targetChapter: SourceChapter,
        action: ReaderNavigationAction,
        repository: CompatibilityRepository,
        usesCachedContent: Bool = true,
        traceMessage: String? = nil
    ) throws -> HomeAdjacentChapterLoadResult {
        let sourceID = book.sourceID.homeTrimmedNilIfEmpty
        if usesCachedContent,
           let cached = try cachedReaderChapter(
            book: book,
            targetChapter: targetChapter,
            sourceID: sourceID,
            repository: repository
           ) {
            var trace = SourceTrace()
            trace.recordParse(sourceID: sourceID ?? book.id, message: "cachedReaderChapter")
            return HomeAdjacentChapterLoadResult(
                chapter: targetChapter,
                document: ReaderTextDocument(
                    bookTitle: book.title,
                    chapterTitle: cached.chapterTitle ?? targetChapter.title,
                    content: cached.content
                ),
                trace: trace
            )
        }

        guard let sourceID else {
            throw HomeBookOpenError.missingSourceOrURL
        }
        guard let chapterURL = targetChapter.url?.homeTrimmedNilIfEmpty else {
            throw HomeBookOpenError.noReadableChapter
        }

        if LocalTextBookResolver.isLocalTextBook(book) {
            throw HomeBookOpenError.noReadableChapter
        }
        guard let source = try bookSource(sourceID: sourceID, repository: repository) else {
            throw HomeBookOpenError.sourceNotFound(sourceID)
        }

        let storedVariables = BookshelfRuleVariables.variables(
            bookVariable: book.variable,
            sourceVariable: try repository.bookSourceVariable(sourceID: sourceID)
        )
        var pipeline = SourcePipeline(
            transport: URLSessionSourceTransport(
                configuration: URLSessionSourceTransportConfiguration(
                    timeoutIntervalForRequest: 10,
                    timeoutIntervalForResource: 18
                )
            )
        )
        pipeline.trace.recordDebug(
            sourceID: sourceID,
            message: traceMessage
                ?? (action == .previousPage ? "◇加载上一章:\(targetChapter.title)" : "◇加载下一章:\(targetChapter.title)")
        )
        let content = try pipeline.contentPages(
            source: source,
            chapterURL: chapterURL,
            maxPages: 5,
            storedVariables: storedVariables,
            chapter: targetChapter
        )
        guard content.kind != .empty else {
            throw HomeBookOpenError.noReadableChapter
        }

        let cachedAt = ISO8601DateFormatter().string(from: Date())
        let cached = CachedChapter(
            id: [book.id, chapterURL].joined(separator: "\u{1F}"),
            bookID: book.id,
            sourceID: sourceID,
            chapterURL: chapterURL,
            chapterTitle: targetChapter.title,
            content: content,
            cachedAt: cachedAt
        )
        try repository.saveCachedChapter(cached)
        return HomeAdjacentChapterLoadResult(
            chapter: targetChapter,
            document: ReaderTextDocument(
                bookTitle: book.title,
                chapterTitle: targetChapter.title,
                content: content
            ),
            trace: pipeline.trace
        )
    }

    nonisolated private static func readerAutoSourceSwitchAttempt(
        for book: ShelfBook,
        failedChapter: SourceChapter?,
        error: Error,
        repository: CompatibilityRepository
    ) throws -> HomeBookAutoSourceSwitchAttempt {
        var prefixTrace = SourceTrace()
        let sourceID = book.sourceID.homeTrimmedNilIfEmpty ?? book.id
        prefixTrace.recordDebug(sourceID: sourceID, message: "⇒阅读失败自动换源:\(book.title)")
        if let failedChapter {
            prefixTrace.recordDebug(sourceID: sourceID, message: "◇失败章节:\(failedChapter.title)")
        }
        prefixTrace.recordDebug(
            sourceID: sourceID,
            message: "◇原始错误:\(error.localizedDescription)",
            state: -1
        )

        var resolver = BookshelfAutoSourceSwitchResolver(
            repository: repository,
            transport: URLSessionSourceTransport(
                configuration: URLSessionSourceTransportConfiguration(
                    timeoutIntervalForRequest: 8,
                    timeoutIntervalForResource: 16
                )
            )
        )
        guard let result = try resolver.switchSourceIfReadable(book: book, currentChapter: failedChapter) else {
            return HomeBookAutoSourceSwitchAttempt(
                destination: nil,
                trace: SourceTrace(events: prefixTrace.events + resolver.pipeline.trace.events)
            )
        }
        let trace = SourceTrace(events: prefixTrace.events + result.trace.events)
        return HomeBookAutoSourceSwitchAttempt(
            destination: HomeBookReaderDestination(
                id: [result.book.id, result.chapter.url ?? result.chapter.title].joined(separator: "\u{1F}"),
                book: result.book,
                document: ReaderTextDocument(
                    bookTitle: result.book.title,
                    chapterTitle: result.chapter.title,
                    content: result.content
                ),
                currentChapter: result.chapter,
                trace: trace
            ),
            trace: trace
        )
    }

    nonisolated private static func cachedReaderChapter(
        book: ShelfBook,
        targetChapter: SourceChapter,
        sourceID: String?,
        repository: CompatibilityRepository
    ) throws -> CachedChapter? {
        let matcher = ReaderCachedChapterMatcher()
        if let sourceID,
           let cached = matcher.cachedChapter(
            matching: targetChapter,
            in: try repository.cachedChapters(bookID: book.id, sourceID: sourceID)
                .filter { $0.content.kind != .empty }
           ) {
            return cached
        }

        let allCached = try repository.cachedChapters(bookID: book.id)
            .filter { $0.content.kind != .empty }
        guard sourceID == nil else {
            guard let targetURL = targetChapter.url?.homeTrimmedNilIfEmpty else {
                return nil
            }
            return allCached.first { $0.chapterURL.homeTrimmedNilIfEmpty == targetURL }
        }
        return matcher.cachedChapter(matching: targetChapter, in: allCached)
    }

    nonisolated private static func readerDisplaySettings(repository: CompatibilityRepository) -> ReaderDisplaySettings {
        (try? repository.readerAppearance(id: ReaderAppearanceEnvelope.activeReaderAppearanceID))?.displaySettings
            ?? .default
    }

    nonisolated private static func readerAppearancePresets(repository: CompatibilityRepository) -> [ReaderAppearanceEnvelope] {
        (try? loadReaderAppearancePresets(repository: repository)) ?? []
    }

    nonisolated private static func readerFontAssets(repository: CompatibilityRepository) -> [ReaderFontAsset] {
        (try? repository.readerFontAssets()) ?? []
    }

    nonisolated private static func loadReaderTtsEngines(repository: CompatibilityRepository) -> [TtsEngineConfig] {
        (try? repository.ttsEngines()) ?? []
    }

    nonisolated private static func readerAutoSourceSwitchEnabled(repository: CompatibilityRepository) -> Bool {
        (try? repository.autoSourceSwitchEnabled()) ?? true
    }

    nonisolated private static func loadReaderAppearancePresets(
        repository: CompatibilityRepository
    ) throws -> [ReaderAppearanceEnvelope] {
        try repository.readerAppearances().filter { appearance in
            appearance.id != ReaderAppearanceEnvelope.activeReaderAppearanceID
                && (appearance.kind == .theme || appearance.kind == .layout)
        }
    }

    nonisolated private static func readerInteractionSettings(repository: CompatibilityRepository) -> ReaderInteractionSettings {
        (try? repository.readerAppearance(id: ReaderAppearanceEnvelope.activeReaderAppearanceID))?.interactionSettings
            ?? .default
    }

    nonisolated private static func dictionaryLookupWord(from text: String) -> String {
        text
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated private static func dictionaryLookupState(
        word: String,
        rules: [DictionaryRuleEnvelope]
    ) throws -> ReaderDictionaryLookupState {
        guard !rules.isEmpty else {
            return ReaderDictionaryLookupState(word: word, isLoading: false)
        }

        var runner = DictionaryLookupRunner(
            transport: URLSessionSourceTransport(configuration: URLSessionSourceTransportConfiguration(
                timeoutIntervalForRequest: 8,
                timeoutIntervalForResource: 16
            ))
        )
        let batch = runner.lookup(word: word, rules: rules)

        return ReaderDictionaryLookupState(
            word: word,
            isLoading: false,
            results: batch.results,
            failures: batch.failures.map {
                ReaderDictionaryLookupFailure(
                    id: $0.ruleID,
                    ruleName: $0.ruleName,
                    message: $0.message
                )
            }
        )
    }

    nonisolated private static func bookSearchDocuments(
        book: ShelfBook,
        sourceID: String?,
        currentChapter: SourceChapter?,
        currentContent: SourceChapterContent,
        currentTitle: String,
        currentURL: String?,
        currentOrder: Int,
        knownChapters: [SourceChapter],
        repository: CompatibilityRepository,
        replaceRules: [ReplaceRule],
        replaceEnabled: Bool,
        renderOptions: ReaderRenderOptions,
        includesCurrentChapter: Bool = true
    ) throws -> [ReaderContentSearchDocument] {
        let directory = try bookSearchDirectory(
            bookID: book.id,
            sourceID: sourceID,
            knownChapters: knownChapters,
            repository: repository
        )
        let cachedChapters = try repository.cachedChapters(bookID: book.id, sourceID: sourceID)
        let chapterMaps = bookSearchChapterMaps(directory)

        var documents = [ReaderContentSearchDocument]()
        var seenIdentities = Set<String>()

        func appendDocument(
            title: String,
            url: String?,
            order: Int,
            content: SourceChapterContent,
            identityPrefix: String
        ) {
            guard let document = Self.bookSearchDocument(
                bookTitle: book.title,
                title: title,
                url: url,
                order: order,
                content: content,
                identityPrefix: identityPrefix,
                replaceRules: replaceRules,
                replaceEnabled: replaceEnabled,
                renderOptions: renderOptions
            ) else {
                return
            }
            guard seenIdentities.insert(document.id).inserted else {
                return
            }
            documents.append(document)
        }

        if includesCurrentChapter {
            appendDocument(
                title: currentTitle,
                url: currentURL,
                order: currentChapter?.order ?? currentOrder,
                content: currentContent,
                identityPrefix: "current"
            )
        }

        let sortedCachedChapters = cachedChapters.enumerated().sorted { left, right in
            let leftOrder = bookSearchChapterOrder(
                for: left.element,
                chapterByURL: chapterMaps.byURL,
                chapterByTitle: chapterMaps.byTitle
            )
            let rightOrder = bookSearchChapterOrder(
                for: right.element,
                chapterByURL: chapterMaps.byURL,
                chapterByTitle: chapterMaps.byTitle
            )
            if leftOrder != rightOrder {
                return leftOrder < rightOrder
            }
            return left.offset < right.offset
        }.map(\.element)

        for (fallbackIndex, cached) in sortedCachedChapters.enumerated() {
            let chapter = bookSearchChapter(
                for: cached,
                chapterByURL: chapterMaps.byURL,
                chapterByTitle: chapterMaps.byTitle
            )
            appendDocument(
                title: chapter?.title ?? cached.chapterTitle ?? "第 \(fallbackIndex + 1) 章",
                url: cached.chapterURL,
                order: chapter?.order ?? fallbackIndex,
                content: cached.content,
                identityPrefix: "cached"
            )
        }

        return documents.sorted { left, right in
            if left.chapterIndex != right.chapterIndex {
                return left.chapterIndex < right.chapterIndex
            }
            return left.chapterTitle.localizedStandardCompare(right.chapterTitle) == .orderedAscending
        }
    }

    nonisolated private static func bookSearchDocument(
        bookTitle: String,
        title: String,
        url: String?,
        order: Int,
        content: SourceChapterContent,
        identityPrefix: String,
        replaceRules: [ReplaceRule],
        replaceEnabled: Bool,
        renderOptions: ReaderRenderOptions
    ) -> ReaderContentSearchDocument? {
        let chapterTitle = title.homeTrimmedNilIfEmpty ?? "未命名章节"
        let chapterURL = url.homeTrimmedNilIfEmpty
        let identity = chapterURL ?? "\(identityPrefix):\(order):\(chapterTitle.homeSearchKey)"
        let text = bookSearchDisplayText(
            bookTitle: bookTitle,
            chapterTitle: chapterTitle,
            content: content,
            replaceRules: replaceRules,
            replaceEnabled: replaceEnabled,
            renderOptions: renderOptions
        )
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return ReaderContentSearchDocument(
            id: identity,
            chapterTitle: chapterTitle,
            chapterURL: chapterURL,
            chapterIndex: order,
            text: text
        )
    }

    nonisolated private static func bookSearchDirectory(
        bookID: String,
        sourceID: String?,
        knownChapters: [SourceChapter],
        repository: CompatibilityRepository
    ) throws -> [SourceChapter] {
        if !knownChapters.isEmpty {
            return knownChapters
        }
        return try repository.shelfBookChapters(bookID: bookID, sourceID: sourceID).map(\.sourceChapter)
    }

    nonisolated private static func bookSearchChapterMaps(
        _ chapters: [SourceChapter]
    ) -> (byURL: [String: SourceChapter], byTitle: [String: SourceChapter]) {
        var byURL = [String: SourceChapter]()
        var byTitle = [String: SourceChapter]()
        for chapter in chapters {
            if let url = chapter.url.homeTrimmedNilIfEmpty, byURL[url] == nil {
                byURL[url] = chapter
            }
            let titleKey = chapter.title.homeSearchKey
            if !titleKey.isEmpty, byTitle[titleKey] == nil {
                byTitle[titleKey] = chapter
            }
        }
        return (byURL, byTitle)
    }

    nonisolated private static func bookSearchChapterOrder(
        for cached: CachedChapter,
        chapterByURL: [String: SourceChapter],
        chapterByTitle: [String: SourceChapter]
    ) -> Int {
        bookSearchChapter(for: cached, chapterByURL: chapterByURL, chapterByTitle: chapterByTitle)?.order ?? Int.max
    }

    nonisolated private static func bookSearchChapter(
        for cached: CachedChapter,
        chapterByURL: [String: SourceChapter],
        chapterByTitle: [String: SourceChapter]
    ) -> SourceChapter? {
        if let match = chapterByURL[cached.chapterURL] {
            return match
        }
        if let titleKey = cached.chapterTitle?.homeSearchKey,
           !titleKey.isEmpty {
            return chapterByTitle[titleKey]
        }
        return nil
    }

    nonisolated private static func bookSearchDisplayText(
        bookTitle: String,
        chapterTitle: String,
        content: SourceChapterContent,
        replaceRules: [ReplaceRule],
        replaceEnabled: Bool,
        renderOptions: ReaderRenderOptions
    ) -> String {
        var displayContent = content
        if replaceEnabled {
            displayContent.text = PurifyEngine().applyWithEffectiveRules(
                replaceRules,
                to: content.text,
                options: PurifyOptions(scope: "content")
            ).output
        }
        let result = ReaderTextRenderer().render(
            document: ReaderTextDocument(
                bookTitle: bookTitle,
                chapterTitle: chapterTitle,
                content: displayContent
            ),
            options: renderOptions
        )
        return result.pages.map(\.text).joined(separator: "\n")
    }

    nonisolated private static func chapter(
        for result: ReaderContentSearchResult,
        in chapters: [SourceChapter]
    ) -> SourceChapter? {
        if let url = result.chapterURL.homeTrimmedNilIfEmpty,
           let match = chapters.first(where: { $0.url.homeTrimmedNilIfEmpty == url }) {
            return match
        }
        if let match = chapters.first(where: { $0.order == result.chapterIndex }) {
            return match
        }
        let titleKey = result.chapterTitle.homeSearchKey
        guard !titleKey.isEmpty else {
            return nil
        }
        return chapters.first { $0.title.homeSearchKey == titleKey }
    }

    nonisolated private static func chapter(
        for snapshot: ReaderPositionSnapshot,
        in chapters: [SourceChapter]
    ) -> SourceChapter? {
        if let match = chapters.first(where: { $0.order == snapshot.chapterIndex }) {
            return match
        }
        let titleKey = snapshot.chapterTitle?.homeSearchKey ?? ""
        guard !titleKey.isEmpty else {
            return nil
        }
        return chapters.first { $0.title.homeSearchKey == titleKey }
    }

    nonisolated private static func chapter(
        matching currentChapter: SourceChapter?,
        in chapters: [SourceChapter]
    ) -> SourceChapter? {
        guard let currentChapter else {
            return nil
        }
        if let url = currentChapter.url.homeTrimmedNilIfEmpty,
           let match = chapters.first(where: { $0.url.homeTrimmedNilIfEmpty == url }) {
            return match
        }
        if let match = chapters.first(where: { $0.order == currentChapter.order }) {
            return match
        }
        let titleKey = currentChapter.title.homeSearchKey
        guard !titleKey.isEmpty else {
            return nil
        }
        return chapters.first { $0.title.homeSearchKey == titleKey }
    }

    nonisolated private static func chapter(
        for plan: ReaderResumePlan,
        in chapters: [SourceChapter]
    ) -> SourceChapter? {
        if let url = plan.chapterURL?.homeTrimmedNilIfEmpty,
           let match = chapters.first(where: { $0.url.homeTrimmedNilIfEmpty == url }) {
            return match
        }
        if let match = chapters.first(where: { $0.order == plan.chapterIndex }) {
            return match
        }
        let titleKey = plan.chapterTitle?.homeSearchKey ?? ""
        guard !titleKey.isEmpty else {
            return nil
        }
        return chapters.first { $0.title.homeSearchKey == titleKey }
    }

    nonisolated private static func localTextTocRebuildMessage(_ result: LocalTextTocRuleRebuildResult) -> String {
        if let name = result.selectedRuleName ?? result.selectedRuleID {
            return "已按 \(name) 重建目录：\(result.savedChapterCount) 章"
        }
        return "未命中启用规则，已使用默认目录：\(result.savedChapterCount) 章"
    }

    nonisolated private static func localTextCharsetMessage(_ result: LocalTextCharsetUpdateResult) -> String {
        if let name = result.selectedRuleName ?? result.selectedRuleID {
            return "已按 \(result.charset) 重新解码，并按 \(name) 重建目录：\(result.savedChapterCount) 章"
        }
        return "已按 \(result.charset) 重新解码：\(result.savedChapterCount) 章"
    }

    nonisolated private static func readerReplaceEnabled(book: ShelfBook) -> Bool {
        if let configured = jsonBool(book.readConfig?.objectValue?["useReplaceRule"]) {
            return configured
        }
        let kind = book.kind?.lowercased() ?? ""
        if kind.contains("image") || kind.contains("manga") || kind.contains("epub") {
            return false
        }
        return true
    }

    nonisolated private static func readerReSegmentEnabled(book: ShelfBook) -> Bool {
        jsonBool(book.readConfig?.objectValue?["reSegment"]) ?? false
    }

    nonisolated private static func jsonBool(_ value: JSONValue?) -> Bool? {
        switch value {
        case .bool(let bool):
            return bool
        case .number(let number):
            return number != 0
        case .string(let text):
            switch text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "true", "1", "yes", "on":
                return true
            case "false", "0", "no", "off":
                return false
            default:
                return nil
            }
        case .object, .array, .null, .none:
            return nil
        }
    }

    nonisolated private static func bookSource(
        sourceID: String,
        repository: CompatibilityRepository
    ) throws -> BookSourceEnvelope? {
        if let source = try repository.bookSource(id: sourceID) {
            return source
        }
        return try repository.bookSourceRecords().first { record in
            record.storageID == sourceID
                || record.source.sourceURL == sourceID
                || record.source.name == sourceID
        }?.source
    }

    nonisolated private static func sourceHasCustomButton(
        book: ShelfBook,
        repository: CompatibilityRepository
    ) -> Bool {
        guard let sourceID = book.sourceID.homeTrimmedNilIfEmpty else {
            return false
        }
        if let source = try? repository.bookSource(id: sourceID) {
            return source.hasCustomButton
        }
        return (try? repository.bookSourceRecords().first { record in
            record.storageID == sourceID
                || record.source.sourceURL == sourceID
                || record.source.name == sourceID
        }?.source.hasCustomButton) ?? false
    }

    nonisolated private static func chapterSourceReplacementPreparation(
        destination: HomeBookReaderDestination,
        currentChapter: SourceChapter?,
        repository: CompatibilityRepository
    ) throws -> HomeChapterSourceReplacementPreparation {
        let sources = try repository.bookSources()
        let rankingPreferences = try repository.sourceSwitchRankingPreferences()
        var coordinator = SourceSwitchCoordinator(
            pipeline: SourcePipeline(
                transport: URLSessionSourceTransport(
                    configuration: URLSessionSourceTransportConfiguration(
                        timeoutIntervalForRequest: 8,
                        timeoutIntervalForResource: 16
                    )
                )
            ),
            matcher: SourceSwitchMatcher(rankingPreferences: rankingPreferences)
        )
        let options = try repository.sourceSwitchOptions(
            baseOptions: SourceSwitchCoordinatorOptions(
                searchOptions: SourceSearchOptions(
                    page: 1,
                    enabledOnly: true,
                    deduplicatesResults: false,
                    precisionSearch: true
                ),
                maxSearchHits: 20,
                maxTOCPages: 3,
                loadsBookInfoWhenAvailable: true
            )
        )
        let cachedSearchHits = try repository.sourceSearchHitsForSourceSwitch(
            bookTitle: destination.book.title,
            author: destination.book.author,
            groups: options.searchOptions.groups,
            checksAuthor: options.checksAuthorInSearchResults,
            enabledOnly: options.searchOptions.enabledOnly
        )
        let batch = coordinator.candidates(
            sources: sources,
            request: SourceSwitchRequest(
                currentSourceID: destination.book.sourceID.homeTrimmedNilIfEmpty,
                currentBookURL: destination.book.bookURL.homeTrimmedNilIfEmpty,
                bookTitle: destination.book.title,
                author: destination.book.author,
                currentChapterTitle: currentChapter?.title ?? destination.document.chapterTitle,
                allowsCurrentSource: destination.book.bookURL.homeTrimmedNilIfEmpty != nil
            ),
            options: options,
            cachedSearchHits: cachedSearchHits
        )
        return HomeChapterSourceReplacementPreparation(
            sheet: HomeChapterSourceReplacementSheet(
                id: [destination.book.id, UUID().uuidString].joined(separator: "\u{1F}"),
                book: destination.book,
                currentChapter: currentChapter,
                batch: batch
            ),
            trace: coordinator.pipeline.trace
        )
    }
}
