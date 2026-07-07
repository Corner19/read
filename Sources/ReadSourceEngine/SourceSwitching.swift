import Foundation
import ReadCompatibility

public struct SourceSwitchRequest: Codable, Equatable, Sendable {
    public var currentSourceID: String?
    public var currentBookURL: String?
    public var bookTitle: String
    public var author: String?
    public var currentChapterTitle: String?
    public var allowsCurrentSource: Bool
    public var storedVariables: [String: String]

    public init(
        currentSourceID: String? = nil,
        currentBookURL: String? = nil,
        bookTitle: String,
        author: String? = nil,
        currentChapterTitle: String? = nil,
        allowsCurrentSource: Bool = false,
        storedVariables: [String: String] = [:]
    ) {
        self.currentSourceID = currentSourceID
        self.currentBookURL = currentBookURL
        self.bookTitle = bookTitle
        self.author = author
        self.currentChapterTitle = currentChapterTitle
        self.allowsCurrentSource = allowsCurrentSource
        self.storedVariables = storedVariables
    }

    var skipsWholeCurrentSource: Bool {
        !allowsCurrentSource
            && currentSourceID != nil
            && currentBookURL?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false
    }

    private enum CodingKeys: String, CodingKey {
        case currentSourceID
        case currentBookURL
        case bookTitle
        case author
        case currentChapterTitle
        case allowsCurrentSource
        case storedVariables
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.currentSourceID = try container.decodeIfPresent(String.self, forKey: .currentSourceID)
        self.currentBookURL = try container.decodeIfPresent(String.self, forKey: .currentBookURL)
        self.bookTitle = try container.decode(String.self, forKey: .bookTitle)
        self.author = try container.decodeIfPresent(String.self, forKey: .author)
        self.currentChapterTitle = try container.decodeIfPresent(String.self, forKey: .currentChapterTitle)
        self.allowsCurrentSource = try container.decodeIfPresent(Bool.self, forKey: .allowsCurrentSource) ?? false
        self.storedVariables = try container.decodeIfPresent([String: String].self, forKey: .storedVariables) ?? [:]
    }
}

public struct SourceSwitchCandidate: Codable, Equatable, Sendable {
    public var sourceID: String
    public var sourceName: String?
    public var sourceGroup: String?
    public var sourceOrder: Int
    public var bookName: String
    public var author: String?
    public var bookURL: String?
    public var tocURL: String?
    public var kind: String?
    public var coverURL: String?
    public var intro: String?
    public var wordCount: String?
    public var latestChapterTitle: String?
    public var updatedAt: String?
    public var variable: JSONValue?
    public var chapters: [SourceChapter]
    public var chapterWordCountText: String?
    public var chapterWordCount: Int?
    public var wordCountElapsedMilliseconds: Int?

    public init(
        sourceID: String,
        sourceName: String? = nil,
        sourceGroup: String? = nil,
        sourceOrder: Int = 0,
        bookName: String,
        author: String? = nil,
        bookURL: String? = nil,
        tocURL: String? = nil,
        kind: String? = nil,
        coverURL: String? = nil,
        intro: String? = nil,
        wordCount: String? = nil,
        latestChapterTitle: String? = nil,
        updatedAt: String? = nil,
        variable: JSONValue? = nil,
        chapters: [SourceChapter] = [],
        chapterWordCountText: String? = nil,
        chapterWordCount: Int? = nil,
        wordCountElapsedMilliseconds: Int? = nil
    ) {
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.sourceGroup = sourceGroup
        self.sourceOrder = sourceOrder
        self.bookName = bookName
        self.author = author
        self.bookURL = bookURL
        self.tocURL = tocURL
        self.kind = kind
        self.coverURL = coverURL
        self.intro = intro
        self.wordCount = wordCount
        self.latestChapterTitle = latestChapterTitle
        self.updatedAt = updatedAt
        self.variable = variable
        self.chapters = chapters
        self.chapterWordCountText = chapterWordCountText
        self.chapterWordCount = chapterWordCount
        self.wordCountElapsedMilliseconds = wordCountElapsedMilliseconds
    }

    public init(hit: SourceSearchHit, bookURL: String? = nil, tocURL: String? = nil, chapters: [SourceChapter] = []) {
        self.init(
            sourceID: hit.sourceID,
            sourceName: hit.sourceName,
            sourceGroup: hit.sourceGroup,
            sourceOrder: hit.sourceOrder,
            bookName: hit.result.name,
            author: hit.result.author,
            bookURL: bookURL,
            tocURL: tocURL ?? hit.result.tocURL,
            kind: hit.result.kind,
            coverURL: hit.result.coverURL,
            intro: hit.result.intro,
            wordCount: hit.result.wordCount,
            latestChapterTitle: hit.result.latestChapterTitle,
            variable: hit.result.variable,
            chapters: chapters
        )
    }

    func matchesCurrentBook(request: SourceSwitchRequest) -> Bool {
        if let currentBookURL = request.currentBookURL?.trimmingCharacters(in: .whitespacesAndNewlines),
           !currentBookURL.isEmpty {
            return bookURL?.trimmingCharacters(in: .whitespacesAndNewlines) == currentBookURL
        }
        return sourceID == request.currentSourceID
    }
}

public enum SourceChapterMatchKind: String, Codable, Equatable, Sendable {
    case exact
    case numeric
    case contains
    case fallbackFirst
    case missing
}

public struct SourceChapterMatch: Codable, Equatable, Sendable {
    public var requestedTitle: String?
    public var matchedChapter: SourceChapter?
    public var score: Double
    public var kind: SourceChapterMatchKind

    public init(
        requestedTitle: String?,
        matchedChapter: SourceChapter?,
        score: Double,
        kind: SourceChapterMatchKind
    ) {
        self.requestedTitle = requestedTitle
        self.matchedChapter = matchedChapter
        self.score = score
        self.kind = kind
    }
}

public struct SourceSwitchResult: Codable, Equatable, Sendable {
    public var candidate: SourceSwitchCandidate
    public var bookTitleScore: Double
    public var authorScore: Double
    public var chapterMatch: SourceChapterMatch
    public var totalScore: Double

