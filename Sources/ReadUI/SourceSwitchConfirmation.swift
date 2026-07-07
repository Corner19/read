import Combine
import Foundation
import ReadData
import ReadSourceEngine
import SwiftUI

public struct SourceSwitchCandidateRowState: Identifiable, Equatable, Sendable {
    public var id: String
    public var sourceID: String
    public var sourceName: String
    public var sourceGroup: String?
    public var sourceOrder: Int
    public var bookName: String
    public var author: String?
    public var bookURL: String?
    public var latestChapterTitle: String?
    public var matchedChapterTitle: String?
    public var matchedChapterKind: SourceChapterMatchKind
    public var chapterWordCountText: String?
    public var chapterWordCount: Int?
    public var wordCountElapsedMilliseconds: Int?
    public var userScore: Int
    public var sourceScore: Int
    public var score: Double
    public var isCurrentBook: Bool

    public init(result: SourceSwitchResult, currentBookURL: String? = nil) {
        self.id = Self.stableID(for: result.candidate)
        self.sourceID = result.candidate.sourceID
        self.sourceName = result.candidate.sourceName ?? result.candidate.sourceID
        self.sourceGroup = result.candidate.sourceGroup
        self.sourceOrder = result.candidate.sourceOrder
        self.bookName = result.candidate.bookName
        self.author = result.candidate.author
        self.bookURL = result.candidate.bookURL
        self.latestChapterTitle = result.candidate.latestChapterTitle
        self.matchedChapterTitle = result.chapterMatch.matchedChapter?.title
        self.matchedChapterKind = result.chapterMatch.kind
        self.chapterWordCountText = result.candidate.chapterWordCountText
        self.chapterWordCount = result.candidate.chapterWordCount
        self.wordCountElapsedMilliseconds = result.candidate.wordCountElapsedMilliseconds
        self.userScore = 0
        self.sourceScore = 0
        self.score = result.totalScore
        self.isCurrentBook = Self.matchesCurrentBookURL(result.candidate.bookURL, currentBookURL: currentBookURL)
    }

    public static func stableID(for candidate: SourceSwitchCandidate) -> String {
        let bookKey = candidate.bookURL?.trimmingCharacters(in: .whitespacesAndNewlines)
            ?? sourceSwitchJoinedMetadata([candidate.bookName, candidate.author])
        return [candidate.sourceID, bookKey].joined(separator: "\u{1F}")
    }

    private static func matchesCurrentBookURL(_ candidateBookURL: String?, currentBookURL: String?) -> Bool {
        guard let candidateBookURL = candidateBookURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              let currentBookURL = currentBookURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              !candidateBookURL.isEmpty,
              !currentBookURL.isEmpty else {
            return false
        }
        return candidateBookURL == currentBookURL
    }
}

public enum SourceSwitchConfirmationError: LocalizedError, Equatable, Sendable {
    case missingCandidate
    case missingHistory
    case historyMismatch
    case currentCandidate

    public var errorDescription: String? {
        switch self {
        case .missingCandidate:
            return "切换前请选择一个书源。"
        case .missingHistory:
            return "暂无可用的书源切换历史。"
        case .historyMismatch:
            return "换源历史不属于当前书籍。"
        case .currentCandidate:
            return "当前书源已在使用中。"
        }
    }
}

@MainActor
public final class SourceSwitchConfirmationViewModel: ObservableObject {
    @Published public private(set) var candidates: [SourceSwitchCandidateRowState]
    @Published public private(set) var candidateFailures: [SourceFailure]
    @Published public private(set) var lastHistory: SourceSwitchHistoryEntry?
    @Published public private(set) var lastRollback: SourceSwitchRollbackPlan?
    @Published public private(set) var lastTrace = SourceTrace()
    @Published public private(set) var lastTraceTitle: String?
    @Published public var selectedCandidateID: String?
    @Published public var errorMessage: String?
    @Published public var candidateFilterText: String = "" {
        didSet {
            normalizeSelectedCandidateForFilter()
        }
    }

