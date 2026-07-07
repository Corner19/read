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

struct SourceTraceDashboard: View {
    @ObservedObject var traceStore: ReadSourceTraceStore

    var body: some View {
        SourceTraceViewer(rows: traceStore.rows, snapshots: traceStore.snapshots)
    }
}

struct HomeBookSearchOriginOption: Identifiable, Equatable, Sendable {
    var id: String
    var shelfBookID: String
    var sourceID: String
    var sourceName: String?
    var sourceGroup: String?
    var title: String
    var author: String?
    var kind: String?
    var coverURL: String?
    var intro: String?
    var wordCount: String?
    var latestChapterTitle: String?
    var bookURL: String?

    init(hit: SourceSearchHit, mergedKey: String) {
        let trimmedBookURL = hit.result.bookURL?.homeTrimmedNilIfEmpty
        self.id = [
            hit.sourceID,
            trimmedBookURL ?? mergedKey
        ].joined(separator: "\u{1F}")
        self.shelfBookID = ["source-search", trimmedBookURL ?? id].joined(separator: "\u{1F}")
        self.sourceID = hit.sourceID
        self.sourceName = hit.sourceName
        self.sourceGroup = hit.sourceGroup
        self.title = hit.result.name
        self.author = hit.result.author?.homeTrimmedNilIfEmpty
        self.kind = hit.result.kind?.homeTrimmedNilIfEmpty
        self.coverURL = hit.result.coverURL?.homeTrimmedNilIfEmpty
        self.intro = hit.result.intro?.homeTrimmedNilIfEmpty
        self.wordCount = hit.result.wordCount?.homeTrimmedNilIfEmpty
        self.latestChapterTitle = hit.result.latestChapterTitle?.homeTrimmedNilIfEmpty
        self.bookURL = trimmedBookURL
    }
}

struct HomeBookSearchResultRow: Identifiable, Equatable, Sendable {
    var id: String
    var shelfBookID: String
    var sourceID: String
    var sourceName: String?
    var sourceGroup: String?
    var title: String
    var author: String?
    var kind: String?
    var coverURL: String?
    var intro: String?
    var wordCount: String?
    var latestChapterTitle: String?
    var bookURL: String?
    var originCount: Int
    var originNames: [String]
    var originOptions: [HomeBookSearchOriginOption]

    init(group: SourceSearchMergedHit) {
        let hit = group.primary
        let mergedKey = [
            hit.result.name.homeSearchKey,
            (hit.result.author ?? "").homeSearchKey
        ].joined(separator: "\u{1F}")
        let origins = group.hits.map { HomeBookSearchOriginOption(hit: $0, mergedKey: mergedKey) }
        let primaryOrigin = origins.first ?? HomeBookSearchOriginOption(hit: hit, mergedKey: mergedKey)
        self.id = ["source-search-row", mergedKey].joined(separator: "\u{1F}")
        self.shelfBookID = primaryOrigin.shelfBookID
        self.sourceID = primaryOrigin.sourceID
        self.sourceName = primaryOrigin.sourceName
        self.sourceGroup = primaryOrigin.sourceGroup
        self.title = primaryOrigin.title
        self.author = primaryOrigin.author
        self.kind = primaryOrigin.kind
        self.coverURL = primaryOrigin.coverURL
        self.intro = primaryOrigin.intro
        self.wordCount = primaryOrigin.wordCount
        self.latestChapterTitle = primaryOrigin.latestChapterTitle
        self.bookURL = primaryOrigin.bookURL
        self.originCount = group.sourceCount
        self.originNames = group.sourceNames
        self.originOptions = origins
    }
}

struct HomeBookSearchRun: Sendable {
    var query: String
    var page: Int
    var rows: [HomeBookSearchResultRow]
    var hits: [SourceSearchHit]
    var failureCount: Int
    var skippedCount: Int
    var searchedSourceCount: Int
    var searchableSourceCount: Int
    var totalSourceCount: Int
    var hasMore: Bool
    var sourceScopeName: String?
    var trace: SourceTrace

    var traceTitle: String {
        if let sourceScopeName {
            return page > 1 ? "≡ 搜索：\(query) 第\(page)页 @ \(sourceScopeName)" : "≡ 搜索：\(query) @ \(sourceScopeName)"
        }
        return page > 1 ? "≡ 搜索：\(query) 第\(page)页" : "≡ 搜索：\(query)"
    }
}

struct HomeBookSearchProgress: Sendable {
    var rows: [HomeBookSearchResultRow]
    var failureCount: Int
    var skippedCount: Int
    var searchedSourceCount: Int
    var searchableSourceCount: Int
    var totalSourceCount: Int
}

struct HomeBookSearchSourcePlan: Sendable {
    var source: BookSourceEnvelope
    var sourceID: String
    var sourceIndex: Int
    var sourceOrder: Int
    var storedVariables: [String: String]
}

struct HomeBookSearchSourceRun: Sendable {
    var sourceIndex: Int
    var hits: [SourceSearchHit]
    var failures: [SourceFailure]
    var trace: SourceTrace
}

public struct HomeBookSearchPaginationStateResolver: Sendable {
    public init() {}

    public func nextPage(
        loadedPage: Int,
        hasMoreResults: Bool,
        isSearching: Bool,
        searchedQuery: String?
    ) -> Int? {
        guard !isSearching,
              hasMoreResults,
              let query = searchedQuery?.trimmingCharacters(in: .whitespacesAndNewlines),
              !query.isEmpty else {
            return nil
        }
        return max(loadedPage, 0) + 1
    }
}

public struct HomeBookSearchStopStateResolver: Sendable {
    public init() {}

    public func canStop(isSearching: Bool) -> Bool {
        isSearching
    }

    public func showsStoppedEmptyState(
        wasSearchStopped: Bool,
        isSearching: Bool,
        resultCount: Int
    ) -> Bool {
        wasSearchStopped && !isSearching && resultCount == 0
    }
}