    public init(
        candidate: SourceSwitchCandidate,
        bookTitleScore: Double,
        authorScore: Double,
        chapterMatch: SourceChapterMatch,
        totalScore: Double
    ) {
        self.candidate = candidate
        self.bookTitleScore = bookTitleScore
        self.authorScore = authorScore
        self.chapterMatch = chapterMatch
        self.totalScore = totalScore
    }
}

public struct SourceSwitchRankingPreferences: Codable, Equatable, Sendable {
    public var bookScores: [String: Int]
    public var sourceScores: [String: Int]

    public init(bookScores: [String: Int] = [:], sourceScores: [String: Int] = [:]) {
        self.bookScores = bookScores
        self.sourceScores = sourceScores
    }

    public static func bookScoreKey(sourceID: String, bookName: String, author: String?) -> String {
        [
            scoreKeyPart(sourceID),
            scoreKeyPart(bookName),
            scoreKeyPart(author ?? "")
        ].joined(separator: "\u{1F}")
    }

    public static func scoreKeyPart(_ value: String) -> String {
        value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .widthInsensitive, .diacriticInsensitive], locale: .current)
    }

    public func bookScore(for candidate: SourceSwitchCandidate) -> Int {
        let key = Self.bookScoreKey(
            sourceID: candidate.sourceID,
            bookName: candidate.bookName,
            author: candidate.author
        )
        return bookScores[key] ?? 0
    }

    public func sourceScore(for sourceID: String) -> Int {
        sourceScores[Self.scoreKeyPart(sourceID)] ?? 0
    }

    public func sourceScore(for candidate: SourceSwitchCandidate) -> Int {
        sourceScore(for: candidate.sourceID)
    }
}

public struct SourceSwitchPointer: Codable, Equatable, Sendable {
    public var sourceID: String?
    public var sourceName: String?
    public var bookURL: String?
    public var tocURL: String?
    public var bookTitle: String?
    public var author: String?
    public var kind: String?
    public var coverURL: String?
    public var intro: String?
    public var wordCount: String?
    public var latestChapterTitle: String?
    public var updatedAt: String?
    public var variable: JSONValue?
    public var chapterTitle: String?
    public var chapterURL: String?
    public var chapterBaseURL: String?
    public var chapterIndex: Int?

    public init(
        sourceID: String? = nil,
        sourceName: String? = nil,
        bookURL: String? = nil,
        tocURL: String? = nil,
        bookTitle: String? = nil,
        author: String? = nil,
        kind: String? = nil,
        coverURL: String? = nil,
        intro: String? = nil,
        wordCount: String? = nil,
        latestChapterTitle: String? = nil,
        updatedAt: String? = nil,
        variable: JSONValue? = nil,
        chapterTitle: String? = nil,
        chapterURL: String? = nil,
        chapterBaseURL: String? = nil,
        chapterIndex: Int? = nil
    ) {
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.bookURL = bookURL
        self.tocURL = tocURL
        self.bookTitle = bookTitle
        self.author = author
        self.kind = kind
        self.coverURL = coverURL
        self.intro = intro
        self.wordCount = wordCount
        self.latestChapterTitle = latestChapterTitle
        self.updatedAt = updatedAt
        self.variable = variable
        self.chapterTitle = chapterTitle
        self.chapterURL = chapterURL
        self.chapterBaseURL = chapterBaseURL
        self.chapterIndex = chapterIndex
    }
}

public struct SourceSwitchHistoryEntry: Codable, Equatable, Sendable {
    public var id: String
    public var bookID: String
    public var bookTitle: String
    public var author: String?
    public var from: SourceSwitchPointer
    public var to: SourceSwitchPointer
    public var matchedChapterKind: SourceChapterMatchKind
    public var score: Double
    public var switchedAt: String

    public init(
        id: String,
        bookID: String,
        bookTitle: String,
        author: String? = nil,
        from: SourceSwitchPointer,
        to: SourceSwitchPointer,
        matchedChapterKind: SourceChapterMatchKind,
        score: Double,
        switchedAt: String
    ) {
        self.id = id
        self.bookID = bookID
        self.bookTitle = bookTitle
        self.author = author
        self.from = from
        self.to = to
        self.matchedChapterKind = matchedChapterKind
        self.score = score
        self.switchedAt = switchedAt
    }

    public func rollbackPlan() -> SourceSwitchRollbackPlan {
        SourceSwitchRollbackPlan(
            historyID: id,
            bookID: bookID,
            restored: from
        )
    }
}

public struct SourceSwitchRollbackPlan: Codable, Equatable, Sendable {
    public var historyID: String
    public var bookID: String
    public var restored: SourceSwitchPointer

    public init(historyID: String, bookID: String, restored: SourceSwitchPointer) {
        self.historyID = historyID
        self.bookID = bookID
        self.restored = restored
    }
}

public struct SourceSwitchCoordinatorOptions: Codable, Equatable, Sendable {
    public var searchOptions: SourceSearchOptions
    public var maxSearchHits: Int
    public var maxTOCPages: Int
    public var loadsBookInfoWhenAvailable: Bool
    public var loadsTOCWhenAvailable: Bool
    public var loadsChapterWordCountWhenAvailable: Bool
    public var filtersSearchResultsByBookIdentity: Bool
    public var checksAuthorInSearchResults: Bool

    private enum CodingKeys: String, CodingKey {
        case searchOptions
        case maxSearchHits
        case maxTOCPages
        case loadsBookInfoWhenAvailable
        case loadsTOCWhenAvailable
        case loadsChapterWordCountWhenAvailable
        case filtersSearchResultsByBookIdentity
        case checksAuthorInSearchResults
    }

