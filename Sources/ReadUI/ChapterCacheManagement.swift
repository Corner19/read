import Combine
import Foundation
import ReadData
import ReadSourceEngine
import SwiftUI

public struct ChapterCacheQueueRowState: Identifiable, Equatable, Sendable {
    public var id: String
    public var bookID: String
    public var sourceID: String?
    public var chapterURL: String
    public var chapterTitle: String?
    public var priority: Int
    public var status: ChapterCacheStatus
    public var retryCount: Int
    public var message: String?

    public init(item: ChapterCacheQueueItem) {
        self.id = item.id
        self.bookID = item.bookID
        self.sourceID = item.sourceID
        self.chapterURL = item.chapterURL
        self.chapterTitle = item.chapterTitle
        self.priority = item.priority
        self.status = item.status
        self.retryCount = item.retryCount
        self.message = item.message
    }
}

public struct CachedChapterRowState: Identifiable, Equatable, Sendable {
    public var id: String
    public var bookID: String
    public var sourceID: String?
    public var chapterURL: String
    public var chapterTitle: String?
    public var contentType: SourceChapterContentKind
    public var byteCount: Int
    public var cachedAt: String
    public var excerpt: String
    public var imageCount: Int

    public init(chapter: CachedChapter) {
        self.id = chapter.id
        self.bookID = chapter.bookID
        self.sourceID = chapter.sourceID
        self.chapterURL = chapter.chapterURL
        self.chapterTitle = chapter.chapterTitle
        self.contentType = chapter.contentType
        self.byteCount = chapter.byteCount
        self.cachedAt = chapter.cachedAt
        self.excerpt = chapter.text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\n", with: " ")
        self.imageCount = chapter.imageURLs.count
    }
}

public struct ChapterCacheStatusSummary: Identifiable, Equatable, Sendable {
    public var id: String { status.rawValue }
    public var status: ChapterCacheStatus
    public var count: Int

    public init(status: ChapterCacheStatus, count: Int) {
        self.status = status
        self.count = count
    }
}

public struct CachedChapterEditorDraft: Equatable, Sendable {
    public var id: String
    public var bookID: String
    public var sourceID: String
    public var chapterURL: String
    public var chapterTitle: String
    public var contentType: SourceChapterContentKind
    public var text: String
    public var imageURLsText: String
    public var imageClickURLsText: String
    public var cachedAt: String

    public init(chapter: CachedChapter? = nil) {
        self.id = chapter?.id ?? UUID().uuidString
        self.bookID = chapter?.bookID ?? ""
        self.sourceID = chapter?.sourceID ?? ""
        self.chapterURL = chapter?.chapterURL ?? ""
        self.chapterTitle = chapter?.chapterTitle ?? ""
        self.contentType = chapter?.contentType ?? .text
        self.text = chapter?.text ?? ""
        self.imageURLsText = chapter?.imageURLs.joined(separator: "\n") ?? ""
        self.imageClickURLsText = chapter?.imageClickURLs.joined(separator: "\n") ?? ""
        self.cachedAt = chapter?.cachedAt ?? ChapterCacheClock.nowString()
    }

    public func makeChapter() -> CachedChapter {
        CachedChapter(
            id: id,
            bookID: bookID.trimmingCharacters(in: .whitespacesAndNewlines),
            sourceID: sourceID.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            chapterURL: chapterURL.trimmingCharacters(in: .whitespacesAndNewlines),
            chapterTitle: chapterTitle.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            contentType: contentType,
            text: text,
            imageURLs: imageURLsText
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty },
            imageClickURLs: imageClickURLsText
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty },
            cachedAt: cachedAt.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? ChapterCacheClock.nowString()
        )
    }
}

private enum ChapterCacheClock {
    static func nowString() -> String {
        ISO8601DateFormatter().string(from: Date())
    }
}

@MainActor
public final class ChapterCacheManagementViewModel: ObservableObject {
    @Published public private(set) var queueItems: [ChapterCacheQueueRowState] = []
    @Published public private(set) var cachedChapters: [CachedChapterRowState] = []
    @Published public private(set) var cacheByteCount: Int = 0
    @Published public private(set) var lastPrunedCount: Int?
    @Published public private(set) var lastDeletedCount: Int?
    @Published public var searchText: String = ""
    @Published public var errorMessage: String?

