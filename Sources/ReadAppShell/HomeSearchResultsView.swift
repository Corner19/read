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

struct HomeChapterSourceReplacementView: View {
    var sheet: HomeChapterSourceReplacementSheet
    var repository: CompatibilityRepository
    var onReplaced: (ChapterSourceReplacementResult) -> Void
    @State private var replacingResultID: String?
    @State private var errorMessage: String?
    @State private var showsError = false

    var body: some View {
        List {
            Section("候选章节") {
                if replaceableResults.isEmpty {
                    Text("未找到可替换章节。")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(replaceableResults.enumerated()), id: \.offset) { _, result in
                        replacementRow(result)
                    }
                }
            }

            if !sheet.batch.candidateFailures.isEmpty {
                Section("已跳过") {
                    ForEach(Array(sheet.batch.candidateFailures.enumerated()), id: \.offset) { _, failure in
                        HStack {
                            Text(failure.sourceName ?? failure.sourceID)
                            Spacer()
                            Text(failure.displayMessage)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("单章换源")
        .onChange(of: errorMessage) { message in
            showsError = message != nil
        }
        .alert("单章换源", isPresented: $showsError) {
            Button("确定", role: .cancel) {
                errorMessage = nil
            }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var replaceableResults: [SourceSwitchResult] {
        sheet.batch.rankedResults.filter {
            $0.chapterMatch.matchedChapter?.url.homeTrimmedNilIfEmpty != nil
        }
    }

    private func replacementRow(_ result: SourceSwitchResult) -> some View {
        let id = resultID(result)
        let isReplacing = replacingResultID == id
        return Button {
            replace(result)
        } label: {
            HStack(alignment: .top, spacing: 12) {
                if isReplacing {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 24, height: 24)
                } else {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 24, height: 24)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(result.candidate.sourceName ?? result.candidate.sourceID)
                        .font(.body)
                    Text(homeJoinedMetadata([result.candidate.bookName, result.candidate.author]) ?? result.candidate.bookName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if let matchedTitle = result.chapterMatch.matchedChapter?.title.homeTrimmedNilIfEmpty {
                        Text("匹配 \(matchedTitle)")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                Text(result.totalScore, format: .number.precision(.fractionLength(2)))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
        .disabled(replacingResultID != nil)
    }

    private func replace(_ result: SourceSwitchResult) {
        guard replacingResultID == nil else {
            return
        }
        guard let chapter = result.chapterMatch.matchedChapter else {
            return
        }
        let id = resultID(result)
        replacingResultID = id
        errorMessage = nil
        let repository = repository
        let book = sheet.book
        Task {
            do {
                let replacement = try await Task.detached(priority: .userInitiated) {
                    var resolver = ChapterSourceReplacementResolver(
                        repository: repository,
                        transport: URLSessionSourceTransport(
                            configuration: URLSessionSourceTransportConfiguration(
                                timeoutIntervalForRequest: 8,
                                timeoutIntervalForResource: 16
                            )
                        )
                    )
                    return try resolver.replaceChapter(
                        book: book,
                        candidate: result.candidate,
                        chapter: chapter
                    )
                }.value
                await MainActor.run {
                    onReplaced(replacement)
                    replacingResultID = nil
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    replacingResultID = nil
                }
            }
        }
    }

    private func resultID(_ result: SourceSwitchResult) -> String {
        SourceSwitchCandidateRowState.stableID(for: result.candidate)
    }
}

struct HomeBookSearchResultsView: View {
    @StateObject private var searchViewModel: HomeBookSourceSearchViewModel
    @StateObject private var bookshelfViewModel: BookshelfManagementViewModel
    @ObservedObject private var traceStore: ReadSourceTraceStore
    @State private var showsError = false
    @State private var isShowingTrace = false

    init(
        repository: CompatibilityRepository,
        initialQuery: String,
        sourceScope: HomeBookSearchSourceScope? = nil,
        traceStore: ReadSourceTraceStore
    ) {
        _searchViewModel = StateObject(wrappedValue: HomeBookSourceSearchViewModel(
            repository: repository,
            initialQuery: initialQuery,
            sourceScope: sourceScope,
            traceStore: traceStore
        ))
        _bookshelfViewModel = StateObject(wrappedValue: BookshelfManagementViewModel(repository: repository))
        self.traceStore = traceStore
    }

    var body: some View {
        ReadManagementScaffold {
            searchHeader
        } content: {
            resultList
        }
        .navigationTitle("搜索结果")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    isShowingTrace = true
                } label: {
                    Label("轨迹", systemImage: "waveform.path.ecg")
                }
                .disabled(traceStore.isEmpty)
            }
        }
        .sheet(isPresented: $isShowingTrace) {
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
                                isShowingTrace = false
                            }
                        }
                    }
            }
        }
        .task {
            bookshelfViewModel.loadReportingErrors()
            searchViewModel.searchIfNeeded()
        }
        .onChange(of: searchViewModel.query) { _ in
            searchViewModel.refreshHistorySuggestions()
        }
        .onChange(of: searchViewModel.errorMessage) { _ in
            showsError = currentErrorMessage != nil
        }
        .onChange(of: bookshelfViewModel.errorMessage) { _ in
            showsError = currentErrorMessage != nil
        }
        .alert("错误", isPresented: $showsError) {
            Button("确定") {
                searchViewModel.errorMessage = nil
                bookshelfViewModel.errorMessage = nil
            }
        } message: {
            Text(currentErrorMessage ?? "")
        }
    }

    private var searchHeader: some View {
        HomeSearchHeaderChrome {
            VStack(alignment: .leading, spacing: 8) {
                HomeSearchField(
                    text: $searchViewModel.query,
                    placeholder: searchPlaceholder,
                    canSubmit: searchViewModel.canSearch,
                    isWorking: searchViewModel.isSearching,
                    onSubmit: searchViewModel.search,
                    onClear: searchViewModel.clear,
                    onStop: searchViewModel.stopSearch
                )

                if showsHistorySuggestions {
                    historySuggestionChips
                }

                if let summary = searchSummaryText {
                    HStack(spacing: 6) {
                        Image(systemName: searchSummarySystemImage)
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 16)
                        Text(summary)
                            .lineLimit(2)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var showsHistorySuggestions: Bool {
        !searchViewModel.isSearching
            && searchViewModel.results.isEmpty
            && !searchViewModel.historySuggestions.isEmpty
    }

    private var historySuggestionChips: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(searchViewModel.historySuggestions, id: \.keyword) { suggestion in
                        Button {
                            searchViewModel.searchSuggestion(suggestion)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "clock")
                                    .font(.system(size: 11, weight: .semibold))
                                Text(suggestion.keyword)
                                    .lineLimit(1)
                            }
                            .font(.caption)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .contextMenu {
                            Button(role: .destructive) {
                                searchViewModel.deleteHistorySuggestion(suggestion)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                }
                .padding(.vertical, 1)
            }

            Button {
                searchViewModel.clearHistorySuggestions()
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel("清空搜索历史")
        }
    }

    private var resultList: some View {
        Group {
            if !searchViewModel.results.isEmpty {
                searchResultsList
            } else if searchViewModel.isSearching {
                resultStatusScrollView(
                    systemImage: "magnifyingglass",
                    title: searchingTitle,
                    message: "搜到的结果会立即显示"
                ) {
                    Button {
                        searchViewModel.stopSearch()
                    } label: {
                        Label("停止搜索", systemImage: "stop.fill")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            } else if HomeBookSearchStopStateResolver().showsStoppedEmptyState(
                wasSearchStopped: searchViewModel.wasSearchStopped,
                isSearching: searchViewModel.isSearching,
                resultCount: searchViewModel.results.count
            ) {
                resultStatusScrollView(
                    systemImage: "stop.circle",
                    title: "搜索已停止",
                    message: "可以调整关键词后重新搜索"
                )
            } else if searchViewModel.searchedQuery != nil {
                resultStatusScrollView(
                    systemImage: "tray",
                    title: "没有找到匹配结果",
                    message: "换个书名或作者再试一次"
                )
            } else {
                resultStatusScrollView(
                    systemImage: "magnifyingglass",
                    title: idleSearchTitle
                )
            }
        }
        .animation(.easeInOut(duration: 0.18), value: searchViewModel.isSearching)
        .animation(.easeInOut(duration: 0.18), value: searchViewModel.results)
    }

    private var searchResultsList: some View {
        List {
            ForEach(searchViewModel.results) { row in
                searchResultRow(row)
                    .listRowInsets(EdgeInsets(top: 5, leading: 12, bottom: 5, trailing: 12))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
            if searchViewModel.isSearching {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("继续搜索中")
                    Spacer(minLength: 0)
                    Button {
                        searchViewModel.stopSearch()
                    } label: {
                        Label("停止搜索", systemImage: "stop.fill")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .listRowInsets(EdgeInsets(top: 10, leading: 18, bottom: 12, trailing: 18))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            } else if searchViewModel.hasMoreResults {
                Button {
                    searchViewModel.loadMoreIfNeeded()
                } label: {
                    Label("加载下一页", systemImage: "arrow.down.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .listRowInsets(EdgeInsets(top: 10, leading: 18, bottom: 12, trailing: 18))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private var searchSummaryText: String? {
        if searchViewModel.isSearching {
            var parts = [String]()
            if let sourceScopeName = searchViewModel.sourceScope?.sourceName {
                parts.append("正在搜索 \(sourceScopeName)")
            } else if searchViewModel.searchableSourceCount > 0 {
                let searchedCount = min(searchViewModel.searchedSourceCount, searchViewModel.searchableSourceCount)
                let page = max(searchViewModel.loadedSearchPage + 1, 1)
                parts.append("正在搜索第 \(page) 页 \(searchedCount)/\(searchViewModel.searchableSourceCount) 个已启用书源")
            } else if searchViewModel.totalSourceCount > 0 {
                parts.append("正在检查书源")
            } else {
                parts.append("正在准备搜索")
            }
            parts.append("已找到 \(searchViewModel.results.count) 个结果")
            if searchViewModel.failureCount > 0 {
                parts.append("\(searchViewModel.failureCount) 个书源失败")
            }
            if searchViewModel.skippedCount > 0 {
                parts.append("\(searchViewModel.skippedCount) 个书源已跳过")
            }
            return parts.joined(separator: "，")
        }
        guard let query = searchViewModel.searchedQuery else {
            return nil
        }
        var parts = [searchSummaryPrefix(query: query)]
        if searchViewModel.wasSearchStopped {
            parts.append("已停止")
        }
        if searchViewModel.loadedSearchPage > 1 {
            parts.append("已加载 \(searchViewModel.loadedSearchPage) 页")
        }
        if searchViewModel.failureCount > 0 {
            parts.append("\(searchViewModel.failureCount) 个书源失败")
        }
        if searchViewModel.skippedCount > 0 {
            parts.append("\(searchViewModel.skippedCount) 个书源已跳过")
        }
        return parts.joined(separator: "，")
    }

    private var searchPlaceholder: String {
        guard let sourceScopeName = searchViewModel.sourceScope?.sourceName else {
            return "搜索书名或作者"
        }
        return "在 \(sourceScopeName) 中搜索"
    }

    private var searchingTitle: String {
        guard let sourceScopeName = searchViewModel.sourceScope?.sourceName else {
            return "正在搜索已启用书源"
        }
        return "正在搜索 \(sourceScopeName)"
    }

    private var idleSearchTitle: String {
        guard let sourceScopeName = searchViewModel.sourceScope?.sourceName else {
            return "搜索书名或作者"
        }
        return "在 \(sourceScopeName) 中搜索"
    }

    private func searchSummaryPrefix(query: String) -> String {
        if let sourceScopeName = searchViewModel.sourceScope?.sourceName {
            return "\"\(query)\" 在 \(sourceScopeName) 找到 \(searchViewModel.results.count) 个结果"
        }
        return "\"\(query)\" 找到 \(searchViewModel.results.count) 个结果"
    }

    private var searchSummarySystemImage: String {
        if searchViewModel.failureCount > 0 {
            return "exclamationmark.triangle"
        }
        return searchViewModel.results.isEmpty ? "magnifyingglass" : "checkmark.circle"
    }

    private var currentErrorMessage: String? {
        searchViewModel.errorMessage ?? bookshelfViewModel.errorMessage
    }

    private func resultStatusScrollView<Accessory: View>(
        systemImage: String,
        title: String,
        message: String? = nil,
        @ViewBuilder accessory: () -> Accessory
    ) -> some View {
        ScrollView {
            resultStatusView(systemImage: systemImage, title: title, message: message, accessory: accessory)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
        }
    }

    private func resultStatusScrollView(
        systemImage: String,
        title: String,
        message: String? = nil
    ) -> some View {
        resultStatusScrollView(systemImage: systemImage, title: title, message: message) {
            EmptyView()
        }
    }

    private func resultStatusView<Accessory: View>(
        systemImage: String,
        title: String,
        message: String? = nil,
        @ViewBuilder accessory: () -> Accessory
    ) -> some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(Color.secondary.opacity(0.08))
                Image(systemName: systemImage)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 48, height: 48)

            Text(title)
                .font(.headline)
                .multilineTextAlignment(.center)

            if let message {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            accessory()
        }
        .frame(maxWidth: 360)
        .frame(maxWidth: .infinity, minHeight: 240)
        .padding(20)
    }

    private func resultStatusView(
        systemImage: String,
        title: String,
        message: String? = nil
    ) -> some View {
        resultStatusView(systemImage: systemImage, title: title, message: message) {
            EmptyView()
        }
    }

    private func searchResultRow(_ row: HomeBookSearchResultRow) -> some View {
        let state = addState(for: row)
        let added = state == .added
        let isUnavailable = state == .unavailable
        let isAdding = state == .adding
        return HStack(alignment: .top, spacing: 12) {
            HomeBookCoverThumbnail(
                coverURL: row.coverURL,
                title: row.title,
                width: 44,
                height: 62
            )
            VStack(alignment: .leading, spacing: 5) {
                Text(row.title)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                if let primary = row.homePrimaryMetadata {
                    Text(primary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let secondary = row.homeSecondaryMetadata {
                    Text(secondary)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
                if let intro = row.intro.homeTrimmedNilIfEmpty {
                    Text(intro)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .padding(.top, 1)
                }
                if isUnavailable {
                    Text("缺少书籍链接")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            searchResultActions(
                row: row,
                added: added,
                isAdding: isAdding,
                isUnavailable: isUnavailable
            )
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) {
            Divider()
                .padding(.leading, 56)
                .opacity(0.16)
        }
        .contextMenu {
            if row.originOptions.count > 1 {
                Section("选择来源") {
                    searchResultOriginMenuItems(row)
                }
            }
        }
        .animation(.easeInOut(duration: 0.16), value: added)
        .animation(.easeInOut(duration: 0.16), value: isAdding)
    }

    private func searchResultActions(
        row: HomeBookSearchResultRow,
        added: Bool,
        isAdding: Bool,
        isUnavailable: Bool
    ) -> some View {
        HStack(spacing: 6) {
            if row.originOptions.count > 1 {
                searchResultOriginMenu(row)
            }
            searchResultActionButton(
                row: row,
                added: added,
                isAdding: isAdding,
                isUnavailable: isUnavailable
            )
        }
        .frame(width: row.originOptions.count > 1 ? 84 : 42, alignment: .trailing)
    }

    private func searchResultOriginMenu(_ row: HomeBookSearchResultRow) -> some View {
        Menu {
            searchResultOriginMenuItems(row)
        } label: {
            ZStack {
                Circle()
                    .fill(Color.secondary.opacity(0.10))
                Image(systemName: "ellipsis")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 38, height: 38)
            .overlay {
                Circle()
                    .stroke(Color.secondary.opacity(0.14), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("选择来源")
        .help("选择来源")
    }

    @ViewBuilder
    private func searchResultOriginMenuItems(_ row: HomeBookSearchResultRow) -> some View {
        ForEach(row.originOptions) { origin in
            let originState = addState(for: origin)
            let originAdded = originState == .added
            let originAdding = originState == .adding
            let originUnavailable = originState == .unavailable
            Button {
                addSearchResultToBookshelf(row, origin: origin)
            } label: {
                Label(
                    origin.sourceMenuTitle,
                    systemImage: searchResultOriginMenuImage(
                        added: originAdded,
                        isAdding: originAdding,
                        isUnavailable: originUnavailable
                    )
                )
            }
            .disabled(originState != .idle)
        }
    }

    private func searchResultActionButton(
        row: HomeBookSearchResultRow,
        added: Bool,
        isAdding: Bool,
        isUnavailable: Bool
    ) -> some View {
        Button {
            addSearchResultToBookshelf(row)
        } label: {
            ZStack {
                Circle()
                    .fill(searchResultActionBackground(
                        added: added,
                        isAdding: isAdding,
                        isUnavailable: isUnavailable
                    ))
                if isAdding {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: searchResultActionImage(added: added, isUnavailable: isUnavailable))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(searchResultActionForeground(added: added, isUnavailable: isUnavailable))
                }
            }
            .frame(width: 38, height: 38)
            .overlay {
                Circle()
                    .stroke(searchResultActionBorder(added: added, isUnavailable: isUnavailable), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .disabled(isUnavailable || added || isAdding)
        .opacity(isUnavailable ? 0.55 : 1)
        .accessibilityLabel(searchResultActionLabel(added: added, isAdding: isAdding, isUnavailable: isUnavailable))
        .help(searchResultActionLabel(added: added, isAdding: isAdding, isUnavailable: isUnavailable))
    }

    private func addSearchResultToBookshelf(
        _ row: HomeBookSearchResultRow,
        origin: HomeBookSearchOriginOption? = nil
    ) {
        Task {
            do {
                try await searchViewModel.addToBookshelf(row, origin: origin)
                bookshelfViewModel.loadReportingErrors()
            } catch {
                searchViewModel.errorMessage = error.localizedDescription
            }
        }
    }

    private func searchResultActionImage(added: Bool, isUnavailable: Bool) -> String {
        if isUnavailable {
            return "exclamationmark"
        }
        return added ? "checkmark" : "plus"
    }

    private func addState(for row: HomeBookSearchResultRow) -> HomeBookSearchAddState {
        HomeBookSearchAddStateResolver().rowState(
            originIDs: row.originOptions.map(\.id),
            primaryBookURL: row.primaryOrigin.bookURL,
            addingIDs: searchViewModel.addingResultIDs,
            addedIDs: searchViewModel.addedResultIDs,
            isOnShelf: row.originOptions.contains { origin in
                bookshelfViewModel.containsSearchOrigin(
                    title: origin.title,
                    author: origin.author,
                    bookURL: origin.bookURL,
                    sourceID: origin.sourceID
                )
            }
        )
    }

    private func searchResultActionBackground(added: Bool, isAdding: Bool, isUnavailable: Bool) -> Color {
        if isUnavailable {
            return Color.secondary.opacity(0.10)
        }
        if isAdding {
            return Color.accentColor.opacity(0.10)
        }
        return added ? Color.green.opacity(0.14) : Color.accentColor.opacity(0.12)
    }

    private func searchResultActionBorder(added: Bool, isUnavailable: Bool) -> Color {
        if isUnavailable {
            return Color.secondary.opacity(0.12)
        }
        return added ? Color.green.opacity(0.18) : Color.accentColor.opacity(0.20)
    }

    private func searchResultActionForeground(added: Bool, isUnavailable: Bool) -> Color {
        if isUnavailable {
            return Color.secondary
        }
        return added ? Color.green : Color.accentColor
    }

    private func searchResultActionLabel(added: Bool, isAdding: Bool, isUnavailable: Bool) -> String {
        if isUnavailable {
            return "无法加入书架"
        }
        if isAdding {
            return "正在加入书架"
        }
        return added ? "已加入书架" : "加入书架"
    }

    private func searchResultOriginMenuImage(added: Bool, isAdding: Bool, isUnavailable: Bool) -> String {
        if isUnavailable {
            return "exclamationmark.triangle"
        }
        if isAdding {
            return "hourglass"
        }
        return added ? "checkmark" : "plus"
    }

    private func addState(for origin: HomeBookSearchOriginOption) -> HomeBookSearchAddState {
        HomeBookSearchAddStateResolver().state(
            originID: origin.id,
            bookURL: origin.bookURL,
            addingIDs: searchViewModel.addingResultIDs,
            addedIDs: searchViewModel.addedResultIDs,
            isOnShelf: bookshelfViewModel.containsSearchOrigin(
                title: origin.title,
                author: origin.author,
                bookURL: origin.bookURL,
                sourceID: origin.sourceID
            )
        )
    }

}
