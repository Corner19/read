import Combine
import Foundation
import ReadCompatibility
import ReadData
import ReadSourceEngine
import SwiftUI

public struct ReaderBookmarkRowState: Identifiable, Equatable, Sendable {
    public var id: String
    public var bookTitle: String
    public var bookAuthor: String?
    public var chapterIndex: Int
    public var chapterPosition: Int
    public var chapterName: String?
    public var selectedText: String?
    public var note: String?
    public var createdAt: String?

    public init(bookmark: ReaderBookmarkEnvelope) {
        self.id = bookmark.id
        self.bookTitle = bookmark.bookTitle ?? "未命名书籍"
        self.bookAuthor = bookmark.bookAuthor
        self.chapterIndex = bookmark.chapterIndex
        self.chapterPosition = bookmark.chapterPosition
        self.chapterName = bookmark.chapterName
        self.selectedText = bookmark.bookText
        self.note = bookmark.content
        self.createdAt = bookmark.createdAt
    }
}

public struct ReaderBookmarkBookSummary: Identifiable, Equatable, Sendable {
    public var id: String { "\(bookTitle)::\(bookAuthor ?? "")" }
    public var bookTitle: String
    public var bookAuthor: String?
    public var bookmarkCount: Int

    public init(bookTitle: String, bookAuthor: String?, bookmarkCount: Int) {
        self.bookTitle = bookTitle
        self.bookAuthor = bookAuthor
        self.bookmarkCount = bookmarkCount
    }
}

public struct ReaderBookmarkEditorDraft: Equatable, Sendable {
    public var id: String?
    public var bookTitle: String
    public var bookAuthor: String
    public var chapterIndex: Int
    public var chapterPosition: Int
    public var chapterName: String
    public var selectedText: String
    public var note: String
    public var createdAt: String
    public var raw: [String: JSONValue]

    public init(bookmark: ReaderBookmarkEnvelope? = nil) {
        let isEditing = bookmark != nil
        let bookmark = bookmark ?? ReaderBookmarkEnvelope(raw: [:])
        self.id = isEditing ? bookmark.id : nil
        self.bookTitle = bookmark.bookTitle ?? ""
        self.bookAuthor = bookmark.bookAuthor ?? ""
        self.chapterIndex = bookmark.chapterIndex
        self.chapterPosition = bookmark.chapterPosition
        self.chapterName = bookmark.chapterName ?? ""
        self.selectedText = bookmark.bookText ?? ""
        self.note = bookmark.content ?? ""
        self.createdAt = bookmark.createdAt ?? ""
        self.raw = bookmark.raw
    }

    public init(newBookmark bookmark: ReaderBookmarkEnvelope) {
        self.id = nil
        self.bookTitle = bookmark.bookTitle ?? ""
        self.bookAuthor = bookmark.bookAuthor ?? ""
        self.chapterIndex = bookmark.chapterIndex
        self.chapterPosition = bookmark.chapterPosition
        self.chapterName = bookmark.chapterName ?? ""
        self.selectedText = bookmark.bookText ?? ""
        self.note = bookmark.content ?? ""
        self.createdAt = bookmark.createdAt ?? ""
        self.raw = bookmark.raw
    }

    public func makeBookmark() -> ReaderBookmarkEnvelope {
        var updated = raw
        ReaderBookmarkFieldAccess.setOptionalText(&updated, keys: ["bookName", "title", "name"], fallbackKey: "bookName", value: bookTitle)
        ReaderBookmarkFieldAccess.setOptionalText(&updated, keys: ["bookAuthor", "author"], fallbackKey: "bookAuthor", value: bookAuthor)
        ReaderBookmarkFieldAccess.setInt(&updated, keys: ["chapterIndex", "chapter"], fallbackKey: "chapterIndex", value: chapterIndex)
        ReaderBookmarkFieldAccess.setInt(
            &updated,
            keys: ["chapterPos", "chapterPosition", "position"],
            fallbackKey: "chapterPos",
            value: chapterPosition
        )
        ReaderBookmarkFieldAccess.setOptionalText(
            &updated,
            keys: ["chapterName", "chapterTitle"],
            fallbackKey: "chapterName",
            value: chapterName
        )
        ReaderBookmarkFieldAccess.setOptionalText(&updated, keys: ["bookText", "text"], fallbackKey: "bookText", value: selectedText)
        ReaderBookmarkFieldAccess.setOptionalText(&updated, keys: ["content", "note"], fallbackKey: "content", value: note)
        ReaderBookmarkFieldAccess.setOptionalText(&updated, keys: ["createdAt", "time"], fallbackKey: "time", value: createdAt)
        return ReaderBookmarkEnvelope(raw: updated)
    }
}