    public init(
        searchOptions: SourceSearchOptions = SourceSearchOptions(page: 1, deduplicatesResults: true),
        maxSearchHits: Int = 20,
        maxTOCPages: Int = 5,
        loadsBookInfoWhenAvailable: Bool = true,
        loadsTOCWhenAvailable: Bool = true,
        loadsChapterWordCountWhenAvailable: Bool = false,
        filtersSearchResultsByBookIdentity: Bool = true,
        checksAuthorInSearchResults: Bool = false
    ) {
        self.searchOptions = searchOptions
        self.maxSearchHits = maxSearchHits
        self.maxTOCPages = maxTOCPages
        self.loadsBookInfoWhenAvailable = loadsBookInfoWhenAvailable
        self.loadsTOCWhenAvailable = loadsTOCWhenAvailable
        self.loadsChapterWordCountWhenAvailable = loadsChapterWordCountWhenAvailable
        self.filtersSearchResultsByBookIdentity = filtersSearchResultsByBookIdentity
        self.checksAuthorInSearchResults = checksAuthorInSearchResults
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.searchOptions = try container.decodeIfPresent(SourceSearchOptions.self, forKey: .searchOptions)
            ?? SourceSearchOptions(page: 1, deduplicatesResults: true)
        self.maxSearchHits = try container.decodeIfPresent(Int.self, forKey: .maxSearchHits) ?? 20
        self.maxTOCPages = try container.decodeIfPresent(Int.self, forKey: .maxTOCPages) ?? 5
        self.loadsBookInfoWhenAvailable = try container.decodeIfPresent(Bool.self, forKey: .loadsBookInfoWhenAvailable) ?? true
        self.loadsTOCWhenAvailable = try container.decodeIfPresent(Bool.self, forKey: .loadsTOCWhenAvailable) ?? true
        self.loadsChapterWordCountWhenAvailable = try container.decodeIfPresent(
            Bool.self,
            forKey: .loadsChapterWordCountWhenAvailable
        ) ?? false
        self.filtersSearchResultsByBookIdentity = try container.decodeIfPresent(
            Bool.self,
            forKey: .filtersSearchResultsByBookIdentity
        ) ?? true
        self.checksAuthorInSearchResults = try container.decodeIfPresent(
            Bool.self,
            forKey: .checksAuthorInSearchResults
        ) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(searchOptions, forKey: .searchOptions)
        try container.encode(maxSearchHits, forKey: .maxSearchHits)
        try container.encode(maxTOCPages, forKey: .maxTOCPages)
        try container.encode(loadsBookInfoWhenAvailable, forKey: .loadsBookInfoWhenAvailable)
        try container.encode(loadsTOCWhenAvailable, forKey: .loadsTOCWhenAvailable)
        try container.encode(loadsChapterWordCountWhenAvailable, forKey: .loadsChapterWordCountWhenAvailable)
        try container.encode(filtersSearchResultsByBookIdentity, forKey: .filtersSearchResultsByBookIdentity)
        try container.encode(checksAuthorInSearchResults, forKey: .checksAuthorInSearchResults)
    }
}

public struct SourceSwitchBatchResult: Codable, Equatable, Sendable {
    public var rankedResults: [SourceSwitchResult]
    public var search: SourceSearchBatchResult
    public var candidateFailures: [SourceFailure]

    public init(
        rankedResults: [SourceSwitchResult] = [],
        search: SourceSearchBatchResult = SourceSearchBatchResult(),
        candidateFailures: [SourceFailure] = []
    ) {
        self.rankedResults = rankedResults
        self.search = search
        self.candidateFailures = candidateFailures
    }
}

public struct SourceSwitchCoordinator<Transport: SourceTransport>: Sendable {
    public var pipeline: SourcePipeline<Transport>
    public var matcher: SourceSwitchMatcher

    public init(
        pipeline: SourcePipeline<Transport>,
        matcher: SourceSwitchMatcher = SourceSwitchMatcher()
    ) {
        self.pipeline = pipeline
        self.matcher = matcher
    }

