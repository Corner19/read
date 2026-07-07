import Foundation
import ReadCompatibility
import ReadSourceEngine

public struct BookshelfSourceCallbackPlanner: Sendable {
    public init() {}

    public func plan(
        event: SourceCallbackEvent,
        sourceRecords: [CompatibilityRepository.StoredBookSource],
        book: ShelfBook,
        chapter: JSONValue? = nil,
        result: String? = nil
    ) -> SourceCallbackPlan? {
        guard let sourceRecord = sourceRecord(for: book, in: sourceRecords) else {
            return nil
        }
        return plan(event: event, sourceRecord: sourceRecord, book: book, chapter: chapter, result: result)
    }

    public func plan(
        event: SourceCallbackEvent,
        sourceRecord: CompatibilityRepository.StoredBookSource,
        book: ShelfBook,
        chapter: JSONValue? = nil,
        result: String? = nil
    ) -> SourceCallbackPlan? {
        SourceCallbackPlanner().plan(
            event: event,
            source: sourceRecord.source,
            sourceID: sourceRecord.source.sourceURL?.trimmedNilIfEmpty ?? sourceRecord.storageID,
            book: Self.bookPayload(book),
            chapter: chapter,
            result: result
        )
    }

    public func sourcePlan(
        event: SourceCallbackEvent,
        sourceRecord: CompatibilityRepository.StoredBookSource,
        result: String? = nil
    ) -> SourceCallbackPlan? {
        SourceCallbackPlanner().plan(
            event: event,
            source: sourceRecord.source,
            sourceID: sourceRecord.source.sourceURL?.trimmedNilIfEmpty ?? sourceRecord.storageID,
            result: result
        )
    }

    public func sourceRecord(
        for book: ShelfBook,
        in sourceRecords: [CompatibilityRepository.StoredBookSource]
    ) -> CompatibilityRepository.StoredBookSource? {
        let sourceID = book.sourceID?.trimmedNilIfEmpty
        let sourceName = book.sourceName?.trimmedNilIfEmpty
        return sourceRecords.first { record in
            sourceID.map { id in
                record.storageID.trimmedNilIfEmpty == id
                    || record.source.sourceURL?.trimmedNilIfEmpty == id
            } == true
                || sourceName.map { record.source.name?.trimmedNilIfEmpty == $0 } == true
        }
    }

    public static func bookPayload(_ book: ShelfBook) -> JSONValue {
        var object = book.rawAndroidJSON?.objectValue ?? [:]
        let tocURL = BookshelfAndroidRawJSON.tocURL(from: book.rawAndroidJSON)
        object["name"] = .string(book.title)
        setString(&object, key: "bookUrl", value: book.bookURL ?? object["bookUrl"]?.textValue ?? "")
        setString(&object, key: "tocUrl", value: tocURL ?? object["tocUrl"]?.textValue ?? "")
        setString(&object, key: "origin", value: book.sourceID ?? object["origin"]?.textValue ?? "")
        setString(&object, key: "originName", value: book.sourceName ?? object["originName"]?.textValue ?? "")
        setOptionalString(&object, key: "author", value: book.author)
        setOptionalString(&object, key: "kind", value: book.kind)
        setOptionalString(&object, key: "coverUrl", value: book.coverURL)
        setOptionalString(&object, key: "intro", value: book.intro)
        setOptionalString(&object, key: "wordCount", value: book.wordCount)
        setOptionalString(&object, key: "customCoverUrl", value: book.customCoverURL)
        setOptionalString(&object, key: "customIntro", value: book.customIntro)
        setOptionalString(&object, key: "customTag", value: book.customTag)
        setOptionalString(&object, key: "latestChapterTitle", value: book.latestChapterTitle)
        setOptionalString(&object, key: "durChapterTime", value: book.lastReadAt)
        if let canUpdate = book.canUpdate {
            object["canUpdate"] = .bool(canUpdate)
        }
        if book.customOrder != 0 {
            object["order"] = .number(Double(book.customOrder))
        }
        if let readConfig = book.readConfig {
            object["readConfig"] = readConfig
        }
        if let variable = book.variable {
            object["variable"] = variable
        }
        return .object(object)
    }

    public static func chapterPayload(_ chapter: SourceChapter, bookURL: String? = nil) -> JSONValue {
        var object: [String: JSONValue] = [
            "title": .string(chapter.title),
            "url": .string(chapter.url ?? ""),
            "baseUrl": .string(chapter.baseURL ?? ""),
            "index": .number(Double(chapter.order)),
            "order": .number(Double(chapter.order)),
            "isVolume": .bool(chapter.isVolume),
            "isVip": .bool(chapter.isVIP),
            "isPay": .bool(chapter.isPay)
        ]
        setOptionalString(&object, key: "bookUrl", value: bookURL)
        setOptionalString(&object, key: "tag", value: chapter.tag)
        setOptionalString(&object, key: "wordCount", value: chapter.wordCount)
        setOptionalString(&object, key: "imgUrl", value: chapter.imageURL)
        if let variable = chapter.variable {
            object["variable"] = variable
        }
        return .object(object)
    }

    private static func setOptionalString(_ object: inout [String: JSONValue], key: String, value: String?) {
        guard let value = value.trimmedNilIfEmpty else {
            return
        }
        setString(&object, key: key, value: value)
    }

    private static func setString(_ object: inout [String: JSONValue], key: String, value: String) {
        object[key] = .string(value)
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
