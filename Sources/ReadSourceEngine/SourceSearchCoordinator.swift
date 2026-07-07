import Foundation

public struct SourceSearchHit: Codable, Equatable, Sendable {
    public var sourceID: String
    public var sourceName: String?
    public var sourceGroup: String?
    public var sourceOrder: Int
    public var resultOrder: Int
    public var result: SourceSearchResult

    public init(
        sourceID: String,
        sourceName: String?,
        sourceGroup: String? = nil,
        sourceOrder: Int = 0,
        resultOrder: Int = 0,
        result: SourceSearchResult
    ) {
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.sourceGroup = sourceGroup
        self.sourceOrder = sourceOrder
        self.resultOrder = resultOrder
        self.result = result
    }
}

public struct SourceFailure: Codable, Equatable, Sendable {
    public var sourceID: String
    public var sourceName: String?
    public var message: String
    public var statusCode: Int?
    public var kind: SourceFailureKind

    public init(
        sourceID: String,
        sourceName: String?,
        message: String,
        statusCode: Int? = nil,
        kind: SourceFailureKind = .unknown
    ) {
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.message = message
        self.statusCode = statusCode
        self.kind = kind
    }

    public var displayMessage: String {
        switch kind {
        case .httpStatus:
            if let statusCode {
                return "HTTP 状态码：\(statusCode)"
            }
            return "HTTP 请求失败"
        case .decoding:
            return "响应解析失败：\(suffix(after: "decoding:") ?? message)"
        case .transport:
            return Self.transportDisplayMessage(message)
        case .unsupportedRuleSyntax:
            return "暂不支持规则：\(suffix(after: "unsupportedRuleSyntax:") ?? message)"
        case .missingRule:
            if message == "missingBookURL" {
                return "缺少书籍链接"
            }
            return "缺少规则：\(suffix(after: "missingRule:") ?? message)"
        case .emptyContent:
            return "未能加载可阅读章节。"
        case .unknown:
            if message == "missingSource" {
                return "缺少书源"
            }
            return message
        }
    }

    private func suffix(after prefix: String) -> String? {
        guard message.hasPrefix(prefix) else {
            return nil
        }
        return String(message.dropFirst(prefix.count))
    }

    private static func transportDisplayMessage(_ message: String) -> String {
        let localized = SourcePipelineError.transport(message).localizedDescription
        let prefix = "书源网络请求失败："
        guard localized.hasPrefix(prefix) else {
            return localized
        }
        return String(localized.dropFirst(prefix.count))
    }
}

public struct SourceSearchBatchResult: Codable, Equatable, Sendable {
    public var hits: [SourceSearchHit]
    public var failures: [SourceFailure]
    public var skippedSourceIDs: [String]

    public init(
        hits: [SourceSearchHit] = [],
        failures: [SourceFailure] = [],
        skippedSourceIDs: [String] = []
    ) {
        self.hits = hits
        self.failures = failures
        self.skippedSourceIDs = skippedSourceIDs
    }
}

public struct SourceSearchProgress: Codable, Equatable, Sendable {
    public var batch: SourceSearchBatchResult
    public var searchedSourceCount: Int
    public var searchableSourceCount: Int
    public var totalSourceCount: Int

    public init(
        batch: SourceSearchBatchResult = SourceSearchBatchResult(),
        searchedSourceCount: Int = 0,
        searchableSourceCount: Int = 0,
        totalSourceCount: Int = 0
    ) {
        self.batch = batch
        self.searchedSourceCount = searchedSourceCount
        self.searchableSourceCount = searchableSourceCount
        self.totalSourceCount = totalSourceCount
    }
}

public struct SourceSearchMergedHit: Codable, Equatable, Sendable {
    public var primary: SourceSearchHit
    public var hits: [SourceSearchHit]
    public var sourceIDs: [String]
    public var sourceNames: [String]

    public var sourceCount: Int {
        sourceIDs.count
    }

    public init(
        primary: SourceSearchHit,
        hits: [SourceSearchHit],
        sourceIDs: [String],
        sourceNames: [String]
    ) {
        self.primary = primary
        self.hits = hits
        self.sourceIDs = sourceIDs
        self.sourceNames = sourceNames
    }
}

public struct SourceSearchHitAggregator: Sendable {
    public init() {}