public struct ReaderBookmarkMergePreview: Equatable, Sendable {
    public var policy: ReaderBookmarkMergePolicy
    public var originalCount: Int
    public var resolvedCount: Int
    public var conflictCount: Int
    public var duplicateCount: Int
    public var conflicts: [ReaderBookmarkConflict]

    public init(policy: ReaderBookmarkMergePolicy, originalCount: Int, result: ReaderBookmarkMergeResult) {
        self.policy = policy
        self.originalCount = originalCount
        self.resolvedCount = result.bookmarks.count
        self.conflictCount = result.conflicts.count
        self.duplicateCount = result.conflicts.reduce(0) { $0 + max(0, $1.duplicateCount - 1) }
        self.conflicts = result.conflicts
    }
}

private enum ReaderBookmarkFieldAccess {
    static func setOptionalText(
        _ raw: inout [String: JSONValue],
        keys: [String],
        fallbackKey: String,
        value: String
    ) {
        let key = keys.first { raw[$0] != nil } ?? fallbackKey
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw[key] != nil || !trimmed.isEmpty {
            raw[key] = .string(trimmed)
        }
    }

    static func setInt(
        _ raw: inout [String: JSONValue],
        keys: [String],
        fallbackKey: String,
        value: Int
    ) {
        let key = keys.first { raw[$0] != nil } ?? fallbackKey
        raw[key] = .number(Double(value))
    }
}

@MainActor
public final class ReaderBookmarkManagementViewModel: ObservableObject {
    @Published public private(set) var bookmarks: [ReaderBookmarkRowState] = []
    @Published public var searchText: String = ""
    @Published public private(set) var lastMergePreview: ReaderBookmarkMergePreview?
    @Published public private(set) var lastActionTrace: SourceTrace?
    @Published public private(set) var lastActionTraceTitle: String?
    @Published public var errorMessage: String?

    private let repository: CompatibilityRepository
    private let resolver: ReaderBookmarkMergeResolver

    public init(
        repository: CompatibilityRepository,
        resolver: ReaderBookmarkMergeResolver = ReaderBookmarkMergeResolver()
    ) {
        self.repository = repository
        self.resolver = resolver
    }

    public var filteredBookmarks: [ReaderBookmarkRowState] {
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else {
            return bookmarks
        }
        return bookmarks.filter { bookmark in
            bookmark.bookTitle.localizedCaseInsensitiveContains(keyword)
                || (bookmark.bookAuthor?.localizedCaseInsensitiveContains(keyword) ?? false)
                || (bookmark.chapterName?.localizedCaseInsensitiveContains(keyword) ?? false)
                || (bookmark.selectedText?.localizedCaseInsensitiveContains(keyword) ?? false)
                || (bookmark.note?.localizedCaseInsensitiveContains(keyword) ?? false)
        }
    }

    public var bookSummaries: [ReaderBookmarkBookSummary] {
        let grouped = Dictionary(grouping: bookmarks) { bookmark in
            "\(bookmark.bookTitle)::\(bookmark.bookAuthor ?? "")"
        }
        return grouped.values.map { rows in
            let first = rows[0]
            return ReaderBookmarkBookSummary(
                bookTitle: first.bookTitle,
                bookAuthor: first.bookAuthor,
                bookmarkCount: rows.count
            )
        }
        .sorted { lhs, rhs in
            if lhs.bookTitle != rhs.bookTitle {
                return lhs.bookTitle < rhs.bookTitle
            }
            return (lhs.bookAuthor ?? "") < (rhs.bookAuthor ?? "")
        }
    }

    public func load(bookTitle: String? = nil, author: String? = nil) throws {
        bookmarks = try repository.readerBookmarks(bookTitle: bookTitle, author: author)
            .map(ReaderBookmarkRowState.init(bookmark:))
    }