public enum HomeBookSearchHistorySelectionAction: Equatable, Sendable {
    case search
    case fillOnly
}

public struct HomeBookSearchHistorySelectionResolver: Sendable {
    public init() {}

    public func action(
        currentQuery: String,
        historyKeyword: String,
        hasShelfBookNamedKeyword: Bool
    ) -> HomeBookSearchHistorySelectionAction {
        let current = currentQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let keyword = historyKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
        if current == keyword || !hasShelfBookNamedKeyword {
            return .search
        }
        return .fillOnly
    }
}

struct HomeBookVariableEditor: Identifiable, Equatable {
    var bookID: String
    var title: String
    var sourceID: String?
    var variable: String

    var id: String {
        bookID
    }
}

struct HomeSourceVariableEditor: Identifiable, Equatable {
    var sourceID: String
    var alternateSourceID: String?
    var title: String
    var variable: String

    var id: String {
        sourceID
    }
}

struct HomeBookSourceEditor: Identifiable, Equatable {
    var sourceID: String
    var draft: BookSourceEditorDraft

    var id: String {
        sourceID
    }
}

struct HomeWebLoginSheet: Identifiable {
    var title: String
    var request: WebLoginRequest
    var cookieStore: SourceCookieStore

    var id: String {
        "\(request.sourceID)\u{1F}\(request.loginURL.absoluteString)"
    }
}

struct HomeBookVariableEditorView: View {
    var title: String
    @State private var variable: String
    var onCancel: () -> Void
    var onSave: (String) -> Void

    init(
        title: String,
        variable: String,
        onCancel: @escaping () -> Void,
        onSave: @escaping (String) -> Void
    ) {
        self.title = title
        _variable = State(initialValue: variable)
        self.onCancel = onCancel
        self.onSave = onSave
    }

    var body: some View {
        Form {
            Section {
                TextEditor(text: $variable)
                    .frame(minHeight: 120)
                    .font(.body.monospaced())
            }
        }
        .navigationTitle(title)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("取消", action: onCancel)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    onSave(variable)
                }
            }
        }
    }
}

struct HomeBookSourceEditorView: View {
    @State private var draft: BookSourceEditorDraft
    var onCancel: () -> Void
    var onSave: (BookSourceEditorDraft) -> Void

    init(
        draft: BookSourceEditorDraft,
        onCancel: @escaping () -> Void,
        onSave: @escaping (BookSourceEditorDraft) -> Void
    ) {
        _draft = State(initialValue: draft)
        self.onCancel = onCancel
        self.onSave = onSave
    }

    var body: some View {
        Form {
            Section("书源") {
                TextField("名称", text: $draft.name)
                TextField("URL", text: $draft.sourceURL, axis: .vertical)
                TextField("分组", text: $draft.group)
                Toggle("启用", isOn: $draft.isEnabled)
            }
            Section("搜索") {
                TextField("搜索 URL", text: $draft.searchURL, axis: .vertical)
            }
            Section("发现") {
                TextField("发现 URL", text: $draft.exploreURL, axis: .vertical)
                Toggle("启用发现", isOn: $draft.isExploreEnabled)
            }
        }
        .navigationTitle("编辑书源")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("取消", action: onCancel)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    onSave(draft)
                }
                .disabled(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || draft.sourceURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}

#if canImport(WebKit)
struct HomeWebLoginContainer: View {
    var title: String
    var repository: CompatibilityRepository
    @ObservedObject var traceStore: ReadSourceTraceStore
    var onClose: () -> Void

    @StateObject private var viewModel: WebLoginViewModel
    @State private var didPersist = false

    init(
        sheet: HomeWebLoginSheet,
        repository: CompatibilityRepository,
        traceStore: ReadSourceTraceStore,
        onClose: @escaping () -> Void
    ) {
        self.title = sheet.title
        self.repository = repository
        self.traceStore = traceStore
        self.onClose = onClose
        _viewModel = StateObject(wrappedValue: WebLoginViewModel(
            request: sheet.request,
            cookieStore: sheet.cookieStore
        ))
    }

    var body: some View {
        WebLoginView(viewModel: viewModel)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        persistLoginState()
                        onClose()
                    }
                }
            }
            .onDisappear {
                persistLoginState()
            }
    }

    private func persistLoginState() {
        guard !didPersist else {
            return
        }
        didPersist = true
        try? repository.saveCookieStore(viewModel.cookieStore)
        traceStore.append(viewModel.trace, title: "≡ 登录：\(title)")
    }
}
#endif

struct HomeBookSearchAddRun: Sendable {
    var originID: String
    var trace: SourceTrace
}

public enum HomeBookSearchAddState: String, Equatable, Sendable {
    case idle
    case adding
    case added
    case unavailable
}

public struct HomeBookSearchAddStateResolver: Sendable {
    public init() {}

    public func rowState(
        originIDs: [String],
        primaryBookURL: String?,
        addingIDs: Set<String>,
        addedIDs: Set<String>,
        isOnShelf: Bool
    ) -> HomeBookSearchAddState {
        if primaryBookURL?.homeTrimmedNilIfEmpty == nil {
            return .unavailable
        }
        if originIDs.contains(where: addingIDs.contains) {
            return .adding
        }
        if originIDs.contains(where: addedIDs.contains) || isOnShelf {
            return .added
        }
        return .idle
    }

    public func state(
        originID: String,
        bookURL: String?,
        addingIDs: Set<String>,
        addedIDs: Set<String>,
        isOnShelf: Bool
    ) -> HomeBookSearchAddState {
        if bookURL?.homeTrimmedNilIfEmpty == nil {
            return .unavailable
        }
        if addingIDs.contains(originID) {
            return .adding
        }
        if addedIDs.contains(originID) || isOnShelf {
            return .added
        }
        return .idle
    }
}