    public func mergedHits(_ hits: [SourceSearchHit], keyword: String) -> [SourceSearchMergedHit] {
        let grouped = Dictionary(grouping: hits, by: searchMergeKey(_:))
        let groups = grouped.values.compactMap { group -> SourceSearchMergedHit? in
            let orderedHits = group.sorted(by: sourceOrder)
            guard let primary = orderedHits.first else {
                return nil
            }
            return SourceSearchMergedHit(
                primary: primary,
                hits: orderedHits,
                sourceIDs: uniqueValues(orderedHits.map(\.sourceID)),
                sourceNames: uniqueValues(orderedHits.map { hit in
                    hit.sourceName.sourceSearchTrimmedNilIfEmpty ?? hit.sourceID
                })
            )
        }
        return groups.sorted { left, right in
            let leftRank = searchRank(left.primary, keyword: keyword)
            let rightRank = searchRank(right.primary, keyword: keyword)
            if leftRank != rightRank {
                return leftRank < rightRank
            }
            if left.sourceCount != right.sourceCount {
                return left.sourceCount > right.sourceCount
            }
            return sourceOrder(left.primary, right.primary)
        }
    }

    private func searchMergeKey(_ hit: SourceSearchHit) -> String {
        return [
            hit.result.name.sourceSearchKey,
            (hit.result.author ?? "").sourceSearchKey
        ].joined(separator: "\u{1F}")
    }

    private func searchRank(_ hit: SourceSearchHit, keyword: String) -> Int {
        let key = keyword.sourceSearchKey
        let name = hit.result.name.sourceSearchKey
        let author = (hit.result.author ?? "").sourceSearchKey
        let kind = (hit.result.kind ?? "").sourceSearchKey
        if name == key || author == key {
            return 0
        }
        if !key.isEmpty, kind.contains(key) {
            return 1
        }
        if !key.isEmpty, name.contains(key) || author.contains(key) {
            return 2
        }
        return 3
    }

    private func sourceOrder(_ left: SourceSearchHit, _ right: SourceSearchHit) -> Bool {
        if left.sourceOrder != right.sourceOrder {
            return left.sourceOrder < right.sourceOrder
        }
        if left.resultOrder != right.resultOrder {
            return left.resultOrder < right.resultOrder
        }
        return left.sourceID < right.sourceID
    }

    private func uniqueValues(_ values: [String]) -> [String] {
        var seen = Set<String>()
        var result = [String]()
        for value in values {
            guard !seen.contains(value) else {
                continue
            }
            seen.insert(value)
            result.append(value)
        }
        return result
    }
}

public enum SourceSearchSortMode: String, Codable, Equatable, Sendable {
    case sourceOrder
    case title
}

public struct SourceSearchOptions: Codable, Equatable, Sendable {
    public var page: Int
    public var enabledOnly: Bool
    public var groups: Set<String>
    public var deduplicatesResults: Bool
    public var sortMode: SourceSearchSortMode
    public var precisionSearch: Bool

    private enum CodingKeys: String, CodingKey {
        case page
        case enabledOnly
        case groups
        case deduplicatesResults
        case sortMode
        case precisionSearch
    }

    public init(
        page: Int = 1,
        enabledOnly: Bool = true,
        groups: Set<String> = [],
        deduplicatesResults: Bool = false,
        sortMode: SourceSearchSortMode = .sourceOrder,
        precisionSearch: Bool = false
    ) {
        self.page = page
        self.enabledOnly = enabledOnly
        self.groups = groups
        self.deduplicatesResults = deduplicatesResults
        self.sortMode = sortMode
        self.precisionSearch = precisionSearch
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.page = try container.decodeIfPresent(Int.self, forKey: .page) ?? 1
        self.enabledOnly = try container.decodeIfPresent(Bool.self, forKey: .enabledOnly) ?? true
        self.groups = try container.decodeIfPresent(Set<String>.self, forKey: .groups) ?? []
        self.deduplicatesResults = try container.decodeIfPresent(Bool.self, forKey: .deduplicatesResults) ?? false
        self.sortMode = try container.decodeIfPresent(SourceSearchSortMode.self, forKey: .sortMode) ?? .sourceOrder
        self.precisionSearch = try container.decodeIfPresent(Bool.self, forKey: .precisionSearch) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(page, forKey: .page)
        try container.encode(enabledOnly, forKey: .enabledOnly)
        try container.encode(groups, forKey: .groups)
        try container.encode(deduplicatesResults, forKey: .deduplicatesResults)
        try container.encode(sortMode, forKey: .sortMode)
        try container.encode(precisionSearch, forKey: .precisionSearch)
    }
}