    public func loadReportingErrors(bookTitle: String? = nil, author: String? = nil) {
        do {
            try load(bookTitle: bookTitle, author: author)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func draft(for bookmarkID: String? = nil) throws -> ReaderBookmarkEditorDraft {
        guard let bookmarkID else {
            return ReaderBookmarkEditorDraft()
        }
        guard let bookmark = try repository.readerBookmarks().first(where: { $0.id == bookmarkID }) else {
            throw ReaderBookmarkManagementError.bookmarkNotFound(bookmarkID)
        }
        return ReaderBookmarkEditorDraft(bookmark: bookmark)
    }

    @discardableResult
    public func saveDraft(_ draft: ReaderBookmarkEditorDraft) throws -> String {
        let bookmark = draft.makeBookmark()
        let id = try repository.saveReaderBookmark(bookmark)
        if let oldID = draft.id, oldID != id {
            try repository.deleteReaderBookmarks(ids: [oldID])
        }
        try load()
        recordBookmarkActionTrace(
            action: "保存书签",
            bookmarks: [bookmark],
            title: "≡ 保存书签：\(bookmark.bookTitle ?? "未命名书籍")"
        )
        return id
    }

    public func saveDraftReportingErrors(_ draft: ReaderBookmarkEditorDraft) {
        do {
            _ = try saveDraft(draft)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    public func previewMerge(policy: ReaderBookmarkMergePolicy = .keepLatest) throws -> ReaderBookmarkMergePreview {
        let allBookmarks = try repository.readerBookmarks()
        let result = resolver.merge(allBookmarks, policy: policy)
        let preview = ReaderBookmarkMergePreview(policy: policy, originalCount: allBookmarks.count, result: result)
        lastMergePreview = preview
        return preview
    }

    public func previewMergeReportingErrors(policy: ReaderBookmarkMergePolicy = .keepLatest) {
        do {
            _ = try previewMerge(policy: policy)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func applyMerge(policy: ReaderBookmarkMergePolicy = .keepLatest) throws {
        let allBookmarks = try repository.readerBookmarks()
        let result = resolver.merge(allBookmarks, policy: policy)
        try repository.deleteReaderBookmarks(ids: Set(allBookmarks.map(\.id)))
        for bookmark in result.bookmarks {
            _ = try repository.saveReaderBookmark(bookmark)
        }
        lastMergePreview = ReaderBookmarkMergePreview(policy: policy, originalCount: allBookmarks.count, result: result)
        try load()
        recordBookmarkActionTrace(
            action: "合并书签",
            bookmarks: result.bookmarks,
            title: "≡ 合并书签：\(result.bookmarks.count)个",
            detail: "◇重复分组:\(result.conflicts.count)"
        )
    }

    public func applyMergeReportingErrors(policy: ReaderBookmarkMergePolicy = .keepLatest) {
        do {
            try applyMerge(policy: policy)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func deleteBookmarks(ids: Set<String>) throws {
        let selected = try repository.readerBookmarks().filter { ids.contains($0.id) }
        try repository.deleteReaderBookmarks(ids: ids)
        try load()
        recordBookmarkActionTrace(
            action: "删除书签",
            bookmarks: selected,
            title: "≡ 删除书签：\(selected.count)个"
        )
    }

    public func deleteBookmarksReportingErrors(ids: Set<String>) {
        do {
            try deleteBookmarks(ids: ids)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func recordBookmarkActionTrace(
        action: String,
        bookmarks: [ReaderBookmarkEnvelope],
        title: String,
        detail: String? = nil
    ) {
        var trace = SourceTrace()
        let summaryID = "reader-bookmark-management"
        trace.recordDebug(sourceID: summaryID, message: "⇒\(action):\(bookmarks.count)")
        if let detail {
            trace.recordDebug(sourceID: summaryID, message: detail)
        }
        if bookmarks.isEmpty {
            trace.recordDebug(sourceID: summaryID, message: "◇未找到匹配书签", state: -1)
        }
        for bookmark in bookmarks {
            trace.recordDebug(
                sourceID: bookmark.bookTitle ?? bookmark.id,
                message: "◇\(action):\(bookmark.chapterName ?? "未知章节") @\(bookmark.chapterPosition)"
            )
        }
        trace.recordDebug(sourceID: summaryID, message: "└\(action)完成:\(bookmarks.count)", state: 1000)
        publishActionTrace(trace, title: title)
    }

    private func publishActionTrace(_ trace: SourceTrace, title: String) {
        guard !trace.events.isEmpty else {
            return
        }
        lastActionTrace = trace
        lastActionTraceTitle = title
    }
}

public enum ReaderBookmarkManagementError: Error, LocalizedError, Equatable {
    case bookmarkNotFound(String)

    public var errorDescription: String? {
        switch self {
        case .bookmarkNotFound(let id):
            return "未找到阅读书签：\(id)"
        }
    }
}

public struct ReaderBookmarkManagementView: View {
    @ObservedObject private var viewModel: ReaderBookmarkManagementViewModel
    private let onSourceTrace: ((SourceTrace, String) -> Void)?
    @State private var selection = Set<String>()
    @State private var isEditing = false
    @State private var showsMergePreview = false
    @State private var editingDraft = ReaderBookmarkEditorDraft()
    @State private var showsError = false

    public init(
        viewModel: ReaderBookmarkManagementViewModel,
        onSourceTrace: ((SourceTrace, String) -> Void)? = nil
    ) {
        self.viewModel = viewModel
        self.onSourceTrace = onSourceTrace
    }

    public var body: some View {
        Group {
            ReadManagementScaffold {
                ReadManagementSearchBar(text: $viewModel.searchText)
                bookSummaryStrip
            } content: {
                List(selection: $selection) {
                    ForEach(viewModel.filteredBookmarks) { bookmark in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Text(bookmark.bookTitle)
                                    .font(.body)
                                    .lineLimit(1)
                                Spacer()
                                Text("#\(bookmark.chapterIndex):\(bookmark.chapterPosition)")
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            if let chapterName = bookmark.chapterName {
                                Text(chapterName)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            if let note = bookmark.note, !note.isEmpty {
                                Text(note)
                                    .font(.caption)
                                    .lineLimit(2)
                            }
                        }
                        .padding(.vertical, 3)
                        .tag(bookmark.id)
                        .swipeActions(edge: .trailing) {
                            Button {
                                edit(bookmarkID: bookmark.id)
                            } label: {
                                Label("编辑", systemImage: "pencil")
                            }
                            Button(role: .destructive) {
                                viewModel.deleteBookmarksReportingErrors(ids: [bookmark.id])
                                publishLastActionTrace()
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                }
            }
            .navigationTitle("书签")
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        editingDraft = ReaderBookmarkEditorDraft()
                        isEditing = true
                    } label: {
                        Label("新建", systemImage: "plus")
                    }
                    Button {
                        viewModel.previewMergeReportingErrors(policy: .keepLatest)
                        showsMergePreview = viewModel.lastMergePreview != nil
                    } label: {
                        Label("合并", systemImage: "rectangle.stack.badge.minus")
                    }
                    .disabled(viewModel.bookmarks.isEmpty)
                    Button(role: .destructive) {
                        viewModel.deleteBookmarksReportingErrors(ids: selection)
                        publishLastActionTrace()
                        selection.removeAll()
                    } label: {
                        Label("删除", systemImage: "trash")
                    }
                    .disabled(selection.isEmpty)
                }
            }
            .sheet(isPresented: $isEditing) {
                ReaderBookmarkEditorView(
                    draft: $editingDraft,
                    onCancel: { isEditing = false },
                    onSave: { draft in
                        viewModel.saveDraftReportingErrors(draft)
                        if viewModel.errorMessage == nil {
                            publishLastActionTrace()
                            isEditing = false
                        }
                    }
                )
            }
            .confirmationDialog(
                "合并重复书签",
                isPresented: $showsMergePreview,
                titleVisibility: .visible
            ) {
                Button("保留最新") {
                    viewModel.applyMergeReportingErrors(policy: .keepLatest)
                    publishLastActionTrace()
                }
                Button("保留最早") {
                    viewModel.applyMergeReportingErrors(policy: .keepOldest)
                    publishLastActionTrace()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text(mergePreviewMessage)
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

    private var bookSummaryStrip: some View {
        ReadSummaryStrip(items: viewModel.bookSummaries) { summary in
            ReadSummaryTile(
                title: summary.bookTitle,
                value: "\(summary.bookmarkCount)",
                systemImage: "book.closed"
            )
        }
    }

    private var mergePreviewMessage: String {
        guard let preview = viewModel.lastMergePreview else {
            return "未找到重复书签。"
        }
        if preview.conflictCount == 0 {
            return "在 \(preview.originalCount) 个书签中未找到重复项。"
        }
        return "\(preview.conflictCount) 组重复，\(preview.duplicateCount) 个重复书签。合并后数量：\(preview.resolvedCount)。"
    }

    private func edit(bookmarkID: String) {
        do {
            editingDraft = try viewModel.draft(for: bookmarkID)
            isEditing = true
            viewModel.errorMessage = nil
        } catch {
            viewModel.errorMessage = error.localizedDescription
        }
    }

    private func publishLastActionTrace() {
        guard viewModel.errorMessage == nil,
              let trace = viewModel.lastActionTrace,
              !trace.events.isEmpty else {
            return
        }
        onSourceTrace?(trace, viewModel.lastActionTraceTitle ?? "≡ 书签操作")
    }
}

struct ReaderBookmarkEditorView: View {
    @Binding var draft: ReaderBookmarkEditorDraft
    var onCancel: () -> Void
    var onSave: (ReaderBookmarkEditorDraft) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("书籍") {
                    TextField("标题", text: $draft.bookTitle)
                    TextField("作者", text: $draft.bookAuthor)
                }
                Section("位置") {
                    TextField("章节", text: $draft.chapterName)
                    Stepper("章节序号：\(draft.chapterIndex)", value: $draft.chapterIndex, in: 0...100_000)
                    Stepper("位置：\(draft.chapterPosition)", value: $draft.chapterPosition, in: 0...10_000_000)
                }
                Section("内容") {
                    TextField("选中文本", text: $draft.selectedText, axis: .vertical)
                    TextField("备注", text: $draft.note, axis: .vertical)
                    TextField("创建时间", text: $draft.createdAt)
                }
            }
            .navigationTitle(draft.id == nil ? "新建书签" : "编辑书签")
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