public enum HomeBookSearchSourceScopeKind: Hashable, Sendable {
    case source
    case groups
}

public struct HomeBookSearchSourceScope: Hashable, Sendable {
    public var kind: HomeBookSearchSourceScopeKind
    public var sourceID: String?
    public var sourceName: String
    public var groups: [String]

    public init(sourceID: String, sourceName: String) {
        self.kind = .source
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.groups = []
    }

    public init(groups: [String]) {
        let normalizedGroups = Self.groupNames(in: groups.joined(separator: ","))
        self.kind = .groups
        self.sourceID = nil
        self.groups = normalizedGroups
        self.sourceName = normalizedGroups.joined(separator: "、")
    }

    public var searchesEnabledOnly: Bool {
        kind == .groups
    }

    public var isEmpty: Bool {
        switch kind {
        case .source:
            return sourceID?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false
        case .groups:
            return groups.isEmpty
        }
    }

    public func matches(_ record: CompatibilityRepository.StoredBookSource) -> Bool {
        switch kind {
        case .source:
            guard let sourceID else {
                return false
            }
            let trimmedID = sourceID.trimmingCharacters(in: .whitespacesAndNewlines)
            return record.storageID == sourceID
                || record.storageID == trimmedID
                || record.source.sourceURL?.trimmingCharacters(in: .whitespacesAndNewlines) == trimmedID
        case .groups:
            let requestedGroups = Set(groups)
            guard !requestedGroups.isEmpty,
                  let sourceGroup = record.source.group?.homeTrimmedNilIfEmpty else {
                return false
            }
            return !requestedGroups.isDisjoint(with: Self.groupNames(in: sourceGroup))
        }
    }

