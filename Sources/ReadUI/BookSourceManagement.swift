import Combine
import Foundation
import ReadCompatibility
import ReadData
import ReadSourceEngine
import SwiftUI
import UniformTypeIdentifiers

public struct BookSourceRowState: Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var sourceURL: String?
    public var group: String?
    public var customOrder: Int
    public var lastUpdateTime: Int
    public var respondTime: Int
    public var weight: Int
    public var sourceHost: String
    public var isEnabled: Bool
    public var isExploreEnabled: Bool
    public var hasExploreURL: Bool
    public var hasWebLoginURL: Bool

    public init(source: BookSourceEnvelope) {
        self.init(id: source.sourceURL ?? source.name ?? UUID().uuidString, source: source)
    }

    public init(id: String, source: BookSourceEnvelope) {
        self.id = id
        self.name = source.name ?? "Unnamed Source"
        self.sourceURL = source.sourceURL
        self.group = source.raw["bookSourceGroup"]?.stringValue
        self.customOrder = source.customOrder ?? 0
        self.lastUpdateTime = Self.intValue(source.raw["lastUpdateTime"]) ?? 0
        self.respondTime = Self.intValue(source.raw["respondTime"]) ?? 180_000
        self.weight = Self.intValue(source.raw["weight"]) ?? 0
        self.sourceHost = Self.host(source.sourceURL)
        self.isEnabled = source.isEnabled
        self.isExploreEnabled = source.isExploreEnabled
        self.hasExploreURL = source.hasExploreURL
        self.hasWebLoginURL = source.loginURL?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }

    private static func intValue(_ value: JSONValue?) -> Int? {
        switch value {
        case .number(let number):
            return Int(number)
        case .string(let text):
            return Int(text.trimmingCharacters(in: .whitespacesAndNewlines))
        default:
            return nil
        }
    }

    private static func host(_ sourceURL: String?) -> String {
        guard let sourceURL,
              let host = URLComponents(string: sourceURL)?.host?.lowercased(),
              !host.isEmpty else {
            return "#"
        }
        return effectiveDomain(host)
    }

    private static func effectiveDomain(_ host: String) -> String {
        if host.contains(":") || host.range(of: #"^\d{1,3}(\.\d{1,3}){3}$"#, options: .regularExpression) != nil {
            return host
        }
        let labels = host.split(separator: ".").map(String.init)
        guard labels.count > 2 else {
            return host
        }
        let last = labels[labels.count - 1]
        let second = labels[labels.count - 2]
        let commonSecondLevelSuffixes: Set<String> = ["ac", "co", "com", "edu", "gov", "net", "org"]
        if last.count == 2, commonSecondLevelSuffixes.contains(second), labels.count > 2 {
            return labels.suffix(3).joined(separator: ".")
        }
        return labels.suffix(2).joined(separator: ".")
    }
}

public struct BookSourceGroupSummary: Identifiable, Equatable, Sendable {
    public var id: String { name }
    public var name: String
    public var totalCount: Int
    public var enabledCount: Int

    public init(name: String, totalCount: Int, enabledCount: Int) {
        self.name = name
        self.totalCount = totalCount
        self.enabledCount = enabledCount
    }
}

public enum BookSourceSortMode: String, CaseIterable, Identifiable, Equatable, Sendable {
    case `default`
    case name
    case url
    case weight
    case update
    case enabled
    case respond

    public static let allCases: [BookSourceSortMode] = [
        .default,
        .name,
        .url,
        .weight,
        .update,
        .enabled,
        .respond
    ]

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .default:
            return "默认"
        case .name:
            return "名称"
        case .url:
            return "地址"
        case .weight:
            return "权重"
        case .update:
            return "更新"
        case .enabled:
            return "启用"
        case .respond:
            return "响应"
        }
    }
}

public struct BookSourceEditorDraft: Equatable, Sendable {
    public var id: String?
    public var name: String
    public var sourceURL: String
    public var group: String
    public var searchURL: String
    public var exploreURL: String
    public var isEnabled: Bool
    public var isExploreEnabled: Bool
    public var raw: [String: JSONValue]

    public init(source: BookSourceEnvelope? = nil, storageID: String? = nil) {
        let source = source ?? BookSourceEnvelope(raw: [:])
        self.id = storageID
        self.name = source.name ?? ""
        self.sourceURL = source.sourceURL ?? ""
        self.group = source.group ?? ""
        self.searchURL = source.raw["searchUrl"]?.stringValue ?? ""
        self.exploreURL = source.exploreURL ?? ""
        self.isEnabled = source.isEnabled
        self.isExploreEnabled = source.isExploreEnabled
        self.raw = source.raw
    }

    public func makeSource() -> BookSourceEnvelope {
        var updated = raw
        BookSourceFieldAccess.setText(&updated, key: "bookSourceName", value: name)
        BookSourceFieldAccess.setText(&updated, key: "bookSourceUrl", value: sourceURL)
        BookSourceFieldAccess.setText(&updated, key: "bookSourceGroup", value: group)
        BookSourceFieldAccess.setOptionalText(&updated, key: "searchUrl", value: searchURL)
        BookSourceFieldAccess.setOptionalText(&updated, key: "exploreUrl", value: exploreURL)
        updated["enabled"] = .bool(isEnabled)
        updated["enabledExplore"] = .bool(isExploreEnabled)
        return BookSourceEnvelope(raw: updated)
    }
}

public struct BookSourceImportConflict: Identifiable, Equatable, Sendable {
    public enum Resolution: String, Codable, Equatable, Sendable {
        case create
        case overwrite
    }

    public var id: String
    public var incomingName: String
    public var existingName: String?
    public var resolution: Resolution

    public init(id: String, incomingName: String, existingName: String?, resolution: Resolution) {
        self.id = id
        self.incomingName = incomingName
        self.existingName = existingName
        self.resolution = resolution
    }
}

public struct BookSourceImportSummary: Equatable, Sendable {
    public var importedCount: Int
    public var root: BookSourceCollectionRoot
    public var recoveredFromTruncatedJSON: Bool

    public init(
        importedCount: Int,
        root: BookSourceCollectionRoot,
        recoveredFromTruncatedJSON: Bool = false
    ) {
        self.importedCount = importedCount
        self.root = root
        self.recoveredFromTruncatedJSON = recoveredFromTruncatedJSON
    }

    public var displayText: String {
        let base = "已导入 \(importedCount) 个书源"
        guard recoveredFromTruncatedJSON else {
            return base
        }
        return "\(base)，文件尾部不完整，已跳过损坏尾部。"
    }
}

public struct BookSourceSearchRequest: Equatable, Sendable {
    public var sourceID: String
    public var sourceName: String

    public init(sourceID: String, sourceName: String) {
        self.sourceID = sourceID
        self.sourceName = sourceName
    }
}

private enum BookSourceBatchGroupAction: String, Identifiable {
    case add
    case remove

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .add:
            return "加入分组"
        case .remove:
            return "移出分组"
        }
    }

    var systemImage: String {
        switch self {
        case .add:
            return "folder.badge.plus"
        case .remove:
            return "folder.badge.minus"
        }
    }
}

public struct BookSourceDebugResult: Equatable, Sendable {
    public var sourceID: String
    public var request: SourceRequest?
    public var trace: [String]
    public var sourceTrace: SourceTrace
    public var statusSummary: SourceTraceStatusSummary?
    public var checkResult: BookSourceCheckResult?

    public init(
        sourceID: String,
        request: SourceRequest?,
        trace: [String],
        sourceTrace: SourceTrace = SourceTrace(),
        statusSummary: SourceTraceStatusSummary? = nil,
        checkResult: BookSourceCheckResult? = nil
    ) {
        self.sourceID = sourceID
        self.request = request
        self.trace = trace
        self.sourceTrace = sourceTrace
        self.statusSummary = statusSummary
        self.checkResult = checkResult
    }

    public var traceRows: [SourceTraceRow] {
        SourceTraceFormatter().printableRows(from: sourceTrace)
    }
}

public struct BookSourceBatchCheckSummary: Equatable, Sendable {
    public var requestedCount: Int
    public var checkedCount: Int
    public var successCount: Int
    public var failedCount: Int
    public var warningCount: Int

    public init(
        requestedCount: Int,
        checkedCount: Int,
        successCount: Int,
        failedCount: Int,
        warningCount: Int
    ) {
        self.requestedCount = requestedCount
        self.checkedCount = checkedCount
        self.successCount = successCount
        self.failedCount = failedCount
        self.warningCount = warningCount
    }

    public var displayText: String {
        var parts = ["已校验 \(checkedCount)/\(requestedCount)"]
        parts.append("成功 \(successCount)")
        if failedCount > 0 {
            parts.append("失败 \(failedCount)")
        }
        if warningCount > 0 {
            parts.append("提示 \(warningCount)")
        }
        return parts.joined(separator: "，")
    }
}