    public mutating func candidates(
        sources: [BookSourceEnvelope],
        request: SourceSwitchRequest,
        options: SourceSwitchCoordinatorOptions = SourceSwitchCoordinatorOptions(),
        storedVariablesBySourceID: [String: [String: String]] = [:],
        cachedSearchHits: [SourceSearchHit] = []
    ) -> SourceSwitchBatchResult {
        let traceSourceID = request.currentSourceID ?? "source-switch"
        pipeline.trace.recordDebug(sourceID: traceSourceID, message: "⇒开始换源搜索:\(request.bookTitle)")
        let filteredSources = sources.filter { source in
            !request.skipsWholeCurrentSource || sourceID(for: source) != request.currentSourceID
        }
        let cachedHits = filteredCachedSearchHits(
            cachedSearchHits,
            sources: filteredSources,
            options: options.searchOptions
        )
        var searchBatch: SourceSearchBatchResult
        if cachedHits.isEmpty {
            var searchCoordinator = SourceSearchCoordinator(pipeline: pipeline)
            searchBatch = searchCoordinator.search(
                sources: filteredSources,
                keyword: request.bookTitle,
                options: options.searchOptions,
                storedVariablesBySourceID: storedVariablesBySourceID
            )
            pipeline = searchCoordinator.pipeline
            recordSearchProgress(
                sources: filteredSources,
                options: options.searchOptions,
                traceSourceID: traceSourceID
            )
        } else {
            searchBatch = SourceSearchBatchResult(hits: cachedHits)
            pipeline.trace.recordDebug(sourceID: traceSourceID, message: "◇换源缓存命中:\(cachedHits.count)")
        }
        pipeline.trace.recordDebug(sourceID: traceSourceID, message: "◇换源搜索命中:\(searchBatch.hits.count)")

        if request.skipsWholeCurrentSource,
           let currentSourceID = request.currentSourceID,
           sources.contains(where: { sourceID(for: $0) == currentSourceID }) {
            searchBatch.skippedSourceIDs.append(currentSourceID)
            pipeline.trace.recordDebug(sourceID: currentSourceID, message: "◇跳过当前书源")
        }
        if options.filtersSearchResultsByBookIdentity {
            let hitCountBeforeFiltering = searchBatch.hits.count
            searchBatch.hits = searchBatch.hits.filter {
                searchHitMatchesRequest(
                    $0,
                    request: request,
                    checksAuthor: options.checksAuthorInSearchResults
                )
            }
            let filteredCount = hitCountBeforeFiltering - searchBatch.hits.count
            if filteredCount > 0 {
                pipeline.trace.recordDebug(sourceID: traceSourceID, message: "◇过滤不匹配搜索结果:\(filteredCount)")
            }
        }

        let sourcesByID = sources.reduce(into: [String: BookSourceEnvelope]()) { result, source in
            result[sourceID(for: source)] = result[sourceID(for: source)] ?? source
        }
        var candidates = [SourceSwitchCandidate]()
        var failures = [SourceFailure]()
        let limitedHits = Array(searchBatch.hits.prefix(max(0, options.maxSearchHits)))
        pipeline.trace.recordDebug(sourceID: traceSourceID, message: "◇换源候选加载:\(limitedHits.count)/\(searchBatch.hits.count)")

        for hit in limitedHits {
            guard let source = sourcesByID[hit.sourceID] else {
                let failure = SourceFailure(
                    sourceID: hit.sourceID,
                    sourceName: hit.sourceName,
                    message: "missingSource",
                    kind: .unknown
                )
                failures.append(failure)
                pipeline.trace.recordDebug(sourceID: hit.sourceID, message: "└换源候选失败:\(failure.displayMessage)", state: -1)
                continue
            }
            guard let bookURL = hit.result.bookURL, !bookURL.isEmpty else {
                let failure = SourceFailure(
                    sourceID: hit.sourceID,
                    sourceName: hit.sourceName,
                    message: "missingBookURL",
                    kind: .missingRule
                )
                failures.append(failure)
                pipeline.trace.recordDebug(sourceID: hit.sourceID, message: "└换源候选失败:\(failure.displayMessage)", state: -1)
                continue
            }

            do {
                let storedVariables = request.storedVariables.merging(storedVariablesBySourceID[hit.sourceID] ?? [:]) { _, sourceValue in
                    sourceValue
                }
                pipeline.trace.recordDebug(sourceID: hit.sourceID, message: "┌加载换源候选:\(hit.result.name)")
                let shouldLoadTOC = options.loadsTOCWhenAvailable || options.loadsChapterWordCountWhenAvailable
                let searchTOCURL = SourceURLResolver.resolve(hit.result.tocURL, bases: [bookURL, source.sourceURL])
                let needsBookInfoForTOC = shouldLoadTOC && searchTOCURL == nil
                let wantsBookInfo = options.loadsBookInfoWhenAvailable
                    || options.loadsChapterWordCountWhenAvailable
                    || needsBookInfoForTOC
                recordBookInfoLoadDecision(
                    sourceID: hit.sourceID,
                    source: source,
                    enabled: wantsBookInfo,
                    existingTOCURL: searchTOCURL
                )
                let bookInfo = try loadBookInfoIfAvailable(
                    source: source,
                    bookURL: bookURL,
                    storedVariables: storedVariables,
                    enabled: wantsBookInfo && searchTOCURL == nil
                )
                let tocURL = SourceURLResolver.resolve(bookInfo?.tocURL, bases: [bookURL, source.sourceURL]) ?? searchTOCURL
                recordTOCLoadDecision(sourceID: hit.sourceID, enabled: shouldLoadTOC)
                let chapters = try loadTOCIfAvailable(
                    source: source,
                    bookURL: bookURL,
                    tocURL: tocURL,
                    maxPages: options.maxTOCPages,
                    storedVariables: storedVariables,
                    enabled: shouldLoadTOC
                )
                recordChapterWordCountLoadDecision(
                    sourceID: hit.sourceID,
                    request: request,
                    chapters: chapters,
                    enabled: options.loadsChapterWordCountWhenAvailable
                )
                let chapterWordCount = loadChapterWordCountIfAvailable(
                    source: source,
                    request: request,
                    chapters: chapters,
                    storedVariables: storedVariables,
                    enabled: options.loadsChapterWordCountWhenAvailable
                )
                candidates.append(SourceSwitchCandidate(
                    sourceID: hit.sourceID,
                    sourceName: hit.sourceName,
                    sourceGroup: hit.sourceGroup,
                    sourceOrder: hit.sourceOrder,
                    bookName: bookInfo?.name ?? hit.result.name,
                    author: bookInfo?.author ?? hit.result.author,
                    bookURL: bookURL,
                    tocURL: tocURL,
                    kind: bookInfo?.kind ?? hit.result.kind,
                    coverURL: bookInfo?.coverURL ?? hit.result.coverURL,
                    intro: bookInfo?.intro ?? hit.result.intro,
                    wordCount: bookInfo?.wordCount ?? hit.result.wordCount,
                    latestChapterTitle: bookInfo?.latestChapterTitle ?? hit.result.latestChapterTitle,
                    updatedAt: bookInfo?.updateTime,
                    variable: Self.mergedVariableValue(hit.result.variable, bookInfo?.variable),
                    chapters: chapters,
                    chapterWordCountText: chapterWordCount.text,
                    chapterWordCount: chapterWordCount.count,
                    wordCountElapsedMilliseconds: chapterWordCount.elapsedMilliseconds
                ))
                pipeline.trace.recordDebug(sourceID: hit.sourceID, message: "└换源候选完成:\(chapters.count)章", state: 1000)
            } catch {
                let failure = sourceFailure(for: hit, error: error)
                failures.append(failure)
                pipeline.trace.recordDebug(sourceID: hit.sourceID, message: "└换源候选失败:\(failure.displayMessage)", state: -1)
            }
        }

        let rankedResults = matcher.rank(request: request, candidates: candidates)
        pipeline.trace.recordDebug(sourceID: traceSourceID, message: "◇换源候选排序:\(rankedResults.count)", state: 1000)
        return SourceSwitchBatchResult(
            rankedResults: rankedResults,
            search: searchBatch,
            candidateFailures: failures
        )
    }

    private func filteredCachedSearchHits(
        _ hits: [SourceSearchHit],
        sources: [BookSourceEnvelope],
        options: SourceSearchOptions
    ) -> [SourceSearchHit] {
        guard !hits.isEmpty else {
            return []
        }
        let sourcesByID = sources.enumerated().reduce(into: [String: (source: BookSourceEnvelope, index: Int)]()) { result, item in
            guard sourceShouldSearch(item.element, options: options) else {
                return
            }
            result[sourceID(for: item.element)] = (source: item.element, index: item.offset)
        }
        var seen = Set<String>()
        var filtered = [SourceSearchHit]()
        for var hit in hits {
            guard let source = sourcesByID[hit.sourceID] else {
                continue
            }
            hit.sourceName = source.source.name ?? hit.sourceName
            hit.sourceGroup = source.source.group ?? hit.sourceGroup
            hit.sourceOrder = source.source.customOrder ?? hit.sourceOrder
            let key = cachedSearchHitKey(hit)
            guard seen.insert(key).inserted else {
                continue
            }
            filtered.append(hit)
        }
        return filtered.sorted { left, right in
            if left.sourceOrder != right.sourceOrder {
                return left.sourceOrder < right.sourceOrder
            }
            if left.resultOrder != right.resultOrder {
                return left.resultOrder < right.resultOrder
            }
            return left.sourceID < right.sourceID
        }
    }

