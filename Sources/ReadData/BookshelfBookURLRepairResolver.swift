import Foundation
import ReadSourceEngine

public struct BookshelfBookURLRepairResult: Sendable {
    public var book: ShelfBook
    public var trace: SourceTrace

    public init(book: ShelfBook, trace: SourceTrace) {
        self.book = book
        self.trace = trace
    }
}

public struct BookshelfBookURLRepairResolver<Transport: SourceTransport>: Sendable {
    public var repository: CompatibilityRepository
    public var pipeline: SourcePipeline<Transport>

    public init(repository: CompatibilityRepository, transport: Transport) {
        self.repository = repository
        self.pipeline = SourcePipeline(transport: transport)
    }

    public init(repository: CompatibilityRepository, pipeline: SourcePipeline<Transport>) {
        self.repository = repository
        self.pipeline = pipeline
    }

    public mutating func repairIfNeeded(_ book: ShelfBook) throws -> BookshelfBookURLRepairResult? {
        guard Self.needsRepair(book.bookURL) else {
            return nil
        }
        let traceSourceID = book.sourceID.trimmedNilIfEmpty ?? book.id
        let androidURL = Self.androidURLParts(book.bookURL)
        guard let sourceRecord = try bookSourceRecord(
            sourceID: androidURL?.origin ?? book.sourceID,
            sourceName: book.sourceName
        ) else {
            if let androidURL,
               let resolvedURL = SourceURLResolver.resolve(androidURL.url, bases: []),
               let resolvedURL = resolvedURL.trimmedNilIfEmpty,
               !Self.containsTemplate(resolvedURL) {
                let repaired = bookByReplacingURL(book, bookURL: resolvedURL)
                try repository.saveShelfBook(repaired)
                pipeline.trace.recordDebug(
                    sourceID: book.sourceID.trimmedNilIfEmpty ?? book.id,
                    message: "◇修复书籍链接内联选项",
                    state: 1000
                )
                return BookshelfBookURLRepairResult(book: repaired, trace: pipeline.trace)
            }
            pipeline.trace.recordDebug(
                sourceID: traceSourceID,
                message: "◇书籍链接需要修复，但未找到原书源",
                state: -1
            )
            return BookshelfBookURLRepairResult(book: book, trace: pipeline.trace)
        }

        let candidateBookURL = androidURL?.url ?? book.bookURL
        if Self.containsTemplate(candidateBookURL) == false,
           let resolvedURL = SourceURLResolver.resolve(candidateBookURL, bases: [sourceRecord.source.sourceURL]),
           let resolvedURL = resolvedURL.trimmedNilIfEmpty,
           resolvedURL != book.bookURL?.trimmingCharacters(in: .whitespacesAndNewlines),
           !Self.containsTemplate(resolvedURL) {
            let repaired = mergedBook(book, sourceRecord: sourceRecord, result: nil, bookURL: resolvedURL)
            try repository.saveShelfBook(repaired)
            pipeline.trace.recordDebug(
                sourceID: sourceRecord.source.sourceURL.trimmedNilIfEmpty ?? sourceRecord.storageID,
                message: androidURL == nil ? "◇修复书籍相对链接" : "◇修复书籍链接内联选项",
                state: 1000
            )
            return BookshelfBookURLRepairResult(book: repaired, trace: pipeline.trace)
        }

        let results: [SourceSearchResult]
        do {
            results = try pipeline.search(
                source: sourceRecord.source,
                keyword: book.title,
                storedVariables: sourceVariables(sourceRecord)
            )
        } catch {
            pipeline.trace.recordDebug(
                sourceID: sourceRecord.source.sourceURL.trimmedNilIfEmpty ?? sourceRecord.storageID,
                message: "◇书籍链接修复失败:\(error.localizedDescription)",
                state: -1
            )
            return BookshelfBookURLRepairResult(book: book, trace: pipeline.trace)
        }
        guard let result = bestResult(for: book, results: results),
              let repairedURL = result.bookURL?.trimmedNilIfEmpty,
              !Self.containsTemplate(repairedURL) else {
            pipeline.trace.recordDebug(
                sourceID: sourceRecord.source.sourceURL.trimmedNilIfEmpty ?? sourceRecord.storageID,
                message: "◇书籍链接修复失败:未搜索到可用详情链接",
                state: -1
            )
            return BookshelfBookURLRepairResult(book: book, trace: pipeline.trace)
        }
        let repaired = mergedBook(book, sourceRecord: sourceRecord, result: result, bookURL: repairedURL)
        try repository.saveShelfBook(repaired)
        return BookshelfBookURLRepairResult(book: repaired, trace: pipeline.trace)
    }

    public static func needsRepair(_ bookURL: String?) -> Bool {
        guard let bookURL = bookURL?.trimmingCharacters(in: .whitespacesAndNewlines), !bookURL.isEmpty else {
            return false
        }
        if androidURLParts(bookURL) != nil {
            return true
        }
        if containsTemplate(bookURL) {
            return true
        }
        guard let scheme = URLComponents(string: bookURL)?.scheme?.lowercased() else {
            return true
        }
        return !["http", "https", "file", "local"].contains(scheme)
    }

