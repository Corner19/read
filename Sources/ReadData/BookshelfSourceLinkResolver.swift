import Foundation
import ReadSourceEngine

public struct BookshelfSourceLinkAddResult: Sendable {
    public var book: ShelfBook
    public var callbackPlan: SourceCallbackPlan?
    public var callbackExecutionResult: SourceCallbackExecutionResult?
    public var trace: SourceTrace
    public var isExisting: Bool

    public init(
        book: ShelfBook,
        callbackPlan: SourceCallbackPlan? = nil,
        callbackExecutionResult: SourceCallbackExecutionResult? = nil,
        trace: SourceTrace = SourceTrace(),
        isExisting: Bool = false
    ) {
        self.book = book
        self.callbackPlan = callbackPlan
        self.callbackExecutionResult = callbackExecutionResult
        self.trace = trace
        self.isExisting = isExisting
    }
}

public struct BookshelfSourceLinkResolver<Transport: SourceTransport>: Sendable {
    public var repository: CompatibilityRepository
    public var pipeline: SourcePipeline<Transport>
    public var fallbackResolver: BookshelfLinkResolver

    private enum MatchingMode: Sendable {
        case singleLink
        case batchURLImport
    }

    public init(
        repository: CompatibilityRepository,
        transport: Transport,
        fallbackResolver: BookshelfLinkResolver = BookshelfLinkResolver()
    ) {
        self.repository = repository
        self.pipeline = SourcePipeline(transport: transport)
        self.fallbackResolver = fallbackResolver
    }

    public init(
        repository: CompatibilityRepository,
        pipeline: SourcePipeline<Transport>,
        fallbackResolver: BookshelfLinkResolver = BookshelfLinkResolver()
    ) {
        self.repository = repository
        self.pipeline = pipeline
        self.fallbackResolver = fallbackResolver
    }

    @discardableResult
    public mutating func addBook(
        from url: URL,
        groupID: String? = nil,
        requiresMatchingSource: Bool = false
    ) throws -> ShelfBook {
        try addBookResult(
            from: url,
            groupID: groupID,
            requiresMatchingSource: requiresMatchingSource
        ).book
    }

    @discardableResult
    public mutating func addBookResult(
        from url: URL,
        groupID: String? = nil,
        requiresMatchingSource: Bool = false
    ) throws -> BookshelfSourceLinkAddResult {
        let traceStartIndex = pipeline.trace.events.count
        let target = try fallbackResolver.target(from: url)
        let traceSourceID = traceSourceID(for: target)
        pipeline.trace.recordDebug(sourceID: traceSourceID, message: "⇒开始加入书架:\(target.url.absoluteString)")
        if let existing = try repository.shelfBook(bookURL: target.url.absoluteString) {
            pipeline.trace.recordDebug(sourceID: traceSourceID, message: "◇已在书架:\(existing.title)", state: 1000)
            return BookshelfSourceLinkAddResult(
                book: existing,
                trace: traceDelta(from: traceStartIndex),
                isExisting: true
            )
        }
        let fallback = try fallbackResolver.book(from: url, groupID: groupID)
        let resolved = try resolvedBook(
            for: target,
            fallback: fallback,
            matchingMode: .singleLink,
            allowsFallback: !requiresMatchingSource
        )
        return try addResolvedBook(resolved, traceStartIndex: traceStartIndex)
    }

    @discardableResult
    public mutating func addBook(
        fromSharedText text: String,
        groupID: String? = nil,
        requiresMatchingSource: Bool = false
    ) throws -> ShelfBook {
        try addBookResult(
            fromSharedText: text,
            groupID: groupID,
            requiresMatchingSource: requiresMatchingSource
        ).book
    }

    @discardableResult
    public mutating func addBookResult(
        fromSharedText text: String,
        groupID: String? = nil,
        requiresMatchingSource: Bool = false
    ) throws -> BookshelfSourceLinkAddResult {
        do {
            return try addSingleBookResult(
                fromSharedText: text,
                groupID: groupID,
                matchingMode: .singleLink,
                allowsFallback: !requiresMatchingSource
            )
        } catch let directError as BookshelfLinkImportError {
            let fragments = sharedBookLinkFragments(in: text)
            guard !fragments.isEmpty else {
                throw directError
            }
            var firstError: Error?
            for fragment in fragments {
                do {
                    return try addSingleBookResult(
                        fromSharedText: fragment,
                        groupID: groupID,
                        matchingMode: .singleLink,
                        allowsFallback: !requiresMatchingSource
                    )
                } catch {
                    if firstError == nil {
                        firstError = error
                    }
                }
            }
            throw firstError ?? directError
        }
    }