private enum BookSourceFieldAccess {
    static func setText(_ raw: inout [String: JSONValue], key: String, value: String) {
        raw[key] = .string(value.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func setOptionalText(_ raw: inout [String: JSONValue], key: String, value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw[key] != nil || !trimmed.isEmpty {
            raw[key] = .string(trimmed)
        }
    }
}

private func normalizedBookSourceCheckOptions(_ options: BookSourceCheckOptions) -> BookSourceCheckOptions {
    var updated = options
    let keyword = updated.keyword.trimmingCharacters(in: .whitespacesAndNewlines)
    updated.keyword = keyword.isEmpty ? BookSourceCheckOptions().keyword : keyword
    updated.timeoutMilliseconds = max(1_000, updated.timeoutMilliseconds)
    if !updated.checkDomain && !updated.checkSearch && !updated.checkDiscovery {
        updated.checkSearch = true
    }
    if !updated.checkSearch && !updated.checkDiscovery {
        updated.checkInfo = false
    }
    if !updated.checkInfo {
        updated.checkToc = false
        updated.checkContent = false
    }
    if !updated.checkToc {
        updated.checkContent = false
    }
    return updated
}

public struct BookSourceJSONDocument: FileDocument, Equatable {
    public static var readableContentTypes: [UTType] { [.json, .plainText, .data] }
    public static var writableContentTypes: [UTType] { [.json] }

    public var data: Data

    public init(data: Data = Data("[]".utf8)) {
        self.data = data
    }

    public init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data("[]".utf8)
    }

    public func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

@MainActor
public final class BookSourceManagementViewModel: ObservableObject {
    @Published public private(set) var sources: [BookSourceRowState] = []
    @Published public var searchText: String = ""
    @Published public private(set) var lastImportSummary: BookSourceImportSummary?
    @Published public private(set) var lastDebugResult: BookSourceDebugResult? {
        didSet {
            lastManualTrace = nil
        }
    }
    @Published public private(set) var lastManualTrace: SourceTrace?
    @Published public private(set) var lastActionTrace: SourceTrace?
    @Published public private(set) var lastActionTraceTitle: String?
    @Published public private(set) var lastDebugTrace: SourceTrace?
    @Published public private(set) var lastDebugTraceTitle: String?
    @Published public private(set) var lastDebugTraceRunID = 0
    @Published public private(set) var lastCheckSummary: BookSourceBatchCheckSummary?
    @Published public private(set) var checkOptions = BookSourceCheckOptions()
    @Published public private(set) var checkingSourceID: String?
    @Published public private(set) var checkingSourceIDs = Set<String>()
    @Published public var sortMode: BookSourceSortMode = .default
    @Published public var sortsAscending = true
    @Published public var groupsByDomain = false
    @Published public var errorMessage: String?

    private let repository: CompatibilityRepository

    public init(repository: CompatibilityRepository) {
        self.repository = repository
    }

    public var filteredSources: [BookSourceRowState] {
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered: [BookSourceRowState]
        if keyword.isEmpty {
            filtered = sources
        } else {
            filtered = sources.filter { source in
                source.name.localizedCaseInsensitiveContains(keyword)
                    || (source.sourceURL?.localizedCaseInsensitiveContains(keyword) ?? false)
                    || (source.group?.localizedCaseInsensitiveContains(keyword) ?? false)
                    || (keyword == "启用" && source.isEnabled)
                    || (keyword == "禁用" && !source.isEnabled)
                    || (keyword == "需要登录" && source.hasWebLoginURL)
                    || (keyword == "未分组" && Self.isNoGroup(source.group))
                    || (keyword == "启用发现" && source.hasExploreURL && source.isExploreEnabled)
                    || (keyword == "禁用发现" && source.hasExploreURL && !source.isExploreEnabled)
                    || (keyword.hasPrefix("group:")
                        && Self.splitGroups(source.group ?? "").contains(
                            String(keyword.dropFirst("group:".count))
                        ))
            }
        }
        return sortedSources(filtered)
    }

    public var groupSummaries: [BookSourceGroupSummary] {
        var summaries = [String: BookSourceGroupSummary]()
        for source in sources {
            let groups = Self.uniqueGroups(Self.splitGroups(source.group ?? ""))
            let names = groups.isEmpty ? ["未分组"] : groups
            for name in names {
                var summary = summaries[name] ?? BookSourceGroupSummary(
                    name: name,
                    totalCount: 0,
                    enabledCount: 0
                )
                summary.totalCount += 1
                if source.isEnabled {
                    summary.enabledCount += 1
                }
                summaries[name] = summary
            }
        }
        return summaries.values.sorted { left, right in
            left.name.localizedStandardCompare(right.name) == .orderedAscending
        }
    }

    public var isCheckingSources: Bool {
        !checkingSourceIDs.isEmpty
    }

    private func sortedSources(_ rows: [BookSourceRowState]) -> [BookSourceRowState] {
        if groupsByDomain {
            return stableSorted(rows) { left, right in
                let leftInvalid = left.sourceHost == "#"
                let rightInvalid = right.sourceHost == "#"
                if leftInvalid != rightInvalid {
                    return leftInvalid ? 1 : -1
                }
                let hostComparison = compareText(left.sourceHost, right.sourceHost, ascending: true)
                if hostComparison != 0 {
                    return hostComparison
                }
                if left.lastUpdateTime != right.lastUpdateTime {
                    return left.lastUpdateTime > right.lastUpdateTime ? -1 : 1
                }
                return 0
            }
        }

        guard sortMode != .default else {
            return sortsAscending ? rows : Array(rows.reversed())
        }

        return stableSorted(rows) { left, right in
            switch sortMode {
            case .default:
                return 0
            case .name:
                return compareText(left.name, right.name, ascending: sortsAscending)
            case .url:
                return compareText(left.sourceURL ?? "", right.sourceURL ?? "", ascending: sortsAscending)
            case .weight:
                return compareInt(left.weight, right.weight, ascending: sortsAscending)
            case .update:
                return compareInt(left.lastUpdateTime, right.lastUpdateTime, ascending: !sortsAscending)
            case .respond:
                return compareInt(left.respondTime, right.respondTime, ascending: sortsAscending)
            case .enabled:
                if left.isEnabled != right.isEnabled {
                    if sortsAscending {
                        return left.isEnabled ? -1 : 1
                    }
                    return left.isEnabled ? 1 : -1
                }
                return compareText(left.name, right.name, ascending: true)
            }
        }
    }

    private func stableSorted(
        _ rows: [BookSourceRowState],
        by areInIncreasingOrder: (BookSourceRowState, BookSourceRowState) -> Int
    ) -> [BookSourceRowState] {
        rows.enumerated()
            .sorted { left, right in
                let result = areInIncreasingOrder(left.element, right.element)
                if result != 0 {
                    return result < 0
                }
                return left.offset < right.offset
            }
            .map(\.element)
    }

    private func compareInt(_ left: Int, _ right: Int, ascending: Bool) -> Int {
        guard left != right else {
            return 0
        }
        let result = left < right ? -1 : 1
        return ascending ? result : -result
    }

    private func compareText(_ left: String, _ right: String, ascending: Bool) -> Int {
        let result: Int
        switch left.localizedStandardCompare(right) {
        case .orderedAscending:
            result = -1
        case .orderedDescending:
            result = 1
        case .orderedSame:
            result = 0
        }
        return ascending ? result : -result
    }

    public var lastDebugTraceRows: [SourceTraceRow] {
        if let lastManualTrace {
            return SourceTraceFormatter().printableRows(from: lastManualTrace)
        }
        return lastDebugResult?.traceRows ?? []
    }

    public var lastDebugTraceSnapshots: [SourceTracePageSnapshot] {
        if let lastManualTrace {
            return SourceTraceFormatter().pageSnapshots(from: lastManualTrace)
        }
        guard let trace = lastDebugResult?.sourceTrace else {
            return []
        }
        return SourceTraceFormatter().pageSnapshots(from: trace)
    }

    public func updateCheckOptions(_ options: BookSourceCheckOptions) {
        let normalized = normalizedBookSourceCheckOptions(options)
        do {
            try repository.saveBookSourceCheckOptions(normalized)
            checkOptions = normalized
            errorMessage = nil
        } catch {
            checkOptions = normalized
            errorMessage = error.localizedDescription
        }
    }

    public func load() throws {
        checkOptions = normalizedBookSourceCheckOptions(try repository.bookSourceCheckOptions())
        sources = try repository.bookSourceRecords().map { record in
            BookSourceRowState(id: record.storageID, source: record.source)
        }
    }

    public func loadReportingErrors() {
        do {
            try load()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    public func importBookSources(data: Data) throws -> BookSourceImportSummary {
        let collection = try BookSourceCollection(data: data)
        for source in collection.sources {
            _ = try repository.saveBookSource(source)
        }
        try load()
        let summary = BookSourceImportSummary(
            importedCount: collection.sources.count,
            root: collection.root,
            recoveredFromTruncatedJSON: collection.recoveredFromTruncatedJSON
        )
        lastImportSummary = summary
        recordImportActionTrace(summary: summary, sources: collection.sources)
        return summary
    }

    public func importBookSources(document: BookSourceJSONDocument) {
        do {
            _ = try importBookSources(data: document.data)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func exportBookSources() throws -> Data {
        let collection = BookSourceCollection(sources: try repository.bookSources(), root: .array)
        return try collection.exportedData()
    }

    public func exportBookSources(sourceIDs: Set<String>) throws -> Data {
        let requestedIDs = Set(orderedUniqueIDs(Array(sourceIDs)))
        let records = try repository.bookSourceRecords().filter { record in
            requestedIDs.contains(record.storageID)
                || requestedIDs.contains(record.source.sourceURL ?? "")
        }
        let collection = BookSourceCollection(sources: records.map(\.source), root: .array)
        return try collection.exportedData()
    }

    public func exportBookSourcesDocument() throws -> BookSourceJSONDocument {
        BookSourceJSONDocument(data: try exportBookSources())
    }

    public func exportBookSourcesDocument(sourceIDs: Set<String>) throws -> BookSourceJSONDocument {
        BookSourceJSONDocument(data: try exportBookSources(sourceIDs: sourceIDs))
    }

    public func draft(for sourceID: String? = nil) throws -> BookSourceEditorDraft {
        guard let sourceID else {
            return BookSourceEditorDraft()
        }
        guard let source = try repository.bookSource(id: sourceID) else {
            throw BookSourceManagementError.sourceNotFound(sourceID)
        }
        return BookSourceEditorDraft(source: source, storageID: sourceID)
    }

    @discardableResult
    public func saveDraft(_ draft: BookSourceEditorDraft) throws -> String {
        let source = draft.makeSource()
        let id = try repository.saveBookSource(source, storageID: draft.id)
        try load()
        let record = CompatibilityRepository.StoredBookSource(storageID: id, source: source)
        recordSourceActionTrace(
            action: "保存书源",
            records: [record],
            title: "≡ 保存书源：\(sourceDisplayName(for: record))"
        )
        return id
    }

    public func saveDraftReportingErrors(_ draft: BookSourceEditorDraft) {
        do {
            _ = try saveDraft(draft)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func previewImportConflicts(data: Data) throws -> [BookSourceImportConflict] {
        let collection = try BookSourceCollection(data: data)
        return try collection.sources.map { source in
            let id = storageID(for: source)
            let existing = try repository.bookSource(id: id)
            return BookSourceImportConflict(
                id: id,
                incomingName: source.name ?? "Unnamed Source",
                existingName: existing?.name,
                resolution: existing == nil ? .create : .overwrite
            )
        }
    }

    public func setEnabled(sourceID: String, enabled: Bool) throws {
        guard var source = try repository.bookSource(id: sourceID) else {
            return
        }
        source.raw["enabled"] = .bool(enabled)
        _ = try repository.saveBookSource(source, storageID: sourceID)
        try load()
        let record = CompatibilityRepository.StoredBookSource(storageID: sourceID, source: source)
        recordSourceActionTrace(
            action: enabled ? "启用书源" : "禁用书源",
            records: [record],
            title: enabled ? "≡ 启用书源：\(source.name ?? sourceID)" : "≡ 禁用书源：\(source.name ?? sourceID)"
        )
    }

    public func setEnabledReportingErrors(sourceID: String, enabled: Bool) {
        do {
            try setEnabled(sourceID: sourceID, enabled: enabled)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func setSourcesEnabled(sourceIDs: Set<String>, enabled: Bool) throws {
        let orderedIDs = orderedSourceIDs(sourceIDs)
        let records = try sourceRecords(matching: orderedIDs)
        for id in orderedIDs {
            try repository.setBookSourceEnabled(id: id, enabled: enabled)
        }
        try load()
        recordSourceActionTrace(
            action: enabled ? "批量启用书源" : "批量禁用书源",
            records: records,
            title: enabled ? "≡ 启用书源：\(records.count)个" : "≡ 禁用书源：\(records.count)个"
        )
    }

    public func setSourcesEnabledReportingErrors(sourceIDs: Set<String>, enabled: Bool) {
        do {
            try setSourcesEnabled(sourceIDs: sourceIDs, enabled: enabled)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func setExploreEnabled(sourceID: String, enabled: Bool) throws {
        let record = try bookSourceRecord(matching: sourceID)
        try repository.setBookSourceExploreEnabled(id: sourceID, enabled: enabled)
        try load()
        if let record {
            recordSourceActionTrace(
                action: enabled ? "启用发现" : "禁用发现",
                records: [record],
                title: enabled ? "≡ 启用发现：\(sourceDisplayName(for: record))" : "≡ 禁用发现：\(sourceDisplayName(for: record))"
            )
        }
    }

    public func setExploreEnabledReportingErrors(sourceID: String, enabled: Bool) {
        do {
            try setExploreEnabled(sourceID: sourceID, enabled: enabled)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func setSourcesExploreEnabled(sourceIDs: Set<String>, enabled: Bool) throws {
        let orderedIDs = orderedSourceIDs(sourceIDs)
        let records = try sourceRecords(matching: orderedIDs)
        for id in orderedIDs {
            try repository.setBookSourceExploreEnabled(id: id, enabled: enabled)
        }
        try load()
        recordSourceActionTrace(
            action: enabled ? "批量启用发现" : "批量禁用发现",
            records: records,
            title: enabled ? "≡ 启用发现：\(records.count)个" : "≡ 禁用发现：\(records.count)个"
        )
    }

    public func setSourcesExploreEnabledReportingErrors(sourceIDs: Set<String>, enabled: Bool) {
        do {
            try setSourcesExploreEnabled(sourceIDs: sourceIDs, enabled: enabled)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func addSourcesToGroups(sourceIDs: Set<String>, groups: String) throws {
        let incomingGroups = Self.splitGroups(groups)
        guard !incomingGroups.isEmpty else {
            return
        }
        let orderedIDs = orderedSourceIDs(sourceIDs)
        let records = try sourceRecords(matching: orderedIDs)
        for id in orderedIDs {
            guard var target = try bookSourceRecord(matching: id) else {
                throw BookSourceManagementError.sourceNotFound(id)
            }
            let currentGroups = Self.splitGroups(target.source.group ?? "")
            target.source.raw["bookSourceGroup"] = .string(Self.joinedGroups(currentGroups + incomingGroups))
            _ = try repository.saveBookSource(target.source, storageID: target.storageID)
        }
        try load()
        recordGroupActionTrace(
            action: "加入书源分组",
            records: records,
            groups: incomingGroups,
            title: "≡ 加入分组：\(records.count)个"
        )
    }

    public func removeSourcesFromGroups(sourceIDs: Set<String>, groups: String) throws {
        let removedGroups = Set(Self.splitGroups(groups))
        guard !removedGroups.isEmpty else {
            return
        }
        let orderedIDs = orderedSourceIDs(sourceIDs)
        let records = try sourceRecords(matching: orderedIDs)
        for id in orderedIDs {
            guard var target = try bookSourceRecord(matching: id) else {
                throw BookSourceManagementError.sourceNotFound(id)
            }
            let updatedGroups = Self.splitGroups(target.source.group ?? "").filter { !removedGroups.contains($0) }
            target.source.raw["bookSourceGroup"] = .string(Self.joinedGroups(updatedGroups))
            _ = try repository.saveBookSource(target.source, storageID: target.storageID)
        }
        try load()
        recordGroupActionTrace(
            action: "移出书源分组",
            records: records,
            groups: Array(removedGroups).sorted(),
            title: "≡ 移出分组：\(records.count)个"
        )
    }

    public func createGroupFromUngrouped(_ groups: String) throws {
        let newGroups = Self.splitGroups(groups)
        guard !newGroups.isEmpty else {
            return
        }
        let records = try repository.bookSourceRecords().filter { record in
            Self.splitGroups(record.source.group ?? "").isEmpty
        }
        for var record in records {
            record.source.raw["bookSourceGroup"] = .string(Self.joinedGroups(newGroups))
            _ = try repository.saveBookSource(record.source, storageID: record.storageID)
        }
        try load()
        recordGroupActionTrace(
            action: "新增书源分组",
            records: records,
            groups: newGroups,
            title: "≡ 新增分组：\(Self.joinedGroups(newGroups))"
        )
    }

    public func renameGroup(_ oldGroup: String, to newGroups: String?) throws {
        let oldGroup = oldGroup.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !oldGroup.isEmpty else {
            return
        }
        let replacementGroups = Self.splitGroups(newGroups ?? "")
        let records = try repository.bookSourceRecords().filter { record in
            Self.splitGroups(record.source.group ?? "").contains(oldGroup)
        }
        for var record in records {
            let remainingGroups = Self.splitGroups(record.source.group ?? "").filter { $0 != oldGroup }
            record.source.raw["bookSourceGroup"] = .string(Self.joinedGroups(remainingGroups + replacementGroups))
            _ = try repository.saveBookSource(record.source, storageID: record.storageID)
        }
        try load()
        recordGroupActionTrace(
            action: replacementGroups.isEmpty ? "删除书源分组" : "重命名书源分组",
            records: records,
            groups: replacementGroups.isEmpty ? [oldGroup] : [oldGroup] + replacementGroups,
            title: replacementGroups.isEmpty
                ? "≡ 删除分组：\(oldGroup)"
                : "≡ 重命名分组：\(oldGroup)→\(Self.joinedGroups(replacementGroups))"
        )
    }

    public func deleteGroup(_ group: String) throws {
        try renameGroup(group, to: nil)
    }

    public func addSourcesToGroupsReportingErrors(sourceIDs: Set<String>, groups: String) {
        do {
            try addSourcesToGroups(sourceIDs: sourceIDs, groups: groups)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func removeSourcesFromGroupsReportingErrors(sourceIDs: Set<String>, groups: String) {
        do {
            try removeSourcesFromGroups(sourceIDs: sourceIDs, groups: groups)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func createGroupFromUngroupedReportingErrors(_ groups: String) {
        do {
            try createGroupFromUngrouped(groups)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func renameGroupReportingErrors(_ oldGroup: String, to newGroups: String?) {
        do {
            try renameGroup(oldGroup, to: newGroups)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func deleteGroupReportingErrors(_ group: String) {
        do {
            try deleteGroup(group)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func searchRequest(sourceID: String) throws -> BookSourceSearchRequest {
        guard let sourceRecord = try bookSourceRecord(matching: sourceID) else {
            throw BookSourceManagementError.sourceNotFound(sourceID)
        }
        return BookSourceSearchRequest(
            sourceID: sourceRecord.source.sourceURL?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .nilIfEmpty ?? sourceRecord.storageID,
            sourceName: sourceRecord.source.name ?? sourceRecord.storageID
        )
    }

    public func sourceVariable(sourceID: String) throws -> String {
        try repository.bookSourceVariable(sourceID: sourceID) ?? ""
    }

    public func saveSourceVariable(sourceID: String, variable: String?) throws {
        try repository.saveBookSourceVariable(sourceID: sourceID, variable: variable)
    }

    public func webLoginRequest(sourceID: String) throws -> WebLoginRequest? {
        guard let sourceRecord = try bookSourceRecord(matching: sourceID),
              let loginURL = Self.resolvedLoginURL(for: sourceRecord) else {
            return nil
        }
        return WebLoginRequest(
            sourceID: sourceRecord.source.sourceURL?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .nilIfEmpty ?? sourceRecord.storageID,
            loginURL: loginURL
        )
    }

    public func cookieStore() throws -> SourceCookieStore {
        try repository.cookieStore()
    }

    public func saveCookieStore(_ cookieStore: SourceCookieStore) throws {
        try repository.saveCookieStore(cookieStore)
    }

    public func clearCookies(sourceID: String) throws {
        guard let sourceRecord = try bookSourceRecord(matching: sourceID) else {
            throw BookSourceManagementError.sourceNotFound(sourceID)
        }
        try repository.removeCookies(sourceIDs: Self.cookieSourceIDs(for: sourceRecord))
        try load()
        recordSourceActionTrace(
            action: "清理书源 Cookie",
            records: [sourceRecord],
            title: "≡ 清 Cookie：\(sourceDisplayName(for: sourceRecord))"
        )
    }

    public func clearCookiesReportingErrors(sourceID: String) {
        do {
            try clearCookies(sourceID: sourceID)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func recordManualTrace(_ trace: SourceTrace) {
        lastManualTrace = trace
        publishDebugTrace(trace, title: "≡ 书源登录")
        errorMessage = nil
    }

    @discardableResult
    public func debugSource(
        sourceID: String,
        keyword: String = "test"
    ) throws -> BookSourceDebugResult {
        guard let source = try repository.bookSource(id: sourceID) else {
            throw BookSourceManagementError.sourceNotFound(sourceID)
        }
        let runtimeSourceID = source.sourceURL ?? sourceID
        var sourceTrace = SourceTrace()
        sourceTrace.recordDebug(sourceID: runtimeSourceID, message: "开始校验", elapsedMilliseconds: 0)
        sourceTrace.recordDebug(sourceID: runtimeSourceID, message: "⇒开始搜索关键字:\(keyword)", elapsedMilliseconds: 0)
        let sourceVariable = try repository.bookSourceVariable(sourceID: sourceID)
            ?? source.sourceURL.flatMap { try? repository.bookSourceVariable(sourceID: $0) }
        var trace = [
            "source=\(source.name ?? sourceID)",
            "group=\(source.group ?? "")",
            "enabled=\(source.isEnabled)",
            "ruleSearch=\(source.raw["ruleSearch"] != nil)",
            "sourceVariableBytes=\(sourceVariable?.utf8.count ?? 0)"
        ]
        let request: SourceRequest?
        do {
            request = try SourceRequestBuilder().searchRequest(source: source, keyword: keyword)
            if let request {
                sourceTrace.recordRequest(request, sourceID: runtimeSourceID)
                sourceTrace.recordDebug(sourceID: runtimeSourceID, message: "校验成功", state: 1000, elapsedMilliseconds: 1)
                trace.append("method=\(request.method)")
                trace.append("urlLength=\(request.url.count)")
                trace.append("headerCount=\(request.headers.count)")
                trace.append("bodyBytes=\(request.body?.utf8.count ?? 0)")
            }
        } catch SourceRequestError.missingURL(let key) {
            request = nil
            sourceTrace.recordDebug(sourceID: runtimeSourceID, message: "搜索URL为空", state: -1, elapsedMilliseconds: 1)
            trace.append("missingURL=\(key)")
        }
        let statusSummary = SourceTraceFormatter().statusSummary(from: sourceTrace, sourceID: runtimeSourceID)
        let checkIssue = request == nil
            ? BookSourceCheckIssue(group: "搜索链接规则为空", message: "搜索URL为空", isFailure: false)
            : nil
        let checkIssues = checkIssue.map { [$0] } ?? []
        let checkResult = BookSourceCheckResult(
            sourceID: runtimeSourceID,
            status: checkIssues.contains(where: \.isFailure) ? .failed : .success,
            issues: checkIssues,
            responseTimeMilliseconds: 1,
            trace: sourceTrace,
            statusSummary: statusSummary
        )
        if let statusSummary {
            trace.append("status=\(statusSummary.displayText)")
        }
        let result = BookSourceDebugResult(
            sourceID: sourceID,
            request: request,
            trace: trace,
            sourceTrace: sourceTrace,
            statusSummary: statusSummary,
            checkResult: checkResult
        )
        lastDebugResult = result
        publishDebugTrace(sourceTrace, title: debugTraceTitle(action: "校验书源", sourceID: sourceID))
        return result
    }

    public func debugSourceReportingErrors(sourceID: String, keyword: String = "test") {
        do {
            _ = try debugSource(sourceID: sourceID, keyword: keyword)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    public func runSourceDebug<Transport: SourceTransport>(
        sourceID: String,
        key: String = "test",
        transport: Transport
    ) throws -> BookSourceDebugResult {
        let result = try Self.performSourceDebug(
            repository: repository,
            sourceID: sourceID,
            key: key,
            transport: transport
        )
        lastDebugResult = result
        publishDebugTrace(result.sourceTrace, title: debugTraceTitle(action: "调试书源", sourceID: sourceID))
        return result
    }

    public func runSourceDebugReportingErrors(sourceID: String, key: String = "test") {
        guard !isCheckingSources else {
            return
        }
        checkingSourceID = sourceID
        checkingSourceIDs = [sourceID]
        let repository = repository
        Task {
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try Self.performSourceDebug(
                        repository: repository,
                        sourceID: sourceID,
                        key: key,
                        transport: URLSessionSourceTransport(
                            configuration: URLSessionSourceTransportConfiguration(
                                timeoutIntervalForRequest: 8,
                                timeoutIntervalForResource: 12
                            )
                        )
                    )
                }.value
                lastDebugResult = result
                publishDebugTrace(result.sourceTrace, title: debugTraceTitle(action: "调试书源", sourceID: sourceID))
                errorMessage = nil
            } catch {
                errorMessage = error.localizedDescription
            }
            checkingSourceID = nil
            checkingSourceIDs = []
        }
    }

    @discardableResult
    public func checkSource<Transport: SourceTransport>(
        sourceID: String,
        transport: Transport,
        options: BookSourceCheckOptions? = nil,
        domainProbe: any BookSourceDomainProbing = SocketBookSourceDomainProbe()
    ) throws -> BookSourceDebugResult {
        let result = try Self.performSourceCheck(
            repository: repository,
            sourceID: sourceID,
            transport: transport,
            options: normalizedBookSourceCheckOptions(options ?? checkOptions),
            domainProbe: domainProbe
        )
        try load()
        lastDebugResult = result
        publishDebugTrace(result.sourceTrace, title: debugTraceTitle(action: "校验书源", sourceID: sourceID))
        return result
    }

    public func checkSourceReportingErrors(
        sourceID: String,
        keyword: String? = nil
    ) {
        guard !isCheckingSources else {
            return
        }
        checkingSourceID = sourceID
        checkingSourceIDs = [sourceID]
        let repository = repository
        let options = effectiveCheckOptions(keyword: keyword)
        Task {
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try Self.performSourceCheck(
                        repository: repository,
                        sourceID: sourceID,
                        transport: URLSessionSourceTransport(
                            configuration: URLSessionSourceTransportConfiguration(
                                timeoutIntervalForRequest: 8,
                                timeoutIntervalForResource: 12
                            )
                        ),
                        options: options
                    )
                }.value
                try load()
                lastDebugResult = result
                lastCheckSummary = Self.batchCheckSummary(from: [result], requestedCount: 1)
                publishDebugTrace(result.sourceTrace, title: debugTraceTitle(action: "校验书源", sourceID: sourceID))
                errorMessage = nil
            } catch {
                errorMessage = error.localizedDescription
            }
            checkingSourceID = nil
            checkingSourceIDs = []
        }
    }

    @discardableResult
    public func checkSources<Transport: SourceTransport>(
        sourceIDs: [String],
        transport: Transport,
        options: BookSourceCheckOptions? = nil
    ) throws -> BookSourceBatchCheckSummary {
        let orderedIDs = orderedUniqueIDs(sourceIDs)
        let effectiveOptions = normalizedBookSourceCheckOptions(options ?? checkOptions)
        let results = try orderedIDs.map { sourceID in
            try Self.performSourceCheck(
                repository: repository,
                sourceID: sourceID,
                transport: transport,
                options: effectiveOptions
            )
        }
        try load()
        let summary = Self.batchCheckSummary(from: results, requestedCount: orderedIDs.count)
        lastDebugResult = results.last
        lastCheckSummary = summary
        publishDebugTrace(
            combinedDebugTrace(from: results),
            title: "≡ 批量校验书源：\(orderedIDs.count)个"
        )
        return summary
    }

    public func checkSourcesReportingErrors(
        sourceIDs: Set<String>,
        keyword: String? = nil
    ) {
        let orderedIDs = orderedUniqueIDs(sources.map(\.id).filter { sourceIDs.contains($0) })
        guard !orderedIDs.isEmpty, !isCheckingSources else {
            return
        }

        checkingSourceIDs = Set(orderedIDs)
        checkingSourceID = orderedIDs.first
        let repository = repository
        let options = effectiveCheckOptions(keyword: keyword)
        Task {
            var results = [BookSourceDebugResult]()
            do {
                for sourceID in orderedIDs {
                    checkingSourceID = sourceID
                    let result = try await Task.detached(priority: .userInitiated) {
                        try Self.performSourceCheck(
                            repository: repository,
                            sourceID: sourceID,
                            transport: URLSessionSourceTransport(
                                configuration: URLSessionSourceTransportConfiguration(
                                    timeoutIntervalForRequest: 8,
                                    timeoutIntervalForResource: 12
                                )
                            ),
                            options: options
                        )
                    }.value
                    results.append(result)
                    checkingSourceIDs.remove(sourceID)
                    try load()
                }
                lastDebugResult = results.last
                lastCheckSummary = Self.batchCheckSummary(from: results, requestedCount: orderedIDs.count)
                publishDebugTrace(
                    combinedDebugTrace(from: results),
                    title: "≡ 批量校验书源：\(orderedIDs.count)个"
                )
                errorMessage = nil
            } catch {
                lastCheckSummary = Self.batchCheckSummary(from: results, requestedCount: orderedIDs.count)
                errorMessage = error.localizedDescription
            }
            checkingSourceID = nil
            checkingSourceIDs = []
        }
    }

    public func deleteSources(ids: Set<String>) throws {
        let orderedIDs = orderedSourceIDs(ids)
        let records = try sourceRecords(matching: orderedIDs)
        for id in orderedIDs {
            try repository.deleteBookSource(id: id)
        }
        try load()
        recordSourceActionTrace(
            action: "删除书源",
            records: records,
            title: "≡ 删除书源：\(records.count)个"
        )
    }

    public func deleteSourcesReportingErrors(ids: Set<String>) {
        do {
            try deleteSources(ids: ids)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    public func moveSource(id: String, placement: BookSourceOrderPlacement) throws -> Int {
        let record = try bookSourceRecord(matching: id)
        let newOrder = try repository.moveBookSource(id: id, placement: placement)
        try load()
        if let record {
            let action = placement == .top ? "置顶书源" : "置底书源"
            recordMoveActionTrace(
                action: action,
                record: record,
                newOrder: newOrder,
                title: placement == .top
                    ? "≡ 置顶书源：\(sourceDisplayName(for: record))"
                    : "≡ 置底书源：\(sourceDisplayName(for: record))"
            )
        }
        return newOrder
    }

    @discardableResult
    public func moveSources(sourceIDs: Set<String>, placement: BookSourceOrderPlacement) throws -> [String: Int] {
        let orderedIDs = orderedSourceIDs(sourceIDs)
        guard !orderedIDs.isEmpty else {
            return [:]
        }
        let records = try sourceRecords(matching: orderedIDs)
        let newOrders = try repository.moveBookSources(ids: orderedIDs, placement: placement)
        try load()
        let action = placement == .top ? "批量置顶书源" : "批量置底书源"
        recordBatchMoveActionTrace(
            action: action,
            records: records,
            newOrders: newOrders,
            title: placement == .top
                ? "≡ 置顶书源：\(records.count)个"
                : "≡ 置底书源：\(records.count)个"
        )
        return newOrders
    }

    public func moveSourceReportingErrors(id: String, placement: BookSourceOrderPlacement) {
        do {
            _ = try moveSource(id: id, placement: placement)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func moveSourcesReportingErrors(sourceIDs: Set<String>, placement: BookSourceOrderPlacement) {
        do {
            _ = try moveSources(sourceIDs: sourceIDs, placement: placement)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func bookSourceRecord(matching id: String) throws -> CompatibilityRepository.StoredBookSource? {
        let trimmedID = id.trimmingCharacters(in: .whitespacesAndNewlines)
        return try repository.bookSourceRecords().first { record in
            record.storageID == id
                || record.storageID == trimmedID
                || record.source.sourceURL?.trimmingCharacters(in: .whitespacesAndNewlines) == trimmedID
        }
    }

    private func sourceRecords(matching ids: [String]) throws -> [CompatibilityRepository.StoredBookSource] {
        var seen = Set<String>()
        var result = [CompatibilityRepository.StoredBookSource]()
        for id in ids {
            guard let record = try bookSourceRecord(matching: id),
                  seen.insert(record.storageID).inserted else {
                continue
            }
            result.append(record)
        }
        return result
    }

    private func orderedSourceIDs(_ ids: Set<String>) -> [String] {
        let requested = Set(ids)
        var ordered = sources.map(\.id).filter { requested.contains($0) }
        let existing = Set(ordered)
        ordered.append(contentsOf: orderedUniqueIDs(Array(ids)).filter { !existing.contains($0) })
        return ordered
    }

    private func recordImportActionTrace(summary: BookSourceImportSummary, sources: [BookSourceEnvelope]) {
        var trace = SourceTrace()
        let sourceID = "book-source-import"
        trace.recordDebug(sourceID: sourceID, message: "⇒开始导入书源:\(summary.importedCount)")
        if summary.recoveredFromTruncatedJSON {
            trace.recordDebug(sourceID: sourceID, message: "◇文件尾部不完整，已跳过损坏尾部", state: -1)
        }
        let previewNames = sources.prefix(5).map { $0.name ?? $0.sourceURL ?? "Unnamed Source" }
        if !previewNames.isEmpty {
            trace.recordDebug(sourceID: sourceID, message: "◇导入书源样例:\(previewNames.joined(separator: ","))")
        }
        if sources.count > previewNames.count {
            trace.recordDebug(sourceID: sourceID, message: "◇其余书源:\(sources.count - previewNames.count)个")
        }
        trace.recordDebug(sourceID: sourceID, message: "└导入书源完成:\(summary.importedCount)", state: 1000)
        publishActionTrace(trace, title: "≡ 导入书源：\(summary.importedCount)个")
    }

    private func recordSourceActionTrace(
        action: String,
        records: [CompatibilityRepository.StoredBookSource],
        title: String
    ) {
        var trace = SourceTrace()
        let summaryID = "book-source-management"
        trace.recordDebug(sourceID: summaryID, message: "⇒\(action):\(records.count)")
        if records.isEmpty {
            trace.recordDebug(sourceID: summaryID, message: "◇未找到匹配书源", state: -1)
        }
        for record in records {
            trace.recordDebug(
                sourceID: sourceTraceID(for: record),
                message: "◇\(action):\(sourceDisplayName(for: record))"
            )
        }
        trace.recordDebug(sourceID: summaryID, message: "└\(action)完成:\(records.count)", state: 1000)
        publishActionTrace(trace, title: title)
    }

    private func recordGroupActionTrace(
        action: String,
        records: [CompatibilityRepository.StoredBookSource],
        groups: [String],
        title: String
    ) {
        var trace = SourceTrace()
        let summaryID = "book-source-management"
        trace.recordDebug(sourceID: summaryID, message: "⇒\(action):\(groups.joined(separator: ","))")
        for record in records {
            trace.recordDebug(
                sourceID: sourceTraceID(for: record),
                message: "◇\(action):\(sourceDisplayName(for: record))"
            )
        }
        trace.recordDebug(sourceID: summaryID, message: "└\(action)完成:\(records.count)", state: 1000)
        publishActionTrace(trace, title: title)
    }

    private func recordMoveActionTrace(
        action: String,
        record: CompatibilityRepository.StoredBookSource,
        newOrder: Int,
        title: String
    ) {
        var trace = SourceTrace()
        let sourceID = sourceTraceID(for: record)
        trace.recordDebug(sourceID: sourceID, message: "⇒\(action):\(sourceDisplayName(for: record))")
        trace.recordDebug(sourceID: sourceID, message: "◇customOrder:\(newOrder)")
        trace.recordDebug(sourceID: sourceID, message: "└\(action)完成:\(sourceDisplayName(for: record))", state: 1000)
        publishActionTrace(trace, title: title)
    }

    private func recordBatchMoveActionTrace(
        action: String,
        records: [CompatibilityRepository.StoredBookSource],
        newOrders: [String: Int],
        title: String
    ) {
        var trace = SourceTrace()
        let summaryID = "book-source-management"
        trace.recordDebug(sourceID: summaryID, message: "⇒\(action):\(records.count)")
        if records.isEmpty {
            trace.recordDebug(sourceID: summaryID, message: "◇未找到匹配书源", state: -1)
        }
        for record in records {
            let order = newOrders[record.storageID] ?? record.source.customOrder ?? 0
            trace.recordDebug(
                sourceID: sourceTraceID(for: record),
                message: "◇\(sourceDisplayName(for: record)):customOrder:\(order)"
            )
        }
        trace.recordDebug(sourceID: summaryID, message: "└\(action)完成:\(records.count)", state: 1000)
        publishActionTrace(trace, title: title)
    }

    private func publishActionTrace(_ trace: SourceTrace, title: String) {
        guard !trace.events.isEmpty else {
            return
        }
        lastActionTrace = trace
        lastActionTraceTitle = title
    }

    private func publishDebugTrace(_ trace: SourceTrace, title: String) {
        guard !trace.events.isEmpty else {
            return
        }
        lastDebugTrace = trace
        lastDebugTraceTitle = title
        lastDebugTraceRunID += 1
    }

    private func combinedDebugTrace(from results: [BookSourceDebugResult]) -> SourceTrace {
        SourceTrace(events: results.flatMap(\.sourceTrace.events))
    }

    private func debugTraceTitle(action: String, sourceID: String) -> String {
        let displayName = (try? bookSourceRecord(matching: sourceID)).map { sourceDisplayName(for: $0) } ?? sourceID
        return "≡ \(action)：\(displayName)"
    }

    private func sourceTraceID(for record: CompatibilityRepository.StoredBookSource) -> String {
        record.source.sourceURL?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? record.storageID
    }

    private func sourceDisplayName(for record: CompatibilityRepository.StoredBookSource) -> String {
        record.source.name?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? record.storageID
    }

    private static func resolvedLoginURL(for sourceRecord: CompatibilityRepository.StoredBookSource) -> URL? {
        guard let loginURL = sourceRecord.source.loginURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              !loginURL.isEmpty else {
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

    private static func cookieSourceIDs(for sourceRecord: CompatibilityRepository.StoredBookSource) -> [String] {
        var seen = Set<String>()
        var ids = [String]()
        for id in [sourceRecord.source.sourceURL, sourceRecord.storageID] {
            guard let trimmed = id?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !trimmed.isEmpty,
                  !seen.contains(trimmed) else {
                continue
            }
            seen.insert(trimmed)
            ids.append(trimmed)
        }
        return ids
    }

    private func storageID(for source: BookSourceEnvelope) -> String {
        source.sourceURL ?? source.name ?? "book-source"
    }

    private func orderedUniqueIDs(_ ids: [String]) -> [String] {
        var seen = Set<String>()
        var result = [String]()
        for id in ids where !seen.contains(id) {
            seen.insert(id)
            result.append(id)
        }
        return result
    }

    nonisolated private static func splitGroups(_ groups: String) -> [String] {
        groups
            .split { character in
                character == "," || character == ";" || character == "，" || character == "；"
            }
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    nonisolated private static func uniqueGroups(_ groups: [String]) -> [String] {
        var seen = Set<String>()
        var result = [String]()
        for group in groups where !seen.contains(group) {
            seen.insert(group)
            result.append(group)
        }
        return result
    }

    nonisolated private static func isNoGroup(_ group: String?) -> Bool {
        let groups = splitGroups(group ?? "")
        return groups.isEmpty || groups.contains("未分组")
    }

    nonisolated private static func joinedGroups(_ groups: [String]) -> String {
        uniqueGroups(groups).joined(separator: ",")
    }

    private func effectiveCheckOptions(keyword: String?) -> BookSourceCheckOptions {
        var updated = checkOptions
        if let keyword = keyword?.trimmingCharacters(in: .whitespacesAndNewlines), !keyword.isEmpty {
            updated.keyword = keyword
        }
        return normalizedBookSourceCheckOptions(updated)
    }

    nonisolated private static func performSourceCheck<Transport: SourceTransport>(
        repository: CompatibilityRepository,
        sourceID: String,
        transport: Transport,
        options: BookSourceCheckOptions,
        domainProbe: any BookSourceDomainProbing = SocketBookSourceDomainProbe()
    ) throws -> BookSourceDebugResult {
        guard let source = try repository.bookSource(id: sourceID) else {
            throw BookSourceManagementError.sourceNotFound(sourceID)
        }
        var runner = BookSourceCheckRunner(
            pipeline: SourcePipeline(transport: transport),
            options: options,
            domainProbe: domainProbe
        )
        let checkResult = runner.check(source: source)
        _ = try repository.applyBookSourceCheckResult(
            checkResult,
            storageID: sourceID,
            writesSourceComment: options.writesSourceComment
        )
        return BookSourceDebugResult(
            sourceID: sourceID,
            request: nil,
            trace: sourceCheckTraceLines(source: source, result: checkResult),
            sourceTrace: checkResult.trace,
            statusSummary: checkResult.statusSummary,
            checkResult: checkResult
        )
    }

    nonisolated private static func performSourceDebug<Transport: SourceTransport>(
        repository: CompatibilityRepository,
        sourceID: String,
        key: String,
        transport: Transport
    ) throws -> BookSourceDebugResult {
        guard let source = try repository.bookSource(id: sourceID) else {
            throw BookSourceManagementError.sourceNotFound(sourceID)
        }
        let runtimeSourceID = source.sourceURL ?? sourceID
        let storedVariables = try sourceRuleVariables(repository: repository, sourceID: sourceID, source: source)
        var pipeline = SourcePipeline(transport: transport)
        let mode = runSourceDebugPipeline(
            pipeline: &pipeline,
            source: source,
            key: key,
            storedVariables: storedVariables
        )
        let statusSummary = SourceTraceFormatter().statusSummary(from: pipeline.trace, sourceID: runtimeSourceID)
        var trace = [
            "source=\(source.name ?? sourceID)",
            "group=\(source.group ?? "")",
            "enabled=\(source.isEnabled)",
            "debugKey=\(key)",
            "debugMode=\(mode)"
        ]
        if let statusSummary {
            trace.append("status=\(statusSummary.displayText)")
        }
        let rows = SourceTraceFormatter().rows(from: pipeline.trace)
        trace.append("requestCount=\(rows.filter { $0.phase == .request }.count)")
        return BookSourceDebugResult(
            sourceID: sourceID,
            request: nil,
            trace: trace,
            sourceTrace: pipeline.trace,
            statusSummary: statusSummary
        )
    }

    nonisolated private static func runSourceDebugPipeline<Transport: SourceTransport>(
        pipeline: inout SourcePipeline<Transport>,
        source: BookSourceEnvelope,
        key: String,
        storedVariables: [String: String]
    ) -> String {
        let sourceID = source.sourceURL ?? source.name ?? "book-source"
        let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if isAbsoluteURL(trimmedKey) {
                try runDetailDebug(
                    pipeline: &pipeline,
                    source: source,
                    bookURL: trimmedKey,
                    storedVariables: storedVariables
                )
                return "detail"
            }
            if trimmedKey.contains("::") {
                let exploreURL = String(trimmedKey.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false).last ?? "")
                pipeline.trace.recordDebug(sourceID: sourceID, message: "⇒开始访问发现页:\(exploreURL)")
                let page = try pipeline.explorePage(source: source, explore: exploreURL, storedVariables: storedVariables)
                guard let firstURL = page.items.first?.url?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !firstURL.isEmpty else {
                    return "explore"
                }
                try runDetailDebug(
                    pipeline: &pipeline,
                    source: source,
                    bookURL: firstURL,
                    storedVariables: storedVariables
                )
                return "explore"
            }
            if trimmedKey.hasPrefix("++") {
                let tocURL = String(trimmedKey.dropFirst(2)).trimmingCharacters(in: .whitespacesAndNewlines)
                pipeline.trace.recordDebug(sourceID: sourceID, message: "⇒开始访问目录页:\(tocURL)")
                let chapters = try pipeline.chapterPages(
                    source: source,
                    bookURL: tocURL,
                    tocURL: tocURL,
                    maxPages: 5,
                    storedVariables: storedVariables
                )
                try runFirstContentDebug(
                    pipeline: &pipeline,
                    source: source,
                    chapters: chapters,
                    storedVariables: storedVariables
                )
                return "toc"
            }
            if trimmedKey.hasPrefix("--") {
                let chapterURL = String(trimmedKey.dropFirst(2)).trimmingCharacters(in: .whitespacesAndNewlines)
                pipeline.trace.recordDebug(sourceID: sourceID, message: "⇒开始访问正文页:\(chapterURL)")
                _ = try pipeline.content(
                    source: source,
                    chapterURL: chapterURL,
                    storedVariables: storedVariables,
                    chapterTitle: "调试"
                )
                return "content"
            }
            let results = try pipeline.search(source: source, keyword: trimmedKey, storedVariables: storedVariables)
            guard let firstResult = results.first,
                  let firstURL = firstResult.bookURL?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !firstURL.isEmpty else {
                pipeline.trace.recordDebug(sourceID: sourceID, message: "︽未获取到书籍", state: -1)
                return "search"
            }
            if let tocURL = SourceURLResolver.resolve(firstResult.tocURL, bases: [firstURL, source.sourceURL])?.trimmingCharacters(in: .whitespacesAndNewlines),
               !tocURL.isEmpty {
                pipeline.trace.recordDebug(sourceID: sourceID, message: "≡已获取目录链接,跳过详情页")
                let chapters = try pipeline.chapterPages(
                    source: source,
                    bookURL: firstURL,
                    tocURL: tocURL,
                    maxPages: 5,
                    storedVariables: storedVariables
                )
                try runFirstContentDebug(
                    pipeline: &pipeline,
                    source: source,
                    chapters: chapters,
                    storedVariables: storedVariables
                )
                return "search"
            }
            try runDetailDebug(
                pipeline: &pipeline,
                source: source,
                bookURL: firstURL,
                storedVariables: storedVariables
            )
            return "search"
        } catch {
            pipeline.trace.recordDebug(
                sourceID: sourceID,
                message: "└调试失败:\(sourceDebugFailureMessage(error))",
                state: -1
            )
            return "failed"
        }
    }

    nonisolated private static func runDetailDebug<Transport: SourceTransport>(
        pipeline: inout SourcePipeline<Transport>,
        source: BookSourceEnvelope,
        bookURL: String,
        storedVariables: [String: String]
    ) throws {
        let info = try pipeline.bookInfo(source: source, bookURL: bookURL, storedVariables: storedVariables)
        let tocURL = SourceURLResolver.resolve(info.tocURL, bases: [bookURL, source.sourceURL])
        let chapters = try pipeline.chapterPages(
            source: source,
            bookURL: bookURL,
            tocURL: tocURL,
            maxPages: 5,
            storedVariables: storedVariables
        )
        try runFirstContentDebug(
            pipeline: &pipeline,
            source: source,
            chapters: chapters,
            storedVariables: storedVariables
        )
    }

    nonisolated private static func runFirstContentDebug<Transport: SourceTransport>(
        pipeline: inout SourcePipeline<Transport>,
        source: BookSourceEnvelope,
        chapters: [SourceChapter],
        storedVariables: [String: String]
    ) throws {
        let readableChapters = chapters.filter(isReadableDebugChapter)
        guard let chapter = readableChapters.first,
              let chapterURL = chapter.url?.trimmingCharacters(in: .whitespacesAndNewlines),
              !chapterURL.isEmpty else {
            return
        }
        let nextChapterURL = readableChapters
            .dropFirst()
            .first?
            .url?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackNextChapterURL = nextChapterURL?.isEmpty == false ? nextChapterURL : chapterURL
        _ = try pipeline.content(
            source: source,
            chapterURL: chapterURL,
            storedVariables: storedVariables,
            chapter: chapter,
            nextChapterURL: fallbackNextChapterURL
        )
    }

    nonisolated private static func isReadableDebugChapter(_ chapter: SourceChapter) -> Bool {
        guard let url = chapter.url?.trimmingCharacters(in: .whitespacesAndNewlines), !url.isEmpty else {
            return false
        }
        let title = chapter.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if chapter.isVolume, !title.isEmpty, url.hasPrefix(title) {
            return false
        }
        return true
    }

    nonisolated private static func sourceRuleVariables(
        repository: CompatibilityRepository,
        sourceID: String,
        source: BookSourceEnvelope
    ) throws -> [String: String] {
        let variables = try repository.bookSourceRuleVariables(sourceID: sourceID)
        if !variables.isEmpty {
            return variables
        }
        guard let sourceURL = source.sourceURL else {
            return [:]
        }
        return try repository.bookSourceRuleVariables(sourceID: sourceURL)
    }

    nonisolated private static func isAbsoluteURL(_ value: String) -> Bool {
        URLComponents(string: value)?.scheme?.isEmpty == false
    }

    nonisolated private static func sourceDebugFailureMessage(_ error: Error) -> String {
        if case SourceRequestError.missingURL(let key) = error {
            return "书源缺少必要规则：\(key)"
        }
        if let localized = error as? LocalizedError,
           let description = localized.errorDescription,
           !description.isEmpty {
            return description
        }
        return String(describing: error)
    }

    nonisolated private static func sourceCheckTraceLines(
        source: BookSourceEnvelope,
        result: BookSourceCheckResult
    ) -> [String] {
        var lines = [
            "source=\(source.name ?? result.sourceID)",
            "group=\(source.group ?? "")",
            "enabled=\(source.isEnabled)",
            "checkStatus=\(result.status.rawValue)",
            "respondTime=\(result.responseTimeMilliseconds)"
        ]
        if !result.issues.isEmpty {
            lines.append("issues=\(result.issues.map(\.group).joined(separator: ","))")
        }
        if let statusSummary = result.statusSummary {
            lines.append("status=\(statusSummary.displayText)")
        }
        let rows = SourceTraceFormatter().rows(from: result.trace)
        lines.append("requestCount=\(rows.filter { $0.phase == .request }.count)")
        return lines
    }

    nonisolated private static func batchCheckSummary(
        from results: [BookSourceDebugResult],
        requestedCount: Int
    ) -> BookSourceBatchCheckSummary {
        BookSourceBatchCheckSummary(
            requestedCount: requestedCount,
            checkedCount: results.count,
            successCount: results.filter { $0.checkResult?.status == .success }.count,
            failedCount: results.filter { $0.checkResult?.status == .failed }.count,
            warningCount: results.filter { result in
                result.checkResult?.status == .success
                    && result.checkResult?.issues.contains(where: { !$0.isFailure }) == true
            }.count
        )
    }
}

public enum BookSourceManagementError: Error, LocalizedError, Equatable {
    case sourceNotFound(String)

    public var errorDescription: String? {
        switch self {
        case .sourceNotFound(let id):
            return "未找到书源：\(id)"
        }
    }
}

private struct BookSourceWebLoginSheet: Identifiable {
    var title: String
    var request: WebLoginRequest
    var cookieStore: SourceCookieStore

    var id: String {
        "\(request.sourceID)\u{1F}\(request.loginURL.absoluteString)"
    }
}

public struct BookSourceManagementView: View {
    @ObservedObject private var viewModel: BookSourceManagementViewModel
    private let onSearchSource: (BookSourceSearchRequest) -> Void
    @State private var selection = Set<String>()
    @State private var isImporting = false
    @State private var isScanningQRCode = false
    @State private var isResolvingQRCode = false
    @State private var isExporting = false
    @State private var isEditing = false
    @State private var isEditingCheckOptions = false
    @State private var isShowingTrace = false
    @State private var showsImportConflicts = false
    @State private var pendingImportData: Data?
    @State private var pendingImportConflicts = [BookSourceImportConflict]()
    @State private var editingDraft = BookSourceEditorDraft()
    @State private var checkOptionsDraft = BookSourceCheckOptions()
    @State private var exportDocument = BookSourceJSONDocument()
    @State private var webLoginSheet: BookSourceWebLoginSheet?
    @State private var batchGroupAction: BookSourceBatchGroupAction?
    @State private var batchGroupText = ""
    @State private var showsError = false
    private let onSourceTrace: (SourceTrace, String) -> Void

    public init(
        viewModel: BookSourceManagementViewModel,
        onSearchSource: @escaping (BookSourceSearchRequest) -> Void = { _ in },
        onSourceTrace: @escaping (SourceTrace, String) -> Void = { _, _ in }
    ) {
        self.viewModel = viewModel
        self.onSearchSource = onSearchSource
        self.onSourceTrace = onSourceTrace
    }

    public var body: some View {
        Group {
            ReadManagementScaffold {
                ReadManagementSearchBar(text: $viewModel.searchText)
                importSummaryLine
                checkSummaryLine
                groupSummaryStrip
            } content: {
                List(selection: $selection) {
                    ForEach(viewModel.filteredSources) { source in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(source.name)
                                    .font(.body)
                                    .lineLimit(1)
                                if let sourceURL = source.sourceURL {
                                    Text(sourceURL)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                if source.hasExploreURL {
                                    Label(
                                        source.isExploreEnabled ? "发现已启用" : "发现已禁用",
                                        systemImage: source.isExploreEnabled ? "safari.fill" : "safari"
                                    )
                                    .font(.caption2)
                                    .foregroundStyle(source.isExploreEnabled ? .green : .red)
                                    .lineLimit(1)
                                }
                                if let status = debugStatus(for: source) {
                                    Text(status.displayText)
                                        .font(.caption2)
                                        .foregroundStyle(status.isError ? .red : .secondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 12)
                            if viewModel.checkingSourceIDs.contains(source.id) {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Toggle("", isOn: binding(for: source))
                                    .labelsHidden()
                            }
                        }
                        .padding(.vertical, 3)
                        .tag(source.id)
                        .swipeActions(edge: .trailing) {
                            Button {
                                viewModel.moveSourceReportingErrors(id: source.id, placement: .top)
                                publishLastActionTrace()
                            } label: {
                                Label("置顶书源", systemImage: "arrow.up.to.line")
                            }
                            .disabled(viewModel.isCheckingSources)
                            Button {
                                viewModel.moveSourceReportingErrors(id: source.id, placement: .bottom)
                                publishLastActionTrace()
                            } label: {
                                Label("置底书源", systemImage: "arrow.down.to.line")
                            }
                            .disabled(viewModel.isCheckingSources)
                            if source.hasWebLoginURL {
                                Button {
                                    openWebLogin(source: source)
                                } label: {
                                    Label("登录", systemImage: "person.crop.circle.badge.key")
                                }
                                .disabled(viewModel.isCheckingSources)
                            }
                            Button(role: .destructive) {
                                viewModel.clearCookiesReportingErrors(sourceID: source.id)
                                publishLastActionTrace()
                            } label: {
                                Label("清 Cookie", systemImage: "key.slash")
                            }
                            .disabled(viewModel.isCheckingSources)
                            if source.hasExploreURL {
                                Button {
                                    viewModel.setExploreEnabledReportingErrors(
                                        sourceID: source.id,
                                        enabled: !source.isExploreEnabled
                                    )
                                    publishLastActionTrace()
                                } label: {
                                    Label(
                                        source.isExploreEnabled ? "禁用发现" : "启用发现",
                                        systemImage: source.isExploreEnabled ? "safari" : "safari.fill"
                                    )
                                }
                                .tint(source.isExploreEnabled ? .orange : .green)
                                .disabled(viewModel.isCheckingSources)
                            }
                            Button {
                                openSearch(source: source)
                            } label: {
                                Label("搜索", systemImage: "magnifyingglass")
                            }
                            .disabled(viewModel.isCheckingSources)
                            Button {
                                viewModel.checkSourceReportingErrors(sourceID: source.id)
                            } label: {
                                Label("校验", systemImage: "checkmark.seal")
                            }
                            .disabled(viewModel.isCheckingSources)
                            Button {
                                viewModel.runSourceDebugReportingErrors(sourceID: source.id)
                            } label: {
                                Label("调试", systemImage: "stethoscope")
                            }
                            .disabled(viewModel.isCheckingSources)
                            Button {
                                edit(sourceID: source.id)
                            } label: {
                                Label("编辑", systemImage: "pencil")
                            }
                            .disabled(viewModel.isCheckingSources)
                            Button(role: .destructive) {
                                viewModel.deleteSourcesReportingErrors(ids: [source.id])
                                publishLastActionTrace()
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                            .disabled(viewModel.isCheckingSources)
                        }
                    }
                }
            }
            .navigationTitle("书源")
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        editingDraft = BookSourceEditorDraft()
                        isEditing = true
                    } label: {
                        Label("新建", systemImage: "plus")
                    }
                    Button {
                        isImporting = true
                    } label: {
                        Label("导入", systemImage: "square.and.arrow.down")
                    }
                    Button {
                        isScanningQRCode = true
                    } label: {
                        Label(isResolvingQRCode ? "解析中" : "扫码", systemImage: "qrcode.viewfinder")
                    }
                    .disabled(isResolvingQRCode)
                    Button {
                        prepareExport()
                    } label: {
                        Label("导出", systemImage: "square.and.arrow.up")
                    }
                    .disabled(viewModel.sources.isEmpty)
                    Button {
                        prepareSelectedExport()
                    } label: {
                        Label("导出所选", systemImage: "square.and.arrow.up.on.square")
                    }
                    .disabled(selection.isEmpty || viewModel.isCheckingSources)
                    Button {
                        viewModel.moveSourcesReportingErrors(sourceIDs: selection, placement: .top)
                        publishLastActionTrace()
                        selection.removeAll()
                    } label: {
                        Label("置顶所选", systemImage: "arrow.up.to.line")
                    }
                    .disabled(selection.isEmpty || viewModel.isCheckingSources)
                    Button {
                        viewModel.moveSourcesReportingErrors(sourceIDs: selection, placement: .bottom)
                        publishLastActionTrace()
                        selection.removeAll()
                    } label: {
                        Label("置底所选", systemImage: "arrow.down.to.line")
                    }
                    .disabled(selection.isEmpty || viewModel.isCheckingSources)
                    Menu {
                        Picker("排序字段", selection: $viewModel.sortMode) {
                            ForEach(BookSourceSortMode.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        Toggle(isOn: $viewModel.sortsAscending) {
                            Label("升序", systemImage: "arrow.up")
                        }
                        Toggle(isOn: $viewModel.groupsByDomain) {
                            Label("按域名分组", systemImage: "globe.asia.australia")
                        }
                    } label: {
                        Label("排序", systemImage: "arrow.up.arrow.down")
                    }
                    .disabled(viewModel.sources.isEmpty)
                    Button {
                        checkOptionsDraft = viewModel.checkOptions
                        isEditingCheckOptions = true
                    } label: {
                        Label("校验设置", systemImage: "slider.horizontal.3")
                    }
                    .disabled(viewModel.isCheckingSources)
                    Button {
                        isShowingTrace = true
                    } label: {
                        Label("轨迹", systemImage: "waveform.path.ecg")
                    }
                    .disabled(viewModel.lastDebugTraceRows.isEmpty)
                    Button {
                        viewModel.setSourcesEnabledReportingErrors(sourceIDs: selection, enabled: true)
                        publishLastActionTrace()
                        selection.removeAll()
                    } label: {
                        Label("启用", systemImage: "checkmark.circle")
                    }
                    .disabled(selection.isEmpty || viewModel.isCheckingSources)
                    Button {
                        viewModel.setSourcesEnabledReportingErrors(sourceIDs: selection, enabled: false)
                        publishLastActionTrace()
                        selection.removeAll()
                    } label: {
                        Label("禁用", systemImage: "pause.circle")
                    }
                    .disabled(selection.isEmpty || viewModel.isCheckingSources)
                    Button {
                        viewModel.setSourcesExploreEnabledReportingErrors(sourceIDs: selection, enabled: true)
                        publishLastActionTrace()
                        selection.removeAll()
                    } label: {
                        Label("启用发现", systemImage: "safari.fill")
                    }
                    .disabled(selection.isEmpty || viewModel.isCheckingSources)
                    Button {
                        viewModel.setSourcesExploreEnabledReportingErrors(sourceIDs: selection, enabled: false)
                        publishLastActionTrace()
                        selection.removeAll()
                    } label: {
                        Label("禁用发现", systemImage: "safari")
                    }
                    .disabled(selection.isEmpty || viewModel.isCheckingSources)
                    Button {
                        beginBatchGroupAction(.add)
                    } label: {
                        Label("加入分组", systemImage: "folder.badge.plus")
                    }
                    .disabled(selection.isEmpty || viewModel.isCheckingSources)
                    Button {
                        beginBatchGroupAction(.remove)
                    } label: {
                        Label("移出分组", systemImage: "folder.badge.minus")
                    }
                    .disabled(selection.isEmpty || viewModel.isCheckingSources)
                    Button {
                        viewModel.checkSourcesReportingErrors(sourceIDs: selection)
                        selection.removeAll()
                    } label: {
                        Label("校验", systemImage: "checkmark.seal")
                    }
                    .disabled(selection.isEmpty || viewModel.isCheckingSources)
                    Button(role: .destructive) {
                        viewModel.deleteSourcesReportingErrors(ids: selection)
                        publishLastActionTrace()
                        selection.removeAll()
                    } label: {
                        Label("删除", systemImage: "trash")
                    }
                    .disabled(selection.isEmpty || viewModel.isCheckingSources)
                }
            }
            .sheet(isPresented: $isEditing) {
                BookSourceEditorView(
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
            .sheet(isPresented: $isEditingCheckOptions) {
                BookSourceCheckOptionsEditorView(
                    options: $checkOptionsDraft,
                    onCancel: { isEditingCheckOptions = false },
                    onSave: { options in
                        viewModel.updateCheckOptions(options)
                        isEditingCheckOptions = false
                    }
                )
            }
            .sheet(item: $batchGroupAction) { action in
                BookSourceBatchGroupEditorView(
                    action: action,
                    groupText: $batchGroupText,
                    onCancel: {
                        batchGroupAction = nil
                        batchGroupText = ""
                    },
                    onSave: { groups in
                        applyBatchGroupAction(action, groups: groups)
                    }
                )
            }
            .sheet(isPresented: $isShowingTrace) {
                NavigationStack {
                    SourceTraceViewer(
                        rows: viewModel.lastDebugTraceRows,
                        snapshots: viewModel.lastDebugTraceSnapshots
                    )
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("关闭") {
                                    isShowingTrace = false
                                }
                            }
                        }
                }
            }
            #if canImport(WebKit)
            .sheet(item: $webLoginSheet) { sheet in
                NavigationStack {
                    BookSourceWebLoginContainer(
                        sheet: sheet,
                        managementViewModel: viewModel,
                        onClose: { webLoginSheet = nil }
                    )
                }
            }
            #endif
            .confirmationDialog(
                "导入冲突",
                isPresented: $showsImportConflicts,
                titleVisibility: .visible
            ) {
                Button("覆盖现有书源") {
                    commitPendingImport()
                }
                Button("取消", role: .cancel) {
                    pendingImportData = nil
                    pendingImportConflicts = []
                }
            } message: {
                Text(importConflictMessage)
            }
            .task {
                viewModel.loadReportingErrors()
            }
            .fileImporter(
                isPresented: $isImporting,
                allowedContentTypes: BookSourceJSONDocument.readableContentTypes,
                allowsMultipleSelection: false,
                onCompletion: importResult(_:)
            )
            .sheet(isPresented: $isScanningQRCode) {
                NavigationStack {
                    ReadQRCodeScannerView { value in
                        isScanningQRCode = false
                        prepareScannedQRCode(value)
                    } onError: { message in
                        isScanningQRCode = false
                        viewModel.errorMessage = message
                    }
                    .ignoresSafeArea()
                    .navigationTitle("扫码添加")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("取消") {
                                isScanningQRCode = false
                            }
                        }
                    }
                }
            }
            .fileExporter(
                isPresented: $isExporting,
                document: exportDocument,
                contentType: .json,
                defaultFilename: "bookSource.json"
            ) { result in
                if case .failure(let error) = result {
                    viewModel.errorMessage = error.localizedDescription
                }
            }
                .onChange(of: viewModel.errorMessage) { message in
                    showsError = message != nil
                }
                .onChange(of: viewModel.lastDebugTraceRunID) { _ in
                    publishLastDebugTrace()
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

    private func openWebLogin(source: BookSourceRowState) {
        #if canImport(WebKit)
        do {
            guard let request = try viewModel.webLoginRequest(sourceID: source.id) else {
                viewModel.errorMessage = "书源未配置可打开的登录地址。"
                return
            }
            webLoginSheet = BookSourceWebLoginSheet(
                title: source.name,
                request: request,
                cookieStore: try viewModel.cookieStore()
            )
        } catch {
            viewModel.errorMessage = error.localizedDescription
        }
        #else
        viewModel.errorMessage = "当前平台不支持网页登录。"
        #endif
    }

    private func debugStatus(for source: BookSourceRowState) -> SourceTraceStatusSummary? {
        guard viewModel.lastDebugResult?.sourceID == source.id else {
            return nil
        }
        return viewModel.lastDebugResult?.statusSummary
    }

    private var checkSummaryLine: some View {
        Group {
            if let summary = viewModel.lastCheckSummary {
                Text(summary.displayText)
                    .font(.caption)
                    .foregroundStyle(summary.failedCount > 0 ? .red : .secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 6)
            }
        }
    }

    private var importSummaryLine: some View {
        Group {
            if let summary = viewModel.lastImportSummary {
                Text(summary.displayText)
                    .font(.caption)
                    .foregroundStyle(summary.recoveredFromTruncatedJSON ? .orange : .secondary)
                    .lineLimit(2)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 6)
            }
        }
    }

    private var groupSummaryStrip: some View {
        ReadSummaryStrip(items: viewModel.groupSummaries) { group in
            ReadSummaryTile(
                title: group.name,
                value: "\(group.enabledCount)/\(group.totalCount)",
                systemImage: "folder"
            )
        }
    }

    private func binding(for source: BookSourceRowState) -> Binding<Bool> {
        Binding(
            get: { source.isEnabled },
            set: { enabled in
                viewModel.setEnabledReportingErrors(sourceID: source.id, enabled: enabled)
                publishLastActionTrace()
            }
        )
    }

    private func importResult(_ result: Result<[URL], Error>) {
        do {
            guard let url = try result.get().first else {
                return
            }
            guard url.startAccessingSecurityScopedResource() else {
                viewModel.errorMessage = "无法访问所选文件。"
                return
            }
            defer { url.stopAccessingSecurityScopedResource() }
            prepareImport(data: try Data(contentsOf: url))
        } catch {
            viewModel.errorMessage = error.localizedDescription
        }
    }

    private func prepareScannedQRCode(_ value: String) {
        isResolvingQRCode = true
        Task {
            do {
                let payload = try await resolvedQRCodeImportPayload(value)
                let data: Data
                if let payloadData = payload.data {
                    data = payloadData
                } else if let text = payload.text {
                    data = Data(text.utf8)
                } else {
                    throw CompatibilityImportIngressError.missingPayload
                }
                await MainActor.run {
                    prepareImport(data: data)
                    isResolvingQRCode = false
                }
            } catch {
                await MainActor.run {
                    isResolvingQRCode = false
                    viewModel.errorMessage = error.localizedDescription
                }
            }
        }
    }

    private var importConflictMessage: String {
        let overwritten = pendingImportConflicts.filter { $0.resolution == .overwrite }
        guard !overwritten.isEmpty else {
            return "不会覆盖现有书源。"
        }
        let names = overwritten.prefix(3).map(\.incomingName).joined(separator: ", ")
        let suffix = overwritten.count > 3 ? "，以及另外 \(overwritten.count - 3) 个" : ""
        return "本次导入将覆盖 \(overwritten.count) 个现有书源：\(names)\(suffix)。"
    }

    private func prepareImport(data: Data) {
        do {
            let conflicts = try viewModel.previewImportConflicts(data: data)
            pendingImportConflicts = conflicts
            pendingImportData = data
            if conflicts.contains(where: { $0.resolution == .overwrite }) {
                showsImportConflicts = true
            } else {
                commitPendingImport()
            }
        } catch {
            pendingImportData = nil
            pendingImportConflicts = []
            viewModel.errorMessage = error.localizedDescription
        }
    }

    private func commitPendingImport() {
        guard let data = pendingImportData else {
            return
        }
        viewModel.importBookSources(document: BookSourceJSONDocument(data: data))
        publishLastActionTrace()
        pendingImportData = nil
        pendingImportConflicts = []
    }

    private func prepareExport() {
        do {
            exportDocument = try viewModel.exportBookSourcesDocument()
            isExporting = true
        } catch {
            viewModel.errorMessage = error.localizedDescription
        }
    }

    private func prepareSelectedExport() {
        do {
            exportDocument = try viewModel.exportBookSourcesDocument(sourceIDs: selection)
            isExporting = true
        } catch {
            viewModel.errorMessage = error.localizedDescription
        }
    }

    private func edit(sourceID: String) {
        do {
            editingDraft = try viewModel.draft(for: sourceID)
            isEditing = true
        } catch {
            viewModel.errorMessage = error.localizedDescription
        }
    }

    private func openSearch(source: BookSourceRowState) {
        do {
            onSearchSource(try viewModel.searchRequest(sourceID: source.id))
        } catch {
            viewModel.errorMessage = error.localizedDescription
        }
    }

    private func beginBatchGroupAction(_ action: BookSourceBatchGroupAction) {
        batchGroupText = ""
        batchGroupAction = action
    }

    private func applyBatchGroupAction(_ action: BookSourceBatchGroupAction, groups: String) {
        switch action {
        case .add:
            viewModel.addSourcesToGroupsReportingErrors(sourceIDs: selection, groups: groups)
        case .remove:
            viewModel.removeSourcesFromGroupsReportingErrors(sourceIDs: selection, groups: groups)
        }
        if viewModel.errorMessage == nil {
            publishLastActionTrace()
            selection.removeAll()
            batchGroupAction = nil
            batchGroupText = ""
        }
    }

    private func publishLastActionTrace() {
        guard viewModel.errorMessage == nil,
              let trace = viewModel.lastActionTrace,
              !trace.events.isEmpty else {
            return
        }
        onSourceTrace(trace, viewModel.lastActionTraceTitle ?? "≡ 书源操作")
    }

    private func publishLastDebugTrace() {
        guard viewModel.errorMessage == nil,
              let trace = viewModel.lastDebugTrace,
              !trace.events.isEmpty else {
            return
        }
        onSourceTrace(trace, viewModel.lastDebugTraceTitle ?? "≡ 书源运行轨迹")
    }
}

#if canImport(WebKit)
private struct BookSourceWebLoginContainer: View {
    var sheet: BookSourceWebLoginSheet
    @ObservedObject var managementViewModel: BookSourceManagementViewModel
    var onClose: () -> Void

    @StateObject private var viewModel: WebLoginViewModel
    @State private var didPersist = false

    init(
        sheet: BookSourceWebLoginSheet,
        managementViewModel: BookSourceManagementViewModel,
        onClose: @escaping () -> Void
    ) {
        self.sheet = sheet
        self.managementViewModel = managementViewModel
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
        do {
            try managementViewModel.saveCookieStore(viewModel.cookieStore)
            managementViewModel.recordManualTrace(viewModel.trace)
        } catch {
            managementViewModel.errorMessage = error.localizedDescription
        }
    }
}
#endif

private struct BookSourceBatchGroupEditorView: View {
    var action: BookSourceBatchGroupAction
    @Binding var groupText: String
    var onCancel: () -> Void
    var onSave: (String) -> Void

    private var trimmedGroupText: String {
        groupText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("分组") {
                    TextField("分组名称", text: $groupText, axis: .vertical)
                }
            }
            .navigationTitle(action.title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onSave(trimmedGroupText)
                    }
                    .disabled(trimmedGroupText.isEmpty)
                }
            }
        }
    }
}

struct BookSourceEditorView: View {
    @Binding var draft: BookSourceEditorDraft
    var onCancel: () -> Void
    var onSave: (BookSourceEditorDraft) -> Void

    var body: some View {
        NavigationStack {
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
            .navigationTitle(draft.id == nil ? "新建书源" : "编辑书源")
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
}

private struct BookSourceCheckOptionsEditorView: View {
    @Binding var options: BookSourceCheckOptions
    var onCancel: () -> Void
    var onSave: (BookSourceCheckOptions) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("关键字") {
                    TextField("搜索关键字", text: keywordBinding)
                }
                Section("超时") {
                    Stepper(value: timeoutSecondsBinding, in: 1...600, step: 5) {
                        Text("\(timeoutSecondsBinding.wrappedValue) 秒")
                    }
                }
                Section("校验项") {
                    Toggle("域名", isOn: toggleBinding(\.checkDomain))
                    Toggle("搜索", isOn: toggleBinding(\.checkSearch))
                    Toggle("发现", isOn: toggleBinding(\.checkDiscovery))
                    Toggle("详情", isOn: toggleBinding(\.checkInfo))
                        .disabled(!options.checkSearch && !options.checkDiscovery)
                    Toggle("目录", isOn: toggleBinding(\.checkToc))
                        .disabled(!options.checkInfo)
                    Toggle("正文", isOn: toggleBinding(\.checkContent))
                        .disabled(!options.checkInfo || !options.checkToc)
                }
                Section("写回") {
                    Toggle("错误写入评论", isOn: toggleBinding(\.writesSourceComment))
                }
            }
            .navigationTitle("校验设置")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onSave(normalizedBookSourceCheckOptions(options))
                    }
                }
            }
            .onAppear {
                options = normalizedBookSourceCheckOptions(options)
            }
        }
    }

    private var keywordBinding: Binding<String> {
        Binding {
            options.keyword
        } set: { value in
            var updated = options
            updated.keyword = value
            options = updated
        }
    }

    private var timeoutSecondsBinding: Binding<Int> {
        Binding {
            max(1, options.timeoutMilliseconds / 1_000)
        } set: { value in
            var updated = options
            updated.timeoutMilliseconds = max(1, value) * 1_000
            options = normalizedBookSourceCheckOptions(updated)
        }
    }

    private func toggleBinding(_ keyPath: WritableKeyPath<BookSourceCheckOptions, Bool>) -> Binding<Bool> {
        Binding {
            options[keyPath: keyPath]
        } set: { value in
            var updated = options
            updated[keyPath: keyPath] = value
            options = normalizedBookSourceCheckOptions(updated)
        }
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