    private func bestResult(for book: ShelfBook, results: [SourceSearchResult]) -> SourceSearchResult? {
        let title = Self.normalized(book.title)
        let author = Self.normalized(book.author)
        return results.first {
            Self.normalized($0.name) == title && (author.isEmpty || Self.normalized($0.author) == author)
        } ?? results.first {
            Self.normalized($0.name) == title
        } ?? results.first
    }

    private func mergedBook(
        _ book: ShelfBook,
        sourceRecord: CompatibilityRepository.StoredBookSource,
        result: SourceSearchResult?,
        bookURL: String
    ) -> ShelfBook {
        ShelfBook(
            id: book.id,
            title: result?.name.trimmedNilIfEmpty ?? book.title,
            author: result?.author.trimmedNilIfEmpty ?? book.author,
            sourceID: sourceRecord.source.sourceURL.trimmedNilIfEmpty ?? sourceRecord.storageID,
            sourceName: sourceRecord.source.name.trimmedNilIfEmpty ?? book.sourceName,
            bookURL: bookURL,
            groupID: book.groupID,
            kind: result?.kind.trimmedNilIfEmpty ?? book.kind,
            coverURL: result?.coverURL.trimmedNilIfEmpty ?? book.coverURL,
            intro: result?.intro.trimmedNilIfEmpty ?? book.intro,
            wordCount: result?.wordCount.trimmedNilIfEmpty ?? book.wordCount,
            customCoverURL: book.customCoverURL,
            customIntro: book.customIntro,
            customTag: book.customTag,
            canUpdate: book.canUpdate,
            readConfig: book.readConfig,
            variable: book.variable,
            rawAndroidJSON: book.rawAndroidJSON,
            isPinned: book.isPinned,
            customOrder: book.customOrder,
            latestChapterTitle: result?.latestChapterTitle.trimmedNilIfEmpty ?? book.latestChapterTitle,
            updatedAt: book.updatedAt,
            lastReadAt: book.lastReadAt
        )
    }

    private func bookByReplacingURL(_ book: ShelfBook, bookURL: String) -> ShelfBook {
        ShelfBook(
            id: book.id,
            title: book.title,
            author: book.author,
            sourceID: book.sourceID,
            sourceName: book.sourceName,
            bookURL: bookURL,
            groupID: book.groupID,
            kind: book.kind,
            coverURL: book.coverURL,
            intro: book.intro,
            wordCount: book.wordCount,
            customCoverURL: book.customCoverURL,
            customIntro: book.customIntro,
            customTag: book.customTag,
            canUpdate: book.canUpdate,
            readConfig: book.readConfig,
            variable: book.variable,
            rawAndroidJSON: book.rawAndroidJSON,
            isPinned: book.isPinned,
            customOrder: book.customOrder,
            latestChapterTitle: book.latestChapterTitle,
            updatedAt: book.updatedAt,
            lastReadAt: book.lastReadAt
        )
    }

    private func bookSourceRecord(sourceID: String?, sourceName: String?) throws -> CompatibilityRepository.StoredBookSource? {
        let trimmedSourceID = sourceID?.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSourceName = sourceName?.trimmingCharacters(in: .whitespacesAndNewlines)
        return try repository.bookSourceRecords().first { record in
            trimmedSourceID.map {
                record.storageID.trimmingCharacters(in: .whitespacesAndNewlines) == $0
                    || record.source.sourceURL?.trimmingCharacters(in: .whitespacesAndNewlines) == $0
            } == true
                || trimmedSourceName.map { record.source.name?.trimmingCharacters(in: .whitespacesAndNewlines) == $0 } == true
        }
    }

    private func sourceVariables(_ sourceRecord: CompatibilityRepository.StoredBookSource) -> [String: String] {
        let variable = (try? repository.bookSourceVariable(sourceID: sourceRecord.storageID))
            ?? sourceRecord.source.sourceURL.flatMap { try? repository.bookSourceVariable(sourceID: $0) }
        return BookshelfRuleVariables.variables(bookVariable: nil, sourceVariable: variable)
    }

    private static func containsTemplate(_ value: String?) -> Bool {
        guard let value else {
            return false
        }
        return value.contains("{{")
            || value.contains("}}")
            || value.localizedCaseInsensitiveContains("%7B%7B")
            || value.localizedCaseInsensitiveContains("%7D%7D")
    }

    private static func androidURLParts(_ value: String?) -> (url: String, origin: String?)? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        var index = value.startIndex
        while index < value.endIndex {
            defer {
                index = value.index(after: index)
            }
            guard value[index] == "," else {
                continue
            }
            var next = value.index(after: index)
            while next < value.endIndex, value[next].isWhitespace {
                next = value.index(after: next)
            }
            guard next < value.endIndex, value[next] == "{" else {
                continue
            }
            let url = String(value[..<index]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !url.isEmpty else {
                continue
            }
            return (url: url, origin: androidURLSourceOrigin(String(value[next...])))
        }
        return nil
    }

    private static func androidURLSourceOrigin(_ option: String) -> String? {
        guard
            let data = option.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return nil
        }
        for key in ["origin", "bookSourceUrl", "sourceUrl", "sourceID"] {
            if let value = object[key] as? String, let trimmed = Optional(value).trimmedNilIfEmpty {
                return trimmed
            }
        }
        return nil
    }

    private static func normalized(_ value: String?) -> String {
        value?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .lowercased() ?? ""
    }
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
}