    public static func groupNames(in value: String) -> [String] {
        value
            .components(separatedBy: CharacterSet(charactersIn: ",，;；\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}

struct HomeBookSearchRoute: Hashable, Sendable {
    var query: String
    var sourceScope: HomeBookSearchSourceScope? = nil
}

enum HomeBookshelfLayoutMode: String, CaseIterable, Identifiable {
    case list
    case grid

    var id: String {
        rawValue
    }

    var systemImage: String {
        switch self {
        case .list:
            return "list.bullet"
        case .grid:
            return "square.grid.2x2"
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .list:
            return "列表"
        case .grid:
            return "网格"
        }
    }
}

struct HomeBookReaderDestination: Identifiable, Hashable, Sendable {
    var id: String
    var book: ShelfBook
    var document: ReaderTextDocument
    var currentChapter: SourceChapter?
    var trace: SourceTrace?

    static func == (left: HomeBookReaderDestination, right: HomeBookReaderDestination) -> Bool {
        left.id == right.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

struct HomeBookAutoSourceSwitchAttempt: Sendable {
    var destination: HomeBookReaderDestination?
    var trace: SourceTrace
}

struct HomeAdjacentChapterLoadResult: Sendable {
    var chapter: SourceChapter
    var document: ReaderTextDocument
    var trace: SourceTrace
}

struct HomeReaderChapterListRefreshResult: Sendable {
    var book: ShelfBook
    var chapters: [SourceChapter]
    var savedChapterCount: Int
    var trace: SourceTrace
}

struct HomeBookOpenFailure: LocalizedError, Sendable {
    var message: String
    var trace: SourceTrace

    var errorDescription: String? {
        message
    }
}

struct HomeBookSourceSwitchSheet: Identifiable {
    var id: String
    var viewModel: SourceSwitchConfirmationViewModel
}

struct HomeBookSourceSwitchPreparation: Sendable {
    var book: ShelfBook
    var batch: SourceSwitchBatchResult
    var currentChapter: SourceChapter?
    var trace: SourceTrace
}

nonisolated func homeBookSourceSwitchPreparation(
    for shelfBook: ShelfBook,
    currentChapter: SourceChapter?,
    repository: CompatibilityRepository
) throws -> HomeBookSourceSwitchPreparation {
    let records = try repository.bookSourceRecords()
    let sources = records.map(\.source)
    var storedVariablesBySourceID = [String: [String: String]]()
    for record in records {
        let variables = try repository.bookSourceRuleVariables(sourceID: record.storageID)
        guard !variables.isEmpty else {
            continue
        }
        storedVariablesBySourceID[record.storageID] = variables
        if let sourceURL = record.source.sourceURL {
            storedVariablesBySourceID[sourceURL] = variables
        }
    }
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
    let sourceSwitchOptions = try repository.sourceSwitchOptions(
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
        bookTitle: shelfBook.title,
        author: shelfBook.author,
        groups: sourceSwitchOptions.searchOptions.groups,
        checksAuthor: sourceSwitchOptions.checksAuthorInSearchResults,
        enabledOnly: sourceSwitchOptions.searchOptions.enabledOnly
    )
    let batch = coordinator.candidates(
        sources: sources,
        request: SourceSwitchRequest(
            currentSourceID: shelfBook.sourceID.homeTrimmedNilIfEmpty,
            currentBookURL: shelfBook.bookURL.homeTrimmedNilIfEmpty,
            bookTitle: shelfBook.title,
            author: shelfBook.author,
            currentChapterTitle: currentChapter?.title ?? shelfBook.latestChapterTitle,
            allowsCurrentSource: shelfBook.bookURL.homeTrimmedNilIfEmpty != nil,
            storedVariables: BookshelfRuleVariables.variables(from: shelfBook.variable)
        ),
        options: sourceSwitchOptions,
        storedVariablesBySourceID: storedVariablesBySourceID,
        cachedSearchHits: cachedSearchHits
    )
    return HomeBookSourceSwitchPreparation(
        book: shelfBook,
        batch: batch,
        currentChapter: currentChapter,
        trace: coordinator.pipeline.trace
    )
}

struct HomeChapterSourceReplacementSheet: Identifiable, Sendable {
    var id: String
    var book: ShelfBook
    var currentChapter: SourceChapter?
    var batch: SourceSwitchBatchResult
}

struct HomeChapterSourceReplacementPreparation: Sendable {
    var sheet: HomeChapterSourceReplacementSheet
    var trace: SourceTrace
}

@MainActor
public final class ReadSourceTraceStore: ObservableObject {
    @Published public private(set) var rows = [SourceTraceRow]()
    @Published public private(set) var snapshots = [SourceTracePageSnapshot]()
    @Published public var isEnabled: Bool
    private let formatter = SourceTraceFormatter()
    private let maximumRowCount: Int
    private var runCounter = 0

    public init(maximumRowCount: Int = 100, isEnabled: Bool = true) {
        self.maximumRowCount = max(1, maximumRowCount)
        self.isEnabled = isEnabled
    }

    public var isEmpty: Bool {
        rows.isEmpty && snapshots.isEmpty
    }

    public func replace(with trace: SourceTrace) {
        guard isEnabled else {
            return
        }
        runCounter = 0
        rows = prefixedRows(from: trace, runID: runCounter)
        snapshots = prefixedSnapshots(from: trace, runID: runCounter)
        trimRowsIfNeeded()
        runCounter += 1
    }

    public func append(_ trace: SourceTrace, title: String? = nil) {
        guard isEnabled else {
            return
        }
        guard !trace.events.isEmpty else {
            return
        }
        let runID = runCounter
        var appended = [SourceTraceRow]()
        if title != nil || !rows.isEmpty {
            appended.append(SourceTraceRow(
                id: "run-\(runID)-separator",
                phase: .debug,
                sourceID: "app-shell",
                title: title ?? "≡ 新运行轨迹",
                detail: ""
            ))
        }
        appended.append(contentsOf: prefixedRows(from: trace, runID: runID))
        rows.append(contentsOf: appended)
        snapshots.append(contentsOf: prefixedSnapshots(from: trace, runID: runID))
        trimRowsIfNeeded()
        runCounter += 1
    }

    public func clear() {
        rows = []
        snapshots = []
        runCounter = 0
    }

    private func prefixedRows(from trace: SourceTrace, runID: Int) -> [SourceTraceRow] {
        formatter.printableRows(from: trace).map { row in
            var updated = row
            updated.id = "run-\(runID)-\(row.id)"
            return updated
        }
    }

    private func prefixedSnapshots(from trace: SourceTrace, runID: Int) -> [SourceTracePageSnapshot] {
        formatter.pageSnapshots(from: trace).map { snapshot in
            var updated = snapshot
            updated.id = "run-\(runID)-\(snapshot.id)"
            return updated
        }
    }

    private func trimRowsIfNeeded() {
        guard rows.count > maximumRowCount || snapshots.count > maximumRowCount else {
            return
        }
        let runIDsBeforeRowTrim = Set(rows.compactMap { runID(from: $0.id) })
        rows = Array(rows.suffix(maximumRowCount))
        let visibleRunIDs = Set(rows.compactMap { runID(from: $0.id) })
        let droppedRunIDs = runIDsBeforeRowTrim.subtracting(visibleRunIDs)
        snapshots = Array(snapshots.suffix(maximumRowCount))
            .filter { snapshot in
                guard let snapshotRunID = runID(from: snapshot.id) else {
                    return true
                }
                return !droppedRunIDs.contains(snapshotRunID)
            }
    }

    private func runID(from id: String) -> String? {
        let parts = id.split(separator: "-", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count >= 2, parts[0] == "run" else {
            return nil
        }
        return "\(parts[0])-\(parts[1])"
    }
}

@MainActor
final class HomeBookSourceSearchViewModel: ObservableObject {
    @Published var query = ""
    @Published private(set) var searchedQuery: String?
    @Published private(set) var results = [HomeBookSearchResultRow]()
    @Published private(set) var failureCount = 0
    @Published private(set) var skippedCount = 0
    @Published private(set) var searchedSourceCount = 0
    @Published private(set) var searchableSourceCount = 0
    @Published private(set) var totalSourceCount = 0
    @Published private(set) var isSearching = false
    @Published private(set) var loadedSearchPage = 0
    @Published private(set) var hasMoreResults = false
    @Published private(set) var wasSearchStopped = false
    @Published private(set) var historySuggestions = [SearchHistorySuggestion]()
    @Published private(set) var addingResultIDs = Set<String>()
    @Published private(set) var addedResultIDs = Set<String>()
    @Published var errorMessage: String?

    private let repository: CompatibilityRepository
    private let traceStore: ReadSourceTraceStore?
    let sourceScope: HomeBookSearchSourceScope?
    private var searchTask: Task<Void, Never>?
    private var activeSearchID: UUID?
    private var currentSearchHits = [SourceSearchHit]()

    init(
        repository: CompatibilityRepository,
        initialQuery: String = "",
        sourceScope: HomeBookSearchSourceScope? = nil,
        traceStore: ReadSourceTraceStore? = nil
    ) {
        self.repository = repository
        self.traceStore = traceStore
        self.sourceScope = sourceScope
        self.query = initialQuery
    }

    var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var canSearch: Bool {
        !trimmedQuery.isEmpty && !isSearching
    }

    func clear() {
        searchTask?.cancel()
        searchTask = nil
        activeSearchID = nil
        query = ""
        searchedQuery = nil
        results = []
        failureCount = 0
        skippedCount = 0
        searchedSourceCount = 0
        searchableSourceCount = 0
        totalSourceCount = 0
        loadedSearchPage = 0
        hasMoreResults = false
        wasSearchStopped = false
        currentSearchHits = []
        addingResultIDs = []
        addedResultIDs = []
        isSearching = false
        errorMessage = nil
        refreshHistorySuggestions()
    }

    func searchIfNeeded() {
        guard searchedQuery == nil, !trimmedQuery.isEmpty else {
            refreshHistorySuggestions()
            return
        }
        search()
    }

    func refreshHistorySuggestions() {
        do {
            let histories = try repository.searchHistoryEntries()
            historySuggestions = SearchHistorySuggestionProvider().suggestions(
                from: histories,
                matching: trimmedQuery,
                limit: 8
            )
        } catch {
            historySuggestions = []
        }
    }

    func search() {
        let keyword = trimmedQuery
        guard !keyword.isEmpty else {
            return
        }
        _ = try? repository.recordSearchKeyword(keyword)
        refreshHistorySuggestions()
        startSearch(keyword: keyword, page: 1, resetResults: true)
    }

    func searchSuggestion(_ suggestion: SearchHistorySuggestion) {
        let keyword = suggestion.keyword
        let action = HomeBookSearchHistorySelectionResolver().action(
            currentQuery: query,
            historyKeyword: keyword,
            hasShelfBookNamedKeyword: hasShelfBookNamed(keyword)
        )
        query = keyword
        switch action {
        case .search:
            search()
        case .fillOnly:
            refreshHistorySuggestions()
        }
    }

    func deleteHistorySuggestion(_ suggestion: SearchHistorySuggestion) {
        do {
            _ = try repository.deleteSearchHistory(keyword: suggestion.keyword)
            refreshHistorySuggestions()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func clearHistorySuggestions() {
        do {
            _ = try repository.clearSearchHistory()
            refreshHistorySuggestions()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func stopSearch() {
        guard HomeBookSearchStopStateResolver().canStop(isSearching: isSearching) else {
            return
        }
        searchTask?.cancel()
        searchTask = nil
        activeSearchID = nil
        isSearching = false
        wasSearchStopped = true
        hasMoreResults = false
        errorMessage = nil
    }

    func loadMoreIfNeeded() {
        let nextPage = HomeBookSearchPaginationStateResolver().nextPage(
            loadedPage: loadedSearchPage,
            hasMoreResults: hasMoreResults,
            isSearching: isSearching,
            searchedQuery: searchedQuery
        )
        guard let nextPage else {
            return
        }
        startSearch(keyword: searchedQuery ?? trimmedQuery, page: nextPage, resetResults: false)
    }

    private func startSearch(keyword: String, page: Int, resetResults: Bool) {
        searchTask?.cancel()
        let searchID = UUID()
        activeSearchID = searchID
        isSearching = true
        wasSearchStopped = false
        searchedQuery = keyword
        if resetResults {
            results = []
            failureCount = 0
            skippedCount = 0
            loadedSearchPage = 0
            hasMoreResults = false
            currentSearchHits = []
            addingResultIDs = []
            addedResultIDs = []
        }
        searchedSourceCount = 0
        searchableSourceCount = 0
        totalSourceCount = 0
        errorMessage = nil

        let repository = repository
        let sourceScope = sourceScope
        let baseHits = resetResults ? [] : currentSearchHits
        let progress = AsyncStream<HomeBookSearchProgress>.makeStream(of: HomeBookSearchProgress.self)
        let progressContinuation = progress.continuation
        let worker = Task.detached(priority: .userInitiated) {
            defer {
                progressContinuation.finish()
            }
            return try await Self.performSearch(
                repository: repository,
                keyword: keyword,
                page: page,
                baseHits: baseHits,
                sourceScope: sourceScope
            ) { update in
                progressContinuation.yield(update)
            }
        }
        progressContinuation.onTermination = { @Sendable _ in
            worker.cancel()
        }

        searchTask = Task {
            do {
                defer {
                    worker.cancel()
                    progressContinuation.finish()
                }
                async let pendingRun: HomeBookSearchRun = worker.value
                for await update in progress.stream {
                    guard !Task.isCancelled, activeSearchID == searchID else {
                        return
                    }
                    applySearchProgress(update)
                }
                let run = try await pendingRun
                guard !Task.isCancelled, activeSearchID == searchID else {
                    return
                }
                applySearchProgress(HomeBookSearchProgress(
                    rows: run.rows,
                    failureCount: run.failureCount,
                    skippedCount: run.skippedCount,
                    searchedSourceCount: run.searchedSourceCount,
                    searchableSourceCount: run.searchableSourceCount,
                    totalSourceCount: run.totalSourceCount
                ))
                currentSearchHits = run.hits
                loadedSearchPage = run.page
                hasMoreResults = run.hasMore
                searchedQuery = run.query
                traceStore?.append(run.trace, title: run.traceTitle)
                isSearching = false
                wasSearchStopped = false
                activeSearchID = nil
                searchTask = nil
            } catch {
                guard !Task.isCancelled, activeSearchID == searchID else {
                    return
                }
                if resetResults {
                    results = []
                    failureCount = 0
                    skippedCount = 0
                    searchedSourceCount = 0
                    searchableSourceCount = 0
                    totalSourceCount = 0
                    loadedSearchPage = 0
                    hasMoreResults = false
                    currentSearchHits = []
                }
                errorMessage = error.localizedDescription
                isSearching = false
                wasSearchStopped = false
                activeSearchID = nil
                searchTask = nil
            }
        }
    }

    private func applySearchProgress(_ progress: HomeBookSearchProgress) {
        results = progress.rows
        failureCount = progress.failureCount
        skippedCount = progress.skippedCount
        searchedSourceCount = progress.searchedSourceCount
        searchableSourceCount = progress.searchableSourceCount
        totalSourceCount = progress.totalSourceCount
    }

    private func hasShelfBookNamed(_ keyword: String) -> Bool {
        let target = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else {
            return false
        }
        return ((try? repository.shelfBooks().contains { book in
            book.title.trimmingCharacters(in: .whitespacesAndNewlines) == target
        }) ?? false)
    }

    func addToBookshelf(
        _ row: HomeBookSearchResultRow,
        origin: HomeBookSearchOriginOption? = nil
    ) async throws {
        let targetOrigin = origin ?? row.primaryOrigin
        guard let bookURL = targetOrigin.bookURL else {
            throw HomeBookSourceSearchError.missingBookURL
        }
        guard !addingResultIDs.contains(targetOrigin.id) else {
            return
        }
        addingResultIDs.insert(targetOrigin.id)
        defer {
            addingResultIDs.remove(targetOrigin.id)
        }
        let repository = repository
        let run = try await Task.detached(priority: .userInitiated) {
            try Self.performAddToBookshelf(
                row: row,
                origin: targetOrigin,
                bookURL: bookURL,
                repository: repository
            )
        }.value
        addedResultIDs.insert(run.originID)
        if !run.trace.events.isEmpty {
            traceStore?.append(run.trace, title: "≡ 加入书架：\(row.title)")
        }
    }

    nonisolated private static func performSearch(
        repository: CompatibilityRepository,
        keyword: String,
        page: Int = 1,
        baseHits: [SourceSearchHit] = [],
        sourceScope: HomeBookSearchSourceScope? = nil,
        onProgress: (@Sendable (HomeBookSearchProgress) -> Void)? = nil
    ) async throws -> HomeBookSearchRun {
        let safePage = max(page, 1)
        let allRecords = try repository.bookSourceRecords()
        let records = sourceScope.map { scope in
            allRecords.filter { scope.matches($0) }
        } ?? allRecords
        let searchesEnabledOnly = sourceScope?.searchesEnabledOnly ?? true
        let searchableCount = searchesEnabledOnly ? records.map(\.source).filter(\.isEnabled).count : records.count
        var storedVariablesBySourceID = [String: [String: String]]()
        for record in records {
            let variables = try repository.bookSourceRuleVariables(sourceID: record.storageID)
            guard !variables.isEmpty else {
                continue
            }
            storedVariablesBySourceID[record.storageID] = variables
            if let sourceURL = record.source.sourceURL {
                storedVariablesBySourceID[sourceURL] = variables
            }
        }

        var batch = SourceSearchBatchResult(hits: baseHits)
        var searchedSourceCount = 0
        var pageHitCount = 0
        let totalSourceCount = records.count
        let plans = records.enumerated().map { sourceIndex, record in
            let sourceID = searchSourceID(for: record)
            return HomeBookSearchSourcePlan(
                source: record.source,
                sourceID: sourceID,
                sourceIndex: sourceIndex,
                sourceOrder: record.source.customOrder ?? sourceIndex,
                storedVariables: storedVariablesBySourceID[sourceID] ?? [:]
            )
        }
        onProgress?(HomeBookSearchProgress(
            rows: mergedRows(from: batch.hits, keyword: keyword),
            failureCount: 0,
            skippedCount: 0,
            searchedSourceCount: 0,
            searchableSourceCount: searchableCount,
            totalSourceCount: totalSourceCount
        ))

        let searchablePlans = plans.filter { plan in
            !searchesEnabledOnly || plan.source.isEnabled
        }
        for plan in plans where searchesEnabledOnly && !plan.source.isEnabled {
            batch.skippedSourceIDs.append(plan.sourceID)
            onProgress?(HomeBookSearchProgress(
                rows: mergedRows(from: batch.hits, keyword: keyword),
                failureCount: batch.failures.count,
                skippedCount: batch.skippedSourceIDs.count,
                searchedSourceCount: searchedSourceCount,
                searchableSourceCount: searchableCount,
                totalSourceCount: totalSourceCount
            ))
        }

        var sourceRuns = [HomeBookSearchSourceRun]()
        await withTaskGroup(of: HomeBookSearchSourceRun.self) { group in
            var nextPlanIndex = 0
            let maxConcurrentSearches = min(max(searchablePlans.count, 1), 6)

            func enqueueNextSearch() {
                guard nextPlanIndex < searchablePlans.count else {
                    return
                }
                let plan = searchablePlans[nextPlanIndex]
                nextPlanIndex += 1
                group.addTask {
                    Self.performSearchSource(plan: plan, keyword: keyword, page: safePage)
                }
            }

            for _ in 0..<maxConcurrentSearches {
                enqueueNextSearch()
            }

            while let sourceRun = await group.next() {
                guard !Task.isCancelled else {
                    group.cancelAll()
                    return
                }
                sourceRuns.append(sourceRun)
                batch.hits.append(contentsOf: sourceRun.hits)
                pageHitCount += sourceRun.hits.count
                batch.failures.append(contentsOf: sourceRun.failures)
                searchedSourceCount += 1
                onProgress?(HomeBookSearchProgress(
                    rows: mergedRows(from: batch.hits, keyword: keyword),
                    failureCount: batch.failures.count,
                    skippedCount: batch.skippedSourceIDs.count,
                    searchedSourceCount: searchedSourceCount,
                    searchableSourceCount: searchableCount,
                    totalSourceCount: totalSourceCount
                ))
                enqueueNextSearch()
            }
        }

        try repository.saveSourceSearchHits(sourceRuns.flatMap(\.hits))
        return HomeBookSearchRun(
            query: keyword,
            page: safePage,
            rows: mergedRows(from: batch.hits, keyword: keyword),
            hits: batch.hits,
            failureCount: batch.failures.count,
            skippedCount: batch.skippedSourceIDs.count,
            searchedSourceCount: searchedSourceCount,
            searchableSourceCount: searchableCount,
            totalSourceCount: totalSourceCount,
            hasMore: pageHitCount > 0,
            sourceScopeName: sourceScope?.sourceName,
            trace: SourceTrace(events: sourceRuns
                .sorted { $0.sourceIndex < $1.sourceIndex }
                .flatMap(\.trace.events))
        )
    }

    nonisolated private static func searchSourceID(for record: CompatibilityRepository.StoredBookSource) -> String {
        let storageID = record.storageID.homeTrimmedNilIfEmpty
        let sourceURL = record.source.sourceURL.homeTrimmedNilIfEmpty
        if let storageID, isKeepBothStorageID(storageID, sourceURL: sourceURL) {
            return storageID
        }
        return sourceURL ?? storageID ?? record.source.name ?? "default"
    }

    nonisolated private static func isKeepBothStorageID(_ storageID: String, sourceURL: String?) -> Bool {
        if let sourceURL {
            return storageID.hasPrefix("\(sourceURL)#import-copy-")
        }
        return storageID.contains("#import-copy-")
    }

    nonisolated private static func performSearchSource(
        plan: HomeBookSearchSourcePlan,
        keyword: String,
        page: Int
    ) -> HomeBookSearchSourceRun {
        var pipeline = SourcePipeline(
            transport: URLSessionSourceTransport(
                configuration: URLSessionSourceTransportConfiguration(
                    timeoutIntervalForRequest: 8,
                    timeoutIntervalForResource: 12
                )
            )
        )
        do {
            let results = try pipeline.search(
                source: plan.source,
                keyword: keyword,
                page: page,
                storedVariables: plan.storedVariables
            )
            let resultOrderOffset = (max(page, 1) - 1) * 10_000
            return HomeBookSearchSourceRun(
                sourceIndex: plan.sourceIndex,
                hits: results.enumerated().map { resultIndex, result in
                    SourceSearchHit(
                        sourceID: plan.sourceID,
                        sourceName: plan.source.name,
                        sourceGroup: plan.source.group,
                        sourceOrder: plan.sourceOrder,
                        resultOrder: resultOrderOffset + resultIndex,
                        result: result
                    )
                },
                failures: [],
                trace: pipeline.trace
            )
        } catch {
            return HomeBookSearchSourceRun(
                sourceIndex: plan.sourceIndex,
                hits: [],
                failures: [searchFailure(source: plan.source, sourceID: plan.sourceID, error: error)],
                trace: pipeline.trace
            )
        }
    }

    nonisolated private static func searchFailure(
        source: BookSourceEnvelope,
        sourceID: String,
        error: Error
    ) -> SourceFailure {
        switch error {
        case SourcePipelineError.httpStatus(let statusCode):
            return SourceFailure(
                sourceID: sourceID,
                sourceName: source.name,
                message: "httpStatus",
                statusCode: statusCode,
                kind: .httpStatus
            )
        case SourcePipelineError.decoding(let message):
            return SourceFailure(
                sourceID: sourceID,
                sourceName: source.name,
                message: "decoding:\(message)",
                kind: .decoding
            )
        case SourcePipelineError.transport(let message):
            return SourceFailure(
                sourceID: sourceID,
                sourceName: source.name,
                message: message,
                kind: .transport
            )
        case SourcePipelineError.emptyContent:
            return SourceFailure(
                sourceID: sourceID,
                sourceName: source.name,
                message: "emptyContent",
                kind: .emptyContent
            )
        case SourceRuleError.unsupportedRuleSyntax(let rule):
            return SourceFailure(
                sourceID: sourceID,
                sourceName: source.name,
                message: "unsupportedRuleSyntax:\(rule)",
                kind: .unsupportedRuleSyntax
            )
        case SourceRuleError.missingRule(let rule):
            return SourceFailure(
                sourceID: sourceID,
                sourceName: source.name,
                message: "missingRule:\(rule)",
                kind: .missingRule
            )
        case SourceRuleError.nonObjectRule(let rule):
            return SourceFailure(
                sourceID: sourceID,
                sourceName: source.name,
                message: "nonObjectRule:\(rule)",
                kind: .unsupportedRuleSyntax
            )
        default:
            return SourceFailure(
                sourceID: sourceID,
                sourceName: source.name,
                message: "unknown",
                kind: .unknown
            )
        }
    }

    nonisolated private static func mergedRows(
        from hits: [SourceSearchHit],
        keyword: String
    ) -> [HomeBookSearchResultRow] {
        SourceSearchHitAggregator().mergedHits(hits, keyword: keyword).map { group in
            HomeBookSearchResultRow(group: group)
        }
    }

    nonisolated private static func performAddToBookshelf(
        row: HomeBookSearchResultRow,
        origin: HomeBookSearchOriginOption,
        bookURL: String,
        repository: CompatibilityRepository
    ) throws -> HomeBookSearchAddRun {
        var resolver = BookshelfSearchResultAddResolver(
            repository: repository,
            transport: URLSessionSourceTransport(
                configuration: URLSessionSourceTransportConfiguration(
                    timeoutIntervalForRequest: 8,
                    timeoutIntervalForResource: 12
                )
            )
        )
        let result = try resolver.addSearchResult(
            origin.sourceSearchResult(bookURL: bookURL),
            sourceID: origin.sourceID,
            sourceName: origin.sourceName,
            shelfBookID: origin.shelfBookID
        )
        return HomeBookSearchAddRun(originID: origin.id, trace: result.trace)
    }
}

struct HomeSearchField: View {
    @Binding var text: String
    var placeholder: String
    var canSubmit: Bool
    var isWorking: Bool = false
    var submitSystemImage: String = "arrow.right"
    var onSubmit: () -> Void
    var onClear: () -> Void
    var onStop: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 20)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.body)
                .lineLimit(1)
                .submitLabel(.search)
                .onSubmit(onSubmit)
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button(action: onClear) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清空搜索")
            }
            if isWorking {
                if let onStop {
                    Button(action: onStop) {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 12, weight: .bold))
                            .frame(width: 36, height: 36)
                            .background(
                                Circle()
                                    .fill(Color.orange.opacity(0.16))
                            )
                            .foregroundStyle(Color.orange)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("停止搜索")
                } else {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 36, height: 36)
                }
            } else {
                Button(action: onSubmit) {
                    Image(systemName: submitSystemImage)
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 36, height: 36)
                        .background(
                            Circle()
                                .fill(canSubmit ? Color.accentColor : Color.secondary.opacity(0.10))
                        )
                        .foregroundStyle(canSubmit ? Color.white : Color.secondary)
                }
                .buttonStyle(.plain)
                .disabled(!canSubmit)
                .accessibilityLabel("搜索")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .frame(minHeight: 46)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.secondary.opacity(0.065))
        )
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.secondary.opacity(0.085), lineWidth: 1)
        }
    }
}

struct HomeSearchHeaderChrome<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 9)
            .background(Color.secondary.opacity(0.018))
            .overlay(alignment: .bottom) {
                Divider()
                    .opacity(0.18)
            }
    }
}