    private let repository: CompatibilityRepository

    public init(repository: CompatibilityRepository) {
        self.repository = repository
    }

    public var filteredQueueItems: [ChapterCacheQueueRowState] {
        filterQueue(queueItems, keyword: searchText)
    }

    public var filteredCachedChapters: [CachedChapterRowState] {
        filterCached(cachedChapters, keyword: searchText)
    }

    public var queueSummaries: [ChapterCacheStatusSummary] {
        ChapterCacheStatus.allCasesForUI.map { status in
            ChapterCacheStatusSummary(
                status: status,
                count: queueItems.filter { $0.status == status }.count
            )
        }
    }

    public func load() throws {
        queueItems = try repository.chapterCacheQueue().map(ChapterCacheQueueRowState.init(item:))
        cachedChapters = try repository.cachedChapters().map(CachedChapterRowState.init(chapter:))
        cacheByteCount = try repository.cacheByteCount()
    }

    public func loadReportingErrors() {
        do {
            try load()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func draft(for cachedChapterID: String? = nil) throws -> CachedChapterEditorDraft {
        guard let cachedChapterID else {
            return CachedChapterEditorDraft()
        }
        guard let chapter = try repository.cachedChapters().first(where: { $0.id == cachedChapterID }) else {
            throw ChapterCacheManagementError.cachedChapterNotFound(cachedChapterID)
        }
        return CachedChapterEditorDraft(chapter: chapter)
    }

    public func saveDraft(_ draft: CachedChapterEditorDraft) throws {
        try repository.saveCachedChapter(draft.makeChapter())
        try load()
    }

    public func saveDraftReportingErrors(_ draft: CachedChapterEditorDraft) {
        do {
            try saveDraft(draft)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func pauseQueueItem(id: String, message: String = "手动暂停") throws {
        try repository.pauseChapterCache(id: id, message: message)
        try load()
    }

    public func resumeQueueItem(id: String, enqueuedAt: String? = nil) throws {
        try repository.resumeChapterCache(id: id, enqueuedAt: enqueuedAt ?? ChapterCacheClock.nowString())
        try load()
    }

    public func retryQueueItem(id: String, enqueuedAt: String? = nil) throws {
        try repository.retryChapterCache(id: id, enqueuedAt: enqueuedAt ?? ChapterCacheClock.nowString())
        try load()
    }

    public func cancelQueueItem(id: String, message: String = "手动取消") throws {
        try repository.cancelChapterCache(id: id, message: message)
        try load()
    }

    public func pauseQueueItemReportingErrors(id: String) {
        runAction { try pauseQueueItem(id: id) }
    }

    public func resumeQueueItemReportingErrors(id: String) {
        runAction { try resumeQueueItem(id: id) }
    }

    public func retryQueueItemReportingErrors(id: String) {
        runAction { try retryQueueItem(id: id) }
    }

    public func cancelQueueItemReportingErrors(id: String) {
        runAction { try cancelQueueItem(id: id) }
    }

    @discardableResult
    public func deleteCachedChapters(ids: Set<String>) throws -> Int {
        let deleted = try repository.deleteCachedChapters(ids: ids)
        lastDeletedCount = deleted
        try load()
        return deleted
    }

    public func deleteCachedChaptersReportingErrors(ids: Set<String>) {
        runAction { _ = try deleteCachedChapters(ids: ids) }
    }

    @discardableResult
    public func pruneCachedChapters(maxTotalBytes: Int) throws -> Int {
        let pruned = try repository.pruneCachedChapters(maxTotalBytes: max(maxTotalBytes, 0))
        lastPrunedCount = pruned
        try load()
        return pruned
    }

    public func pruneCachedChaptersReportingErrors(maxTotalBytes: Int) {
        runAction { _ = try pruneCachedChapters(maxTotalBytes: maxTotalBytes) }
    }

    private func runAction(_ action: () throws -> Void) {
        do {
            try action()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func filterQueue(
        _ rows: [ChapterCacheQueueRowState],
        keyword: String
    ) -> [ChapterCacheQueueRowState] {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return rows
        }
        return rows.filter { row in
            row.bookID.localizedCaseInsensitiveContains(trimmed)
                || row.chapterURL.localizedCaseInsensitiveContains(trimmed)
                || (row.sourceID?.localizedCaseInsensitiveContains(trimmed) ?? false)
                || (row.chapterTitle?.localizedCaseInsensitiveContains(trimmed) ?? false)
                || (row.message?.localizedCaseInsensitiveContains(trimmed) ?? false)
                || row.status.rawValue.localizedCaseInsensitiveContains(trimmed)
        }
    }

    private func filterCached(
        _ rows: [CachedChapterRowState],
        keyword: String
    ) -> [CachedChapterRowState] {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return rows
        }
        return rows.filter { row in
            row.bookID.localizedCaseInsensitiveContains(trimmed)
                || row.chapterURL.localizedCaseInsensitiveContains(trimmed)
                || (row.sourceID?.localizedCaseInsensitiveContains(trimmed) ?? false)
                || (row.chapterTitle?.localizedCaseInsensitiveContains(trimmed) ?? false)
                || row.excerpt.localizedCaseInsensitiveContains(trimmed)
                || row.contentType.rawValue.localizedCaseInsensitiveContains(trimmed)
        }
    }
}

public enum ChapterCacheManagementError: Error, LocalizedError, Equatable {
    case cachedChapterNotFound(String)

    public var errorDescription: String? {
        switch self {
        case .cachedChapterNotFound(let id):
            return "未找到缓存章节：\(id)"
        }
    }
}

public struct ChapterCacheManagementView: View {
    @ObservedObject private var viewModel: ChapterCacheManagementViewModel
    @State private var selection = Set<String>()
    @State private var isEditing = false
    @State private var showsError = false
    @State private var editingDraft = CachedChapterEditorDraft()
    @State private var pruneLimitText = "10485760"

    public init(viewModel: ChapterCacheManagementViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        Group {
            content
            .navigationTitle("章节缓存")
            .toolbar { toolbarContent }
            .sheet(isPresented: $isEditing) {
                CachedChapterEditorView(
                    draft: $editingDraft,
                    onCancel: { isEditing = false },
                    onSave: { draft in
                        viewModel.saveDraftReportingErrors(draft)
                        if viewModel.errorMessage == nil {
                            isEditing = false
                        }
                    }
                )
            }
            .task {
                viewModel.loadReportingErrors()
            }
            .onChange(of: viewModel.errorMessage) { message in
                showsError = message != nil
            }
            .alert("错误", isPresented: $showsError) {
                Button("确定") {
                    viewModel.errorMessage = nil
                }
            } message: {
                Text(viewModel.errorMessage ?? "")
            }
        }
    }

    private var content: some View {
        ReadManagementScaffold {
            searchBar
            statusStrip
        } content: {
            cacheList
        }
    }

    private var searchBar: some View {
        ReadManagementSearchBar(text: $viewModel.searchText)
    }

    private var cacheList: some View {
        List(selection: $selection) {
            Section("队列") {
                ForEach(viewModel.filteredQueueItems) { item in
                    queueRow(item)
                        .tag(item.id)
                }
            }
            Section("离线章节") {
                ForEach(viewModel.filteredCachedChapters) { chapter in
                    cachedChapterRow(chapter)
                        .tag(chapter.id)
                }
            }
            cleanupSection
        }
    }

    private var cleanupSection: some View {
        Section("清理") {
            HStack {
                TextField("最大字节数", text: $pruneLimitText)
                Button {
                    viewModel.pruneCachedChaptersReportingErrors(
                        maxTotalBytes: Int(pruneLimitText) ?? 0
                    )
                } label: {
                    Label("清理", systemImage: "scissors")
                }
            }
            if let lastPrunedCount = viewModel.lastPrunedCount {
                CountRowText(title: "上次清理", count: lastPrunedCount)
            }
            if let lastDeletedCount = viewModel.lastDeletedCount {
                CountRowText(title: "上次删除", count: lastDeletedCount)
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                editingDraft = CachedChapterEditorDraft()
                isEditing = true
            } label: {
                Label("新建", systemImage: "plus")
            }
            Button(role: .destructive) {
                viewModel.deleteCachedChaptersReportingErrors(ids: selection)
                selection.removeAll()
            } label: {
                Label("删除", systemImage: "trash")
            }
            .disabled(selection.isEmpty)
        }
    }

    private var statusStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ReadSummaryTile(
                    title: "字节",
                    value: "\(viewModel.cacheByteCount)",
                    systemImage: "externaldrive"
                )
                ForEach(viewModel.queueSummaries) { summary in
                    ReadSummaryTile(
                        title: summary.status.displayTitle,
                        value: "\(summary.count)",
                        systemImage: "tray.full"
                    )
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
    }

    private func queueRow(_ item: ChapterCacheQueueRowState) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(item.chapterTitle ?? item.chapterURL)
                    .lineLimit(1)
                Spacer()
                Text(item.status.displayTitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(item.bookID)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if let message = item.message {
                Text(message)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .swipeActions(edge: .trailing) {
            Button {
                viewModel.resumeQueueItemReportingErrors(id: item.id)
            } label: {
                Label("继续", systemImage: "play")
            }
            Button {
                viewModel.retryQueueItemReportingErrors(id: item.id)
            } label: {
                Label("重试", systemImage: "arrow.clockwise")
            }
            Button {
                viewModel.pauseQueueItemReportingErrors(id: item.id)
            } label: {
                Label("暂停", systemImage: "pause")
            }
            Button(role: .destructive) {
                viewModel.cancelQueueItemReportingErrors(id: item.id)
            } label: {
                Label("取消", systemImage: "xmark")
            }
        }
    }

    private func cachedChapterRow(_ chapter: CachedChapterRowState) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(chapter.chapterTitle ?? chapter.chapterURL)
                    .lineLimit(1)
                Spacer()
                Text("\(chapter.byteCount)")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Text(chapter.excerpt.isEmpty ? chapter.contentType.displayTitle : chapter.excerpt)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            if chapter.imageCount > 0 {
                Text("\(chapter.imageCount) 张图片")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .swipeActions(edge: .trailing) {
            Button {
                editCachedChapter(id: chapter.id)
            } label: {
                Label("编辑", systemImage: "pencil")
            }
            Button(role: .destructive) {
                viewModel.deleteCachedChaptersReportingErrors(ids: [chapter.id])
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }

    private func editCachedChapter(id: String) {
        do {
            editingDraft = try viewModel.draft(for: id)
            isEditing = true
            viewModel.errorMessage = nil
        } catch {
            viewModel.errorMessage = error.localizedDescription
        }
    }
}

private struct CachedChapterEditorView: View {
    @Binding var draft: CachedChapterEditorDraft
    var onCancel: () -> Void
    var onSave: (CachedChapterEditorDraft) -> Void

    private let contentKinds: [SourceChapterContentKind] = [.text, .image, .mixed, .empty]

    var body: some View {
        NavigationStack {
            Form {
                Section("标识") {
                    TextField("书籍 ID", text: $draft.bookID)
                    TextField("来源 ID", text: $draft.sourceID)
                    TextField("章节 URL", text: $draft.chapterURL)
                    TextField("章节标题", text: $draft.chapterTitle)
                }
                Section("内容") {
                    Picker("类型", selection: $draft.contentType) {
                        ForEach(contentKinds, id: \.rawValue) { kind in
                            Text(kind.displayTitle).tag(kind)
                        }
                    }
                    TextField("文本", text: $draft.text, axis: .vertical)
                    TextField("图片 URL", text: $draft.imageURLsText, axis: .vertical)
                    TextField("图片点击目标", text: $draft.imageClickURLsText, axis: .vertical)
                    TextField("缓存时间", text: $draft.cachedAt)
                }
            }
            .navigationTitle("缓存章节")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onSave(draft)
                    }
                }
            }
        }
    }
}

private struct CountRowText: View {
    var title: String
    var count: Int

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Text("\(count)")
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }
}

private extension ChapterCacheStatus {
    static var allCasesForUI: [ChapterCacheStatus] {
        [.pending, .running, .paused, .succeeded, .failed, .cancelled]
    }

    var displayTitle: String {
        switch self {
        case .pending:
            return "待处理"
        case .running:
            return "运行中"
        case .paused:
            return "已暂停"
        case .succeeded:
            return "已完成"
        case .failed:
            return "失败"
        case .cancelled:
            return "已取消"
        }
    }
}

private extension SourceChapterContentKind {
    var displayTitle: String {
        switch self {
        case .text:
            return "文本"
        case .image:
            return "图片"
        case .mixed:
            return "图文"
        case .empty:
            return "空"
        }
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