    private mutating func addSingleBookResult(
        fromSharedText text: String,
        groupID: String?,
        matchingMode: MatchingMode,
        allowsFallback: Bool
    ) throws -> BookshelfSourceLinkAddResult {
        let traceStartIndex = pipeline.trace.events.count
        let target = try fallbackResolver.target(fromSharedText: text)
        let traceSourceID = traceSourceID(for: target)
        pipeline.trace.recordDebug(sourceID: traceSourceID, message: "⇒开始加入书架:\(target.url.absoluteString)")
        if let existing = try repository.shelfBook(bookURL: target.url.absoluteString) {
            pipeline.trace.recordDebug(sourceID: traceSourceID, message: "◇已在书架:\(existing.title)", state: 1000)
            return BookshelfSourceLinkAddResult(
                book: existing,
                trace: traceDelta(from: traceStartIndex),
                isExisting: true
            )
        }
        let fallback = try fallbackResolver.book(fromSharedText: text, groupID: groupID)
        let resolved = try resolvedBook(
            for: target,
            fallback: fallback,
            matchingMode: matchingMode,
            allowsFallback: allowsFallback
        )
        return try addResolvedBook(resolved, traceStartIndex: traceStartIndex)
    }

    @discardableResult
    public mutating func addBooks(
        fromSharedText text: String,
        groupID: String? = nil,
        requiresMatchingSource: Bool = false
    ) throws -> [ShelfBook] {
        try addBooksResults(
            fromSharedText: text,
            groupID: groupID,
            requiresMatchingSource: requiresMatchingSource
        ).map(\.book)
    }