    private let repository: CompatibilityRepository
    private let book: ShelfBook
    private let currentChapter: SourceChapter?
    private let resultsByID: [String: SourceSwitchResult]

    public init(
        repository: CompatibilityRepository,
        book: ShelfBook,
        batch: SourceSwitchBatchResult,
        currentChapter: SourceChapter? = nil
    ) {
        var resultRows = [(row: SourceSwitchCandidateRowState, result: SourceSwitchResult, order: Int)]()
        var seenRowIDs = Set<String>()
        for (order, result) in batch.rankedResults.enumerated() {
            var row = SourceSwitchCandidateRowState(result: result, currentBookURL: book.bookURL)
            guard seenRowIDs.insert(row.id).inserted else {
                continue
            }
            row.userScore = (try? repository.sourceSwitchBookScore(
                sourceID: result.candidate.sourceID,
                bookName: result.candidate.bookName,
                author: result.candidate.author
            )) ?? 0
            row.sourceScore = (try? repository.sourceSwitchSourceScore(sourceID: result.candidate.sourceID)) ?? 0
            resultRows.append((row, result, order))
        }
        let rows = Self.sortedRows(resultRows.map { ($0.row, $0.order) })
        self.repository = repository
        self.book = book
        self.currentChapter = currentChapter
        self.candidates = rows
        self.candidateFailures = batch.candidateFailures
        self.selectedCandidateID = rows.first(where: { !$0.isCurrentBook })?.id
        self.resultsByID = resultRows.reduce(into: [String: SourceSwitchResult]()) { result, item in
            result[item.row.id] = item.result
        }
        self.lastHistory = try? repository.latestSourceSwitchHistory(bookID: book.id)
    }

    public var filteredCandidates: [SourceSwitchCandidateRowState] {
        Self.filteredRows(candidates, filterText: candidateFilterText)
    }

    private static func filteredRows(
        _ rows: [SourceSwitchCandidateRowState],
        filterText: String
    ) -> [SourceSwitchCandidateRowState] {
        let key = sourceSwitchFilterKey(filterText)
        guard !key.isEmpty else {
            return rows
        }
        return rows.filter { row in
            sourceSwitchFilterKey(row.sourceName).contains(key)
                || sourceSwitchFilterKey(row.latestChapterTitle ?? "").contains(key)
        }
    }

    private func normalizeSelectedCandidateForFilter() {
        let visibleRows = filteredCandidates
        guard let selectedCandidateID,
              visibleRows.contains(where: { $0.id == selectedCandidateID })
        else {
            self.selectedCandidateID = visibleRows.first(where: { !$0.isCurrentBook })?.id
            return
        }
    }

    private static func sortedRows(_ rows: [(SourceSwitchCandidateRowState, Int)]) -> [SourceSwitchCandidateRowState] {
        rows.sorted { left, right in
            if left.0.userScore != right.0.userScore {
                return left.0.userScore > right.0.userScore
            }
            if left.0.sourceScore != right.0.sourceScore {
                return left.0.sourceScore > right.0.sourceScore
            }
            let leftHasUsefulWordCount = hasUsefulWordCount(left.0)
            let rightHasUsefulWordCount = hasUsefulWordCount(right.0)
            if leftHasUsefulWordCount != rightHasUsefulWordCount {
                return leftHasUsefulWordCount
            }
            let leftChapterNumber = chapterNumber(in: left.0.chapterWordCountText)
            let rightChapterNumber = chapterNumber(in: right.0.chapterWordCountText)
            if leftChapterNumber != rightChapterNumber {
                return leftChapterNumber > rightChapterNumber
            }
            let leftWordCount = left.0.chapterWordCount ?? -1
            let rightWordCount = right.0.chapterWordCount ?? -1
            if leftWordCount != rightWordCount {
                return leftWordCount > rightWordCount
            }
            return left.1 < right.1
        }
        .map(\.0)
    }