struct HomeBookshelfControlBar<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color.secondary.opacity(0.010))
            .overlay(alignment: .bottom) {
                Divider()
                    .opacity(0.14)
            }
    }
}

struct HomeBookCoverThumbnail: View {
    var coverURL: String?
    var title: String
    var isPinned: Bool = false
    var width: CGFloat = 42
    var height: CGFloat = 58

    var body: some View {
        ZStack {
            if let coverURL,
               let url = URL(string: coverURL) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image
                            .resizable()
                            .scaledToFill()
                    } else {
                        fallback
                    }
                }
            } else {
                fallback
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(Color.secondary.opacity(0.14), lineWidth: 1)
        }
    }

    private var fallback: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color.accentColor.opacity(isPinned ? 0.22 : 0.14),
                    Color.secondary.opacity(0.08)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            VStack(spacing: 4) {
                Image(systemName: isPinned ? "pin.fill" : "book.closed")
                    .font(.system(size: 15, weight: .semibold))
                Text(title.homeInitial)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(isPinned ? Color.accentColor : Color.secondary)
        }
    }
}

extension String {
    var nonEmpty: String? {
        isEmpty ? nil : self
    }

    var homeTrimmedNilIfEmpty: String? {
        let value = trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    var homeSearchKey: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .widthInsensitive, .diacriticInsensitive], locale: .current)
    }

    var homeInitial: String {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else {
            return "书"
        }
        return String(first).uppercased()
    }
}