    @discardableResult
    public mutating func addBooksResults(
        fromSharedText text: String,
        groupID: String? = nil,
        requiresMatchingSource: Bool = false
    ) throws -> [BookshelfSourceLinkAddResult] {
        let matchingMode: MatchingMode = requiresMatchingSource ? .batchURLImport : .singleLink
        var results = [BookshelfSourceLinkAddResult]()
        var firstError: Error?
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                continue
            }
            let fragments = sharedBookLinkFragments(in: trimmed)
            if fragments.count > 1 {
                for fragment in fragments {
                    do {
                        results.append(try addSingleBookResult(
                            fromSharedText: fragment,
                            groupID: groupID,
                            matchingMode: matchingMode,
                            allowsFallback: !requiresMatchingSource
                        ))
                    } catch {
                        if firstError == nil {
                            firstError = error
                        }
                    }
                }
            } else {
                let candidates = fragments.isEmpty || fragments.first == trimmed
                    ? [trimmed]
                    : [trimmed, fragments[0]]
                var addedFromLine = false
                for candidate in candidates {
                    do {
                        results.append(try addSingleBookResult(
                            fromSharedText: candidate,
                            groupID: groupID,
                            matchingMode: matchingMode,
                            allowsFallback: !requiresMatchingSource
                        ))
                        addedFromLine = true
                        break
                    } catch {
                        if firstError == nil {
                            firstError = error
                        }
                    }
                }
                if !addedFromLine {
                    continue
                }
            }
        }
        if !results.isEmpty {
            return results
        }
        if let firstError {
            throw firstError
        }
        throw BookshelfLinkImportError.missingBookURL
    }

    public mutating func book(from url: URL, groupID: String? = nil) throws -> ShelfBook {
        let fallback = try fallbackResolver.book(from: url, groupID: groupID)
        let target = try fallbackResolver.target(from: url)
        return try resolvedBook(
            for: target,
            fallback: fallback,
            matchingMode: .singleLink,
            allowsFallback: true
        ).book
    }

    public mutating func book(fromSharedText text: String, groupID: String? = nil) throws -> ShelfBook {
        do {
            return try singleBook(fromSharedText: text, groupID: groupID)
        } catch let directError as BookshelfLinkImportError {
            let fragments = sharedBookLinkFragments(in: text)
            guard !fragments.isEmpty else {
                throw directError
            }
            var firstError: Error?
            for fragment in fragments {
                do {
                    return try singleBook(fromSharedText: fragment, groupID: groupID)
                } catch {
                    if firstError == nil {
                        firstError = error
                    }
                }
            }
            throw firstError ?? directError
        }
    }

    private mutating func singleBook(fromSharedText text: String, groupID: String?) throws -> ShelfBook {
        let fallback = try fallbackResolver.book(fromSharedText: text, groupID: groupID)
        let target = try fallbackResolver.target(fromSharedText: text)
        return try resolvedBook(
            for: target,
            fallback: fallback,
            matchingMode: .singleLink,
            allowsFallback: true
        ).book
    }

    private mutating func resolvedBook(
        for target: BookshelfLinkTarget,
        fallback: ShelfBook,
        matchingMode: MatchingMode,
        allowsFallback: Bool
    ) throws -> ResolvedBookshelfSourceBook {
        if let enriched = try enrichedBook(for: target, fallback: fallback, matchingMode: matchingMode) {
            return enriched
        }
        if matchingMode == .batchURLImport || !allowsFallback {
            pipeline.trace.recordDebug(
                sourceID: traceSourceID(for: target),
                message: "└加入书架失败:未找到匹配书源",
                state: -1
            )
            throw BookshelfLinkImportError.missingMatchingSource(target.url.absoluteString)
        }
        return ResolvedBookshelfSourceBook(book: fallback)
    }

    private mutating func enrichedBook(
        for target: BookshelfLinkTarget,
        fallback: ShelfBook,
        matchingMode: MatchingMode
    ) throws -> ResolvedBookshelfSourceBook? {
        for match in try matchingSources(for: target, mode: matchingMode) {
            let record = match.record
            let sourceID = sourceID(for: record)
            pipeline.trace.recordDebug(
                sourceID: sourceID,
                message: "◇匹配书源:\(match.reason) \(record.source.name ?? sourceID)"
            )
            guard let info = try? pipeline.bookInfo(
                source: record.source,
                bookURL: target.url.absoluteString,
                storedVariables: BookshelfRuleVariables.variables(
                    bookVariable: fallback.variable,
                    sourceVariable: sourceVariable(record)
                )
            ) else {
                pipeline.trace.recordDebug(sourceID: sourceID, message: "◇书源详情不可用，尝试下一书源", state: -1)
                continue
            }
            let book = ShelfBook(
                id: fallback.id,
                title: info.name.trimmedNilIfEmpty ?? fallback.title,
                author: info.author.trimmedNilIfEmpty ?? fallback.author,
                sourceID: record.source.sourceURL.trimmedNilIfEmpty ?? record.storageID,
                sourceName: info.sourceName.trimmedNilIfEmpty ?? record.source.name.trimmedNilIfEmpty ?? fallback.sourceName,
                bookURL: target.url.absoluteString,
                groupID: fallback.groupID,
                kind: info.kind.trimmedNilIfEmpty ?? fallback.kind,
                coverURL: info.coverURL.trimmedNilIfEmpty ?? fallback.coverURL,
                intro: info.intro.trimmedNilIfEmpty ?? fallback.intro,
                wordCount: info.wordCount.trimmedNilIfEmpty ?? fallback.wordCount,
                customCoverURL: fallback.customCoverURL,
                customIntro: fallback.customIntro,
                customTag: fallback.customTag,
                canUpdate: fallback.canUpdate,
                readConfig: fallback.readConfig,
                variable: fallback.variable,
                rawAndroidJSON: fallback.rawAndroidJSON,
                isPinned: fallback.isPinned,
                customOrder: fallback.customOrder,
                latestChapterTitle: info.latestChapterTitle.trimmedNilIfEmpty ?? fallback.latestChapterTitle,
                updatedAt: info.updateTime.trimmedNilIfEmpty ?? fallback.updatedAt,
                lastReadAt: fallback.lastReadAt
            )
            return ResolvedBookshelfSourceBook(book: book, source: record.source)
        }
        return nil
    }

    private mutating func addResolvedBook(
        _ resolved: ResolvedBookshelfSourceBook,
        traceStartIndex: Int
    ) throws -> BookshelfSourceLinkAddResult {
        let traceSourceID = resolved.book.sourceID.trimmedNilIfEmpty
            ?? resolved.source.map(sourceID(for:))?.trimmedNilIfEmpty
            ?? resolved.book.id
        if resolved.source == nil {
            pipeline.trace.recordDebug(sourceID: traceSourceID, message: "◇未找到匹配书源，使用链接信息", state: -1)
        }
        let migratedChapters = try chaptersForSameTitleMigration(resolved)
        if let migratedChapters {
            pipeline.trace.recordDebug(sourceID: traceSourceID, message: "◇同名书籍迁移目录:\(migratedChapters.count)章")
        }
        let migratedProgress = try progressForSameTitleMigration(resolved, chapters: migratedChapters)
        let existingSameSourceBook = try existingSameSourceShelfBook(for: resolved.book)
        try repository.addShelfBook(resolved.book)
        if let migratedChapters {
            let savedChapterCount = try repository.saveShelfBookChapters(
                migratedChapters,
                bookID: resolved.book.id,
                sourceID: resolved.book.sourceID,
                cachedAt: Self.iso8601Now()
            )
            if savedChapterCount > 0 {
                pipeline.trace.recordDebug(sourceID: traceSourceID, message: "◇已保存目录:\(savedChapterCount)章")
            } else {
                pipeline.trace.recordDebug(sourceID: traceSourceID, message: "◇目录为空，暂未保存章节", state: -1)
            }
        }
        if let migratedProgress {
            _ = try repository.saveReaderProgress(migratedProgress)
            pipeline.trace.recordDebug(sourceID: traceSourceID, message: "◇已迁移阅读进度")
        }
        var callbackPlan: SourceCallbackPlan?
        var callbackExecutionResult: SourceCallbackExecutionResult?
        if let existingSameSourceBook {
            pipeline.trace.recordDebug(sourceID: traceSourceID, message: "◇详情页命中书架:\(existingSameSourceBook.title)")
        }
        if existingSameSourceBook == nil, let source = resolved.source {
            callbackPlan = SourceCallbackPlanner().plan(
                event: .addBookShelf,
                source: source,
                sourceID: resolved.book.sourceID,
                book: BookshelfSourceCallbackPlanner.bookPayload(resolved.book)
            )
            if let plan = callbackPlan {
                pipeline.trace.recordDebug(
                    sourceID: callbackTraceSourceID(for: plan),
                    message: "书源回调计划:\(plan.event.rawValue)"
                )
                callbackExecutionResult = SourceCallbackExecutor().execute(plan, trace: &pipeline.trace)
            }
        }
        pipeline.trace.recordDebug(sourceID: traceSourceID, message: "└加入书架完成:\(resolved.book.title)", state: 1000)
        return BookshelfSourceLinkAddResult(
            book: resolved.book,
            callbackPlan: callbackPlan,
            callbackExecutionResult: callbackExecutionResult,
            trace: traceDelta(from: traceStartIndex),
            isExisting: existingSameSourceBook != nil
        )
    }

    private func existingSameSourceShelfBook(for book: ShelfBook) throws -> ShelfBook? {
        guard let sourceID = book.sourceID.trimmedNilIfEmpty,
              let candidate = try repository.shelfBook(title: book.title, author: book.author)
        else {
            return nil
        }
        guard candidate.bookURL?.trimmedNilIfEmpty != book.bookURL?.trimmedNilIfEmpty else {
            return nil
        }
        let sourceKey = sourceID.bookshelfSourceLinkKey
        return candidate.sourceID.trimmedNilIfEmpty?.bookshelfSourceLinkKey == sourceKey ? candidate : nil
    }

    private mutating func chaptersForSameTitleMigration(_ resolved: ResolvedBookshelfSourceBook) throws -> [SourceChapter]? {
        guard let source = resolved.source,
              let bookURL = resolved.book.bookURL?.trimmedNilIfEmpty,
              let existing = try repository.shelfBook(title: resolved.book.title, author: resolved.book.author)
        else {
            return nil
        }
        guard existing.bookURL?.trimmedNilIfEmpty != bookURL else {
            return nil
        }
        return try pipeline.chapters(
            source: source,
            bookURL: bookURL,
            storedVariables: BookshelfRuleVariables.variables(
                bookVariable: resolved.book.variable,
                sourceVariable: resolved.book.sourceID.flatMap { try? repository.bookSourceVariable(sourceID: $0) }
            )
        )
    }

    private func sourceVariable(_ record: CompatibilityRepository.StoredBookSource) -> String? {
        (try? repository.bookSourceVariable(sourceID: record.storageID))
            ?? record.source.sourceURL.flatMap { try? repository.bookSourceVariable(sourceID: $0) }
    }

    private func progressForSameTitleMigration(
        _ resolved: ResolvedBookshelfSourceBook,
        chapters: [SourceChapter]?
    ) throws -> ReaderProgressEnvelope? {
        guard let chapters, !chapters.isEmpty,
              let bookURL = resolved.book.bookURL?.trimmedNilIfEmpty
        else {
            return nil
        }
        let resolver = ReaderProgressResumeResolver()
        let records = try repository.readerProgressRecords(
            bookTitle: resolved.book.title,
            author: resolved.book.author
        )
        guard let latestProgress = resolver.latestProgress(
            from: records,
            bookTitle: resolved.book.title,
            author: resolved.book.author
        ) else {
            return nil
        }
        let plan = resolver.plan(progress: latestProgress, chapters: chapters)
        return latestProgress
            .copyingBookIdentity(
                title: resolved.book.title,
                author: resolved.book.author,
                bookURL: bookURL
            )
            .copyingResumePlan(plan)
    }

    private func matchingSources(for target: BookshelfLinkTarget, mode: MatchingMode) throws -> [MatchedBookshelfSource] {
        let records = try repository.bookSourceRecords()
        var result = [MatchedBookshelfSource]()
        var seen = Set<String>()
        func append(_ record: CompatibilityRepository.StoredBookSource?, reason: String) {
            guard let record, seen.insert(record.storageID).inserted else {
                return
            }
            result.append(MatchedBookshelfSource(record: record, reason: reason))
        }
        if let origin = target.origin?.trimmedNilIfEmpty,
           let record = records.first(where: { matchesSource($0, id: origin) }) {
            switch mode {
            case .singleLink:
                append(record, reason: "内联origin")
            case .batchURLImport:
                if sourceCanAddBook(record, targetURL: target.url) {
                    append(record, reason: "内联origin")
                }
            }
        }

        if let baseURL = Self.baseURLString(for: target.url),
           let record = records.first(where: { $0.source.isEnabled && matchesSource($0, id: baseURL) }) {
            append(record, reason: "域名")
        }

        records
            .filter { $0.source.isEnabled }
            .sorted { left, right in
                let leftOrder = left.source.customOrder ?? Int.max
                let rightOrder = right.source.customOrder ?? Int.max
                if leftOrder != rightOrder {
                    return leftOrder < rightOrder
                }
                return (left.source.name ?? left.storageID) < (right.source.name ?? right.storageID)
            }
            .filter { record in
                sourceCanAddBook(record, targetURL: target.url)
            }
            .forEach { append($0, reason: "bookUrlPattern") }
        return result
    }

    private func sharedBookLinkFragments(in text: String) -> [String] {
        var fragments = [String]()
        var cursor = text.startIndex
        while cursor < text.endIndex {
            guard let range = Self.firstSupportedSchemeRange(in: text, from: cursor) else {
                break
            }
            var end = range.lowerBound
            while end < text.endIndex, !text[end].isWhitespace {
                end = text.index(after: end)
            }

            var rawURL = String(text[range.lowerBound..<end])
            let hadAndroidOptionComma = rawURL.hasSuffix(",")
            rawURL = Self.trimTrailingURLPunctuation(rawURL)
            var fragment = rawURL

            if hadAndroidOptionComma {
                var optionStart = end
                while optionStart < text.endIndex, text[optionStart].isWhitespace {
                    optionStart = text.index(after: optionStart)
                }
                if optionStart < text.endIndex,
                   text[optionStart] == "{",
                   let optionEnd = Self.jsonObjectEnd(in: text, from: optionStart) {
                    fragment += ", " + String(text[optionStart...optionEnd])
                    end = text.index(after: optionEnd)
                }
            }

            if !fragment.isEmpty {
                fragments.append(fragment)
            }
            cursor = end
        }
        return fragments
    }

    private static func firstSupportedSchemeRange(in text: String, from start: String.Index) -> Range<String.Index>? {
        let searchRange = start..<text.endIndex
        return ["https://", "http://", "read://", "readios://", "legado-ios://"]
            .compactMap { text.range(of: $0, options: [.caseInsensitive], range: searchRange) }
            .min { $0.lowerBound < $1.lowerBound }
    }

    private static func trimTrailingURLPunctuation(_ value: String) -> String {
        value.trimmingCharacters(in: CharacterSet(charactersIn: "，。；;、<>“”\"'()[]（）【】《》「」『』"))
            .trimmingCharacters(in: CharacterSet(charactersIn: ",."))
    }

    private static func jsonObjectEnd(in text: String, from start: String.Index) -> String.Index? {
        var depth = 0
        var inString = false
        var isEscaped = false
        var index = start
        while index < text.endIndex {
            let character = text[index]
            if inString {
                if isEscaped {
                    isEscaped = false
                } else if character == "\\" {
                    isEscaped = true
                } else if character == "\"" {
                    inString = false
                }
            } else {
                if character == "\"" {
                    inString = true
                } else if character == "{" {
                    depth += 1
                } else if character == "}" {
                    depth -= 1
                    if depth == 0 {
                        return index
                    }
                    if depth < 0 {
                        return nil
                    }
                }
            }
            index = text.index(after: index)
        }
        return nil
    }

    private func sourceCanAddBook(_ record: CompatibilityRepository.StoredBookSource, targetURL: URL) -> Bool {
        guard let pattern = record.source.raw["bookUrlPattern"]?.stringValue?.trimmedNilIfEmpty,
              pattern.uppercased() != "NONE"
        else {
            return false
        }
        return Self.matchesWholeString(targetURL.absoluteString, pattern: pattern)
    }

    private func matchesSource(_ record: CompatibilityRepository.StoredBookSource, id: String) -> Bool {
        let expected = id.trimmingCharacters(in: .whitespacesAndNewlines)
        return record.storageID.trimmingCharacters(in: .whitespacesAndNewlines) == expected
            || record.source.sourceURL?.trimmingCharacters(in: .whitespacesAndNewlines) == expected
    }

    private func callbackTraceSourceID(for plan: SourceCallbackPlan) -> String {
        plan.sourceID.trimmedNilIfEmpty
            ?? plan.sourceName.trimmedNilIfEmpty
            ?? plan.event.rawValue
    }

    private func sourceID(for record: CompatibilityRepository.StoredBookSource) -> String {
        record.source.sourceURL.trimmedNilIfEmpty ?? record.storageID
    }

    private func sourceID(for source: BookSourceEnvelope) -> String {
        source.sourceURL.trimmedNilIfEmpty ?? source.name.trimmedNilIfEmpty ?? "book-source"
    }

    private func traceSourceID(for target: BookshelfLinkTarget) -> String {
        target.origin.trimmedNilIfEmpty
            ?? Self.baseURLString(for: target.url)
            ?? target.url.host?.trimmedNilIfEmpty
            ?? "bookshelf-link"
    }

    private func traceDelta(from startIndex: Int) -> SourceTrace {
        guard startIndex < pipeline.trace.events.count else {
            return SourceTrace()
        }
        return SourceTrace(events: Array(pipeline.trace.events.dropFirst(startIndex)))
    }

    private static func baseURLString(for url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased() else {
            return nil
        }
        var result = "\(scheme)://\(host)"
        if let port = url.port {
            result += ":\(port)"
        }
        return result
    }

    private static func matchesWholeString(_ value: String, pattern: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return false
        }
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        return regex.firstMatch(in: value, range: range)?.range == range
    }

    private static func iso8601Now() -> String {
        ISO8601DateFormatter().string(from: Date())
    }
}

private struct ResolvedBookshelfSourceBook: Sendable {
    var book: ShelfBook
    var source: BookSourceEnvelope?

    init(book: ShelfBook, source: BookSourceEnvelope? = nil) {
        self.book = book
        self.source = source
    }
}

private struct MatchedBookshelfSource: Sendable {
    var record: CompatibilityRepository.StoredBookSource
    var reason: String
}

private extension Optional where Wrapped == String {
    var trimmedNilIfEmpty: String? {
        guard let value = self?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        return value
    }
}

private extension String {
    var trimmedNilIfEmpty: String? {
        let value = trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    var bookshelfSourceLinkKey: String {
        trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