    private static func hasUsefulWordCount(_ row: SourceSwitchCandidateRowState) -> Bool {
        (row.chapterWordCount ?? -1) > 1000
    }

    private static func chapterNumber(in text: String?) -> Int {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines),
              text.first == "[",
              let endIndex = text.firstIndex(of: "]") else {
            return -1
        }
        return Int(text[text.index(after: text.startIndex)..<endIndex]) ?? -1
    }

    public func selectCandidate(id: String) {
        guard candidates.first(where: { $0.id == id })?.isCurrentBook != true else {
            return
        }
        selectedCandidateID = id
        errorMessage = nil
    }

    public func setCandidateScore(id: String, score: Int) throws {
        guard let row = candidates.first(where: { $0.id == id }) else {
            throw SourceSwitchConfirmationError.missingCandidate
        }
        let normalizedScore = max(-1, min(1, score))
        try repository.saveSourceSwitchBookScore(
            sourceID: row.sourceID,
            bookName: row.bookName,
            author: row.author,
            score: normalizedScore
        )
        let updatedSourceScore = (try? repository.sourceSwitchSourceScore(sourceID: row.sourceID)) ?? row.sourceScore
        let scoredRows = candidates.enumerated().map { item -> (SourceSwitchCandidateRowState, Int) in
            var updated = item.element
            if updated.id == id {
                updated.userScore = normalizedScore
            }
            if updated.sourceID == row.sourceID {
                updated.sourceScore = updatedSourceScore
            }
            return (updated, item.offset)
        }
        candidates = Self.sortedRows(scoredRows)
        selectedCandidateID = id
        var trace = SourceTrace()
        trace.recordDebug(sourceID: row.sourceID, message: "⇒调整换源评分:\(row.sourceName)")
        trace.recordDebug(sourceID: row.sourceID, message: "◇评分:\(Self.scoreActionText(normalizedScore))")
        trace.recordDebug(sourceID: row.sourceID, message: "◇来源累计评分:\(updatedSourceScore)")
        trace.recordDebug(sourceID: row.sourceID, message: "└调整换源评分完成:\(row.bookName)", state: 1000)
        publishTrace(trace, title: "≡ 换源评分：\(row.sourceName)")
        errorMessage = nil
    }

    public func setCandidateScoreReportingErrors(id: String, score: Int) {
        do {
            try setCandidateScore(id: id, score: score)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func candidateSourceDraft(id: String) throws -> BookSourceEditorDraft {
        guard let row = candidates.first(where: { $0.id == id }) else {
            throw SourceSwitchConfirmationError.missingCandidate
        }
        guard let record = try sourceRecord(matching: row.sourceID) else {
            throw BookSourceManagementError.sourceNotFound(row.sourceID)
        }
        return BookSourceEditorDraft(source: record.source, storageID: record.storageID)
    }

    @discardableResult
    public func saveCandidateSourceDraft(_ draft: BookSourceEditorDraft) throws -> String {
        let source = draft.makeSource()
        let existingStorageID = try draft.id.flatMap { try sourceRecord(matching: $0)?.storageID }
        let storageID = try repository.saveBookSource(source, storageID: existingStorageID ?? draft.id)
        refreshCandidateRows(afterSaving: source, storageID: storageID, previousDraft: draft)
        let sourceID = source.sourceURL?.sourceSwitchTrimmedNilIfEmpty ?? storageID
        let displayName = source.name?.sourceSwitchTrimmedNilIfEmpty ?? storageID
        var trace = SourceTrace()
        trace.recordDebug(
            sourceID: sourceID,
            message: "保存书源:\(displayName)",
            state: 1000
        )
        publishTrace(trace, title: "≡ 编辑换源书源：\(displayName)")
        errorMessage = nil
        return storageID
    }

    public func saveCandidateSourceDraftReportingErrors(_ draft: BookSourceEditorDraft) {
        do {
            _ = try saveCandidateSourceDraft(draft)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func moveCandidateSource(id: String, placement: BookSourceOrderPlacement) throws {
        guard let row = candidates.first(where: { $0.id == id }) else {
            throw SourceSwitchConfirmationError.missingCandidate
        }
        let newOrder = try repository.moveBookSource(id: row.sourceID, placement: placement)
        var movedRows = [SourceSwitchCandidateRowState]()
        var otherRows = [SourceSwitchCandidateRowState]()
        for var candidate in candidates {
            if candidate.sourceID == row.sourceID {
                candidate.sourceOrder = newOrder
                movedRows.append(candidate)
            } else {
                otherRows.append(candidate)
            }
        }
        candidates = placement == .top ? movedRows + otherRows : otherRows + movedRows
        selectedCandidateID = id
        var trace = SourceTrace()
        trace.recordDebug(sourceID: row.sourceID, message: "⇒调整换源书源顺序:\(row.sourceName)")
        trace.recordDebug(sourceID: row.sourceID, message: "◇位置:\(Self.placementActionText(placement))")
        trace.recordDebug(sourceID: row.sourceID, message: "◇customOrder:\(newOrder)")
        trace.recordDebug(sourceID: row.sourceID, message: "└调整换源书源顺序完成:\(row.sourceName)", state: 1000)
        publishTrace(trace, title: "≡ 调整换源书源：\(row.sourceName)")
        errorMessage = nil
    }

    public func moveCandidateSourceReportingErrors(id: String, placement: BookSourceOrderPlacement) {
        do {
            try moveCandidateSource(id: id, placement: placement)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func disableCandidateSource(id: String) throws {
        guard let row = candidates.first(where: { $0.id == id }) else {
            throw SourceSwitchConfirmationError.missingCandidate
        }
        var trace = SourceTrace()
        trace.recordDebug(sourceID: row.sourceID, message: "⇒禁用换源候选书源:\(row.sourceName)")
        try repository.setBookSourceEnabled(id: row.sourceID, enabled: false)
        removeCandidateSourceRows(sourceID: row.sourceID)
        trace.recordDebug(sourceID: row.sourceID, message: "◇已禁用书源:\(row.sourceName)")
        trace.recordDebug(sourceID: row.sourceID, message: "└禁用换源候选完成:\(row.sourceName)", state: 1000)
        publishTrace(trace, title: "≡ 禁用换源书源：\(row.sourceName)")
        errorMessage = nil
    }

    public func disableCandidateSourceReportingErrors(id: String) {
        do {
            try disableCandidateSource(id: id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    public func deleteCandidateSource(
        id: String,
        historyID: String = UUID().uuidString,
        switchedAt: String = ISO8601DateFormatter().string(from: Date())
    ) throws -> SourceSwitchHistoryEntry? {
        guard let row = candidates.first(where: { $0.id == id }) else {
            throw SourceSwitchConfirmationError.missingCandidate
        }
        var trace = SourceTrace()
        trace.recordDebug(sourceID: row.sourceID, message: "⇒删除换源候选书源:\(row.sourceName)")
        let shouldAutoSwitch = row.isCurrentBook
        try repository.deleteBookSource(id: row.sourceID)
        removeCandidateSourceRows(sourceID: row.sourceID)
        trace.recordDebug(sourceID: row.sourceID, message: "◇已删除书源:\(row.sourceName)")
        if shouldAutoSwitch {
            guard let nextCandidateID = candidates.first(where: { !$0.isCurrentBook })?.id else {
                errorMessage = "没有有效源"
                trace.recordDebug(sourceID: row.sourceID, message: "└删除当前书源后无可用候选", state: -1)
                publishTrace(trace, title: "≡ 删除换源书源：\(row.sourceName)")
                return nil
            }
            let history = try confirmSelected(
                id: nextCandidateID,
                historyID: historyID,
                switchedAt: switchedAt
            )
            if let switchedRow = candidates.first(where: { $0.id == nextCandidateID }) {
                trace.recordDebug(
                    sourceID: switchedRow.sourceID,
                    message: "◇删除当前书源后自动换源:\(switchedRow.sourceName)"
                )
            }
            trace.recordDebug(sourceID: row.sourceID, message: "└删除换源候选完成:\(row.sourceName)", state: 1000)
            publishTrace(trace, title: "≡ 删除换源书源：\(row.sourceName)")
            return history
        }
        errorMessage = nil
        trace.recordDebug(sourceID: row.sourceID, message: "└删除换源候选完成:\(row.sourceName)", state: 1000)
        publishTrace(trace, title: "≡ 删除换源书源：\(row.sourceName)")
        return nil
    }

    public func deleteCandidateSourceReportingErrors(id: String) {
        do {
            try deleteCandidateSource(id: id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func removeCandidateSourceRows(sourceID: String) {
        candidates.removeAll { $0.sourceID == sourceID }
        normalizeSelectedCandidateForFilter()
    }

    private func sourceRecord(matching id: String) throws -> CompatibilityRepository.StoredBookSource? {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        return try repository.bookSourceRecords().first { record in
            record.storageID == id
                || record.storageID == trimmed
                || record.source.sourceURL == id
                || record.source.sourceURL == trimmed
        }
    }

    private func refreshCandidateRows(
        afterSaving source: BookSourceEnvelope,
        storageID: String,
        previousDraft: BookSourceEditorDraft
    ) {
        let previousIDs = Set([
            previousDraft.id,
            previousDraft.raw["bookSourceUrl"]?.stringValue,
            previousDraft.sourceURL
        ].compactMap { $0?.sourceSwitchTrimmedNilIfEmpty })
        let displayName = source.name?.sourceSwitchTrimmedNilIfEmpty
        let group = source.group?.sourceSwitchTrimmedNilIfEmpty
        let customOrder = source.customOrder
        candidates = candidates.map { row in
            guard previousIDs.contains(row.sourceID) || row.sourceID == storageID else {
                return row
            }
            var updated = row
            updated.sourceName = displayName ?? updated.sourceName
            updated.sourceGroup = group
            if let customOrder {
                updated.sourceOrder = customOrder
            }
            return updated
        }
        normalizeSelectedCandidateForFilter()
    }

    @discardableResult
    public func confirmSelected(
        id: String? = nil,
        historyID: String = UUID().uuidString,
        switchedAt: String
    ) throws -> SourceSwitchHistoryEntry {
        let candidateID = id ?? selectedCandidateID
        guard let candidateID,
              let candidate = candidates.first(where: { $0.id == candidateID }),
              let result = resultsByID[candidateID] else {
            throw SourceSwitchConfirmationError.missingCandidate
        }
        guard !candidate.isCurrentBook else {
            throw SourceSwitchConfirmationError.currentCandidate
        }
        var trace = SourceTrace()
        trace.recordDebug(sourceID: candidate.sourceID, message: "⇒开始换源:\(book.title)")
        trace.recordDebug(sourceID: candidate.sourceID, message: "◇目标书源:\(candidate.sourceName)")
        if let bookURL = candidate.bookURL?.sourceSwitchTrimmedNilIfEmpty {
            trace.recordDebug(sourceID: candidate.sourceID, message: "◇目标地址:\(bookURL)")
        }
        let history: SourceSwitchHistoryEntry
        do {
            history = try repository.recordSourceSwitch(
                book: book,
                result: result,
                currentChapter: currentChapter,
                id: historyID,
                switchedAt: switchedAt
            )
        } catch {
            trace.recordDebug(
                sourceID: candidate.sourceID,
                message: "└换源失败:\(error.localizedDescription)",
                state: -1
            )
            publishTrace(trace, title: "≡ 换源：\(book.title)")
            throw error
        }
        trace.recordDebug(
            sourceID: candidate.sourceID,
            message: "└换源完成:\(candidate.bookName)",
            state: 1000
        )
        lastHistory = history
        lastRollback = nil
        selectedCandidateID = candidateID
        publishTrace(trace, title: "≡ 换源：\(book.title)")
        errorMessage = nil
        return history
    }

    public func confirmSelectedReportingErrors(
        id: String? = nil,
        historyID: String = UUID().uuidString,
        switchedAt: String
    ) {
        do {
            _ = try confirmSelected(id: id, historyID: historyID, switchedAt: switchedAt)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    public func rollbackLastSwitch() throws -> SourceSwitchRollbackPlan {
        guard let lastHistory else {
            throw SourceSwitchConfirmationError.missingHistory
        }
        let currentBook = try repository.shelfBooks().first { $0.id == book.id } ?? book
        let resolver = BookshelfSourceRestoreResolver(repository: repository)
        let result: BookshelfSourceRestoreResult
        do {
            result = try resolver.restore(book: currentBook, history: lastHistory)
        } catch let failure as BookshelfSourceRestoreFailure {
            publishTrace(failure.trace, title: "≡ 还源：\(currentBook.title)")
            switch failure.error {
            case .noHistory:
                throw SourceSwitchConfirmationError.missingHistory
            case .historyMismatch:
                throw SourceSwitchConfirmationError.historyMismatch
            }
        }
        let plan = result.rollbackPlan
        lastRollback = plan
        self.lastHistory = try repository.latestSourceSwitchHistory(bookID: plan.bookID)
        publishTrace(result.trace, title: "≡ 还源：\(currentBook.title)")
        errorMessage = nil
        return plan
    }

    public func rollbackLastSwitchReportingErrors() {
        do {
            _ = try rollbackLastSwitch()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func publishTrace(_ trace: SourceTrace, title: String) {
        lastTraceTitle = title
        lastTrace = trace
    }

    private static func scoreActionText(_ score: Int) -> String {
        switch score {
        case 1:
            return "优先"
        case -1:
            return "降权"
        default:
            return "清除"
        }
    }

    private static func placementActionText(_ placement: BookSourceOrderPlacement) -> String {
        switch placement {
        case .top:
            return "置顶"
        case .bottom:
            return "置底"
        }
    }
}

public struct SourceSwitchConfirmationView: View {
    @ObservedObject private var viewModel: SourceSwitchConfirmationViewModel
    @State private var showsError = false
    @State private var sourceDeletionCandidate: SourceSwitchCandidateRowState?
    @State private var isEditingSource = false
    @State private var editingSourceDraft = BookSourceEditorDraft()
    private let onSourceTrace: ((SourceTrace, String) -> Void)?

    public init(
        viewModel: SourceSwitchConfirmationViewModel,
        onSourceTrace: ((SourceTrace, String) -> Void)? = nil
    ) {
        self.viewModel = viewModel
        self.onSourceTrace = onSourceTrace
    }

    public var body: some View {
        sourceSwitchList
            .navigationTitle("切换书源")
            .searchable(text: $viewModel.candidateFilterText, prompt: "筛选书源或最新章节")
            .onChange(of: viewModel.errorMessage) { message in
                showsError = message != nil
            }
            .onChange(of: viewModel.lastTrace) { trace in
                guard !trace.events.isEmpty else {
                    return
                }
                onSourceTrace?(trace, viewModel.lastTraceTitle ?? "≡ 换源操作")
            }
            .sheet(isPresented: $isEditingSource) {
                BookSourceEditorView(
                    draft: $editingSourceDraft,
                    onCancel: {
                        isEditingSource = false
                    },
                    onSave: { draft in
                        do {
                            _ = try viewModel.saveCandidateSourceDraft(draft)
                            isEditingSource = false
                        } catch {
                            viewModel.errorMessage = error.localizedDescription
                        }
                    }
                )
            }
            .alert(
                "书源切换",
                isPresented: $showsError,
                actions: {
                    Button("确定", role: .cancel) {
                        viewModel.errorMessage = nil
                    }
                },
                message: {
                    Text(viewModel.errorMessage ?? "")
                }
            )
            .confirmationDialog(
                "删除书源",
                isPresented: sourceDeletionPresented,
                titleVisibility: .visible
            ) {
                if let sourceDeletionCandidate {
                    Button("删除书源", role: .destructive) {
                        viewModel.deleteCandidateSourceReportingErrors(id: sourceDeletionCandidate.id)
                    }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("确定删除 \(sourceDeletionCandidate?.sourceName ?? "此书源")？")
            }
    }

    private var sourceDeletionPresented: Binding<Bool> {
        Binding {
            sourceDeletionCandidate != nil
        } set: { isPresented in
            if !isPresented {
                sourceDeletionCandidate = nil
            }
        }
    }

    private var sourceSwitchList: some View {
        List {
            candidateSection
            skippedSection
            operationSection
        }
    }

    private var candidateSection: some View {
        Section("候选来源") {
            if viewModel.candidates.isEmpty {
                Text("未找到可切换书源。")
                    .foregroundStyle(.secondary)
            } else if viewModel.filteredCandidates.isEmpty {
                Text("没有匹配的候选来源。")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(viewModel.filteredCandidates) { candidate in
                    candidateRow(candidate)
                }
            }
        }
    }

    @ViewBuilder
    private var skippedSection: some View {
        if !viewModel.candidateFailures.isEmpty {
            Section("已跳过") {
                ForEach(Array(viewModel.candidateFailures.enumerated()), id: \.offset) { _, failure in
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

    private var operationSection: some View {
        Section("操作") {
            Button {
                viewModel.confirmSelectedReportingErrors(switchedAt: ISO8601DateFormatter().string(from: Date()))
            } label: {
                Label("切换", systemImage: "arrow.triangle.2.circlepath")
            }
            .disabled(viewModel.selectedCandidateID == nil)

            Button {
                viewModel.rollbackLastSwitchReportingErrors()
            } label: {
                Label("还源", systemImage: "arrow.uturn.backward")
            }
            .disabled(viewModel.lastHistory == nil)
        }
    }

    private func candidateRow(_ candidate: SourceSwitchCandidateRowState) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Button {
                viewModel.selectCandidate(id: candidate.id)
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: candidateIndicatorImage(candidate))
                        .foregroundStyle(candidateIndicatorColor(candidate))
                        .padding(.top, 2)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(candidate.sourceName)
                                .font(.body)
                            if candidate.isCurrentBook {
                                Text("当前")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        if let sourceGroup = candidate.sourceGroup.sourceSwitchTrimmedNilIfEmpty {
                            Text(sourceGroup)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                        Text(sourceSwitchJoinedMetadata([candidate.bookName, candidate.author]))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        if let latestChapterTitle = candidate.latestChapterTitle.sourceSwitchTrimmedNilIfEmpty {
                            Text(latestChapterTitle)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if let matchedChapterText = candidate.matchedChapterText {
                            Text(matchedChapterText)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                        if let chapterWordCountText = candidate.chapterWordCountText.sourceSwitchTrimmedNilIfEmpty {
                            Text(chapterWordCountText)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        if let responseTimeText = candidate.responseTimeText {
                            Text(responseTimeText)
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }
            .buttonStyle(.plain)

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 8) {
                Text(candidate.score, format: .number.precision(.fractionLength(2)))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                sourceSwitchScoreControls(candidate)
            }
        }
        .contextMenu {
            Button {
                viewModel.moveCandidateSourceReportingErrors(id: candidate.id, placement: .top)
            } label: {
                Label("置顶书源", systemImage: "arrow.up.to.line")
            }

            Button {
                viewModel.moveCandidateSourceReportingErrors(id: candidate.id, placement: .bottom)
            } label: {
                Label("置底书源", systemImage: "arrow.down.to.line")
            }

            Button {
                editCandidateSource(candidate)
            } label: {
                Label("编辑书源", systemImage: "pencil")
            }

            Button {
                viewModel.disableCandidateSourceReportingErrors(id: candidate.id)
            } label: {
                Label("禁用书源", systemImage: "slash.circle")
            }

            Button(role: .destructive) {
                sourceDeletionCandidate = candidate
            } label: {
                Label("删除书源", systemImage: "trash")
            }
        }
    }

    private func editCandidateSource(_ candidate: SourceSwitchCandidateRowState) {
        do {
            editingSourceDraft = try viewModel.candidateSourceDraft(id: candidate.id)
            isEditingSource = true
        } catch {
            viewModel.errorMessage = error.localizedDescription
        }
    }

    private func candidateIndicatorImage(_ candidate: SourceSwitchCandidateRowState) -> String {
        if viewModel.selectedCandidateID == candidate.id || candidate.isCurrentBook {
            return "checkmark.circle.fill"
        }
        return "circle"
    }

    private func candidateIndicatorColor(_ candidate: SourceSwitchCandidateRowState) -> Color {
        if viewModel.selectedCandidateID == candidate.id {
            return Color.accentColor
        }
        return Color.secondary
    }

    private func sourceSwitchScoreControls(_ candidate: SourceSwitchCandidateRowState) -> some View {
        HStack(spacing: 8) {
            Button {
                viewModel.setCandidateScoreReportingErrors(
                    id: candidate.id,
                    score: candidate.userScore == 1 ? 0 : 1
                )
            } label: {
                Image(systemName: candidate.userScore == 1 ? "hand.thumbsup.fill" : "hand.thumbsup")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(candidate.userScore == 1 ? Color.red : Color.secondary)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(candidate.userScore == 1 ? "取消优先" : "优先此候选")

            Button {
                viewModel.setCandidateScoreReportingErrors(
                    id: candidate.id,
                    score: candidate.userScore == -1 ? 0 : -1
                )
            } label: {
                Image(systemName: candidate.userScore == -1 ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(candidate.userScore == -1 ? Color.blue : Color.secondary)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(candidate.userScore == -1 ? "取消降权" : "降权此候选")
        }
    }
}

private extension SourceSwitchCandidateRowState {
    var matchedChapterText: String? {
        guard let matchedChapterTitle = matchedChapterTitle.sourceSwitchTrimmedNilIfEmpty else {
            return nil
        }
        if matchedChapterTitle == latestChapterTitle.sourceSwitchTrimmedNilIfEmpty {
            return nil
        }
        return "匹配 \(matchedChapterTitle)"
    }

    var responseTimeText: String? {
        guard let wordCountElapsedMilliseconds,
              wordCountElapsedMilliseconds >= 0
        else {
            return nil
        }
        return "响应 \(wordCountElapsedMilliseconds) ms"
    }
}

private extension Optional where Wrapped == String {
    var sourceSwitchTrimmedNilIfEmpty: String? {
        guard let value = self?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        return value
    }
}

private extension String {
    var sourceSwitchTrimmedNilIfEmpty: String? {
        let value = trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}

private func sourceSwitchJoinedMetadata(_ values: [String?]) -> String {
    let parts = values.compactMap(\.sourceSwitchTrimmedNilIfEmpty)
    return parts.isEmpty ? "未知书籍" : parts.joined(separator: " · ")
}

private func sourceSwitchFilterKey(_ value: String) -> String {
    value
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .folding(options: [.caseInsensitive, .widthInsensitive, .diacriticInsensitive], locale: .current)
}