public struct SourceSearchCoordinator<Transport: SourceTransport>: Sendable {
    public var pipeline: SourcePipeline<Transport>

    public init(pipeline: SourcePipeline<Transport>) {
        self.pipeline = pipeline
    }

    public mutating func search(
        sources: [BookSourceEnvelope],
        keyword: String,
        page: Int = 1
    ) -> SourceSearchBatchResult {
        search(sources: sources, keyword: keyword, options: SourceSearchOptions(page: page))
    }

    public mutating func search(
        sources: [BookSourceEnvelope],
        keyword: String,
        options: SourceSearchOptions,
        storedVariablesBySourceID: [String: [String: String]] = [:],
        onProgress: ((SourceSearchProgress) -> Void)? = nil
    ) -> SourceSearchBatchResult {
        var batch = SourceSearchBatchResult()
        let searchableSources = sources.map { source in
            shouldSearch(source, options: options)
        }
        let searchableSourceCount = searchableSources.filter { $0 }.count
        var searchedSourceCount = 0

        onProgress?(SourceSearchProgress(
            batch: batch,
            searchedSourceCount: searchedSourceCount,
            searchableSourceCount: searchableSourceCount,
            totalSourceCount: sources.count
        ))

        for (sourceIndex, source) in sources.enumerated() {
            let sourceID = source.sourceURL ?? source.name ?? "default"
            guard searchableSources[sourceIndex] else {
                batch.skippedSourceIDs.append(sourceID)
                onProgress?(SourceSearchProgress(
                    batch: normalizedBatch(batch, options: options),
                    searchedSourceCount: searchedSourceCount,
                    searchableSourceCount: searchableSourceCount,
                    totalSourceCount: sources.count
                ))
                continue
            }
            do {
                let results = try pipeline.search(
                    source: source,
                    keyword: keyword,
                    page: options.page,
                    storedVariables: storedVariablesBySourceID[sourceID] ?? [:]
                )
                let filteredResults = precisionFiltered(results, keyword: keyword, enabled: options.precisionSearch)
                batch.hits.append(contentsOf: filteredResults.enumerated().map { resultIndex, result in
                    SourceSearchHit(
                        sourceID: sourceID,
                        sourceName: source.name,
                        sourceGroup: source.group,
                        sourceOrder: source.customOrder ?? sourceIndex,
                        resultOrder: resultIndex,
                        result: result
                    )
                })
            } catch SourcePipelineError.httpStatus(let statusCode) {
                batch.failures.append(SourceFailure(
                    sourceID: sourceID,
                    sourceName: source.name,
                    message: "httpStatus",
                    statusCode: statusCode,
                    kind: .httpStatus
                ))
            } catch SourcePipelineError.decoding(let message) {
                batch.failures.append(SourceFailure(
                    sourceID: sourceID,
                    sourceName: source.name,
                    message: "decoding:\(message)",
                    kind: .decoding
                ))
            } catch SourcePipelineError.transport(let message) {
                batch.failures.append(SourceFailure(
                    sourceID: sourceID,
                    sourceName: source.name,
                    message: message,
                    kind: .transport
                ))
            } catch SourcePipelineError.emptyContent {
                batch.failures.append(SourceFailure(
                    sourceID: sourceID,
                    sourceName: source.name,
                    message: "emptyContent",
                    kind: .emptyContent
                ))
            } catch SourceRuleError.unsupportedRuleSyntax(let rule) {
                batch.failures.append(SourceFailure(
                    sourceID: sourceID,
                    sourceName: source.name,
                    message: "unsupportedRuleSyntax:\(rule)",
                    kind: .unsupportedRuleSyntax
                ))
            } catch SourceRuleError.missingRule(let rule) {
                batch.failures.append(SourceFailure(
                    sourceID: sourceID,
                    sourceName: source.name,
                    message: "missingRule:\(rule)",
                    kind: .missingRule
                ))
            } catch SourceRuleError.nonObjectRule(let rule) {
                batch.failures.append(SourceFailure(
                    sourceID: sourceID,
                    sourceName: source.name,
                    message: "nonObjectRule:\(rule)",
                    kind: .unsupportedRuleSyntax
                ))
            } catch {
                batch.failures.append(SourceFailure(
                    sourceID: sourceID,
                    sourceName: source.name,
                    message: "unknown",
                    kind: .unknown
                ))
            }
            searchedSourceCount += 1
            onProgress?(SourceSearchProgress(
                batch: normalizedBatch(batch, options: options),
                searchedSourceCount: searchedSourceCount,
                searchableSourceCount: searchableSourceCount,
                totalSourceCount: sources.count
            ))
        }
        return normalizedBatch(batch, options: options)
    }