extension Optional where Wrapped == String {
    var homeTrimmedNilIfEmpty: String? {
        guard let value = self?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        return value
    }
}

func homeJoinedMetadata(_ values: [String?]) -> String? {
    let parts = values.compactMap(\.homeTrimmedNilIfEmpty)
    guard !parts.isEmpty else {
        return nil
    }
    return parts.joined(separator: " · ")
}

extension ShelfBookRowState {
    var homePrimaryMetadata: String? {
        homeJoinedMetadata([author, sourceName])
    }

    var homeSecondaryMetadata: String? {
        homeJoinedMetadata([latestChapterTitle, kind, wordCount])
    }
}

extension HomeBookSearchOriginOption {
    func sourceSearchResult(bookURL: String) -> SourceSearchResult {
        SourceSearchResult(
            name: title,
            author: author,
            kind: kind,
            coverURL: coverURL,
            intro: intro,
            wordCount: wordCount,
            latestChapterTitle: latestChapterTitle,
            bookURL: bookURL
        )
    }

    var sourceMenuTitle: String {
        let name = sourceName.homeTrimmedNilIfEmpty ?? sourceID
        if let group = sourceGroup.homeTrimmedNilIfEmpty {
            return "\(name) · \(group)"
        }
        return name
    }
}

extension HomeBookSearchResultRow {
    var primaryOrigin: HomeBookSearchOriginOption {
        originOptions.first ?? HomeBookSearchOriginOption(
            hit: SourceSearchHit(
                sourceID: sourceID,
                sourceName: sourceName,
                sourceGroup: sourceGroup,
                result: SourceSearchResult(
                    name: title,
                    author: author,
                    kind: kind,
                    coverURL: coverURL,
                    intro: intro,
                    wordCount: wordCount,
                    latestChapterTitle: latestChapterTitle,
                    bookURL: bookURL
                )
            ),
            mergedKey: id
        )
    }