    private func cachedSearchHitKey(_ hit: SourceSearchHit) -> String {
        [
            hit.sourceID,
            hit.result.bookURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? hit.result.name,
            hit.result.author ?? ""
        ].joined(separator: "\u{1F}")
    }

    private static func mergedVariableValue(_ base: JSONValue?, _ override: JSONValue?) -> JSONValue? {
        guard let overrideObject = override?.objectValue else {
            return base
        }
        var merged = base?.objectValue ?? [:]
        for (key, value) in overrideObject {
            merged[key] = value
        }
        return merged.isEmpty ? nil : .object(merged)
    }

    private mutating func recordBookInfoLoadDecision(
        sourceID: String,
        source: BookSourceEnvelope,
        enabled: Bool,
        existingTOCURL: String?
    ) {
        guard enabled else {
            pipeline.trace.recordDebug(sourceID: sourceID, message: "◇换源详情跳过:设置关闭")
            return
        }
        if existingTOCURL?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
            pipeline.trace.recordDebug(sourceID: sourceID, message: "≡已获取目录链接,跳过详情页")
            return
        }
        guard source.raw["ruleBookInfo"]?.objectValue != nil else {
            pipeline.trace.recordDebug(sourceID: sourceID, message: "◇换源详情跳过:缺少ruleBookInfo")
            return
        }
    }

    private mutating func recordTOCLoadDecision(sourceID: String, enabled: Bool) {
        guard enabled else {
            pipeline.trace.recordDebug(sourceID: sourceID, message: "◇换源目录跳过:设置关闭")
            return
        }
    }

    private mutating func recordChapterWordCountLoadDecision(
        sourceID: String,
        request: SourceSwitchRequest,
        chapters: [SourceChapter],
        enabled: Bool
    ) {
        guard enabled else {
            pipeline.trace.recordDebug(sourceID: sourceID, message: "◇换源字数跳过:设置关闭")
            return
        }
        guard !chapters.isEmpty else {
            pipeline.trace.recordDebug(sourceID: sourceID, message: "◇换源字数跳过:无目录")
            return
        }
        guard let chapter = chapterForWordCount(request: request, chapters: chapters) else {
            pipeline.trace.recordDebug(sourceID: sourceID, message: "◇换源字数跳过:无匹配章节")
            return
        }
        guard chapter.url?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
            pipeline.trace.recordDebug(sourceID: sourceID, message: "◇换源字数跳过:章节链接为空")
            return
        }
    }

    private mutating func loadBookInfoIfAvailable(
        source: BookSourceEnvelope,
        bookURL: String,
        storedVariables: [String: String],
        enabled: Bool
    ) throws -> SourceBookInfo? {
        guard enabled, source.raw["ruleBookInfo"]?.objectValue != nil else {
            return nil
        }
        return try pipeline.bookInfo(source: source, bookURL: bookURL, storedVariables: storedVariables)
    }

    private mutating func loadTOCIfAvailable(
        source: BookSourceEnvelope,
        bookURL: String,
        tocURL: String?,
        maxPages: Int,
        storedVariables: [String: String],
        enabled: Bool
    ) throws -> [SourceChapter] {
        guard enabled else {
            return []
        }
        if let tocURL = tocURL?.trimmingCharacters(in: .whitespacesAndNewlines), !tocURL.isEmpty {
            return try loadExplicitTOCPages(
                source: source,
                bookURL: bookURL,
                tocURL: tocURL,
                maxPages: maxPages,
                storedVariables: storedVariables
            )
        }
        return try pipeline.chapterPages(
            source: source,
            bookURL: bookURL,
            maxPages: maxPages,
            storedVariables: storedVariables
        )
    }

    private mutating func loadExplicitTOCPages(
        source: BookSourceEnvelope,
        bookURL: String,
        tocURL: String,
        maxPages: Int,
        storedVariables: [String: String]
    ) throws -> [SourceChapter] {
        guard maxPages > 0 else {
            return []
        }

        var pages = [SourceChapterListPage]()
        var visited = Set<String>()
        var currentURL = tocURL

        for page in 1...maxPages {
            guard !visited.contains(currentURL) else {
                break
            }
            visited.insert(currentURL)
            let pageResult = try pipeline.chapterPage(
                source: source,
                request: SourceRequest(method: "GET", url: currentURL),
                context: explicitTOCContext(
                    bookURL: bookURL,
                    tocURL: currentURL,
                    page: page,
                    storedVariables: storedVariables
                )
            )
            pages.append(pageResult)
            guard let nextURL = pageResult.nextPageURL, !visited.contains(nextURL) else {
                break
            }
            currentURL = nextURL
        }

        return SourceChapterListPage.merged(pages)
    }

    private func explicitTOCContext(
        bookURL: String,
        tocURL: String,
        page: Int,
        storedVariables: [String: String]
    ) -> RuleContext {
        RuleContext(variables: [
            "baseUrl": tocURL,
            "baseURL": tocURL,
            "bookUrl": bookURL,
            "bookURL": bookURL,
            "tocUrl": tocURL,
            "tocURL": tocURL,
            "url": tocURL
        ], page: page, storedVariables: storedVariables)
    }

    private mutating func loadChapterWordCountIfAvailable(
        source: BookSourceEnvelope,
        request: SourceSwitchRequest,
        chapters: [SourceChapter],
        storedVariables: [String: String],
        enabled: Bool
    ) -> (text: String?, count: Int?, elapsedMilliseconds: Int?) {
        guard enabled,
              let chapter = chapterForWordCount(request: request, chapters: chapters),
              let chapterURL = chapter.url?.trimmingCharacters(in: .whitespacesAndNewlines),
              !chapterURL.isEmpty else {
            return (nil, nil, nil)
        }

        let chapterIndex = chapterDisplayIndex(chapter, in: chapters)
        let title = truncatedChapterTitle(chapter.title)
        let nextChapterURL = nextChapterURL(after: chapter, in: chapters)
        let started = Date()
        do {
            let content = try pipeline.content(
                source: source,
                chapterURL: chapterURL,
                storedVariables: storedVariables,
                chapter: chapter,
                nextChapterURL: nextChapterURL
            )
            let count = content.text.count
            return (
                "[\(chapterIndex)] \(title)\n字数：\(count)",
                count,
                elapsedMilliseconds(since: started)
            )
        } catch {
            return (
                "[\(chapterIndex)] \(title)\n获取字数失败：\(error.localizedDescription)",
                -1,
                elapsedMilliseconds(since: started)
            )
        }
    }

    private func chapterForWordCount(request: SourceSwitchRequest, chapters: [SourceChapter]) -> SourceChapter? {
        let requestedTitle = request.currentChapterTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard requestedTitle?.isEmpty == false else {
            return chapters.last
        }
        return matcher.matchChapter(title: request.currentChapterTitle, in: chapters).matchedChapter
    }

    private func nextChapterURL(after chapter: SourceChapter, in chapters: [SourceChapter]) -> String? {
        guard let index = chapters.firstIndex(where: { sameChapter($0, as: chapter) }),
              chapters.indices.contains(index + 1),
              let nextURL = chapters[index + 1].url?.trimmingCharacters(in: .whitespacesAndNewlines),
              !nextURL.isEmpty else {
            return nil
        }
        return nextURL
    }

    private func sameChapter(_ lhs: SourceChapter, as rhs: SourceChapter) -> Bool {
        if let leftURL = lhs.url?.trimmingCharacters(in: .whitespacesAndNewlines),
           let rightURL = rhs.url?.trimmingCharacters(in: .whitespacesAndNewlines),
           !leftURL.isEmpty,
           leftURL == rightURL {
            return true
        }
        return lhs.order == rhs.order && lhs.title == rhs.title
    }

    private func chapterDisplayIndex(_ chapter: SourceChapter, in chapters: [SourceChapter]) -> Int {
        if let index = chapters.firstIndex(where: { $0 == chapter }) {
            return index + 1
        }
        return max(1, chapter.order + 1)
    }

    private func truncatedChapterTitle(_ title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > 20 else {
            return trimmed
        }
        return String(trimmed.prefix(20)) + "…"
    }

    private func elapsedMilliseconds(since startDate: Date) -> Int {
        max(0, Int(Date().timeIntervalSince(startDate) * 1000))
    }

    private func sourceID(for source: BookSourceEnvelope) -> String {
        source.sourceURL ?? source.name ?? "default"
    }

    private mutating func recordSearchProgress(
        sources: [BookSourceEnvelope],
        options: SourceSearchOptions,
        traceSourceID: String
    ) {
        let searchableSources = sources.filter { sourceShouldSearch($0, options: options) }
        let total = searchableSources.count
        guard total > 0 else {
            return
        }
        for (index, source) in searchableSources.enumerated() {
            let name = source.name ?? sourceID(for: source)
            pipeline.trace.recordDebug(
                sourceID: traceSourceID,
                message: "◇换源搜索进度:\(index + 1)/\(total) \(name)"
            )
        }
    }

    private func sourceShouldSearch(_ source: BookSourceEnvelope, options: SourceSearchOptions) -> Bool {
        if options.enabledOnly, !source.isEnabled {
            return false
        }
        let requestedGroups = Set(options.groups.flatMap { sourceSwitchGroupNames(in: $0) })
        guard !requestedGroups.isEmpty else {
            return true
        }
        guard let group = source.group,
              !group.isEmpty else {
            return false
        }
        return !requestedGroups.isDisjoint(with: sourceSwitchGroupNames(in: group))
    }

    private func searchHitMatchesRequest(
        _ hit: SourceSearchHit,
        request: SourceSwitchRequest,
        checksAuthor: Bool
    ) -> Bool {
        guard sourceSwitchSearchKey(hit.result.name) == sourceSwitchSearchKey(request.bookTitle) else {
            return false
        }
        guard checksAuthor else {
            return true
        }
        let requestedAuthor = sourceSwitchSearchKey(request.author ?? "")
        guard !requestedAuthor.isEmpty else {
            return true
        }
        return sourceSwitchSearchKey(hit.result.author ?? "").contains(requestedAuthor)
    }

    private func sourceSwitchSearchKey(_ value: String) -> String {
        value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .lowercased()
    }

    private func sourceSwitchGroupNames(in value: String) -> [String] {
        value
            .components(separatedBy: CharacterSet(charactersIn: ",，;；\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private func sourceFailure(for hit: SourceSearchHit, error: Error) -> SourceFailure {
        switch error {
        case SourcePipelineError.httpStatus(let statusCode):
            return SourceFailure(sourceID: hit.sourceID, sourceName: hit.sourceName, message: "httpStatus", statusCode: statusCode, kind: .httpStatus)
        case SourcePipelineError.decoding(let message):
            return SourceFailure(sourceID: hit.sourceID, sourceName: hit.sourceName, message: "decoding:\(message)", kind: .decoding)
        case SourcePipelineError.transport(let message):
            return SourceFailure(sourceID: hit.sourceID, sourceName: hit.sourceName, message: message, kind: .transport)
        case SourcePipelineError.emptyContent:
            return SourceFailure(sourceID: hit.sourceID, sourceName: hit.sourceName, message: "emptyContent", kind: .emptyContent)
        case SourceRuleError.unsupportedRuleSyntax(let rule):
            return SourceFailure(sourceID: hit.sourceID, sourceName: hit.sourceName, message: "unsupportedRuleSyntax:\(rule)", kind: .unsupportedRuleSyntax)
        case SourceRuleError.missingRule(let rule):
            return SourceFailure(sourceID: hit.sourceID, sourceName: hit.sourceName, message: "missingRule:\(rule)", kind: .missingRule)
        case SourceRuleError.nonObjectRule(let rule):
            return SourceFailure(sourceID: hit.sourceID, sourceName: hit.sourceName, message: "nonObjectRule:\(rule)", kind: .unsupportedRuleSyntax)
        default:
            return SourceFailure(sourceID: hit.sourceID, sourceName: hit.sourceName, message: "unknown", kind: .unknown)
        }
    }
}

public struct SourceSwitchMatcher: Sendable {
    private struct ChapterOrdinal: Equatable {
        var volumeNumber: Int?
        var chapterNumber: Int?
    }

    public var minimumCandidateScore: Double
    public var rankingPreferences: SourceSwitchRankingPreferences

    public init(
        minimumCandidateScore: Double = 0.40,
        rankingPreferences: SourceSwitchRankingPreferences = SourceSwitchRankingPreferences()
    ) {
        self.minimumCandidateScore = minimumCandidateScore
        self.rankingPreferences = rankingPreferences
    }

    public func bestCandidate(
        request: SourceSwitchRequest,
        candidates: [SourceSwitchCandidate]
    ) -> SourceSwitchResult? {
        rank(request: request, candidates: candidates).first
    }

    public func rank(
        request: SourceSwitchRequest,
        candidates: [SourceSwitchCandidate]
    ) -> [SourceSwitchResult] {
        candidates.compactMap { candidate in
            if !request.allowsCurrentSource,
               candidate.matchesCurrentBook(request: request) {
                return nil
            }

            let titleScore = stringScore(request.bookTitle, candidate.bookName)
            guard titleScore > 0 else {
                return nil
            }

            let authorScore = self.authorScore(request.author, candidate.author)
            let chapterMatch = matchChapter(
                title: request.currentChapterTitle,
                in: candidate.chapters
            )
            let totalScore = titleScore * 0.65 + authorScore * 0.20 + chapterMatch.score * 0.15
            guard totalScore >= minimumCandidateScore else {
                return nil
            }

            return SourceSwitchResult(
                candidate: candidate,
                bookTitleScore: titleScore,
                authorScore: authorScore,
                chapterMatch: chapterMatch,
                totalScore: totalScore
            )
        }
        .sorted { left, right in
            let leftBookScore = rankingPreferences.bookScore(for: left.candidate)
            let rightBookScore = rankingPreferences.bookScore(for: right.candidate)
            if leftBookScore != rightBookScore {
                return leftBookScore > rightBookScore
            }
            let leftSourceScore = rankingPreferences.sourceScore(for: left.candidate)
            let rightSourceScore = rankingPreferences.sourceScore(for: right.candidate)
            if leftSourceScore != rightSourceScore {
                return leftSourceScore > rightSourceScore
            }
            let leftHasUsefulWordCount = (left.candidate.chapterWordCount ?? -1) > 1000
            let rightHasUsefulWordCount = (right.candidate.chapterWordCount ?? -1) > 1000
            if leftHasUsefulWordCount != rightHasUsefulWordCount {
                return leftHasUsefulWordCount
            }
            let leftWordCountChapterNumber = chapterNumber(inWordCountText: left.candidate.chapterWordCountText)
            let rightWordCountChapterNumber = chapterNumber(inWordCountText: right.candidate.chapterWordCountText)
            if leftWordCountChapterNumber != rightWordCountChapterNumber {
                return leftWordCountChapterNumber > rightWordCountChapterNumber
            }
            let leftChapterWordCount = left.candidate.chapterWordCount ?? -1
            let rightChapterWordCount = right.candidate.chapterWordCount ?? -1
            if leftChapterWordCount != rightChapterWordCount {
                return leftChapterWordCount > rightChapterWordCount
            }
            if left.candidate.sourceOrder != right.candidate.sourceOrder {
                return left.candidate.sourceOrder < right.candidate.sourceOrder
            }
            return left.candidate.sourceID < right.candidate.sourceID
        }
    }

    public func matchChapter(title: String?, in chapters: [SourceChapter]) -> SourceChapterMatch {
        let sortedChapters = chapters.sorted { left, right in
            if left.order != right.order {
                return left.order < right.order
            }
            return left.title < right.title
        }
        guard !sortedChapters.isEmpty else {
            return SourceChapterMatch(
                requestedTitle: title,
                matchedChapter: nil,
                score: 0,
                kind: .missing
            )
        }

        let requested = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let requested, !requested.isEmpty else {
            return SourceChapterMatch(
                requestedTitle: title,
                matchedChapter: sortedChapters.first,
                score: 0.10,
                kind: .fallbackFirst
            )
        }

        let requestedKey = normalizedKey(requested)
        if let exact = sortedChapters.first(where: { normalizedKey($0.title) == requestedKey }) {
            return SourceChapterMatch(
                requestedTitle: title,
                matchedChapter: exact,
                score: 1.0,
                kind: .exact
            )
        }

        let requestedOrdinal = chapterOrdinal(in: requested)
        if let requestedNumber = requestedOrdinal.chapterNumber,
           let numeric = sortedChapters.first(where: {
               let candidateOrdinal = chapterOrdinal(in: $0.title)
               return candidateOrdinal.chapterNumber == requestedNumber
                   && volumeNumbersAreCompatible(requestedOrdinal.volumeNumber, candidateOrdinal.volumeNumber)
           }) {
            return SourceChapterMatch(
                requestedTitle: title,
                matchedChapter: numeric,
                score: 0.85,
                kind: .numeric
            )
        }

        if let contains = sortedChapters.first(where: {
            let candidateKey = normalizedKey($0.title)
            return candidateKey.contains(requestedKey) || requestedKey.contains(candidateKey)
        }) {
            return SourceChapterMatch(
                requestedTitle: title,
                matchedChapter: contains,
                score: 0.70,
                kind: .contains
            )
        }

        return SourceChapterMatch(
            requestedTitle: title,
            matchedChapter: sortedChapters.first,
            score: 0.10,
            kind: .fallbackFirst
        )
    }

    private func authorScore(_ requested: String?, _ candidate: String?) -> Double {
        guard
            let requested = requested?.trimmingCharacters(in: .whitespacesAndNewlines),
            !requested.isEmpty,
            let candidate = candidate?.trimmingCharacters(in: .whitespacesAndNewlines),
            !candidate.isEmpty
        else {
            return 0.50
        }
        return stringScore(requested, candidate)
    }

    private func stringScore(_ left: String, _ right: String) -> Double {
        let leftKey = normalizedKey(left)
        let rightKey = normalizedKey(right)
        guard !leftKey.isEmpty, !rightKey.isEmpty else {
            return 0
        }
        if leftKey == rightKey {
            return 1.0
        }
        if leftKey.contains(rightKey) || rightKey.contains(leftKey) {
            return 0.75
        }
        return 0
    }

    private func normalizedKey(_ value: String) -> String {
        value
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) }
            .map(String.init)
            .joined()
    }

    private func chapterNumber(in value: String) -> Int? {
        chapterOrdinal(in: value).chapterNumber
    }

    private func chapterNumber(inWordCountText text: String?) -> Int {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines),
              text.first == "[",
              let endIndex = text.firstIndex(of: "]") else {
            return -1
        }
        return Int(text[text.index(after: text.startIndex)..<endIndex]) ?? -1
    }

    private func chapterOrdinal(in value: String) -> ChapterOrdinal {
        let volumeNumber = firstMarkedNumber(in: value, isMarker: isVolumeMarker)
        let chapterNumber = firstMarkedNumber(in: value, isMarker: isChapterMarker) ?? firstInteger(in: value)
        return ChapterOrdinal(volumeNumber: volumeNumber, chapterNumber: chapterNumber)
    }

    private func volumeNumbersAreCompatible(_ requested: Int?, _ candidate: Int?) -> Bool {
        guard let requested else {
            return true
        }
        guard let candidate else {
            return true
        }
        return requested == candidate
    }

    private func firstInteger(in value: String) -> Int? {
        var result = 0
        var hasStarted = false
        for scalar in value.unicodeScalars {
            if let digit = decimalDigitValue(scalar) {
                result = result * 10 + digit
                hasStarted = true
            } else if hasStarted {
                break
            }
        }
        return hasStarted ? result : nil
    }

    private func decimalDigitValue(_ scalar: Unicode.Scalar) -> Int? {
        let value = scalar.value
        if (48...57).contains(value) {
            return Int(value - 48)
        }
        if (0xFF10...0xFF19).contains(value) {
            return Int(value - 0xFF10)
        }
        return nil
    }

    private func firstMarkedNumber(in value: String, isMarker: (Character) -> Bool) -> Int? {
        let characters = Array(value)
        for index in characters.indices where characters[index] == "第" {
            let start = characters.index(after: index)
            let run = numberRun(in: characters, from: start)
            if let number = run.number,
               run.endIndex < characters.endIndex,
               isMarker(characters[run.endIndex]) {
                return number
            }
        }

        for index in characters.indices where isMarker(characters[index]) {
            let run = numberRunBeforeMarker(in: characters, markerIndex: index)
            if let number = run {
                return number
            }
        }

        return nil
    }

    private func numberRun(
        in characters: [Character],
        from start: Int
    ) -> (number: Int?, endIndex: Int) {
        var index = start
        var numberCharacters: [Character] = []
        while index < characters.endIndex, isNumberCharacter(characters[index]) {
            numberCharacters.append(characters[index])
            index = characters.index(after: index)
        }
        return (number: integer(from: numberCharacters), endIndex: index)
    }

    private func numberRunBeforeMarker(in characters: [Character], markerIndex: Int) -> Int? {
        var index = markerIndex
        var numberCharacters: [Character] = []
        while index > characters.startIndex {
            let previous = characters.index(before: index)
            guard isNumberCharacter(characters[previous]) else {
                break
            }
            numberCharacters.insert(characters[previous], at: 0)
            index = previous
        }
        return integer(from: numberCharacters)
    }

    private func integer(from characters: [Character]) -> Int? {
        guard !characters.isEmpty else {
            return nil
        }

        if characters.allSatisfy(isDecimalDigitCharacter) {
            var value = 0
            for character in characters {
                guard let digit = decimalDigitValue(character) else {
                    return nil
                }
                value = value * 10 + digit
            }
            return value
        }

        if characters.allSatisfy(isChineseNumberCharacter) {
            return chineseInteger(from: characters)
        }

        return nil
    }

    private func isNumberCharacter(_ character: Character) -> Bool {
        isDecimalDigitCharacter(character) || isChineseNumberCharacter(character)
    }

    private func isDecimalDigitCharacter(_ character: Character) -> Bool {
        decimalDigitValue(character) != nil
    }

    private func decimalDigitValue(_ character: Character) -> Int? {
        guard character.unicodeScalars.count == 1, let scalar = character.unicodeScalars.first else {
            return nil
        }
        return decimalDigitValue(scalar)
    }

    private func chineseInteger(from characters: [Character]) -> Int? {
        guard !characters.isEmpty else {
            return nil
        }

        if characters.allSatisfy({ chineseDigitValue($0) != nil }) {
            var value = 0
            for character in characters {
                guard let digit = chineseDigitValue(character) else {
                    return nil
                }
                value = value * 10 + digit
            }
            return value > 0 ? value : nil
        }

        var total = 0
        var section = 0
        var number = 0

        for character in characters {
            if let digit = chineseDigitValue(character) {
                number = digit
                continue
            }

            guard let unit = chineseUnitValue(character) else {
                return nil
            }

            if unit == 10_000 {
                section += number
                total += (section == 0 ? 1 : section) * unit
                section = 0
            } else {
                section += (number == 0 ? 1 : number) * unit
            }
            number = 0
        }

        let value = total + section + number
        return value > 0 ? value : nil
    }

    private func isChineseNumberCharacter(_ character: Character) -> Bool {
        chineseDigitValue(character) != nil || chineseUnitValue(character) != nil
    }

    private func chineseDigitValue(_ character: Character) -> Int? {
        switch character {
        case "零", "〇", "○":
            return 0
        case "一", "壹":
            return 1
        case "二", "贰", "两", "兩":
            return 2
        case "三", "叁":
            return 3
        case "四", "肆":
            return 4
        case "五", "伍":
            return 5
        case "六", "陆", "陸":
            return 6
        case "七", "柒":
            return 7
        case "八", "捌":
            return 8
        case "九", "玖":
            return 9
        default:
            return nil
        }
    }

    private func chineseUnitValue(_ character: Character) -> Int? {
        switch character {
        case "十", "拾":
            return 10
        case "百", "佰":
            return 100
        case "千", "仟":
            return 1_000
        case "万", "萬":
            return 10_000
        default:
            return nil
        }
    }

    private func isChapterMarker(_ character: Character) -> Bool {
        switch character {
        case "章", "回", "节", "節", "话", "話", "集":
            return true
        default:
            return false
        }
    }

    private func isVolumeMarker(_ character: Character) -> Bool {
        switch character {
        case "卷", "篇", "部":
            return true
        default:
            return false
        }
    }
}