    private func precisionFiltered(
        _ results: [SourceSearchResult],
        keyword: String,
        enabled: Bool
    ) -> [SourceSearchResult] {
        guard enabled else {
            return results
        }
        let key = keyword.sourceSearchKey
        guard !key.isEmpty else {
            return results
        }
        return results.filter { result in
            result.name.sourceSearchKey.contains(key)
                || (result.author ?? "").sourceSearchKey.contains(key)
                || (result.kind ?? "").sourceSearchKey.contains(key)
        }
    }

    private func shouldSearch(_ source: BookSourceEnvelope, options: SourceSearchOptions) -> Bool {
        if options.enabledOnly, !source.isEnabled {
            return false
        }
        let requestedGroups = Set(options.groups.flatMap { Self.groupNames(in: $0) })
        guard !requestedGroups.isEmpty else {
            return true
        }
        guard let group = source.group,
              !group.isEmpty else {
            return false
        }
        return !requestedGroups.isDisjoint(with: Self.groupNames(in: group))
    }

    private static func groupNames(in value: String) -> [String] {
        value
            .components(separatedBy: CharacterSet(charactersIn: ",，;；\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private func deduplicate(_ hits: [SourceSearchHit], enabled: Bool) -> [SourceSearchHit] {
        guard enabled else {
            return hits
        }

        var seen = Set<String>()
        return hits.filter { hit in
            let key = deduplicationKey(hit)
            guard !seen.contains(key) else {
                return false
            }
            seen.insert(key)
            return true
        }
    }

    private func deduplicationKey(_ hit: SourceSearchHit) -> String {
        var parts = [
            hit.result.name,
            hit.result.author ?? "",
            hit.result.kind ?? ""
        ]
        if let bookURL = hit.result.bookURL.sourceSearchTrimmedNilIfEmpty {
            parts.append(bookURL)
        }
        return parts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .joined(separator: "\u{1F}")
    }

    private func sortedHits(_ hits: [SourceSearchHit], mode: SourceSearchSortMode) -> [SourceSearchHit] {
        switch mode {
        case .sourceOrder:
            return hits.sorted { left, right in
                if left.sourceOrder != right.sourceOrder {
                    return left.sourceOrder < right.sourceOrder
                }
                if left.resultOrder != right.resultOrder {
                    return left.resultOrder < right.resultOrder
                }
                return left.sourceID < right.sourceID
            }
        case .title:
            return hits.sorted { left, right in
                let titleOrder = left.result.name.localizedCaseInsensitiveCompare(right.result.name)
                if titleOrder != .orderedSame {
                    return titleOrder == .orderedAscending
                }
                if left.sourceOrder != right.sourceOrder {
                    return left.sourceOrder < right.sourceOrder
                }
                return left.sourceID < right.sourceID
            }
        }
    }

    private func normalizedBatch(_ batch: SourceSearchBatchResult, options: SourceSearchOptions) -> SourceSearchBatchResult {
        SourceSearchBatchResult(
            hits: deduplicate(sortedHits(batch.hits, mode: options.sortMode), enabled: options.deduplicatesResults),
            failures: batch.failures,
            skippedSourceIDs: batch.skippedSourceIDs
        )
    }
}

private extension String {
    var sourceSearchKey: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .widthInsensitive, .diacriticInsensitive], locale: .current)
    }

    var sourceSearchTrimmedNilIfEmpty: String? {
        let value = trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}

private extension Optional where Wrapped == String {
    var sourceSearchTrimmedNilIfEmpty: String? {
        guard let value = self?.sourceSearchTrimmedNilIfEmpty else {
            return nil
        }
        return value
    }
}