    var homeSourceSummary: String? {
        let primary = sourceName.homeTrimmedNilIfEmpty ?? originNames.first.homeTrimmedNilIfEmpty
        guard originCount > 1 else {
            return primary
        }
        if let primary {
            return "\(primary) 等 \(originCount) 个来源"
        }
        return "\(originCount) 个来源"
    }

    var homePrimaryMetadata: String? {
        homeJoinedMetadata([author, homeSourceSummary])
    }

    var homeSecondaryMetadata: String? {
        homeJoinedMetadata([latestChapterTitle, kind, wordCount])
    }
}

enum HomeBookSourceSearchError: LocalizedError {
    case missingBookURL

    var errorDescription: String? {
        switch self {
        case .missingBookURL:
            return "搜索结果缺少书籍链接，无法加入书架。"
        }
    }
}

enum HomeBookOpenError: LocalizedError {
    case missingSourceOrURL
    case sourceNotFound(String)
    case noReadableChapter
    case noAdjacentChapter(ReaderNavigationAction)
    case missingCurrentChapter

    var errorDescription: String? {
        switch self {
        case .missingSourceOrURL:
            return "这本书缺少书源或书籍链接，无法打开。"
        case .sourceNotFound(let sourceID):
            return "未找到书源：\(sourceID)"
        case .noReadableChapter:
            return "未能加载可阅读章节。"
        case .noAdjacentChapter(let action):
            return action == .previousPage ? "已经是第一章。" : "已经是最后一章。"
        case .missingCurrentChapter:
            return "缺少当前章节信息，无法跨章翻页。"
        }
    }
}

enum HomeBookSourceSwitchError: LocalizedError {
    case noHistory

    var errorDescription: String? {
        switch self {
        case .noHistory:
            return "这本书暂无可还原的换源历史。"
        }
    }
}
