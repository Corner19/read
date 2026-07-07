import Foundation
import GRDB
import ReadCompatibility
import ReadPurify
import ReadSourceEngine
import ReadSpeech

public struct CompatibilityRepository: Sendable {
    public let queue: DatabaseQueue

    public init(queue: DatabaseQueue) {
        self.queue = queue
    }

    public struct StoredBookSource: Equatable, Sendable {
        public var storageID: String
        public var source: BookSourceEnvelope

        public init(storageID: String, source: BookSourceEnvelope) {
            self.storageID = storageID
            self.source = source
        }
    }

    public struct StoredTtsEngine: Equatable, Sendable {
        public var storageID: String
        public var engine: TtsEngineConfig

        public init(storageID: String, engine: TtsEngineConfig) {
            self.storageID = storageID
            self.engine = engine
        }
    }

    public struct StoredReplaceRule: Equatable, Sendable {
        public var storageID: String
        public var rule: ReplaceRule

        public init(storageID: String, rule: ReplaceRule) {
            self.storageID = storageID
            self.rule = rule
        }
    }

    public func saveBookSource(_ source: BookSourceEnvelope, storageID: String? = nil) throws -> String {
        let id = storageID ?? bookSourceStorageID(source)
        let rawJSON = try jsonString(source.exportedData())
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO book_sources (id, name, source_url, raw_json, updated_at)
                    VALUES (?, ?, ?, ?, CURRENT_TIMESTAMP)
                    ON CONFLICT(id) DO UPDATE SET
                        name = excluded.name,
                        source_url = excluded.source_url,
                        raw_json = excluded.raw_json,
                        updated_at = CURRENT_TIMESTAMP
                    """,
                arguments: [id, source.name, source.sourceURL, rawJSON]
            )
        }
        return id
    }

    public func saveBookSourceKeepingBoth(_ source: BookSourceEnvelope) throws -> String {
        try saveBookSource(source, storageID: uniqueBookSourceStorageID(for: source))
    }

    public func bookSource(id: String) throws -> BookSourceEnvelope? {
        try queue.read { db in
            guard let rawJSON = try String.fetchOne(
                db,
                sql: "SELECT raw_json FROM book_sources WHERE id = ?",
                arguments: [id]
            ) else {
                return nil
            }
            return try BookSourceEnvelope(data: Data(rawJSON.utf8))
        }
    }

    public func bookSources() throws -> [BookSourceEnvelope] {
        try bookSourceRecords().map(\.source)
    }

    public func bookSourceRecords() throws -> [StoredBookSource] {
        try queue.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: "SELECT id, raw_json FROM book_sources ORDER BY name, id"
            )
            return try rows.enumerated().map { item in
                let row = item.element
                let id: String = row["id"]
                let rawJSON: String = row["raw_json"]
                return (
                    index: item.offset,
                    record: StoredBookSource(
                        storageID: id,
                        source: try BookSourceEnvelope(data: Data(rawJSON.utf8))
                    )
                )
            }
            .sorted { left, right in
                let leftOrder = left.record.source.customOrder ?? left.index
                let rightOrder = right.record.source.customOrder ?? right.index
                if leftOrder != rightOrder {
                    return leftOrder < rightOrder
                }
                if left.record.source.name != right.record.source.name {
                    return (left.record.source.name ?? "") < (right.record.source.name ?? "")
                }
                return left.record.storageID < right.record.storageID
            }
            .map(\.record)
        }
    }

    private func bookSourceRecord(matching id: String) throws -> StoredBookSource? {
        let trimmedID = id.trimmingCharacters(in: .whitespacesAndNewlines)
        return try bookSourceRecords().first { record in
            record.storageID == id
                || record.storageID == trimmedID
                || record.source.sourceURL == id
                || record.source.sourceURL == trimmedID
        }
    }

    public func deleteBookSource(id: String) throws {
        let target = try bookSourceRecord(matching: id)
        let sourceIDs = sourceCleanupIDs(requestedID: id, target: target)
        for sourceID in sourceIDs {
            try clearSourceSwitchScores(sourceID: sourceID)
            try saveBookSourceVariable(sourceID: sourceID, variable: nil)
        }
        try clearSourceSearchHits(sourceIDs: sourceIDs)
        try queue.write { db in
            try db.execute(
                sql: "DELETE FROM book_sources WHERE id = ?",
                arguments: [target?.storageID ?? id]
            )
        }
    }

    private func sourceCleanupIDs(requestedID: String, target: StoredBookSource?) -> [String] {
        var seen = Set<String>()
        return [
            requestedID,
            target?.storageID,
            target?.source.sourceURL
        ]
        .compactMap { $0.flatMap(trimmedNonEmpty(_:)) }
        .filter { seen.insert($0).inserted }
    }

    private func clearSourceSearchHits(sourceIDs: [String]) throws {
        let ids = sourceIDs.compactMap(trimmedNonEmpty(_:))
        guard !ids.isEmpty else {
            return
        }
        let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ", ")
        try queue.write { db in
            try db.execute(
                sql: "DELETE FROM source_search_hits WHERE source_id IN (\(placeholders))",
                arguments: StatementArguments(ids)
            )
        }
    }

    public func setBookSourceEnabled(id: String, enabled: Bool) throws {
        guard var target = try bookSourceRecord(matching: id) else {
            throw CompatibilityRepositoryError.bookSourceNotFound(id)
        }
        target.source.raw["enabled"] = .bool(enabled)
        _ = try saveBookSource(target.source, storageID: target.storageID)
    }

    public func setBookSourceExploreEnabled(id: String, enabled: Bool) throws {
        guard var target = try bookSourceRecord(matching: id) else {
            throw CompatibilityRepositoryError.bookSourceNotFound(id)
        }
        target.source.raw["enabledExplore"] = .bool(enabled)
        _ = try saveBookSource(target.source, storageID: target.storageID)
    }

    public func moveBookSource(id: String, placement: BookSourceOrderPlacement) throws -> Int {
        guard let target = try bookSourceRecord(matching: id) else {
            throw CompatibilityRepositoryError.bookSourceNotFound(id)
        }
        let movedOrders = try moveBookSources(ids: [id], placement: placement)
        return movedOrders[target.storageID] ?? target.source.customOrder ?? 0
    }

    public func moveBookSources(ids: [String], placement: BookSourceOrderPlacement) throws -> [String: Int] {
        let requestedIDs = ids.compactMap(trimmedNonEmpty(_:))
        guard !requestedIDs.isEmpty else {
            return [:]
        }
        let records = try bookSourceRecords()
        let indexedRecords = records.enumerated().map { item in
            (index: item.offset, record: item.element)
        }
        func sourceOrder(_ item: (index: Int, record: StoredBookSource)) -> Int {
            item.record.source.customOrder ?? item.index
        }
        func matches(_ record: StoredBookSource, id: String) -> Bool {
            let trimmedID = id.trimmingCharacters(in: .whitespacesAndNewlines)
            return record.storageID == id
                || record.storageID == trimmedID
                || record.source.sourceURL == id
                || record.source.sourceURL?.trimmingCharacters(in: .whitespacesAndNewlines) == trimmedID
        }
        var seenStorageIDs = Set<String>()
        var targets = [(index: Int, record: StoredBookSource)]()
        for id in requestedIDs {
            guard let target = indexedRecords.first(where: { matches($0.record, id: id) }) else {
                throw CompatibilityRepositoryError.bookSourceNotFound(id)
            }
            guard seenStorageIDs.insert(target.record.storageID).inserted else {
                continue
            }
            targets.append(target)
        }
        let orders = indexedRecords.map { sourceOrder($0) }
        let newOrder: Int
        switch placement {
        case .top:
            newOrder = (orders.min() ?? 0) - 1
        case .bottom:
            newOrder = (orders.max() ?? 0) + 1
        }
        let sortedTargets = targets.sorted { left, right in
            let leftOrder = sourceOrder(left)
            let rightOrder = sourceOrder(right)
            if leftOrder != rightOrder {
                return leftOrder < rightOrder
            }
            return left.index < right.index
        }
        var movedOrders = [String: Int]()
        for (index, target) in sortedTargets.enumerated() {
            let targetOrder = placement == .top ? newOrder - index : newOrder + index
            var source = target.record.source
            source.raw["customOrder"] = .number(Double(targetOrder))
            _ = try saveBookSource(source, storageID: target.record.storageID)
            movedOrders[target.record.storageID] = targetOrder
        }
        return movedOrders
    }

    public func applyBookSourceCheckResult(
        _ result: BookSourceCheckResult,
        storageID: String? = nil,
        writesSourceComment: Bool = false
    ) throws -> BookSourceCheckApplicationPlan? {
        let id = storageID ?? result.sourceID
        guard let source = try bookSource(id: id) else {
            return nil
        }
        let plan = BookSourceCheckResultApplier().applicationPlan(
            source: source,
            result: result,
            writesSourceComment: writesSourceComment
        )
        _ = try saveBookSource(plan.updatedSource, storageID: id)
        return plan
    }

    public func saveTtsEngine(_ engine: TtsEngineConfig, storageID: String? = nil) throws -> String {
        let id = storageID ?? ttsEngineStorageID(engine)
        let rawJSON = try jsonString(engine.exportedData())
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO tts_engines (id, name, raw_json, updated_at)
                    VALUES (?, ?, ?, CURRENT_TIMESTAMP)
                    ON CONFLICT(id) DO UPDATE SET
                        name = excluded.name,
                        raw_json = excluded.raw_json,
                        updated_at = CURRENT_TIMESTAMP
                    """,
                arguments: [id, engine.name, rawJSON]
            )
        }
        return id
    }

    public func saveTtsEngineKeepingBoth(_ engine: TtsEngineConfig) throws -> String {
        try saveTtsEngine(engine, storageID: uniqueTtsEngineStorageID(for: engine))
    }

    public func ttsEngine(id: String) throws -> TtsEngineConfig? {
        try queue.read { db in
            guard let rawJSON = try String.fetchOne(
                db,
                sql: "SELECT raw_json FROM tts_engines WHERE id = ?",
                arguments: [id]
            ) else {
                return nil
            }
            return try TtsEngineConfig(data: Data(rawJSON.utf8))
        }
    }

    public func ttsEngines() throws -> [TtsEngineConfig] {
        try ttsEngineRecords().map(\.engine)
    }

    public func ttsEngineRecords() throws -> [StoredTtsEngine] {
        try queue.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: "SELECT id, raw_json FROM tts_engines ORDER BY name, id"
            )
            return try rows.map { row in
                let id: String = row["id"]
                let rawJSON: String = row["raw_json"]
                return StoredTtsEngine(storageID: id, engine: try TtsEngineConfig(data: Data(rawJSON.utf8)))
            }
        }
    }

    public func deleteTtsEngine(id: String) throws {
        try queue.write { db in
            try db.execute(
                sql: "DELETE FROM tts_engines WHERE id = ?",
                arguments: [id]
            )
        }
    }

    public func saveReplaceRule(_ rule: ReplaceRule, storageID: String? = nil) throws -> String {
        let id = storageID ?? replaceRuleStorageID(rule)
        let rawJSON = try jsonString(rule.exportedData())
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO replace_rules (id, name, rule_order, enabled, raw_json, updated_at)
                    VALUES (?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
                    ON CONFLICT(id) DO UPDATE SET
                        name = excluded.name,
                        rule_order = excluded.rule_order,
                        enabled = excluded.enabled,
                        raw_json = excluded.raw_json,
                        updated_at = CURRENT_TIMESTAMP
                    """,
                arguments: [id, rule.name, rule.order, rule.isEnabled ? 1 : 0, rawJSON]
            )
        }
        return id
    }

    public func saveReplaceRuleKeepingBoth(_ rule: ReplaceRule) throws -> String {
        try saveReplaceRule(rule, storageID: uniqueReplaceRuleStorageID(for: rule))
    }

    public func saveReplaceRules(_ rules: [ReplaceRule]) throws -> [String] {
        try rules.map { try saveReplaceRule($0) }
    }

    public func replaceRule(id: String) throws -> ReplaceRule? {
        try queue.read { db in
            guard let rawJSON = try String.fetchOne(
                db,
                sql: "SELECT raw_json FROM replace_rules WHERE id = ?",
                arguments: [id]
            ) else {
                return nil
            }
            return try JSONDecoder().decode(ReplaceRule.self, from: Data(rawJSON.utf8))
        }
    }

    public func replaceRules() throws -> [ReplaceRule] {
        try replaceRuleRecords().map(\.rule)
    }

    public func replaceRuleRecords() throws -> [StoredReplaceRule] {
        try queue.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: "SELECT id, raw_json FROM replace_rules ORDER BY rule_order, name, id"
            )
            return try rows.map { row in
                let id: String = row["id"]
                let rawJSON: String = row["raw_json"]
                return StoredReplaceRule(
                    storageID: id,
                    rule: try JSONDecoder().decode(ReplaceRule.self, from: Data(rawJSON.utf8))
                )
            }
        }
    }

    public func deleteReplaceRule(id: String) throws {
        try queue.write { db in
            try db.execute(
                sql: "DELETE FROM replace_rules WHERE id = ?",
                arguments: [id]
            )
        }
    }

    private func bookSourceStorageID(_ source: BookSourceEnvelope) -> String {
        source.sourceURL ?? source.name ?? "book-source"
    }

    private func ttsEngineStorageID(_ engine: TtsEngineConfig) -> String {
        engine.id
    }

    private func replaceRuleStorageID(_ rule: ReplaceRule) -> String {
        rule.id
    }

    private func uniqueBookSourceStorageID(for source: BookSourceEnvelope) throws -> String {
        try uniqueStorageID(base: bookSourceStorageID(source)) { try bookSource(id: $0) != nil }
    }

    private func uniqueTtsEngineStorageID(for engine: TtsEngineConfig) throws -> String {
        try uniqueStorageID(base: ttsEngineStorageID(engine)) { try ttsEngine(id: $0) != nil }
    }

    private func uniqueReplaceRuleStorageID(for rule: ReplaceRule) throws -> String {
        try uniqueStorageID(base: replaceRuleStorageID(rule)) { try replaceRule(id: $0) != nil }
    }

    private func uniqueStorageID(base: String, exists: (String) throws -> Bool) throws -> String {
        if try !exists(base) {
            return base
        }

        var index = 2
        while true {
            let candidate = "\(base)#import-copy-\(index)"
            if try !exists(candidate) {
                return candidate
            }
            index += 1
        }
    }

    public func saveReaderAppearance(_ appearance: ReaderAppearanceEnvelope) throws -> String {
        let id = appearance.id
        let rawJSON = try jsonString(appearance.exportedData())
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO reader_appearance_configs (id, kind, name, raw_json, updated_at)
                    VALUES (?, ?, ?, ?, CURRENT_TIMESTAMP)
                    ON CONFLICT(id) DO UPDATE SET
                        kind = excluded.kind,
                        name = excluded.name,
                        raw_json = excluded.raw_json,
                        updated_at = CURRENT_TIMESTAMP
                    """,
                arguments: [id, appearance.kind.rawValue, appearance.name, rawJSON]
            )
        }
        return id
    }

    public func readerAppearance(id: String) throws -> ReaderAppearanceEnvelope? {
        try queue.read { db in
            guard let row = try Row.fetchOne(
                db,
                sql: "SELECT kind, raw_json FROM reader_appearance_configs WHERE id = ?",
                arguments: [id]
            ) else {
                return nil
            }
            let kindRaw: String = row["kind"]
            let rawJSON: String = row["raw_json"]
            return try ReaderAppearanceEnvelope(
                data: Data(rawJSON.utf8),
                kind: ReaderAppearanceKind(rawValue: kindRaw) ?? .theme
            )
        }
    }

    public func readerAppearances(kind: ReaderAppearanceKind? = nil) throws -> [ReaderAppearanceEnvelope] {
        try queue.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT kind, raw_json FROM reader_appearance_configs
                    \(kind == nil ? "" : "WHERE kind = ?")
                    ORDER BY kind, name, id
                    """,
                arguments: kind.map { [$0.rawValue] } ?? []
            )
            return try rows.map { row in
                let kindRaw: String = row["kind"]
                let rawJSON: String = row["raw_json"]
                return try ReaderAppearanceEnvelope(
                    data: Data(rawJSON.utf8),
                    kind: ReaderAppearanceKind(rawValue: kindRaw) ?? .theme
                )
            }
        }
    }

    public func deleteReaderAppearance(id: String) throws {
        try queue.write { db in
            try db.execute(sql: "DELETE FROM reader_appearance_configs WHERE id = ?", arguments: [id])
        }
    }

    public func saveReaderFontAsset(_ asset: ReaderFontAsset) throws -> String {
        let rawJSON = try jsonString(RoundTrip.encodeObject(asset.raw))
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO reader_font_assets (
                        id, display_name, file_name, format, content_type,
                        body_base64, byte_count, raw_json, updated_at
                    )
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
                    ON CONFLICT(id) DO UPDATE SET
                        display_name = excluded.display_name,
                        file_name = excluded.file_name,
                        format = excluded.format,
                        content_type = excluded.content_type,
                        body_base64 = excluded.body_base64,
                        byte_count = excluded.byte_count,
                        raw_json = excluded.raw_json,
                        updated_at = CURRENT_TIMESTAMP
                    """,
                arguments: [
                    asset.id,
                    asset.displayName,
                    asset.fileName,
                    asset.format.rawValue,
                    asset.contentType,
                    asset.data.base64EncodedString(),
                    asset.byteCount,
                    rawJSON
                ]
            )
        }
        return asset.id
    }

    public func readerFontAsset(id: String) throws -> ReaderFontAsset? {
        try queue.read { db in
            guard let row = try Row.fetchOne(db, sql: "SELECT * FROM reader_font_assets WHERE id = ?", arguments: [id]) else {
                return nil
            }
            return try readerFontAsset(row: row)
        }
    }

    public func readerFontAssets() throws -> [ReaderFontAsset] {
        try queue.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT * FROM reader_font_assets
                    ORDER BY display_name COLLATE NOCASE ASC, file_name COLLATE NOCASE ASC, id ASC
                    """
            )
            return try rows.map(readerFontAsset(row:))
        }
    }

    public func deleteReaderFontAsset(id: String) throws {
        try queue.write { db in
            try db.execute(sql: "DELETE FROM reader_font_assets WHERE id = ?", arguments: [id])
        }
    }

    public func saveReaderBookmark(_ bookmark: ReaderBookmarkEnvelope) throws -> String {
        let id = bookmark.id
        let rawJSON = try jsonString(bookmark.exportedData())
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO reader_bookmarks (
                        id, book_title, book_author, chapter_index, chapter_position,
                        chapter_name, raw_json, updated_at
                    )
                    VALUES (?, ?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
                    ON CONFLICT(id) DO UPDATE SET
                        book_title = excluded.book_title,
                        book_author = excluded.book_author,
                        chapter_index = excluded.chapter_index,
                        chapter_position = excluded.chapter_position,
                        chapter_name = excluded.chapter_name,
                        raw_json = excluded.raw_json,
                        updated_at = CURRENT_TIMESTAMP
                    """,
                arguments: [
                    id,
                    bookmark.bookTitle,
                    bookmark.bookAuthor,
                    bookmark.chapterIndex,
                    bookmark.chapterPosition,
                    bookmark.chapterName,
                    rawJSON
                ]
            )
        }
        return id
    }

    public func readerBookmarks(bookTitle: String? = nil, author: String? = nil) throws -> [ReaderBookmarkEnvelope] {
        try queue.read { db in
            let filter: (String, [String])
            switch (bookTitle, author) {
            case (.some(let title), .some(let author)):
                filter = ("WHERE book_title = ? AND book_author = ?", [title, author])
            case (.some(let title), .none):
                filter = ("WHERE book_title = ?", [title])
            case (.none, .some(let author)):
                filter = ("WHERE book_author = ?", [author])
            case (.none, .none):
                filter = ("", [])
            }
            let rows = try String.fetchAll(
                db,
                sql: """
                    SELECT raw_json FROM reader_bookmarks
                    \(filter.0)
                    ORDER BY book_title, book_author, chapter_index, chapter_position, id
                    """,
                arguments: StatementArguments(filter.1)
            )
            return try rows.map { try ReaderBookmarkEnvelope(data: Data($0.utf8)) }
        }
    }

    public func deleteReaderBookmarks(ids: Set<String>) throws {
        guard !ids.isEmpty else {
            return
        }
        try queue.write { db in
            for id in ids {
                try db.execute(sql: "DELETE FROM reader_bookmarks WHERE id = ?", arguments: [id])
            }
        }
    }

    public func saveReaderProgress(_ progress: ReaderProgressEnvelope) throws -> String {
        let id = progress.id
        let rawJSON = try jsonString(progress.exportedData())
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO reader_progress (
                        id, book_title, book_author, chapter_index, chapter_position,
                        chapter_title, read_at, raw_json, updated_at
                    )
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
                    ON CONFLICT(id) DO UPDATE SET
                        book_title = excluded.book_title,
                        book_author = excluded.book_author,
                        chapter_index = excluded.chapter_index,
                        chapter_position = excluded.chapter_position,
                        chapter_title = excluded.chapter_title,
                        read_at = excluded.read_at,
                        raw_json = excluded.raw_json,
                        updated_at = CURRENT_TIMESTAMP
                    """,
                arguments: [
                    id,
                    progress.bookTitle,
                    progress.bookAuthor,
                    progress.chapterIndex,
                    progress.chapterPosition,
                    progress.chapterTitle,
                    progress.readAt,
                    rawJSON
                ]
            )
        }
        return id
    }

    @discardableResult
    public func deleteReaderProgress(id: String) throws -> Bool {
        let trimmedID = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty else {
            return false
        }
        return try queue.write { db in
            let before = try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM reader_progress WHERE id = ?",
                arguments: [trimmedID]
            ) ?? 0
            try db.execute(sql: "DELETE FROM reader_progress WHERE id = ?", arguments: [trimmedID])
            return before > 0
        }
    }

    public func readerProgressRecords(bookTitle: String? = nil, author: String? = nil) throws -> [ReaderProgressEnvelope] {
        try queue.read { db in
            let filter: (String, [String])
            switch (bookTitle, author) {
            case (.some(let title), .some(let author)):
                filter = ("WHERE book_title = ? AND book_author = ?", [title, author])
            case (.some(let title), .none):
                filter = ("WHERE book_title = ?", [title])
            case (.none, .some(let author)):
                filter = ("WHERE book_author = ?", [author])
            case (.none, .none):
                filter = ("", [])
            }
            let rows = try String.fetchAll(
                db,
                sql: """
                    SELECT raw_json FROM reader_progress
                    \(filter.0)
                    ORDER BY book_title, book_author, chapter_index, chapter_position, id
                    """,
                arguments: StatementArguments(filter.1)
            )
            return try rows.map { try ReaderProgressEnvelope(data: Data($0.utf8)) }
        }
    }

    public func saveTextTocRule(_ rule: TextTocRuleEnvelope) throws -> String {
        let id = rule.id
        let rawJSON = try jsonString(rule.exportedData())
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO text_toc_rules (
                        id, name, rule, example, serial_number, enabled, raw_json, updated_at
                    )
                    VALUES (?, ?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
                    ON CONFLICT(id) DO UPDATE SET
                        name = excluded.name,
                        rule = excluded.rule,
                        example = excluded.example,
                        serial_number = excluded.serial_number,
                        enabled = excluded.enabled,
                        raw_json = excluded.raw_json,
                        updated_at = CURRENT_TIMESTAMP
                    """,
                arguments: [
                    id,
                    rule.name,
                    rule.rule,
                    rule.example,
                    rule.serialNumber,
                    rule.isEnabled ? 1 : 0,
                    rawJSON
                ]
            )
        }
        return id
    }

    public func textTocRules(enabledOnly: Bool = false) throws -> [TextTocRuleEnvelope] {
        try queue.read { db in
            let rows = try String.fetchAll(
                db,
                sql: """
                    SELECT raw_json FROM text_toc_rules
                    \(enabledOnly ? "WHERE enabled = 1" : "")
                    ORDER BY serial_number, name, id
                    """
            )
            return try rows.map { try TextTocRuleEnvelope(data: Data($0.utf8)) }
        }
    }

    public func textTocRule(id: String) throws -> TextTocRuleEnvelope? {
        try queue.read { db in
            guard let rawJSON = try String.fetchOne(
                db,
                sql: "SELECT raw_json FROM text_toc_rules WHERE id = ?",
                arguments: [id]
            ) else {
                return nil
            }
            return try TextTocRuleEnvelope(data: Data(rawJSON.utf8))
        }
    }

    public func deleteTextTocRule(id: String) throws {
        try queue.write { db in
            try db.execute(
                sql: "DELETE FROM text_toc_rules WHERE id = ?",
                arguments: [id]
            )
        }
    }

    public func saveDictionaryRule(_ rule: DictionaryRuleEnvelope) throws -> String {
        let id = rule.id
        let rawJSON = try jsonString(rule.exportedData())
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO dictionary_rules (
                        id, name, url_rule, show_rule, sort_number, enabled, raw_json, updated_at
                    )
                    VALUES (?, ?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
                    ON CONFLICT(id) DO UPDATE SET
                        name = excluded.name,
                        url_rule = excluded.url_rule,
                        show_rule = excluded.show_rule,
                        sort_number = excluded.sort_number,
                        enabled = excluded.enabled,
                        raw_json = excluded.raw_json,
                        updated_at = CURRENT_TIMESTAMP
                    """,
                arguments: [
                    id,
                    rule.name,
                    rule.urlRule,
                    rule.showRule,
                    rule.sortNumber,
                    rule.isEnabled ? 1 : 0,
                    rawJSON
                ]
            )
        }
        return id
    }

    public func dictionaryRules(enabledOnly: Bool = false) throws -> [DictionaryRuleEnvelope] {
        try queue.read { db in
            let rows = try String.fetchAll(
                db,
                sql: """
                    SELECT raw_json FROM dictionary_rules
                    \(enabledOnly ? "WHERE enabled = 1" : "")
                    ORDER BY sort_number, name, id
                    """
            )
            return try rows.map { try DictionaryRuleEnvelope(data: Data($0.utf8)) }
        }
    }

    public func saveSearchHistory(_ history: SearchHistoryEnvelope) throws -> String {
        let id = history.id
        let rawJSON = try jsonString(history.exportedData())
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO search_history_entries (
                        id, keyword, source_id, source_name, searched_at, raw_json, updated_at
                    )
                    VALUES (?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
                    ON CONFLICT(id) DO UPDATE SET
                        keyword = excluded.keyword,
                        source_id = excluded.source_id,
                        source_name = excluded.source_name,
                        searched_at = excluded.searched_at,
                        raw_json = excluded.raw_json,
                        updated_at = CURRENT_TIMESTAMP
                    """,
                arguments: [
                    id,
                    history.keyword,
                    history.sourceID,
                    history.sourceName,
                    history.searchedAt,
                    rawJSON
                ]
            )
        }
        return id
    }

    public func recordSearchKeyword(
        _ keyword: String,
        lastUseTime: Int64? = nil
    ) throws -> String? {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }
        let resolvedLastUseTime = lastUseTime ?? Self.unixMillisecondsNow()
        return try queue.write { db in
            let existing = try Row.fetchOne(
                db,
                sql: """
                    SELECT id, raw_json FROM search_history_entries
                    WHERE keyword = ?
                    ORDER BY searched_at DESC, updated_at DESC, id
                    LIMIT 1
                    """,
                arguments: [trimmed]
            )
            let existingID: String? = existing.map { row in row["id"] }
            let id = existingID ?? Self.searchKeywordStorageID(trimmed)
            let existingHistory = try existing.flatMap { row -> SearchHistoryEnvelope? in
                let rawJSON: String = row["raw_json"]
                return try SearchHistoryEnvelope(data: Data(rawJSON.utf8))
            }
            var rawObject = existingHistory?.raw.objectValue ?? [:]
            let nextUsage = (existingHistory?.usage ?? 0) + 1
            rawObject["word"] = .string(trimmed)
            rawObject["usage"] = .number(Double(nextUsage))
            rawObject["lastUseTime"] = .number(Double(resolvedLastUseTime))
            let history = SearchHistoryEnvelope(raw: .object(rawObject))
            let rawJSON = try jsonString(history.exportedData())
            try db.execute(
                sql: """
                    INSERT INTO search_history_entries (
                        id, keyword, source_id, source_name, searched_at, raw_json, updated_at
                    )
                    VALUES (?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
                    ON CONFLICT(id) DO UPDATE SET
                        keyword = excluded.keyword,
                        source_id = excluded.source_id,
                        source_name = excluded.source_name,
                        searched_at = excluded.searched_at,
                        raw_json = excluded.raw_json,
                        updated_at = CURRENT_TIMESTAMP
                    """,
                arguments: [
                    id,
                    history.keyword,
                    history.sourceID,
                    history.sourceName,
                    history.searchedAt,
                    rawJSON
                ]
            )
            return id
        }
    }

    public func searchHistoryEntries(keyword: String? = nil) throws -> [SearchHistoryEnvelope] {
        try queue.read { db in
            let rows = try String.fetchAll(
                db,
                sql: """
                    SELECT raw_json FROM search_history_entries
                    \(keyword == nil ? "" : "WHERE keyword = ?")
                    ORDER BY searched_at DESC, keyword, id
                    """,
                arguments: keyword.map { [$0] } ?? []
            )
            return try rows.map { try SearchHistoryEnvelope(data: Data($0.utf8)) }
        }
    }

    public func deleteSearchHistory(keyword: String) throws -> Int {
        let requestedKey = Self.searchHistoryKey(keyword)
        guard !requestedKey.isEmpty else {
            return 0
        }
        return try queue.write { db in
            let rows = try Row.fetchAll(
                db,
                sql: "SELECT id, raw_json FROM search_history_entries"
            )
            let ids = try rows.compactMap { row -> String? in
                let rawJSON: String = row["raw_json"]
                let history = try SearchHistoryEnvelope(data: Data(rawJSON.utf8))
                guard Self.searchHistoryKey(history.keyword ?? "") == requestedKey else {
                    return nil
                }
                let id: String = row["id"]
                return id
            }
            guard !ids.isEmpty else {
                return 0
            }
            let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ", ")
            try db.execute(
                sql: "DELETE FROM search_history_entries WHERE id IN (\(placeholders))",
                arguments: StatementArguments(ids)
            )
            return ids.count
        }
    }

    @discardableResult
    public func clearSearchHistory() throws -> Int {
        try queue.write { db in
            let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM search_history_entries") ?? 0
            try db.execute(sql: "DELETE FROM search_history_entries")
            return count
        }
    }

    public func saveSourceSearchHits(_ hits: [SourceSearchHit], searchedAt: String? = nil) throws {
        guard !hits.isEmpty else {
            return
        }
        let timestamp = searchedAt ?? Self.iso8601Now()
        let records = try hits.map { hit in
            (
                id: sourceSearchHitStorageID(hit),
                hit: hit,
                rawJSON: try jsonString(jsonData(hit))
            )
        }
        try queue.write { db in
            for record in records {
                try db.execute(
                    sql: """
                        INSERT INTO source_search_hits (
                            id, book_name, author, source_id, source_name, source_group,
                            source_order, result_order, latest_chapter_title, book_url,
                            raw_json, searched_at, updated_at
                        )
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
                        ON CONFLICT(id) DO UPDATE SET
                            book_name = excluded.book_name,
                            author = excluded.author,
                            source_id = excluded.source_id,
                            source_name = excluded.source_name,
                            source_group = excluded.source_group,
                            source_order = excluded.source_order,
                            result_order = excluded.result_order,
                            latest_chapter_title = excluded.latest_chapter_title,
                            book_url = excluded.book_url,
                            raw_json = excluded.raw_json,
                            searched_at = excluded.searched_at,
                            updated_at = CURRENT_TIMESTAMP
                        """,
                    arguments: [
                        record.id,
                        record.hit.result.name,
                        record.hit.result.author,
                        record.hit.sourceID,
                        record.hit.sourceName,
                        record.hit.sourceGroup,
                        record.hit.sourceOrder,
                        record.hit.resultOrder,
                        record.hit.result.latestChapterTitle,
                        record.hit.result.bookURL,
                        record.rawJSON,
                        timestamp
                    ]
                )
            }
        }
    }

    public func sourceSearchHitsForSourceSwitch(
        bookTitle: String,
        author: String? = nil,
        groups: Set<String> = [],
        checksAuthor: Bool = false,
        enabledOnly: Bool = true
    ) throws -> [SourceSearchHit] {
        let recordsBySourceID = try currentSourceRecordsBySearchID(groups: groups, enabledOnly: enabledOnly)
        guard !recordsBySourceID.isEmpty else {
            return []
        }
        let requestedTitle = bookTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !requestedTitle.isEmpty else {
            return []
        }
        let requestedTitleKey = Self.sourceSearchCacheKey(requestedTitle)
        let requestedAuthorKey = Self.sourceSearchCacheKey(author ?? "")
        let titles = Array(Set([bookTitle, requestedTitle]))
        let placeholders = Array(repeating: "?", count: titles.count).joined(separator: ", ")
        let rows = try queue.read { db in
            try Row.fetchAll(
                db,
                sql: """
                    SELECT raw_json FROM source_search_hits
                    WHERE book_name IN (\(placeholders))
                    ORDER BY searched_at DESC, source_order, result_order, id
                    """,
                arguments: StatementArguments(titles)
            )
        }

        var seen = Set<String>()
        var hits = [SourceSearchHit]()
        for row in rows {
            let rawJSON: String = row["raw_json"]
            var hit = try JSONDecoder().decode(SourceSearchHit.self, from: Data(rawJSON.utf8))
            guard Self.sourceSearchCacheKey(hit.result.name) == requestedTitleKey else {
                continue
            }
            if checksAuthor, !requestedAuthorKey.isEmpty {
                let hitAuthorKey = Self.sourceSearchCacheKey(hit.result.author ?? "")
                guard hitAuthorKey.contains(requestedAuthorKey) else {
                    continue
                }
            }
            guard let record = recordsBySourceID[hit.sourceID] else {
                continue
            }
            hit.sourceName = trimmedNonEmpty(record.source.name) ?? hit.sourceName
            hit.sourceGroup = trimmedNonEmpty(record.source.group) ?? hit.sourceGroup
            hit.sourceOrder = record.source.customOrder ?? hit.sourceOrder
            let id = sourceSearchHitStorageID(hit)
            guard seen.insert(id).inserted else {
                continue
            }
            hits.append(hit)
        }

        return hits.sorted { left, right in
            if left.sourceOrder != right.sourceOrder {
                return left.sourceOrder < right.sourceOrder
            }
            if left.resultOrder != right.resultOrder {
                return left.resultOrder < right.resultOrder
            }
            return left.sourceID < right.sourceID
        }
    }

    public func saveRuleSubscription(_ subscription: RuleSubscriptionEnvelope) throws -> String {
        let id = subscription.id
        let rawJSON = try jsonString(subscription.exportedData())
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO rule_subscriptions (
                        id, name, url, rule_type, custom_order, auto_update,
                        update_time, source_url, raw_json, updated_at
                    )
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
                    ON CONFLICT(id) DO UPDATE SET
                        name = excluded.name,
                        url = excluded.url,
                        rule_type = excluded.rule_type,
                        custom_order = excluded.custom_order,
                        auto_update = excluded.auto_update,
                        update_time = excluded.update_time,
                        source_url = excluded.source_url,
                        raw_json = excluded.raw_json,
                        updated_at = CURRENT_TIMESTAMP
                    """,
                arguments: [
                    id,
                    subscription.name,
                    subscription.url,
                    subscription.ruleType,
                    subscription.customOrder,
                    subscription.autoUpdate ? 1 : 0,
                    subscription.updatedAtValue,
                    subscription.sourceURL,
                    rawJSON
                ]
            )
        }
        return id
    }

    public func ruleSubscriptions(type: Int? = nil) throws -> [RuleSubscriptionEnvelope] {
        try queue.read { db in
            let rows = try String.fetchAll(
                db,
                sql: """
                    SELECT raw_json FROM rule_subscriptions
                    \(type == nil ? "" : "WHERE rule_type = ?")
                    ORDER BY rule_type, custom_order, name, id
                    """,
                arguments: type.map { [$0] } ?? []
            )
            return try rows.map { try RuleSubscriptionEnvelope(data: Data($0.utf8)) }
        }
    }

    public func saveRssStar(_ star: RssStarEnvelope) throws -> String {
        let id = star.id
        let rawJSON = try jsonString(star.exportedData())
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO rss_star_entries (
                        id, origin, link, title, group_name, star_time,
                        entry_type, dur_pos, raw_json, updated_at
                    )
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
                    ON CONFLICT(id) DO UPDATE SET
                        origin = excluded.origin,
                        link = excluded.link,
                        title = excluded.title,
                        group_name = excluded.group_name,
                        star_time = excluded.star_time,
                        entry_type = excluded.entry_type,
                        dur_pos = excluded.dur_pos,
                        raw_json = excluded.raw_json,
                        updated_at = CURRENT_TIMESTAMP
                    """,
                arguments: [
                    id,
                    star.origin,
                    star.link,
                    star.title,
                    star.group,
                    star.starTime,
                    star.type,
                    star.durPos,
                    rawJSON
                ]
            )
        }
        return id
    }

    public func rssStars(origin: String? = nil) throws -> [RssStarEnvelope] {
        try queue.read { db in
            let rows = try String.fetchAll(
                db,
                sql: """
                    SELECT raw_json FROM rss_star_entries
                    \(origin == nil ? "" : "WHERE origin = ?")
                    ORDER BY star_time DESC, title, link, id
                    """,
                arguments: origin.map { [$0] } ?? []
            )
            return try rows.map { try RssStarEnvelope(data: Data($0.utf8)) }
        }
    }

    public func saveServerConfig(_ server: ServerConfigEnvelope) throws -> String {
        let id = server.id
        let rawJSON = try jsonString(server.exportedData())
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO server_configs (
                        id, name, server_type, sort_number, webdav_url, raw_json, updated_at
                    )
                    VALUES (?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
                    ON CONFLICT(id) DO UPDATE SET
                        name = excluded.name,
                        server_type = excluded.server_type,
                        sort_number = excluded.sort_number,
                        webdav_url = excluded.webdav_url,
                        raw_json = excluded.raw_json,
                        updated_at = CURRENT_TIMESTAMP
                    """,
                arguments: [
                    id,
                    server.name,
                    server.type,
                    server.sortNumber,
                    server.webDAVURL,
                    rawJSON
                ]
            )
        }
        return id
    }

    public func serverConfigs(type: String? = nil) throws -> [ServerConfigEnvelope] {
        try queue.read { db in
            let rows = try String.fetchAll(
                db,
                sql: """
                    SELECT raw_json FROM server_configs
                    \(type == nil ? "" : "WHERE server_type = ?")
                    ORDER BY server_type, sort_number, name, id
                    """,
                arguments: type.map { [$0] } ?? []
            )
            return try rows.map { try ServerConfigEnvelope(data: Data($0.utf8)) }
        }
    }

    public func saveDirectLinkUploadRule(_ rule: DirectLinkUploadRuleEnvelope) throws -> String {
        let id = rule.id
        let rawJSON = try jsonString(rule.exportedData())
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO direct_link_upload_rules (
                        id, upload_url, download_url_rule, summary, compress, raw_json, updated_at
                    )
                    VALUES (?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
                    ON CONFLICT(id) DO UPDATE SET
                        upload_url = excluded.upload_url,
                        download_url_rule = excluded.download_url_rule,
                        summary = excluded.summary,
                        compress = excluded.compress,
                        raw_json = excluded.raw_json,
                        updated_at = CURRENT_TIMESTAMP
                    """,
                arguments: [
                    id,
                    rule.uploadURL,
                    rule.downloadURLRule,
                    rule.summary,
                    rule.compress ? 1 : 0,
                    rawJSON
                ]
            )
        }
        return id
    }

    public func directLinkUploadRules() throws -> [DirectLinkUploadRuleEnvelope] {
        try queue.read { db in
            let rows = try String.fetchAll(
                db,
                sql: "SELECT raw_json FROM direct_link_upload_rules ORDER BY summary, upload_url, id"
            )
            return try rows.map { try DirectLinkUploadRuleEnvelope(data: Data($0.utf8)) }
        }
    }

    public func saveCoverRule(_ rule: CoverRuleEnvelope) throws -> String {
        let id = rule.id
        let rawJSON = try jsonString(rule.exportedData())
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO cover_rules (
                        id, search_url, cover_rule, enabled, raw_json, updated_at
                    )
                    VALUES (?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
                    ON CONFLICT(id) DO UPDATE SET
                        search_url = excluded.search_url,
                        cover_rule = excluded.cover_rule,
                        enabled = excluded.enabled,
                        raw_json = excluded.raw_json,
                        updated_at = CURRENT_TIMESTAMP
                    """,
                arguments: [
                    id,
                    rule.searchURL,
                    rule.coverRule,
                    rule.isEnabled ? 1 : 0,
                    rawJSON
                ]
            )
        }
        return id
    }

    public func coverRules(enabledOnly: Bool = false) throws -> [CoverRuleEnvelope] {
        try queue.read { db in
            let rows = try String.fetchAll(
                db,
                sql: """
                    SELECT raw_json FROM cover_rules
                    \(enabledOnly ? "WHERE enabled = 1" : "")
                    ORDER BY enabled DESC, search_url, id
                    """
            )
            return try rows.map { try CoverRuleEnvelope(data: Data($0.utf8)) }
        }
    }

    public func saveAndroidPreferenceFile(_ file: AndroidPreferenceFileEnvelope) throws {
        let keysJSON = try jsonString(jsonData(file.keys))
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO android_preference_files (
                        file_name, entry_count, keys_json, raw_xml, updated_at
                    )
                    VALUES (?, ?, ?, ?, CURRENT_TIMESTAMP)
                    ON CONFLICT(file_name) DO UPDATE SET
                        entry_count = excluded.entry_count,
                        keys_json = excluded.keys_json,
                        raw_xml = excluded.raw_xml,
                        updated_at = CURRENT_TIMESTAMP
                    """,
                arguments: [
                    file.fileName,
                    file.entries.count,
                    keysJSON,
                    file.rawXML
                ]
            )
        }
    }

    public func androidPreferenceFile(fileName: String) throws -> AndroidPreferenceFileEnvelope? {
        try queue.read { db in
            guard let rawXML = try String.fetchOne(
                db,
                sql: "SELECT raw_xml FROM android_preference_files WHERE file_name = ?",
                arguments: [fileName]
            ) else {
                return nil
            }
            return AndroidPreferenceFileEnvelope(fileName: fileName, data: Data(rawXML.utf8))
        }
    }

    public func androidPreferenceFiles() throws -> [AndroidPreferenceFileEnvelope] {
        try queue.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: "SELECT file_name, raw_xml FROM android_preference_files ORDER BY file_name"
            )
            return rows.map { row in
                let fileName: String = row["file_name"]
                let rawXML: String = row["raw_xml"]
                return AndroidPreferenceFileEnvelope(fileName: fileName, data: Data(rawXML.utf8))
            }
        }
    }

    public func saveKeyboardAssist(_ assist: KeyboardAssistEnvelope) throws -> String {
        let id = assist.id
        let rawJSON = try jsonString(assist.exportedData())
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO keyboard_assists (
                        id, assist_type, key_text, value_text, serial_number, raw_json, updated_at
                    )
                    VALUES (?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
                    ON CONFLICT(id) DO UPDATE SET
                        assist_type = excluded.assist_type,
                        key_text = excluded.key_text,
                        value_text = excluded.value_text,
                        serial_number = excluded.serial_number,
                        raw_json = excluded.raw_json,
                        updated_at = CURRENT_TIMESTAMP
                    """,
                arguments: [
                    id,
                    assist.type,
                    assist.key,
                    assist.value,
                    assist.serialNumber,
                    rawJSON
                ]
            )
        }
        return id
    }

    public func keyboardAssists(type: Int? = nil) throws -> [KeyboardAssistEnvelope] {
        try queue.read { db in
            let rows = try String.fetchAll(
                db,
                sql: """
                    SELECT raw_json FROM keyboard_assists
                    \(type == nil ? "" : "WHERE assist_type = ?")
                    ORDER BY assist_type, serial_number, key_text, id
                    """,
                arguments: type.map { [$0] } ?? []
            )
            return try rows.map { try KeyboardAssistEnvelope(data: Data($0.utf8)) }
        }
    }

    public func saveLocalBook(_ book: LocalBookDocument, id: String? = nil) throws -> String {
        let bookID = id ?? "\(book.format.rawValue):\(book.title)"
        let metadataJSON = try localBookMetadataJSON(book)
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO local_books (id, title, author, format, metadata_json, updated_at)
                    VALUES (?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
                    ON CONFLICT(id) DO UPDATE SET
                        title = excluded.title,
                        author = excluded.author,
                        format = excluded.format,
                        metadata_json = excluded.metadata_json,
                        updated_at = CURRENT_TIMESTAMP
                    """,
                arguments: [bookID, book.title, book.author, book.format.rawValue, metadataJSON]
            )
            try db.execute(sql: "DELETE FROM local_book_chapters WHERE book_id = ?", arguments: [bookID])
            for chapter in book.chapters {
                try db.execute(
                    sql: """
                        INSERT INTO local_book_chapters (
                            book_id, chapter_order, title, href, content_text,
                            image_urls_json, image_click_urls_json, anchor_offsets_json
                        )
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                    arguments: [
                        bookID,
                        chapter.order,
                        chapter.title,
                        chapter.href,
                        chapter.content.text,
                        try jsonString(JSONEncoder().encode(chapter.content.imageURLs)),
                        try jsonString(JSONEncoder().encode(chapter.content.imageClickURLs)),
                        try chapter.anchors.map { try jsonString(JSONEncoder().encode($0)) }
                    ]
                )
            }
        }
        return bookID
    }

    public func localBook(id: String) throws -> LocalBookDocument? {
        try queue.read { db in
            guard let row = try Row.fetchOne(db, sql: "SELECT * FROM local_books WHERE id = ?", arguments: [id]) else {
                return nil
            }
            let chapters = try Row.fetchAll(
                db,
                sql: "SELECT * FROM local_book_chapters WHERE book_id = ? ORDER BY chapter_order ASC",
                arguments: [id]
            ).map(localBookChapter(row:))
            let formatRaw: String = row["format"]
            let metadata = try localBookMetadata(row: row)
            return LocalBookDocument(
                title: row["title"],
                author: row["author"],
                format: LocalBookFormat(rawValue: formatRaw) ?? .txt,
                chapters: chapters,
                originalData: metadata.originalData,
                charset: metadata.charset,
                cover: metadata.cover,
                resources: metadata.resources,
                navigationLinks: metadata.navigationLinks,
                remoteResources: metadata.remoteResources,
                protectionInfo: metadata.protectionInfo
            )
        }
    }

    public func localBooks() throws -> [LocalBookDocument] {
        try queue.read { db in
            let ids = try String.fetchAll(db, sql: "SELECT id FROM local_books ORDER BY title, id")
            return try ids.compactMap { id in
                guard let row = try Row.fetchOne(db, sql: "SELECT * FROM local_books WHERE id = ?", arguments: [id]) else {
                    return nil
                }
                let chapters = try Row.fetchAll(
                    db,
                    sql: "SELECT * FROM local_book_chapters WHERE book_id = ? ORDER BY chapter_order ASC",
                    arguments: [id]
                ).map(localBookChapter(row:))
                let formatRaw: String = row["format"]
                let metadata = try localBookMetadata(row: row)
                return LocalBookDocument(
                    title: row["title"],
                    author: row["author"],
                    format: LocalBookFormat(rawValue: formatRaw) ?? .txt,
                    chapters: chapters,
                    originalData: metadata.originalData,
                    charset: metadata.charset,
                    cover: metadata.cover,
                    resources: metadata.resources,
                    navigationLinks: metadata.navigationLinks,
                    remoteResources: metadata.remoteResources,
                    protectionInfo: metadata.protectionInfo
                )
            }
        }
    }

    public func deleteLocalBook(id: String) throws {
        try queue.write { db in
            try db.execute(sql: "DELETE FROM local_book_chapters WHERE book_id = ?", arguments: [id])
            try db.execute(sql: "DELETE FROM local_books WHERE id = ?", arguments: [id])
        }
    }

    public func saveSubscriptionSource(_ source: SubscriptionSourceEnvelope) throws -> String {
        let id = source.id
        let rawJSON = try jsonString(source.exportedData())
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO subscription_sources (id, name, url, kind, enabled, raw_json, updated_at)
                    VALUES (?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
                    ON CONFLICT(id) DO UPDATE SET
                        name = excluded.name,
                        url = excluded.url,
                        kind = excluded.kind,
                        enabled = excluded.enabled,
                        raw_json = excluded.raw_json,
                        updated_at = CURRENT_TIMESTAMP
                    """,
                arguments: [id, source.name, source.url, source.kind.rawValue, source.isEnabled ? 1 : 0, rawJSON]
            )
        }
        return id
    }

    public func subscriptionSource(id: String) throws -> SubscriptionSourceEnvelope? {
        try queue.read { db in
            guard let rawJSON = try String.fetchOne(
                db,
                sql: "SELECT raw_json FROM subscription_sources WHERE id = ?",
                arguments: [id]
            ) else {
                return nil
            }
            return try SubscriptionSourceEnvelope(data: Data(rawJSON.utf8))
        }
    }

    public func subscriptionSources(enabledOnly: Bool = false) throws -> [SubscriptionSourceEnvelope] {
        try queue.read { db in
            let rows = try String.fetchAll(
                db,
                sql: """
                    SELECT raw_json FROM subscription_sources
                    \(enabledOnly ? "WHERE enabled = 1" : "")
                    ORDER BY name, id
                    """
            )
            return try rows.map { try SubscriptionSourceEnvelope(data: Data($0.utf8)) }
        }
    }

    public func deleteSubscriptionSource(id: String) throws {
        try queue.write { db in
            try db.execute(sql: "DELETE FROM subscription_feed_items WHERE source_id = ?", arguments: [id])
            try db.execute(sql: "DELETE FROM subscription_refresh_queue WHERE source_id = ?", arguments: [id])
            try db.execute(sql: "DELETE FROM subscription_refresh_logs WHERE source_id = ?", arguments: [id])
            try db.execute(sql: "DELETE FROM subscription_sources WHERE id = ?", arguments: [id])
        }
    }

    @discardableResult
    public func saveSubscriptionFeedItems(
        _ items: [SubscriptionItem],
        sourceID: String,
        fetchedAt: String
    ) throws -> SubscriptionFeedSaveResult {
        try queue.write { db in
            var insertedCount = 0
            var updatedCount = 0
            var itemIDs = [String]()

            for item in items {
                let record = SubscriptionFeedItemRecord(sourceID: sourceID, item: item, fetchedAt: fetchedAt)
                let existed = try Int.fetchOne(
                    db,
                    sql: "SELECT COUNT(*) FROM subscription_feed_items WHERE id = ?",
                    arguments: [record.id]
                ) ?? 0
                if existed == 0 {
                    insertedCount += 1
                } else {
                    updatedCount += 1
                }
                itemIDs.append(record.id)
                try db.execute(
                    sql: """
                        INSERT INTO subscription_feed_items (
                            id, source_id, title, url, summary, published_at,
                            fetched_at, is_read, read_at, updated_at
                        )
                        VALUES (?, ?, ?, ?, ?, ?, ?, 0, NULL, CURRENT_TIMESTAMP)
                        ON CONFLICT(id) DO UPDATE SET
                            title = excluded.title,
                            url = excluded.url,
                            summary = excluded.summary,
                            published_at = excluded.published_at,
                            fetched_at = excluded.fetched_at,
                            is_read = subscription_feed_items.is_read,
                            read_at = subscription_feed_items.read_at,
                            updated_at = CURRENT_TIMESTAMP
                        """,
                    arguments: [
                        record.id,
                        record.sourceID,
                        record.title,
                        record.url,
                        record.summary,
                        record.publishedAt,
                        record.fetchedAt
                    ]
                )
            }

            return SubscriptionFeedSaveResult(
                sourceID: sourceID,
                fetchedCount: items.count,
                insertedCount: insertedCount,
                updatedCount: updatedCount,
                itemIDs: itemIDs
            )
        }
    }

    public func subscriptionFeedItems(
        sourceID: String? = nil,
        unreadOnly: Bool = false
    ) throws -> [SubscriptionFeedItemRecord] {
        try queue.read { db in
            let rows: [Row]
            if let sourceID {
                rows = try Row.fetchAll(
                    db,
                    sql: """
                        SELECT * FROM subscription_feed_items
                        WHERE source_id = ? \(unreadOnly ? "AND is_read = 0" : "")
                        ORDER BY fetched_at DESC, published_at DESC, title ASC, id ASC
                        """,
                    arguments: [sourceID]
                )
            } else {
                rows = try Row.fetchAll(
                    db,
                    sql: """
                        SELECT * FROM subscription_feed_items
                        \(unreadOnly ? "WHERE is_read = 0" : "")
                        ORDER BY fetched_at DESC, published_at DESC, title ASC, id ASC
                        """
                )
            }
            return rows.map(subscriptionFeedItem(row:))
        }
    }

    public func markSubscriptionFeedItemRead(id: String, isRead: Bool, readAt: String? = nil) throws {
        try queue.write { db in
            try db.execute(
                sql: """
                    UPDATE subscription_feed_items
                    SET is_read = ?, read_at = ?, updated_at = CURRENT_TIMESTAMP
                    WHERE id = ?
                    """,
                arguments: [isRead ? 1 : 0, isRead ? readAt : nil, id]
            )
        }
    }

    public func subscriptionUnreadCount(sourceID: String? = nil) throws -> Int {
        try queue.read { db in
            if let sourceID {
                return try Int.fetchOne(
                    db,
                    sql: "SELECT COUNT(*) FROM subscription_feed_items WHERE source_id = ? AND is_read = 0",
                    arguments: [sourceID]
                ) ?? 0
            }
            return try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM subscription_feed_items WHERE is_read = 0"
            ) ?? 0
        }
    }

    @discardableResult
    public func deleteSubscriptionFeedItems(ids: Set<String>) throws -> Int {
        try queue.write { db in
            var deleted = 0
            for id in ids {
                try db.execute(sql: "DELETE FROM subscription_feed_items WHERE id = ?", arguments: [id])
                deleted += db.changesCount
            }
            return deleted
        }
    }

    public func enqueueSubscriptionRefresh(
        sourceID: String,
        priority: Int = 0,
        enqueuedAt: String
    ) throws -> String {
        let id = "\(sourceID):\(enqueuedAt)"
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO subscription_refresh_queue (id, source_id, priority, status, enqueued_at, updated_at)
                    VALUES (?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
                    ON CONFLICT(id) DO UPDATE SET
                        priority = excluded.priority,
                        status = excluded.status,
                        updated_at = CURRENT_TIMESTAMP
                    """,
                arguments: [id, sourceID, priority, BookUpdateStatus.pending.rawValue, enqueuedAt]
            )
        }
        return id
    }

    public func subscriptionRefreshQueue(status: BookUpdateStatus? = nil) throws -> [SubscriptionRefreshQueueItem] {
        try queue.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT * FROM subscription_refresh_queue
                    \(status == nil ? "" : "WHERE status = ?")
                    ORDER BY priority DESC, enqueued_at ASC, id ASC
                    """,
                arguments: status.map { [$0.rawValue] } ?? []
            )
            return rows.map(subscriptionRefreshQueueItem(row:))
        }
    }

    public func claimNextSubscriptionRefresh(startedAt: String) throws -> SubscriptionRefreshQueueItem? {
        try queue.write { db in
            guard let id = try String.fetchOne(
                db,
                sql: """
                    SELECT id FROM subscription_refresh_queue
                    WHERE status = ?
                    ORDER BY priority DESC, enqueued_at ASC, id ASC
                    LIMIT 1
                    """,
                arguments: [BookUpdateStatus.pending.rawValue]
            ) else {
                return nil
            }
            try db.execute(
                sql: """
                    UPDATE subscription_refresh_queue
                    SET status = ?, started_at = ?, updated_at = CURRENT_TIMESTAMP
                    WHERE id = ?
                    """,
                arguments: [BookUpdateStatus.running.rawValue, startedAt, id]
            )
            guard let row = try Row.fetchOne(db, sql: "SELECT * FROM subscription_refresh_queue WHERE id = ?", arguments: [id]) else {
                return nil
            }
            return subscriptionRefreshQueueItem(row: row)
        }
    }

    public func finishSubscriptionRefresh(
        id: String,
        status: BookUpdateStatus,
        finishedAt: String,
        message: String? = nil
    ) throws {
        try queue.write { db in
            try db.execute(
                sql: """
                    UPDATE subscription_refresh_queue
                    SET status = ?, finished_at = ?, message = ?, updated_at = CURRENT_TIMESTAMP
                    WHERE id = ?
                    """,
                arguments: [status.rawValue, finishedAt, message, id]
            )
        }
    }

    public func cancelSubscriptionRefresh(id: String, message: String? = nil) throws {
        try queue.write { db in
            try db.execute(
                sql: """
                    UPDATE subscription_refresh_queue
                    SET status = ?, message = ?, updated_at = CURRENT_TIMESTAMP
                    WHERE id = ?
                    """,
                arguments: [BookUpdateStatus.cancelled.rawValue, message, id]
            )
        }
    }

    public func saveSubscriptionRefreshLog(_ log: SubscriptionRefreshLog) throws {
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO subscription_refresh_logs (
                        id, source_id, status, item_count, new_item_count, checked_at, message
                    )
                    VALUES (?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET
                        status = excluded.status,
                        item_count = excluded.item_count,
                        new_item_count = excluded.new_item_count,
                        checked_at = excluded.checked_at,
                        message = excluded.message
                    """,
                arguments: [
                    log.id,
                    log.sourceID,
                    log.status.rawValue,
                    log.itemCount,
                    log.newItemCount,
                    log.checkedAt,
                    log.message
                ]
            )
        }
    }

    public func subscriptionRefreshLogs(sourceID: String? = nil) throws -> [SubscriptionRefreshLog] {
        try queue.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT * FROM subscription_refresh_logs
                    \(sourceID == nil ? "" : "WHERE source_id = ?")
                    ORDER BY checked_at DESC, id DESC
                    """,
                arguments: sourceID.map { [$0] } ?? []
            )
            return rows.map(subscriptionRefreshLog(row:))
        }
    }

    public func saveWebDAVConfig(_ config: WebDAVConfig) throws -> String {
        let id = config.id
        let rawJSON = try jsonString(config.exportedData())
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO webdav_configs (id, name, base_url, raw_json, updated_at)
                    VALUES (?, ?, ?, ?, CURRENT_TIMESTAMP)
                    ON CONFLICT(id) DO UPDATE SET
                        name = excluded.name,
                        base_url = excluded.base_url,
                        raw_json = excluded.raw_json,
                        updated_at = CURRENT_TIMESTAMP
                    """,
                arguments: [id, config.name, config.baseURL, rawJSON]
            )
        }
        return id
    }

    public func saveWebDAVConfig(
        _ config: WebDAVConfig,
        credentialStore: any WebDAVCredentialStore
    ) throws -> String {
        let id = try saveWebDAVConfig(config.sanitizedForSecureStorage())
        if let credential = config.credential {
            try credentialStore.save(credential, for: id)
        }
        return id
    }

    public func webDAVConfig(id: String) throws -> WebDAVConfig? {
        try queue.read { db in
            guard let rawJSON = try String.fetchOne(
                db,
                sql: "SELECT raw_json FROM webdav_configs WHERE id = ?",
                arguments: [id]
            ) else {
                return nil
            }
            return try WebDAVConfig(data: Data(rawJSON.utf8))
        }
    }

    public func webDAVConfigs() throws -> [WebDAVConfig] {
        try queue.read { db in
            let rows = try String.fetchAll(
                db,
                sql: "SELECT raw_json FROM webdav_configs ORDER BY name, id"
            )
            return try rows.map { try WebDAVConfig(data: Data($0.utf8)) }
        }
    }

    public func deleteWebDAVConfig(id: String) throws {
        try queue.write { db in
            try db.execute(sql: "DELETE FROM webdav_configs WHERE id = ?", arguments: [id])
        }
    }

    public func deleteWebDAVConfig(id: String, credentialStore: any WebDAVCredentialStore) throws {
        try deleteWebDAVConfig(id: id)
        try credentialStore.deleteCredential(for: id)
    }

    public func saveAppSettings(_ settings: AppSettingsEnvelope) throws -> String {
        let id = settings.id
        let rawJSON = try jsonString(settings.exportedData())
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO app_settings (id, name, raw_json, updated_at)
                    VALUES (?, ?, ?, CURRENT_TIMESTAMP)
                    ON CONFLICT(id) DO UPDATE SET
                        name = excluded.name,
                        raw_json = excluded.raw_json,
                        updated_at = CURRENT_TIMESTAMP
                    """,
                arguments: [id, settings.name, rawJSON]
            )
        }
        return id
    }

    public func appSettings(id: String = "default") throws -> AppSettingsEnvelope? {
        try queue.read { db in
            guard let rawJSON = try String.fetchOne(
                db,
                sql: "SELECT raw_json FROM app_settings WHERE id = ?",
                arguments: [id]
            ) else {
                return nil
            }
            return try AppSettingsEnvelope(data: Data(rawJSON.utf8))
        }
    }

    public func appSettingsList() throws -> [AppSettingsEnvelope] {
        try queue.read { db in
            let rows = try String.fetchAll(
                db,
                sql: "SELECT raw_json FROM app_settings ORDER BY name, id"
            )
            return try rows.map { try AppSettingsEnvelope(data: Data($0.utf8)) }
        }
    }

    public func searchSettings(_ keyword: String, id: String = "default") throws -> [AppSettingsItem] {
        let settings = try appSettings(id: id) ?? AppSettingsEnvelope.defaultEnvelope(id: id)
        return settings.catalog.search(keyword)
    }

    public func bookSourceCheckOptions(settingsID: String = "default") throws -> BookSourceCheckOptions {
        let settings = try appSettings(id: settingsID) ?? AppSettingsEnvelope.defaultEnvelope(id: settingsID)
        return bookSourceCheckOptions(from: settings.raw)
    }

    public func sourceSwitchOptions(
        settingsID: String = "default",
        baseOptions: SourceSwitchCoordinatorOptions = SourceSwitchCoordinatorOptions()
    ) throws -> SourceSwitchCoordinatorOptions {
        let settings = try appSettings(id: settingsID) ?? AppSettingsEnvelope.defaultEnvelope(id: settingsID)
        return sourceSwitchOptions(from: settings.raw, baseOptions: baseOptions)
    }

    public func autoSourceSwitchEnabled(settingsID: String = "default") throws -> Bool {
        let settings = try appSettings(id: settingsID) ?? AppSettingsEnvelope.defaultEnvelope(id: settingsID)
        return autoSourceSwitchEnabled(from: settings.raw)
    }

    public func saveAutoSourceSwitchEnabled(
        _ enabled: Bool,
        settingsID: String = "default"
    ) throws {
        var settings = try appSettings(id: settingsID) ?? AppSettingsEnvelope.defaultEnvelope(id: settingsID)
        var sourceSwitch = settings.raw["sourceSwitch"]?.objectValue ?? [:]
        sourceSwitch["autoChangeSource"] = .bool(enabled)
        sourceSwitch["autoSourceSwitch"] = .bool(enabled)
        settings.raw["sourceSwitch"] = .object(sourceSwitch)
        settings.raw["autoChangeSource"] = .bool(enabled)
        _ = try saveAppSettings(settings)
    }

    public func sourceSwitchBatchDelaySeconds(settingsID: String = "default") throws -> Int {
        let settings = try appSettings(id: settingsID) ?? AppSettingsEnvelope.defaultEnvelope(id: settingsID)
        return sourceSwitchBatchDelaySeconds(from: settings.raw)
    }

    public func showAddToShelfAlert(settingsID: String = "default") throws -> Bool {
        let settings = try appSettings(id: settingsID) ?? AppSettingsEnvelope.defaultEnvelope(id: settingsID)
        return showAddToShelfAlert(from: settings.raw)
    }

    public func readerProgressSyncSettings(settingsID: String = "default") throws -> ReaderProgressSyncSettings {
        let settings = try appSettings(id: settingsID) ?? AppSettingsEnvelope.defaultEnvelope(id: settingsID)
        return readerProgressSyncSettings(from: settings.raw)
    }

    public func saveSourceSwitchBatchDelaySeconds(
        _ seconds: Int,
        settingsID: String = "default"
    ) throws {
        let clamped = max(0, min(9_999, seconds))
        var settings = try appSettings(id: settingsID) ?? AppSettingsEnvelope.defaultEnvelope(id: settingsID)
        var sourceSwitch = settings.raw["sourceSwitch"]?.objectValue ?? [:]
        sourceSwitch["batchDelaySeconds"] = .number(Double(clamped))
        sourceSwitch["batchChangeSourceDelay"] = .number(Double(clamped))
        settings.raw["sourceSwitch"] = .object(sourceSwitch)
        settings.raw["batchChangeSourceDelay"] = .number(Double(clamped))
        _ = try saveAppSettings(settings)
    }

    public func traceLoggingEnabled(settingsID: String = "default") throws -> Bool {
        let settings = try appSettings(id: settingsID) ?? AppSettingsEnvelope.defaultEnvelope(id: settingsID)
        return traceLoggingEnabled(from: settings.raw, fallback: true)
    }

    public func sourceSwitchRankingPreferences(settingsID: String = "default") throws -> SourceSwitchRankingPreferences {
        let settings = try appSettings(id: settingsID) ?? AppSettingsEnvelope.defaultEnvelope(id: settingsID)
        return SourceSwitchRankingPreferences(
            bookScores: sourceSwitchBookScores(from: settings.raw),
            sourceScores: sourceSwitchSourceScores(from: settings.raw)
        )
    }

    public func bookSourceVariable(
        sourceID: String,
        settingsID: String = "default"
    ) throws -> String? {
        let settings = try appSettings(id: settingsID) ?? AppSettingsEnvelope.defaultEnvelope(id: settingsID)
        return bookSourceVariable(sourceID: sourceID, raw: settings.raw)
    }

    public func bookSourceRuleVariables(
        sourceID: String,
        settingsID: String = "default"
    ) throws -> [String: String] {
        guard let variable = try bookSourceVariable(sourceID: sourceID, settingsID: settingsID) else {
            return [:]
        }
        return ["sourceVariable": variable]
    }

    public func saveBookSourceVariable(
        sourceID: String,
        variable: String?,
        settingsID: String = "default"
    ) throws {
        let trimmedSourceID = sourceID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSourceID.isEmpty else {
            return
        }
        var settings = try appSettings(id: settingsID) ?? AppSettingsEnvelope.defaultEnvelope(id: settingsID)
        var variables = settings.raw["bookSourceVariables"]?.objectValue ?? [:]
        if let variable {
            variables[trimmedSourceID] = .string(variable)
        } else {
            variables.removeValue(forKey: trimmedSourceID)
        }
        if variables.isEmpty {
            settings.raw.removeValue(forKey: "bookSourceVariables")
        } else {
            settings.raw["bookSourceVariables"] = .object(variables)
        }
        _ = try saveAppSettings(settings)
    }

    public func sourceSwitchBookScore(
        sourceID: String,
        bookName: String,
        author: String?,
        settingsID: String = "default"
    ) throws -> Int {
        let settings = try appSettings(id: settingsID) ?? AppSettingsEnvelope.defaultEnvelope(id: settingsID)
        let key = sourceSwitchBookScoreKey(sourceID: sourceID, bookName: bookName, author: author)
        return sourceSwitchBookScores(from: settings.raw)[key] ?? 0
    }

    public func sourceSwitchSourceScore(
        sourceID: String,
        settingsID: String = "default"
    ) throws -> Int {
        let settings = try appSettings(id: settingsID) ?? AppSettingsEnvelope.defaultEnvelope(id: settingsID)
        let key = SourceSwitchRankingPreferences.scoreKeyPart(sourceID)
        return sourceSwitchSourceScores(from: settings.raw)[key] ?? 0
    }

    public func saveSourceSwitchBookScore(
        sourceID: String,
        bookName: String,
        author: String?,
        score: Int,
        settingsID: String = "default"
    ) throws {
        var settings = try appSettings(id: settingsID) ?? AppSettingsEnvelope.defaultEnvelope(id: settingsID)
        var sourceSwitch = settings.raw["sourceSwitch"]?.objectValue ?? [:]
        var scores = sourceSwitch["bookScores"]?.objectValue ?? [:]
        var sourceScores = sourceSwitch["sourceScores"]?.objectValue ?? [:]
        let key = sourceSwitchBookScoreKey(sourceID: sourceID, bookName: bookName, author: author)
        let sourceKey = SourceSwitchRankingPreferences.scoreKeyPart(sourceID)
        let previousScore = sourceSwitchScoreValue(scores[key] ?? .number(0), clampsToUserScore: true) ?? 0
        let normalizedScore = max(-1, min(1, score))
        if normalizedScore == 0 {
            scores.removeValue(forKey: key)
        } else {
            scores[key] = .number(Double(normalizedScore))
        }
        let sourceScore = (sourceSwitchScoreValue(sourceScores[sourceKey] ?? .number(0), clampsToUserScore: false) ?? 0)
            + normalizedScore
            - previousScore
        if sourceScore == 0 {
            sourceScores.removeValue(forKey: sourceKey)
        } else {
            sourceScores[sourceKey] = .number(Double(sourceScore))
        }
        sourceSwitch["bookScores"] = .object(scores)
        sourceSwitch["sourceScores"] = .object(sourceScores)
        settings.raw["sourceSwitch"] = .object(sourceSwitch)
        _ = try saveAppSettings(settings)
    }

    public func clearSourceSwitchScores(
        sourceID: String,
        settingsID: String = "default"
    ) throws {
        let sourceKey = SourceSwitchRankingPreferences.scoreKeyPart(sourceID)
        guard !sourceKey.isEmpty else {
            return
        }
        var settings = try appSettings(id: settingsID) ?? AppSettingsEnvelope.defaultEnvelope(id: settingsID)
        var sourceSwitch = settings.raw["sourceSwitch"]?.objectValue ?? [:]
        var bookScores = sourceSwitch["bookScores"]?.objectValue ?? [:]
        var sourceScores = sourceSwitch["sourceScores"]?.objectValue ?? [:]
        let keyPrefix = sourceKey + "\u{1F}"
        bookScores = bookScores.filter { !$0.key.hasPrefix(keyPrefix) }
        sourceScores.removeValue(forKey: sourceKey)
        sourceSwitch["bookScores"] = .object(bookScores)
        sourceSwitch["sourceScores"] = .object(sourceScores)
        settings.raw["sourceSwitch"] = .object(sourceSwitch)
        _ = try saveAppSettings(settings)
    }

    private func bookSourceVariable(sourceID: String, raw: [String: JSONValue]) -> String? {
        let trimmedSourceID = sourceID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSourceID.isEmpty,
              let variables = raw["bookSourceVariables"]?.objectValue else {
            return nil
        }
        return variables[trimmedSourceID]?.stringValue
    }

    public func saveBookSourceCheckOptions(
        _ options: BookSourceCheckOptions,
        settingsID: String = "default"
    ) throws {
        var settings = try appSettings(id: settingsID) ?? AppSettingsEnvelope.defaultEnvelope(id: settingsID)
        settings.raw["bookSourceCheck"] = .object([
            "keyword": .string(options.keyword),
            "timeoutMilliseconds": .number(Double(options.timeoutMilliseconds)),
            "checkDomain": .bool(options.checkDomain),
            "checkSearch": .bool(options.checkSearch),
            "checkDiscovery": .bool(options.checkDiscovery),
            "checkInfo": .bool(options.checkInfo),
            "checkToc": .bool(options.checkToc),
            "checkContent": .bool(options.checkContent),
            "writesSourceComment": .bool(options.writesSourceComment),
            "wSourceComment": .bool(options.writesSourceComment)
        ])
        _ = try saveAppSettings(settings)
    }

    private func bookSourceCheckOptions(from raw: [String: JSONValue]) -> BookSourceCheckOptions {
        let defaults = BookSourceCheckOptions()
        let object = raw["bookSourceCheck"]?.objectValue ?? [:]

        func value(_ keys: [String]) -> JSONValue? {
            for key in keys {
                if let value = object[key] ?? raw[key] {
                    return value
                }
            }
            return nil
        }

        func text(_ keys: [String], fallback: String) -> String {
            guard let text = value(keys)?.textValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty
            else {
                return fallback
            }
            return text
        }

        func int(_ keys: [String]) -> Int? {
            guard let value = value(keys) else {
                return nil
            }
            if let number = value.numberValue {
                return Int(number)
            }
            if let text = value.textValue {
                return Int(text.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            return nil
        }

        func bool(_ keys: [String], fallback: Bool) -> Bool {
            guard let value = value(keys) else {
                return fallback
            }
            if let bool = value.boolValue {
                return bool
            }
            switch value.textValue?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "true", "1", "yes", "y":
                return true
            case "false", "0", "no", "n":
                return false
            default:
                return fallback
            }
        }

        let timeoutMilliseconds = int(["timeoutMilliseconds", "checkSourceTimeout"])
            ?? int(["timeoutSeconds"]).map { $0 * 1_000 }
            ?? defaults.timeoutMilliseconds

        return BookSourceCheckOptions(
            keyword: text(["keyword", "checkKeyword", "searchKeyword"], fallback: defaults.keyword),
            timeoutMilliseconds: max(1_000, timeoutMilliseconds),
            checkDomain: bool(["checkDomain"], fallback: defaults.checkDomain),
            checkSearch: bool(["checkSearch"], fallback: defaults.checkSearch),
            checkDiscovery: bool(["checkDiscovery"], fallback: defaults.checkDiscovery),
            checkInfo: bool(["checkInfo"], fallback: defaults.checkInfo),
            checkToc: bool(["checkToc", "checkCategory"], fallback: defaults.checkToc),
            checkContent: bool(["checkContent"], fallback: defaults.checkContent),
            writesSourceComment: bool(
                ["writesSourceComment", "wSourceComment", "writeSourceComment"],
                fallback: defaults.writesSourceComment
            )
        )
    }

    private func sourceSwitchOptions(
        from raw: [String: JSONValue],
        baseOptions: SourceSwitchCoordinatorOptions
    ) -> SourceSwitchCoordinatorOptions {
        let object = raw["sourceSwitch"]?.objectValue ?? raw["changeSource"]?.objectValue ?? [:]

        func value(_ keys: [String]) -> JSONValue? {
            for key in keys {
                if let value = object[key] ?? raw[key] {
                    return value
                }
            }
            return nil
        }

        func bool(_ keys: [String], fallback: Bool) -> Bool {
            guard let value = value(keys) else {
                return fallback
            }
            if let bool = value.boolValue {
                return bool
            }
            switch value.textValue?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "true", "1", "yes", "y":
                return true
            case "false", "0", "no", "n":
                return false
            default:
                return fallback
            }
        }

        func int(_ keys: [String], fallback: Int) -> Int {
            guard let value = value(keys) else {
                return fallback
            }
            if let number = value.numberValue {
                return max(0, Int(number))
            }
            if let text = value.textValue?.trimmingCharacters(in: .whitespacesAndNewlines),
               let number = Int(text) {
                return max(0, number)
            }
            return fallback
        }

        func groups(_ keys: [String]) -> Set<String>? {
            guard let value = value(keys) else {
                return nil
            }
            let parts: [String]
            if let array = value.arrayValue {
                parts = array.compactMap(\.textValue)
            } else if let text = value.textValue {
                parts = [text]
            } else {
                parts = []
            }
            return Set(parts.flatMap { sourceSwitchGroupNames(in: $0) })
        }

        var options = baseOptions
        options.maxSearchHits = int(["maxSearchHits", "sourceSwitch.maxSearchHits"], fallback: baseOptions.maxSearchHits)
        options.maxTOCPages = int(["maxTOCPages", "maxTocPages", "sourceSwitch.maxTOCPages"], fallback: baseOptions.maxTOCPages)
        options.loadsBookInfoWhenAvailable = bool(
            ["loadInfo", "loadsBookInfoWhenAvailable", "changeSourceLoadInfo", "sourceSwitch.loadInfo"],
            fallback: baseOptions.loadsBookInfoWhenAvailable
        )
        options.loadsTOCWhenAvailable = bool(
            ["loadToc", "loadTOC", "loadsTOCWhenAvailable", "changeSourceLoadToc", "sourceSwitch.loadToc"],
            fallback: baseOptions.loadsTOCWhenAvailable
        )
        options.loadsChapterWordCountWhenAvailable = bool(
            [
                "loadWordCount",
                "loadsChapterWordCountWhenAvailable",
                "changeSourceLoadWordCount",
                "sourceSwitch.loadWordCount"
            ],
            fallback: baseOptions.loadsChapterWordCountWhenAvailable
        )
        options.checksAuthorInSearchResults = bool(
            ["checkAuthor", "checksAuthorInSearchResults", "changeSourceCheckAuthor", "sourceSwitch.checkAuthor"],
            fallback: baseOptions.checksAuthorInSearchResults
        )
        if let searchGroups = groups([
            "searchGroup",
            "searchGroups",
            "sourceSwitch.searchGroup",
            "sourceSwitch.searchGroups"
        ]) {
            options.searchOptions.groups = searchGroups
        }
        return options
    }

    private func sourceSwitchGroupNames(in value: String) -> [String] {
        value
            .components(separatedBy: CharacterSet(charactersIn: ",，;；\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private func autoSourceSwitchEnabled(from raw: [String: JSONValue]) -> Bool {
        let object = raw["sourceSwitch"]?.objectValue ?? raw["changeSource"]?.objectValue ?? [:]
        for key in ["autoChangeSource", "auto", "autoSourceSwitch", "sourceSwitch.autoChangeSource"] {
            guard let value = object[key] ?? raw[key] else {
                continue
            }
            guard let enabled = boolSettingValue(value) else {
                continue
            }
            return enabled
        }
        return true
    }

    private func sourceSwitchBatchDelaySeconds(from raw: [String: JSONValue]) -> Int {
        let object = raw["sourceSwitch"]?.objectValue ?? raw["changeSource"]?.objectValue ?? [:]
        for key in [
            "batchDelaySeconds",
            "batchChangeSourceDelay",
            "sourceSwitch.batchDelaySeconds",
            "sourceSwitch.batchChangeSourceDelay"
        ] {
            guard let value = object[key] ?? raw[key],
                  let delaySeconds = intSettingValue(value) else {
                continue
            }
            return max(0, min(9_999, delaySeconds))
        }
        return 0
    }

    private func traceLoggingEnabled(from raw: [String: JSONValue], fallback: Bool) -> Bool {
        let object = raw["logs"]?.objectValue ?? [:]
        for key in ["traceEnabled", "recordLog", "debugLog", "logs.traceEnabled"] {
            guard let value = object[key] ?? raw[key],
                  let enabled = boolSettingValue(value) else {
                continue
            }
            return enabled
        }
        return fallback
    }

    private func showAddToShelfAlert(from raw: [String: JSONValue]) -> Bool {
        let object = raw["bookshelf"]?.objectValue ?? raw["reader"]?.objectValue ?? [:]
        for key in [
            "showAddToShelfAlert",
            "bookshelf.showAddToShelfAlert",
            "reader.showAddToShelfAlert"
        ] {
            guard let value = object[key] ?? raw[key],
                  let enabled = boolSettingValue(value) else {
                continue
            }
            return enabled
        }
        return true
    }

    private func readerProgressSyncSettings(from raw: [String: JSONValue]) -> ReaderProgressSyncSettings {
        let object = raw["backup"]?.objectValue ?? raw["reader"]?.objectValue ?? [:]

        func bool(_ keys: [String], fallback: Bool) -> Bool {
            for key in keys {
                guard let value = object[key] ?? raw[key],
                      let enabled = boolSettingValue(value) else {
                    continue
                }
                return enabled
            }
            return fallback
        }

        return ReaderProgressSyncSettings(
            syncBookProgress: bool(
                ["syncBookProgress", "backup.syncBookProgress", "reader.syncBookProgress"],
                fallback: ReaderProgressSyncSettings.androidDefault.syncBookProgress
            ),
            syncBookProgressPlus: bool(
                ["syncBookProgressPlus", "backup.syncBookProgressPlus", "reader.syncBookProgressPlus"],
                fallback: ReaderProgressSyncSettings.androidDefault.syncBookProgressPlus
            )
        )
    }

    private func sourceSwitchBookScores(from raw: [String: JSONValue]) -> [String: Int] {
        let object = raw["sourceSwitch"]?.objectValue ?? raw["changeSource"]?.objectValue ?? [:]
        let scoresObject = object["bookScores"]?.objectValue
            ?? object["sourceSwitch.bookScores"]?.objectValue
            ?? raw["sourceSwitch.bookScores"]?.objectValue
            ?? [:]
        return scoresObject.reduce(into: [String: Int]()) { result, item in
            if let score = sourceSwitchScoreValue(item.value, clampsToUserScore: true) {
                result[item.key] = score
            }
        }
    }

    private func sourceSwitchSourceScores(from raw: [String: JSONValue]) -> [String: Int] {
        let object = raw["sourceSwitch"]?.objectValue ?? raw["changeSource"]?.objectValue ?? [:]
        let scoresObject = object["sourceScores"]?.objectValue
            ?? object["sourceSwitch.sourceScores"]?.objectValue
            ?? raw["sourceSwitch.sourceScores"]?.objectValue
            ?? [:]
        return scoresObject.reduce(into: [String: Int]()) { result, item in
            if let score = sourceSwitchScoreValue(item.value, clampsToUserScore: false) {
                result[SourceSwitchRankingPreferences.scoreKeyPart(item.key)] = score
            }
        }
    }

    private func sourceSwitchScoreValue(_ value: JSONValue, clampsToUserScore: Bool) -> Int? {
        let score: Int
        if let number = value.numberValue {
            score = Int(number)
        } else if let text = value.textValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                  let number = Int(text) {
            score = number
        } else {
            return nil
        }
        return clampsToUserScore ? max(-1, min(1, score)) : score
    }

    private func boolSettingValue(_ value: JSONValue) -> Bool? {
        if let bool = value.boolValue {
            return bool
        }
        switch value.textValue?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "true", "1", "yes", "y", "on":
            return true
        case "false", "0", "no", "n", "off":
            return false
        default:
            return nil
        }
    }

    private func intSettingValue(_ value: JSONValue) -> Int? {
        if let number = value.numberValue {
            return Int(number)
        }
        guard let text = value.textValue?.trimmingCharacters(in: .whitespacesAndNewlines) else {
            return nil
        }
        return Int(text)
    }

    private func mergedBookVariable(base: JSONValue?, incoming: JSONValue?) -> JSONValue? {
        guard let incomingObject = variableObject(incoming) else {
            return base
        }
        var merged = variableObject(base) ?? [:]
        for (key, value) in incomingObject {
            merged[key] = value
        }
        return merged.isEmpty ? nil : .object(merged)
    }

    private func variableObject(_ value: JSONValue?) -> [String: JSONValue]? {
        guard let value else {
            return nil
        }
        switch value {
        case .object(let object):
            return object
        case .string(let string):
            let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                return nil
            }
            if let decoded = try? RoundTrip.decodeValue(Data(trimmed.utf8)),
               let object = decoded.objectValue {
                return object
            }
            return ["custom": .string(trimmed)]
        case .number, .bool:
            return value.textValue.map { ["custom": .string($0)] }
        case .array, .null:
            return nil
        }
    }

    private func sourceSwitchBookScoreKey(sourceID: String, bookName: String, author: String?) -> String {
        SourceSwitchRankingPreferences.bookScoreKey(sourceID: sourceID, bookName: bookName, author: author)
    }

    public func saveAndroidBackup(_ backup: AndroidBackupEnvelope, id: String = "latest") throws -> String {
        let rawJSON = try jsonString(backup.exportedData())
        let createdAt = backup.raw["createdAt"]?.stringValue
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO android_backups (id, raw_json, created_at, updated_at)
                    VALUES (?, ?, ?, CURRENT_TIMESTAMP)
                    ON CONFLICT(id) DO UPDATE SET
                        raw_json = excluded.raw_json,
                        created_at = excluded.created_at,
                        updated_at = CURRENT_TIMESTAMP
                    """,
                arguments: [id, rawJSON, createdAt]
            )
        }
        return id
    }

    public func androidBackup(id: String = "latest") throws -> AndroidBackupEnvelope? {
        try queue.read { db in
            guard let rawJSON = try String.fetchOne(
                db,
                sql: "SELECT raw_json FROM android_backups WHERE id = ?",
                arguments: [id]
            ) else {
                return nil
            }
            return try AndroidBackupEnvelope(data: Data(rawJSON.utf8))
        }
    }

    @discardableResult
    public func importBackup(_ backup: AndroidBackupEnvelope, id: String = "latest") throws -> MigrationReport {
        _ = try saveAndroidBackup(sanitizedBackupForSecureStorage(backup), id: id)
        for source in backup.bookSources {
            _ = try saveBookSource(source)
        }
        for engine in backup.ttsEngines {
            _ = try saveTtsEngine(engine)
        }
        _ = try saveReplaceRules(backup.replaceRules)
        if let snapshot = backup.bookshelfSnapshot {
            for group in snapshot.groups {
                try saveBookshelfGroup(group)
            }
            try saveShelfBooks(snapshot.books)
        }
        for appearance in backup.readerAppearances {
            _ = try saveReaderAppearance(appearance)
        }
        for book in backup.localBooks {
            _ = try saveLocalBook(book)
        }
        for source in backup.subscriptionSources {
            _ = try saveSubscriptionSource(source)
        }
        for config in backup.webDAVConfigs {
            _ = try saveWebDAVConfig(config.sanitizedForSecureStorage())
        }
        for settings in backup.appSettings {
            _ = try saveAppSettings(settings)
        }
        for bookmark in backup.readerBookmarks {
            _ = try saveReaderBookmark(bookmark)
        }
        for progress in backup.readerProgressRecords {
            _ = try saveReaderProgress(progress)
        }
        for rule in backup.textTocRules {
            _ = try saveTextTocRule(rule)
        }
        for rule in backup.dictionaryRules {
            _ = try saveDictionaryRule(rule)
        }
        for history in backup.searchHistories {
            _ = try saveSearchHistory(history)
        }
        for subscription in backup.ruleSubscriptions {
            _ = try saveRuleSubscription(subscription)
        }
        for star in backup.rssStars {
            _ = try saveRssStar(star)
        }
        for server in backup.serverConfigs {
            _ = try saveServerConfig(server.sanitizedForSecureStorage())
        }
        for rule in backup.directLinkUploadRules {
            _ = try saveDirectLinkUploadRule(rule)
        }
        for rule in backup.coverRules {
            _ = try saveCoverRule(rule)
        }
        for file in backup.androidPreferenceFiles {
            try saveAndroidPreferenceFile(file)
        }
        for assist in backup.keyboardAssists {
            _ = try saveKeyboardAssist(assist)
        }
        for image in backup.cachedImages {
            try saveCachedImage(image)
        }
        return backup.migrationReport()
    }

    @discardableResult
    public func importBackupFileSet(_ fileSet: AndroidBackupFileSet, id: String = "latest") throws -> MigrationReport {
        let sanitizedFileSet = try sanitizedBackupFileSetForSecureStorage(fileSet)
        try saveAndroidBackupFileSet(sanitizedFileSet, id: id)
        let envelope = try sanitizedFileSet.envelope()
        _ = try saveAndroidBackup(envelope, id: id)
        for source in try fileSet.bookSources() {
            _ = try saveBookSource(source)
        }
        for engine in try fileSet.ttsEngines() {
            _ = try saveTtsEngine(engine)
        }
        _ = try saveReplaceRules(try fileSet.replaceRules())
        if let snapshot = try fileSet.bookshelfSnapshot() {
            for group in snapshot.groups {
                try saveBookshelfGroup(group)
            }
            try saveShelfBooks(snapshot.books)
        }
        for appearance in try fileSet.readerAppearances() {
            _ = try saveReaderAppearance(appearance)
        }
        for book in try fileSet.localBooks() {
            _ = try saveLocalBook(book)
        }
        for source in try fileSet.subscriptionSources() {
            _ = try saveSubscriptionSource(source)
        }
        for config in try fileSet.webDAVConfigs() {
            _ = try saveWebDAVConfig(config.sanitizedForSecureStorage())
        }
        for settings in try fileSet.appSettings() {
            _ = try saveAppSettings(settings)
        }
        for bookmark in try fileSet.bookmarks() {
            _ = try saveReaderBookmark(bookmark)
        }
        for progress in try fileSet.readProgressRecords() {
            _ = try saveReaderProgress(progress)
        }
        for rule in try fileSet.textTocRules() {
            _ = try saveTextTocRule(rule)
        }
        for rule in try fileSet.dictionaryRules() {
            _ = try saveDictionaryRule(rule)
        }
        for history in try fileSet.searchHistories() {
            _ = try saveSearchHistory(history)
        }
        for subscription in try fileSet.ruleSubscriptions() {
            _ = try saveRuleSubscription(subscription)
        }
        for star in try fileSet.rssStars() {
            _ = try saveRssStar(star)
        }
        for server in try fileSet.serverConfigs() {
            _ = try saveServerConfig(server.sanitizedForSecureStorage())
        }
        for rule in try fileSet.directLinkUploadRules() {
            _ = try saveDirectLinkUploadRule(rule)
        }
        for rule in try fileSet.coverRules() {
            _ = try saveCoverRule(rule)
        }
        for file in fileSet.androidPreferenceFiles() {
            try saveAndroidPreferenceFile(file)
        }
        for assist in try fileSet.keyboardAssists() {
            _ = try saveKeyboardAssist(assist)
        }
        for image in try fileSet.cachedImages() {
            try saveCachedImage(image)
        }
        return fileSet.migrationReport()
    }

    private func sanitizedBackupForSecureStorage(_ backup: AndroidBackupEnvelope) -> AndroidBackupEnvelope {
        var raw = backup.raw
        for key in Self.webDAVBackupKeys {
            guard let value = raw[key] else {
                continue
            }
            raw[key] = sanitizedWebDAVConfigValue(value)
        }
        for key in Self.serverBackupKeys {
            guard let value = raw[key] else {
                continue
            }
            raw[key] = sanitizedServerConfigValue(value)
        }
        return AndroidBackupEnvelope(raw: raw)
    }

    private func sanitizedBackupFileSetForSecureStorage(_ fileSet: AndroidBackupFileSet) throws -> AndroidBackupFileSet {
        var files = fileSet.files
        if let data = files[AndroidBackupFileName.webDAV] {
            let value = try RoundTrip.decodeValue(data)
            files[AndroidBackupFileName.webDAV] = try RoundTrip.encodeValue(sanitizedWebDAVConfigValue(value))
        }
        if let data = files[AndroidBackupFileName.servers],
           let value = try? RoundTrip.decodeValue(data) {
            files[AndroidBackupFileName.servers] = try RoundTrip.encodeValue(sanitizedServerConfigValue(value))
        }
        return AndroidBackupFileSet(files: files)
    }

    private func sanitizedWebDAVConfigValue(_ value: JSONValue) -> JSONValue {
        switch value {
        case .object(let object):
            return .object(WebDAVConfig(raw: object).sanitizedForSecureStorage().raw)
        case .array(let values):
            return .array(values.map(sanitizedWebDAVConfigValue))
        case .string, .number, .bool, .null:
            return value
        }
    }

    private func sanitizedServerConfigValue(_ value: JSONValue) -> JSONValue {
        switch value {
        case .object(let object):
            return .object(ServerConfigEnvelope(raw: object).sanitizedForSecureStorage().raw)
        case .array(let values):
            return .array(values.map(sanitizedServerConfigValue))
        case .string, .number, .bool, .null:
            return value
        }
    }

    private static let webDAVBackupKeys = ["webDAVConfigs", "webDavConfigs", "webDAV", "webDav"]
    private static let serverBackupKeys = ["serverConfigs", "servers"]

    public func exportBackup(createdAt: String? = nil, includeImageCache: Bool = false) throws -> AndroidBackupEnvelope {
        var raw: [String: JSONValue] = [
            "backupVersion": .number(1),
            "bookSources": .array(try bookSources().map { .object($0.raw) }),
            "ttsEngines": .array(try ttsEngines().map { .object($0.raw) }),
            "replaceRules": .array(try replaceRules().map { .object($0.raw) }),
            "bookshelf": try jsonValue(BookshelfBackupSnapshot(
                groups: bookshelfGroups(),
                books: shelfBooks(sortMode: .custom)
            )),
            "readerAppearances": .array(try readerAppearances().map { .object(readerAppearanceRawForExport($0)) }),
            "localBooks": try jsonValue(localBooks()),
            "subscriptionSources": .array(try subscriptionSources().map { .object($0.raw) }),
            "webDAVConfigs": .array(try webDAVConfigs().map { .object($0.raw) }),
            "settings": .array(try appSettingsList().map { .object($0.raw) }),
            "bookmarks": .array(try readerBookmarks().map { .object($0.raw) }),
            "readProgressRecords": .array(try readerProgressRecords().map { .object($0.raw) }),
            "textTocRules": .array(try textTocRules().map { .object($0.raw) }),
            "dictionaryRules": .array(try dictionaryRules().map { .object($0.raw) }),
            "searchHistories": .array(try searchHistoryEntries().map(\.raw)),
            "ruleSubscriptions": .array(try ruleSubscriptions().map { .object($0.raw) }),
            "rssStars": .array(try rssStars().map { .object($0.raw) }),
            "serverConfigs": .array(try serverConfigs().map { .object($0.raw) }),
            "directLinkUploadRules": .array(try directLinkUploadRules().map { .object($0.raw) }),
            "coverRules": .array(try coverRules().map { .object($0.raw) }),
            "androidPreferenceFiles": try jsonValue(androidPreferenceFiles()),
            "keyboardAssists": .array(try keyboardAssists().map { .object($0.raw) })
        ]
        if includeImageCache {
            raw["cachedImages"] = try jsonValue(cachedImages())
        }
        if let createdAt {
            raw["createdAt"] = .string(createdAt)
        }
        return AndroidBackupEnvelope(raw: raw)
    }

    public func saveAndroidBackupFileSet(_ fileSet: AndroidBackupFileSet, id: String = "latest") throws {
        try queue.write { db in
            try db.execute(
                sql: "DELETE FROM android_backup_files WHERE backup_id = ?",
                arguments: [id]
            )
            for name in fileSet.fileNames {
                guard let data = fileSet.files[name] else {
                    continue
                }
                try db.execute(
                    sql: """
                        INSERT INTO android_backup_files (backup_id, path, body_base64, updated_at)
                        VALUES (?, ?, ?, CURRENT_TIMESTAMP)
                        """,
                    arguments: [id, name, data.base64EncodedString()]
                )
            }
        }
    }

    public func androidBackupFileSet(id: String = "latest") throws -> AndroidBackupFileSet? {
        try queue.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: "SELECT path, body_base64 FROM android_backup_files WHERE backup_id = ? ORDER BY path",
                arguments: [id]
            )
            guard !rows.isEmpty else {
                return nil
            }

            var files = [String: Data]()
            for row in rows {
                let path: String = row["path"]
                let bodyBase64: String = row["body_base64"]
                files[path] = Data(base64Encoded: bodyBase64) ?? Data()
            }
            return AndroidBackupFileSet(files: files)
        }
    }

    public func exportBackupFileSet(id: String = "latest", includeImageCache: Bool = false) throws -> AndroidBackupFileSet {
        var files = try androidBackupFileSet(id: id)?.files ?? [:]
        files[AndroidBackupFileName.bookSource] = try RoundTrip.encodeArray(
            bookSources().map { .object($0.raw) }
        )
        files[AndroidBackupFileName.httpTTS] = try RoundTrip.encodeArray(
            ttsEngines().map { .object($0.raw) }
        )
        files[AndroidBackupFileName.replaceRule] = try RoundTrip.encodeArray(
            replaceRules().map { .object($0.raw) }
        )
        files[AndroidBackupFileName.bookshelf] = try jsonData(BookshelfBackupSnapshot(
            groups: bookshelfGroups(),
            books: shelfBooks(sortMode: .custom)
        ))
        files[AndroidBackupFileName.readerAppearance] = try RoundTrip.encodeArray(
            readerAppearances().map { .object(readerAppearanceRawForExport($0)) }
        )
        files[AndroidBackupFileName.localBook] = try jsonData(localBooks())
        files[AndroidBackupFileName.subscriptionSource] = try RoundTrip.encodeArray(
            subscriptionSources().map { .object($0.raw) }
        )
        files[AndroidBackupFileName.webDAV] = try RoundTrip.encodeArray(
            webDAVConfigs().map { .object($0.raw) }
        )
        files[AndroidBackupFileName.appSettings] = try RoundTrip.encodeArray(
            appSettingsList().map { .object($0.raw) }
        )
        files[AndroidBackupFileName.bookmark] = try RoundTrip.encodeArray(
            readerBookmarks().map { .object($0.raw) }
        )
        files[AndroidBackupFileName.readRecord] = try RoundTrip.encodeArray(
            readerProgressRecords().map { .object($0.raw) }
        )
        files[AndroidBackupFileName.txtTocRule] = try RoundTrip.encodeArray(
            textTocRules().map { .object($0.raw) }
        )
        files[AndroidBackupFileName.dictRule] = try RoundTrip.encodeArray(
            dictionaryRules().map { .object($0.raw) }
        )
        files[AndroidBackupFileName.searchHistory] = try RoundTrip.encodeArray(
            searchHistoryEntries().map(\.raw)
        )
        files[AndroidBackupFileName.sourceSub] = try RoundTrip.encodeArray(
            ruleSubscriptions().map { .object($0.raw) }
        )
        files[AndroidBackupFileName.rssStar] = try RoundTrip.encodeArray(
            rssStars().map { .object($0.raw) }
        )
        files[AndroidBackupFileName.servers] = try RoundTrip.encodeArray(
            serverConfigs().map { .object($0.raw) }
        )
        if let rule = try directLinkUploadRules().first {
            files[AndroidBackupFileName.directLinkUploadRule] = try RoundTrip.encodeObject(rule.raw)
        }
        if let rule = try coverRules().first {
            files[AndroidBackupFileName.coverRule] = try RoundTrip.encodeObject(rule.raw)
        }
        for file in try androidPreferenceFiles() {
            files[file.fileName] = file.exportedData()
        }
        files[AndroidBackupFileName.keyboardAssists] = try RoundTrip.encodeArray(
            keyboardAssists().map { .object($0.raw) }
        )
        if includeImageCache {
            files[AndroidBackupFileName.imageCache] = try jsonData(cachedImages())
        } else {
            files.removeValue(forKey: AndroidBackupFileName.imageCache)
        }
        return AndroidBackupFileSet(files: files)
    }

    public func saveCookieStore(_ store: SourceCookieStore) throws {
        try queue.write { db in
            try db.execute(sql: "DELETE FROM source_cookies")
            for (sourceID, cookies) in store.cookiesBySourceID {
                for (name, value) in cookies {
                    try db.execute(
                        sql: """
                            INSERT INTO source_cookies (source_id, name, value, updated_at)
                            VALUES (?, ?, ?, CURRENT_TIMESTAMP)
                            ON CONFLICT(source_id, name) DO UPDATE SET
                                value = excluded.value,
                                updated_at = CURRENT_TIMESTAMP
                            """,
                        arguments: [sourceID, name, value]
                    )
                }
            }
        }
    }

    public func removeCookies(sourceIDs: [String]) throws {
        var seen = Set<String>()
        let ids = sourceIDs.compactMap { sourceID -> String? in
            let trimmed = sourceID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !seen.contains(trimmed) else {
                return nil
            }
            seen.insert(trimmed)
            return trimmed
        }
        guard !ids.isEmpty else {
            return
        }

        try queue.write { db in
            for id in ids {
                try db.execute(
                    sql: "DELETE FROM source_cookies WHERE source_id = ?",
                    arguments: [id]
                )
            }
        }
    }

    public func cookieStore() throws -> SourceCookieStore {
        try queue.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: "SELECT source_id, name, value FROM source_cookies ORDER BY source_id, name"
            )
            let cookies = rows.reduce(into: [String: [String: String]]()) { result, row in
                let sourceID: String = row["source_id"]
                let name: String = row["name"]
                let value: String = row["value"]
                result[sourceID, default: [:]][name] = value
            }
            return SourceCookieStore(cookiesBySourceID: cookies)
        }
    }

    public func saveBookshelfGroup(_ group: BookshelfGroup) throws {
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO bookshelf_groups (id, name, sort_order, updated_at)
                    VALUES (?, ?, ?, CURRENT_TIMESTAMP)
                    ON CONFLICT(id) DO UPDATE SET
                        name = excluded.name,
                        sort_order = excluded.sort_order,
                        updated_at = CURRENT_TIMESTAMP
                    """,
                arguments: [group.id, group.name, group.sortOrder]
            )
        }
    }

    public func bookshelfGroups() throws -> [BookshelfGroup] {
        try queue.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: "SELECT id, name, sort_order FROM bookshelf_groups ORDER BY sort_order, name, id"
            )
            return rows.map { row in
                BookshelfGroup(
                    id: row["id"],
                    name: row["name"],
                    sortOrder: row["sort_order"]
                )
            }
        }
    }

    public func deleteBookshelfGroup(id: String, moveBooksToGroupID: String? = nil) throws {
        try queue.write { db in
            let rows = try Row.fetchAll(
                db,
                sql: "SELECT * FROM shelf_books ORDER BY \(orderClause(for: .custom))"
            )
            let affectedBooks = rows
                .map(shelfBook(row:))
                .filter { Self.bookshelfGroupID($0.groupID, contains: id) }
            for var book in affectedBooks {
                let withoutDeletedGroup = Self.removingBookshelfGroup(id, from: book.groupID)
                book.groupID = moveBooksToGroupID.map {
                    Self.addingBookshelfGroup($0, to: withoutDeletedGroup)
                } ?? withoutDeletedGroup
                try saveShelfBook(book, db: db)
            }
            try db.execute(sql: "DELETE FROM bookshelf_groups WHERE id = ?", arguments: [id])
        }
    }

    public func saveShelfBook(_ book: ShelfBook) throws {
        try queue.write { db in
            try saveShelfBook(book, db: db)
        }
    }

    public func saveShelfBooks(_ books: [ShelfBook]) throws {
        for book in books {
            try saveShelfBook(book)
        }
    }

    @discardableResult
    public func saveBookInfoBook(_ book: ShelfBook, inheritReaderProgress: Bool = true) throws -> String? {
        let storedBook = try queue.write { db -> ShelfBook in
            var storedBook = book
            if storedBook.customOrder == 0 {
                let minOrder = try Int.fetchOne(db, sql: "SELECT MIN(custom_order) FROM shelf_books") ?? 0
                storedBook.customOrder = minOrder - 1
            }
            try saveShelfBook(storedBook, db: db)
            return storedBook
        }
        guard inheritReaderProgress else {
            return nil
        }
        return try inheritLatestReaderProgress(to: storedBook)
    }

    @discardableResult
    public func addShelfBook(_ book: ShelfBook, inheritReaderProgress: Bool = true) throws -> String? {
        let storedBook = try queue.write { db in
            try addShelfBook(book, db: db)
        }
        guard inheritReaderProgress else {
            return nil
        }
        return try inheritLatestReaderProgress(to: storedBook)
    }

    @discardableResult
    public func addShelfBookByBookURL(_ book: ShelfBook, inheritReaderProgress: Bool = true) throws -> String? {
        let storedBook = try queue.write { db in
            try addShelfBookByBookURL(book, db: db)
        }
        guard inheritReaderProgress else {
            return nil
        }
        return try inheritLatestReaderProgress(to: storedBook)
    }

    private func addShelfBook(_ book: ShelfBook, db: Database) throws -> ShelfBook {
        var storedBook = book
        let shouldInheritDuplicateOrder = storedBook.customOrder == 0
        let minOrder = try Int.fetchOne(db, sql: "SELECT MIN(custom_order) FROM shelf_books") ?? 0
        if storedBook.customOrder == 0 {
            storedBook.customOrder = minOrder - 1
        }
        if let duplicate = try shelfBookMatching(
            bookURL: storedBook.bookURL,
            title: storedBook.title,
            author: storedBook.author,
            db: db
        ) {
            let shouldInheritOrder = shouldInheritDuplicateOrder && isSameTitleAuthorMigration(storedBook, duplicate)
            let inheritedRawAndroidJSON = storedBook.rawAndroidJSON == nil && duplicate.rawAndroidJSON != nil
            storedBook.mergeAndroidCustomMetadata(from: duplicate)
            if inheritedRawAndroidJSON {
                storedBook.rawAndroidJSON = BookshelfAndroidRawJSON.applyingIdentity(
                    to: storedBook.rawAndroidJSON,
                    title: storedBook.title,
                    bookURL: storedBook.bookURL,
                    sourceID: storedBook.sourceID,
                    sourceName: storedBook.sourceName,
                    tocURL: nil
                )
            }
            if storedBook.lastReadAt == nil {
                storedBook.lastReadAt = duplicate.lastReadAt
            }
            if shouldInheritOrder {
                storedBook.customOrder = duplicate.customOrder
            }
            if duplicate.id != storedBook.id {
                try deleteShelfBookDependents(bookID: duplicate.id, db: db)
                try db.execute(sql: "DELETE FROM shelf_books WHERE id = ?", arguments: [duplicate.id])
            }
        }
        try saveShelfBook(storedBook, db: db)
        return storedBook
    }

    private func addShelfBookByBookURL(_ book: ShelfBook, db: Database) throws -> ShelfBook {
        var storedBook = book
        let minOrder = try Int.fetchOne(db, sql: "SELECT MIN(custom_order) FROM shelf_books") ?? 0
        if storedBook.customOrder == 0 {
            storedBook.customOrder = minOrder - 1
        }
        if let duplicate = try shelfBookMatching(bookURL: storedBook.bookURL, db: db) {
            let inheritedRawAndroidJSON = storedBook.rawAndroidJSON == nil && duplicate.rawAndroidJSON != nil
            storedBook.mergeAndroidCustomMetadata(from: duplicate)
            if inheritedRawAndroidJSON {
                storedBook.rawAndroidJSON = BookshelfAndroidRawJSON.applyingIdentity(
                    to: storedBook.rawAndroidJSON,
                    title: storedBook.title,
                    bookURL: storedBook.bookURL,
                    sourceID: storedBook.sourceID,
                    sourceName: storedBook.sourceName,
                    tocURL: nil
                )
            }
            if storedBook.lastReadAt == nil {
                storedBook.lastReadAt = duplicate.lastReadAt
            }
            if duplicate.id != storedBook.id {
                try deleteShelfBookDependents(bookID: duplicate.id, db: db)
                try db.execute(sql: "DELETE FROM shelf_books WHERE id = ?", arguments: [duplicate.id])
            }
        }
        try saveShelfBook(storedBook, db: db)
        return storedBook
    }

    private func deleteShelfBookDependents(bookID: String, db: Database) throws {
        for table in [
            "shelf_book_chapters",
            "chapter_cache",
            "chapter_cache_queue",
            "book_update_queue",
            "book_update_logs",
            "source_switch_history"
        ] {
            try db.execute(sql: "DELETE FROM \(table) WHERE book_id = ?", arguments: [bookID])
        }
    }

    private func shelfBookMatching(bookURL: String?, title: String, author: String?, db: Database) throws -> ShelfBook? {
        if let matchedByURL = try shelfBookMatching(bookURL: bookURL, db: db) {
            return matchedByURL
        }
        return try shelfBookMatching(title: title, author: author, db: db)
    }

    private func shelfBookMatching(bookURL: String?, db: Database) throws -> ShelfBook? {
        guard let trimmedBookURL = bookURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmedBookURL.isEmpty else {
            return nil
        }
        return try Row.fetchOne(
            db,
            sql: """
                SELECT * FROM shelf_books
                WHERE book_url = ?
                ORDER BY updated_at DESC, id ASC
                LIMIT 1
                """,
            arguments: [trimmedBookURL]
        ).map(shelfBook(row:))
    }

    private func shelfBookMatching(title: String, author: String?, db: Database) throws -> ShelfBook? {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedAuthor = author?.trimmingCharacters(in: .whitespacesAndNewlines)
        let row: Row?
        if let trimmedAuthor, !trimmedAuthor.isEmpty {
            row = try Row.fetchOne(
                db,
                sql: """
                    SELECT * FROM shelf_books
                    WHERE title = ? AND author = ?
                    ORDER BY updated_at DESC, id ASC
                    LIMIT 1
                    """,
                arguments: [trimmedTitle, trimmedAuthor]
            )
        } else {
            row = try Row.fetchOne(
                db,
                sql: """
                    SELECT * FROM shelf_books
                    WHERE title = ? AND (author IS NULL OR TRIM(author) = '')
                    ORDER BY updated_at DESC, id ASC
                    LIMIT 1
                    """,
                arguments: [trimmedTitle]
            )
        }
        return row.map(shelfBook(row:))
    }

    private func isSameTitleAuthorMigration(_ book: ShelfBook, _ duplicate: ShelfBook) -> Bool {
        let bookURL = book.bookURL?.trimmingCharacters(in: .whitespacesAndNewlines)
        let duplicateURL = duplicate.bookURL?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard bookURL != duplicateURL else {
            return false
        }
        let titleMatches = book.title.trimmingCharacters(in: .whitespacesAndNewlines)
            == duplicate.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let authorMatches = (book.author ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            == (duplicate.author ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return titleMatches && authorMatches
    }

    private func saveShelfBook(_ book: ShelfBook, db: Database) throws {
        try db.execute(
            sql: """
                INSERT INTO shelf_books (
                    id, title, author, source_id, source_name, book_url, group_id,
                    kind, cover_url, intro, word_count,
                    custom_cover_url, custom_intro, custom_tag, can_update,
                    read_config_json, variable_json, raw_android_json,
                    is_pinned, custom_order,
                    latest_chapter_title, book_updated_at, last_read_at, updated_at
                )
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
                ON CONFLICT(id) DO UPDATE SET
                    title = excluded.title,
                    author = excluded.author,
                    source_id = excluded.source_id,
                    source_name = excluded.source_name,
                    book_url = excluded.book_url,
                    group_id = excluded.group_id,
                    kind = excluded.kind,
                    cover_url = excluded.cover_url,
                    intro = excluded.intro,
                    word_count = excluded.word_count,
                    custom_cover_url = excluded.custom_cover_url,
                    custom_intro = excluded.custom_intro,
                    custom_tag = excluded.custom_tag,
                    can_update = excluded.can_update,
                    read_config_json = excluded.read_config_json,
                    variable_json = excluded.variable_json,
                    raw_android_json = excluded.raw_android_json,
                    is_pinned = excluded.is_pinned,
                    custom_order = excluded.custom_order,
                    latest_chapter_title = excluded.latest_chapter_title,
                    book_updated_at = excluded.book_updated_at,
                    last_read_at = excluded.last_read_at,
                    updated_at = CURRENT_TIMESTAMP
                """,
            arguments: [
                book.id,
                book.title,
                book.author,
                book.sourceID,
                book.sourceName,
                book.bookURL,
                book.groupID,
                book.kind,
                book.coverURL,
                book.intro,
                book.wordCount,
                book.customCoverURL,
                book.customIntro,
                book.customTag,
                book.canUpdate.map { $0 ? 1 : 0 },
                try book.readConfig.map { try jsonString(jsonData($0)) },
                try book.variable.map { try jsonString(jsonData($0)) },
                try book.rawAndroidJSON.map { try jsonString(jsonData($0)) },
                book.isPinned ? 1 : 0,
                book.customOrder,
                book.latestChapterTitle,
                book.updatedAt,
                book.lastReadAt
            ]
        )
    }

    @discardableResult
    public func inheritLatestReaderProgress(to book: ShelfBook) throws -> String? {
        guard let bookURL = book.bookURL?.trimmingCharacters(in: .whitespacesAndNewlines), !bookURL.isEmpty else {
            return nil
        }
        let records = try readerProgressRecords() + shelfBookProgressRecords(matching: book)
        guard let latestProgress = ReaderProgressResumeResolver().latestProgress(
            from: records,
            bookTitle: book.title,
            author: book.author
        ) else {
            return nil
        }
        let inheritedProgress = latestProgress.copyingBookIdentity(
            title: book.title,
            author: book.author,
            bookURL: bookURL
        )
        let progressID = try saveReaderProgress(inheritedProgress)
        try saveShelfBook(book.applyingInheritedProgress(inheritedProgress))
        return progressID
    }

    private func shelfBookProgressRecords(matching book: ShelfBook) throws -> [ReaderProgressEnvelope] {
        try shelfBooks().compactMap { candidate in
            guard sameBookIdentity(candidate, book),
                  let progress = readerProgress(fromShelfBook: candidate) else {
                return nil
            }
            return progress
        }
    }

    private func sameBookIdentity(_ left: ShelfBook, _ right: ShelfBook) -> Bool {
        left.title.trimmingCharacters(in: .whitespacesAndNewlines)
            == right.title.trimmingCharacters(in: .whitespacesAndNewlines)
            && (left.author ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                == (right.author ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func readerProgress(fromShelfBook book: ShelfBook) -> ReaderProgressEnvelope? {
        guard var raw = book.rawAndroidJSON?.objectValue else {
            return nil
        }
        let hasProgress = [
            "durChapterIndex",
            "chapterIndex",
            "durChapterPos",
            "chapterPos",
            "chapterPosition",
            "durChapterTitle",
            "chapterTitle",
            "chapterName"
        ].contains { raw[$0] != nil }
        guard hasProgress else {
            return nil
        }

        let progressID = book.bookURL?.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw["id"] == nil, let progressID, !progressID.isEmpty {
            raw["id"] = .string(progressID)
        }
        if raw["bookUrl"] == nil, let bookURL = book.bookURL?.trimmingCharacters(in: .whitespacesAndNewlines), !bookURL.isEmpty {
            raw["bookUrl"] = .string(bookURL)
        }
        raw["name"] = .string(book.title)
        raw["bookName"] = .string(book.title)
        if let author = book.author?.trimmingCharacters(in: .whitespacesAndNewlines), !author.isEmpty {
            raw["author"] = .string(author)
            raw["bookAuthor"] = .string(author)
        }
        if raw["durChapterTime"] == nil,
           let lastReadAt = book.lastReadAt?.trimmingCharacters(in: .whitespacesAndNewlines),
           !lastReadAt.isEmpty {
            raw["durChapterTime"] = .string(lastReadAt)
        }
        return ReaderProgressEnvelope(raw: raw)
    }

    public func shelfBooks(groupID: String? = nil, sortMode: BookshelfSortMode = .custom) throws -> [ShelfBook] {
        try queue.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: "SELECT * FROM shelf_books ORDER BY \(orderClause(for: sortMode))"
            )
            let books = rows.map(shelfBook(row:))
            guard let groupID else {
                return books
            }
            return books.filter { Self.bookshelfGroupID($0.groupID, contains: groupID) }
        }
    }

    public func shelfBook(bookURL: String) throws -> ShelfBook? {
        let trimmedBookURL = bookURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedBookURL.isEmpty else {
            return nil
        }
        return try queue.read { db in
            try Row.fetchOne(
                db,
                sql: """
                    SELECT * FROM shelf_books
                    WHERE book_url = ?
                    ORDER BY updated_at DESC, id ASC
                    LIMIT 1
                    """,
                arguments: [trimmedBookURL]
            ).map(shelfBook(row:))
        }
    }

    public func shelfBook(title: String, author: String?) throws -> ShelfBook? {
        try queue.read { db in
            try shelfBookMatching(title: title, author: author, db: db)
        }
    }

    public func updateShelfBooks(ids: [String], update: BookshelfBatchUpdate) throws {
        guard !ids.isEmpty else {
            return
        }
        try queue.write { db in
            for id in ids {
                if update.groupID != nil {
                    try db.execute(
                        sql: "UPDATE shelf_books SET group_id = ?, updated_at = CURRENT_TIMESTAMP WHERE id = ?",
                        arguments: [update.groupID, id]
                    )
                }
                if let isPinned = update.isPinned {
                    try db.execute(
                        sql: "UPDATE shelf_books SET is_pinned = ?, updated_at = CURRENT_TIMESTAMP WHERE id = ?",
                        arguments: [isPinned ? 1 : 0, id]
                    )
                }
            }
        }
    }

    public func addShelfBooks(ids: [String], toGroupID groupID: String) throws {
        guard !ids.isEmpty else {
            return
        }
        try queue.write { db in
            let books = try shelfBooks(ids: ids, db: db)
            for var book in books {
                book.groupID = Self.addingBookshelfGroup(groupID, to: book.groupID)
                try saveShelfBook(book, db: db)
            }
        }
    }

    public func removeShelfBooks(ids: [String], fromGroupID groupID: String) throws {
        guard !ids.isEmpty else {
            return
        }
        try queue.write { db in
            let books = try shelfBooks(ids: ids, db: db)
            for var book in books {
                book.groupID = Self.removingBookshelfGroup(groupID, from: book.groupID)
                try saveShelfBook(book, db: db)
            }
        }
    }

    public func reorderShelfBooks(ids: [String]) throws {
        try queue.write { db in
            for (index, id) in ids.enumerated() {
                try db.execute(
                    sql: "UPDATE shelf_books SET custom_order = ?, updated_at = CURRENT_TIMESTAMP WHERE id = ?",
                    arguments: [index, id]
                )
            }
        }
    }

    public func deleteShelfBooks(ids: [String]) throws {
        guard !ids.isEmpty else {
            return
        }
        try queue.write { db in
            for id in ids {
                try db.execute(sql: "DELETE FROM shelf_books WHERE id = ?", arguments: [id])
            }
        }
    }

    @discardableResult
    public func moveShelfBookToTop(id: String, movedAt: String? = nil) throws -> ShelfBook? {
        try queue.write { db in
            guard var book = try shelfBooks(ids: [id], db: db).first else {
                return nil
            }
            let minOrder = try Int.fetchOne(db, sql: "SELECT MIN(custom_order) FROM shelf_books") ?? 0
            book.customOrder = minOrder - 1
            if let movedAt = movedAt?.trimmingCharacters(in: .whitespacesAndNewlines),
               !movedAt.isEmpty {
                book.lastReadAt = movedAt
                if var raw = book.rawAndroidJSON?.objectValue {
                    raw["durChapterTime"] = .string(movedAt)
                    book.rawAndroidJSON = .object(raw)
                }
            }
            try saveShelfBook(book, db: db)
            return book
        }
    }

    public func recordSourceSwitch(
        book: ShelfBook,
        result: SourceSwitchResult,
        currentChapter: SourceChapter? = nil,
        id: String = UUID().uuidString,
        switchedAt: String
    ) throws -> SourceSwitchHistoryEntry {
        let storedBook = try shelfBooks().first { $0.id == book.id }
        let sourceRawAndroidJSON = book.rawAndroidJSON ?? storedBook?.rawAndroidJSON
        let sourceVariable = book.variable ?? storedBook?.variable
        let fromTOCURL = BookshelfAndroidRawJSON.tocURL(from: sourceRawAndroidJSON)
        let entry = SourceSwitchHistoryEntry(
            id: id,
            bookID: book.id,
            bookTitle: book.title,
            author: book.author,
            from: SourceSwitchPointer(
                sourceID: book.sourceID,
                sourceName: book.sourceName,
                bookURL: book.bookURL,
                tocURL: fromTOCURL,
                bookTitle: book.title,
                author: book.author,
                kind: book.kind,
                coverURL: book.coverURL,
                intro: book.intro,
                wordCount: book.wordCount,
                latestChapterTitle: book.latestChapterTitle,
                updatedAt: book.updatedAt,
                variable: sourceVariable,
                chapterTitle: currentChapter?.title,
                chapterURL: currentChapter?.url,
                chapterBaseURL: currentChapter?.baseURL,
                chapterIndex: currentChapter?.order
            ),
            to: SourceSwitchPointer(
                sourceID: result.candidate.sourceID,
                sourceName: result.candidate.sourceName,
                bookURL: result.candidate.bookURL,
                tocURL: result.candidate.tocURL,
                bookTitle: result.candidate.bookName,
                author: result.candidate.author ?? book.author,
                kind: result.candidate.kind ?? book.kind,
                coverURL: result.candidate.coverURL ?? book.coverURL,
                intro: result.candidate.intro ?? book.intro,
                wordCount: result.candidate.wordCount ?? book.wordCount,
                latestChapterTitle: result.candidate.latestChapterTitle ?? book.latestChapterTitle,
                updatedAt: result.candidate.updatedAt ?? book.updatedAt,
                variable: mergedBookVariable(base: sourceVariable, incoming: result.candidate.variable),
                chapterTitle: result.chapterMatch.matchedChapter?.title,
                chapterURL: result.chapterMatch.matchedChapter?.url,
                chapterBaseURL: result.chapterMatch.matchedChapter?.baseURL,
                chapterIndex: result.chapterMatch.matchedChapter?.order
            ),
            matchedChapterKind: result.chapterMatch.kind,
            score: result.totalScore,
            switchedAt: switchedAt
        )
        let rawJSON = try jsonString(jsonData(entry))
        let targetRawAndroidJSON = BookshelfAndroidRawJSON.applyingIdentity(
            to: sourceRawAndroidJSON,
            pointer: entry.to,
            fallbackTitle: book.title,
            clearingUpdateError: true
        )
        let targetRawJSON = try targetRawAndroidJSON.map { try jsonString(jsonData($0)) }
        let targetVariableJSON = try entry.to.variable.map { try jsonString(jsonData($0)) }

        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO source_switch_history (
                        id, book_id, book_title, author, from_source_id, to_source_id,
                        switched_at, raw_json, updated_at
                    )
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
                    ON CONFLICT(id) DO UPDATE SET
                        book_id = excluded.book_id,
                        book_title = excluded.book_title,
                        author = excluded.author,
                        from_source_id = excluded.from_source_id,
                        to_source_id = excluded.to_source_id,
                        switched_at = excluded.switched_at,
                        raw_json = excluded.raw_json,
                        updated_at = CURRENT_TIMESTAMP
                    """,
                arguments: [
                    entry.id,
                    entry.bookID,
                    entry.bookTitle,
                    entry.author,
                    entry.from.sourceID,
                    entry.to.sourceID,
                    entry.switchedAt,
                    rawJSON
                ]
            )
            try db.execute(
                sql: """
                    UPDATE shelf_books
                        SET title = ?, author = ?, source_id = ?, source_name = ?, book_url = ?,
                        kind = ?, cover_url = ?, intro = ?, word_count = ?,
                        latest_chapter_title = ?, book_updated_at = ?, variable_json = ?, raw_android_json = ?,
                        updated_at = CURRENT_TIMESTAMP
                    WHERE id = ?
                    """,
                arguments: [
                    entry.to.bookTitle ?? book.title,
                    entry.to.author,
                    entry.to.sourceID,
                    entry.to.sourceName,
                    entry.to.bookURL,
                    entry.to.kind,
                    entry.to.coverURL,
                    entry.to.intro,
                    entry.to.wordCount,
                    entry.to.latestChapterTitle,
                    entry.to.updatedAt,
                    targetVariableJSON,
                    targetRawJSON,
                    entry.bookID
                ]
            )
        }
        _ = try replaceShelfBookChapters(
            result.candidate.chapters,
            bookID: entry.bookID,
            sourceID: entry.to.sourceID,
            cachedAt: switchedAt
        )
        if let progress = try migratedSourceSwitchProgress(
            from: entry.from,
            to: entry.to,
            fallbackTitle: entry.bookTitle,
            fallbackAuthor: entry.author,
            chapters: result.candidate.chapters
        ) {
            let savedProgressID = try saveReaderProgress(progress)
            if let oldProgressID = trimmedNonEmpty(entry.from.bookURL),
               oldProgressID != savedProgressID {
                _ = try deleteReaderProgress(id: oldProgressID)
            }
        }
        return entry
    }

    public func sourceSwitchHistory(bookID: String? = nil) throws -> [SourceSwitchHistoryEntry] {
        try queue.read { db in
            let whereClause = bookID == nil ? "" : "WHERE book_id = ?"
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT raw_json FROM source_switch_history \(whereClause)
                    ORDER BY switched_at DESC, updated_at DESC, rowid DESC
                    """,
                arguments: bookID.map { [$0] } ?? []
            )
            return try rows.map { row in
                let rawJSON: String = row["raw_json"]
                return try JSONDecoder().decode(SourceSwitchHistoryEntry.self, from: Data(rawJSON.utf8))
            }
        }
    }

    public func latestSourceSwitchHistory(bookID: String) throws -> SourceSwitchHistoryEntry? {
        try sourceSwitchHistory(bookID: bookID).first
    }

    @discardableResult
    public func rollbackSourceSwitch(_ entry: SourceSwitchHistoryEntry) throws -> SourceSwitchRollbackPlan {
        let plan = entry.rollbackPlan()
        let storedRestoredChapters = try shelfBookChapters(bookID: plan.bookID, sourceID: plan.restored.sourceID)
        let restoredChapters = storedRestoredChapters.isEmpty
            ? fallbackChapters(from: plan.restored)
            : storedRestoredChapters.map(\.sourceChapter)
        let currentRawAndroidJSON = try shelfBooks().first { $0.id == plan.bookID }?.rawAndroidJSON
        let restoredRawAndroidJSON = BookshelfAndroidRawJSON.applyingIdentity(
            to: currentRawAndroidJSON,
            pointer: plan.restored,
            fallbackTitle: entry.bookTitle,
            clearingUpdateError: true
        )
        let restoredRawJSON = try restoredRawAndroidJSON.map { try jsonString(jsonData($0)) }
        let restoredVariableJSON = try plan.restored.variable.map { try jsonString(jsonData($0)) }
        let progress = try migratedSourceSwitchProgress(
            from: entry.to,
            to: entry.from,
            fallbackTitle: entry.bookTitle,
            fallbackAuthor: entry.author,
            chapters: restoredChapters
        )
        try queue.write { db in
            try db.execute(
                sql: """
                    UPDATE shelf_books
                    SET title = ?, author = ?, source_id = ?, source_name = ?, book_url = ?,
                        kind = ?, cover_url = ?, intro = ?, word_count = ?,
                        latest_chapter_title = ?, book_updated_at = ?, variable_json = ?, raw_android_json = ?,
                        updated_at = CURRENT_TIMESTAMP
                    WHERE id = ?
                    """,
                arguments: [
                    plan.restored.bookTitle ?? entry.bookTitle,
                    plan.restored.author,
                    plan.restored.sourceID,
                    plan.restored.sourceName,
                    plan.restored.bookURL,
                    plan.restored.kind,
                    plan.restored.coverURL,
                    plan.restored.intro,
                    plan.restored.wordCount,
                    plan.restored.latestChapterTitle,
                    plan.restored.updatedAt,
                    restoredVariableJSON,
                    restoredRawJSON,
                    plan.bookID
                ]
            )
            try db.execute(
                sql: "DELETE FROM source_switch_history WHERE id = ?",
                arguments: [entry.id]
            )
        }
        if let progress {
            let savedProgressID = try saveReaderProgress(progress)
            if let oldProgressID = trimmedNonEmpty(entry.to.bookURL),
               oldProgressID != savedProgressID {
                _ = try deleteReaderProgress(id: oldProgressID)
            }
        }
        if storedRestoredChapters.isEmpty, !restoredChapters.isEmpty {
            _ = try replaceShelfBookChapters(
                restoredChapters,
                bookID: plan.bookID,
                sourceID: plan.restored.sourceID,
                cachedAt: entry.switchedAt
            )
        }
        return plan
    }

    private func fallbackChapters(from pointer: SourceSwitchPointer) -> [SourceChapter] {
        guard pointer.chapterTitle?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            || pointer.chapterURL?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
            return []
        }
        let title = trimmedNonEmpty(pointer.chapterTitle)
            ?? trimmedNonEmpty(pointer.chapterURL)
            ?? "Restored Chapter"
        return [
            SourceChapter(
                title: title,
                url: trimmedNonEmpty(pointer.chapterURL),
                order: max(0, pointer.chapterIndex ?? 0),
                baseURL: trimmedNonEmpty(pointer.chapterBaseURL)
            )
        ]
    }

    public func enqueueBookUpdate(bookID: String, priority: Int = 0, enqueuedAt: String) throws -> String {
        let id = "\(bookID):\(enqueuedAt)"
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO book_update_queue (id, book_id, priority, status, enqueued_at, updated_at)
                    VALUES (?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
                    ON CONFLICT(id) DO UPDATE SET
                        priority = excluded.priority,
                        status = excluded.status,
                        updated_at = CURRENT_TIMESTAMP
                    """,
                arguments: [id, bookID, priority, BookUpdateStatus.pending.rawValue, enqueuedAt]
            )
        }
        return id
    }

    public func updateQueue(status: BookUpdateStatus? = nil) throws -> [BookUpdateQueueItem] {
        try queue.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT * FROM book_update_queue
                    \(status == nil ? "" : "WHERE status = ?")
                    ORDER BY priority DESC, enqueued_at ASC, id ASC
                    """,
                arguments: status.map { [$0.rawValue] } ?? []
            )
            return rows.map(updateQueueItem(row:))
        }
    }

    public func claimNextBookUpdate(startedAt: String) throws -> BookUpdateQueueItem? {
        try queue.write { db in
            guard let id = try String.fetchOne(
                db,
                sql: """
                    SELECT id FROM book_update_queue
                    WHERE status = ?
                    ORDER BY priority DESC, enqueued_at ASC, id ASC
                    LIMIT 1
                    """,
                arguments: [BookUpdateStatus.pending.rawValue]
            ) else {
                return nil
            }
            try db.execute(
                sql: """
                    UPDATE book_update_queue
                    SET status = ?, started_at = ?, updated_at = CURRENT_TIMESTAMP
                    WHERE id = ?
                    """,
                arguments: [BookUpdateStatus.running.rawValue, startedAt, id]
            )
            guard let row = try Row.fetchOne(db, sql: "SELECT * FROM book_update_queue WHERE id = ?", arguments: [id]) else {
                return nil
            }
            return updateQueueItem(row: row)
        }
    }

    public func finishBookUpdate(id: String, status: BookUpdateStatus, finishedAt: String, message: String? = nil) throws {
        try queue.write { db in
            try db.execute(
                sql: """
                    UPDATE book_update_queue
                    SET status = ?, finished_at = ?, message = ?, updated_at = CURRENT_TIMESTAMP
                    WHERE id = ?
                    """,
                arguments: [status.rawValue, finishedAt, message, id]
            )
        }
    }

    public func cancelBookUpdate(id: String, message: String? = nil) throws {
        try queue.write { db in
            try db.execute(
                sql: """
                    UPDATE book_update_queue
                    SET status = ?, message = ?, updated_at = CURRENT_TIMESTAMP
                    WHERE id = ?
                    """,
                arguments: [BookUpdateStatus.cancelled.rawValue, message, id]
            )
        }
    }

    public func saveBookUpdateLog(_ log: BookUpdateLog) throws {
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO book_update_logs (
                        id, book_id, status, old_latest_chapter_title,
                        new_latest_chapter_title, checked_at, message
                    )
                    VALUES (?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET
                        status = excluded.status,
                        old_latest_chapter_title = excluded.old_latest_chapter_title,
                        new_latest_chapter_title = excluded.new_latest_chapter_title,
                        checked_at = excluded.checked_at,
                        message = excluded.message
                    """,
                arguments: [
                    log.id,
                    log.bookID,
                    log.status.rawValue,
                    log.oldLatestChapterTitle,
                    log.newLatestChapterTitle,
                    log.checkedAt,
                    log.message
                ]
            )
        }
    }

    public func bookUpdateLogs(bookID: String? = nil) throws -> [BookUpdateLog] {
        try queue.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT * FROM book_update_logs
                    \(bookID == nil ? "" : "WHERE book_id = ?")
                    ORDER BY checked_at DESC, id DESC
                    """,
                arguments: bookID.map { [$0] } ?? []
            )
            return rows.map(updateLog(row:))
        }
    }

    public func enqueueChapterCache(
        bookID: String,
        sourceID: String? = nil,
        chapterURL: String,
        chapterTitle: String? = nil,
        priority: Int = 0,
        enqueuedAt: String
    ) throws -> String {
        let id = "\(bookID):\(chapterURL)"
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO chapter_cache_queue (
                        id, book_id, source_id, chapter_url, chapter_title,
                        priority, status, enqueued_at, updated_at
                    )
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
                    ON CONFLICT(id) DO UPDATE SET
                        source_id = excluded.source_id,
                        chapter_title = excluded.chapter_title,
                        priority = excluded.priority,
                        status = excluded.status,
                        enqueued_at = excluded.enqueued_at,
                        updated_at = CURRENT_TIMESTAMP
                    """,
                arguments: [
                    id,
                    bookID,
                    sourceID,
                    chapterURL,
                    chapterTitle,
                    priority,
                    ChapterCacheStatus.pending.rawValue,
                    enqueuedAt
                ]
            )
        }
        return id
    }

    public func chapterCacheQueue(status: ChapterCacheStatus? = nil) throws -> [ChapterCacheQueueItem] {
        try queue.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT * FROM chapter_cache_queue
                    \(status == nil ? "" : "WHERE status = ?")
                    ORDER BY priority DESC, enqueued_at ASC, id ASC
                    """,
                arguments: status.map { [$0.rawValue] } ?? []
            )
            return rows.map(chapterCacheQueueItem(row:))
        }
    }

    public func claimNextChapterCache(startedAt: String) throws -> ChapterCacheQueueItem? {
        try queue.write { db in
            guard let id = try String.fetchOne(
                db,
                sql: """
                    SELECT id FROM chapter_cache_queue
                    WHERE status = ?
                    ORDER BY priority DESC, enqueued_at ASC, id ASC
                    LIMIT 1
                    """,
                arguments: [ChapterCacheStatus.pending.rawValue]
            ) else {
                return nil
            }
            try db.execute(
                sql: """
                    UPDATE chapter_cache_queue
                    SET status = ?, started_at = ?, updated_at = CURRENT_TIMESTAMP
                    WHERE id = ?
                    """,
                arguments: [ChapterCacheStatus.running.rawValue, startedAt, id]
            )
            guard let row = try Row.fetchOne(db, sql: "SELECT * FROM chapter_cache_queue WHERE id = ?", arguments: [id]) else {
                return nil
            }
            return chapterCacheQueueItem(row: row)
        }
    }

    public func finishChapterCache(
        id: String,
        status: ChapterCacheStatus,
        finishedAt: String,
        message: String? = nil
    ) throws {
        try queue.write { db in
            try db.execute(
                sql: """
                    UPDATE chapter_cache_queue
                    SET status = ?, finished_at = ?, message = ?, updated_at = CURRENT_TIMESTAMP
                    WHERE id = ?
                    """,
                arguments: [status.rawValue, finishedAt, message, id]
            )
        }
    }

    public func cancelChapterCache(id: String, message: String? = nil) throws {
        try setChapterCacheQueueItem(id: id, status: .cancelled, message: message)
    }

    public func pauseChapterCache(id: String, message: String? = nil) throws {
        try setChapterCacheQueueItem(id: id, status: .paused, message: message)
    }

    public func resumeChapterCache(id: String, enqueuedAt: String) throws {
        try queue.write { db in
            try db.execute(
                sql: """
                    UPDATE chapter_cache_queue
                    SET status = ?, enqueued_at = ?, started_at = NULL, finished_at = NULL,
                        message = NULL, updated_at = CURRENT_TIMESTAMP
                    WHERE id = ?
                    """,
                arguments: [ChapterCacheStatus.pending.rawValue, enqueuedAt, id]
            )
        }
    }

    public func retryChapterCache(id: String, enqueuedAt: String) throws {
        try queue.write { db in
            try db.execute(
                sql: """
                    UPDATE chapter_cache_queue
                    SET status = ?, retry_count = retry_count + 1, enqueued_at = ?,
                        started_at = NULL, finished_at = NULL, message = NULL,
                        updated_at = CURRENT_TIMESTAMP
                    WHERE id = ?
                    """,
                arguments: [ChapterCacheStatus.pending.rawValue, enqueuedAt, id]
            )
        }
    }

    public func saveCachedChapter(_ chapter: CachedChapter) throws {
        let imageURLsJSON = try jsonString(JSONEncoder().encode(chapter.imageURLs))
        let imageClickURLsJSON = try jsonString(JSONEncoder().encode(chapter.imageClickURLs))
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO chapter_cache (
                        id, book_id, source_id, chapter_url, chapter_title,
                        content_type, text, image_urls_json, image_click_urls_json,
                        cached_at, byte_count, updated_at
                    )
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
                    ON CONFLICT(id) DO UPDATE SET
                        book_id = excluded.book_id,
                        source_id = excluded.source_id,
                        chapter_url = excluded.chapter_url,
                        chapter_title = excluded.chapter_title,
                        content_type = excluded.content_type,
                        text = excluded.text,
                        image_urls_json = excluded.image_urls_json,
                        image_click_urls_json = excluded.image_click_urls_json,
                        cached_at = excluded.cached_at,
                        byte_count = excluded.byte_count,
                        updated_at = CURRENT_TIMESTAMP
                    """,
                arguments: [
                    chapter.id,
                    chapter.bookID,
                    chapter.sourceID,
                    chapter.chapterURL,
                    chapter.chapterTitle,
                    chapter.contentType.rawValue,
                    chapter.text,
                    imageURLsJSON,
                    imageClickURLsJSON,
                    chapter.cachedAt,
                    chapter.byteCount
                ]
            )
        }
    }

    public func saveShelfBookChapters(
        _ chapters: [SourceChapter],
        bookID: String,
        sourceID: String? = nil,
        cachedAt: String
    ) throws -> Int {
        let rows = chapters.map {
            ShelfBookChapter(bookID: bookID, sourceID: sourceID, chapter: $0, cachedAt: cachedAt)
        }
        try saveShelfBookChapters(rows)
        return rows.count
    }

    @discardableResult
    public func replaceShelfBookChapters(
        _ chapters: [SourceChapter],
        bookID: String,
        sourceID: String? = nil,
        cachedAt: String,
        deletesAllSourcesForBook: Bool = false
    ) throws -> Int {
        let rows = chapters.map {
            ShelfBookChapter(bookID: bookID, sourceID: sourceID, chapter: $0, cachedAt: cachedAt)
        }
        try queue.write { db in
            let mergedRows = try rowsRestoringStoredChapterInfo(
                rows,
                bookID: bookID,
                sourceID: sourceID,
                deletesAllSourcesForBook: deletesAllSourcesForBook,
                db: db
            )
            if deletesAllSourcesForBook {
                try db.execute(
                    sql: "DELETE FROM shelf_book_chapters WHERE book_id = ?",
                    arguments: [bookID]
                )
            } else if let sourceID {
                try db.execute(
                    sql: "DELETE FROM shelf_book_chapters WHERE book_id = ? AND source_id = ?",
                    arguments: [bookID, sourceID]
                )
            } else {
                try db.execute(
                    sql: "DELETE FROM shelf_book_chapters WHERE book_id = ?",
                    arguments: [bookID]
                )
            }
            for chapter in mergedRows {
                try db.execute(
                    sql: """
                        INSERT INTO shelf_book_chapters (
                            id, book_id, source_id, chapter_url, chapter_title,
                            chapter_order, is_volume, is_vip, is_pay,
                            chapter_tag, word_count, chapter_variable_json,
                            img_url, base_url, cached_at, updated_at
                        )
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
                        ON CONFLICT(id) DO UPDATE SET
                            book_id = excluded.book_id,
                            source_id = excluded.source_id,
                            chapter_url = excluded.chapter_url,
                            chapter_title = excluded.chapter_title,
                            chapter_order = excluded.chapter_order,
                            is_volume = excluded.is_volume,
                            is_vip = excluded.is_vip,
                            is_pay = excluded.is_pay,
                            chapter_tag = excluded.chapter_tag,
                            word_count = excluded.word_count,
                            chapter_variable_json = excluded.chapter_variable_json,
                            img_url = excluded.img_url,
                            base_url = excluded.base_url,
                            cached_at = excluded.cached_at,
                            updated_at = CURRENT_TIMESTAMP
                        """,
                    arguments: [
                        chapter.id,
                        chapter.bookID,
                        chapter.sourceID,
                        chapter.chapterURL,
                        chapter.chapterTitle,
                        chapter.order,
                        chapter.isVolume,
                        chapter.isVIP,
                        chapter.isPay,
                        chapter.tag,
                        chapter.wordCount,
                        try chapter.variable.map { try jsonString(jsonData($0)) },
                        chapter.imageURL,
                        chapter.baseURL,
                        chapter.cachedAt
                    ]
                )
            }
        }
        return rows.count
    }

    private func rowsRestoringStoredChapterInfo(
        _ rows: [ShelfBookChapter],
        bookID: String,
        sourceID: String?,
        deletesAllSourcesForBook: Bool,
        db: Database
    ) throws -> [ShelfBookChapter] {
        guard !rows.isEmpty else {
            return rows
        }
        let storedRows: [Row]
        if deletesAllSourcesForBook || sourceID == nil {
            storedRows = try Row.fetchAll(
                db,
                sql: """
                    SELECT chapter_order, chapter_title, word_count, chapter_variable_json, img_url, base_url
                    FROM shelf_book_chapters
                    WHERE book_id = ?
                    """,
                arguments: [bookID]
            )
        } else {
            storedRows = try Row.fetchAll(
                db,
                sql: """
                    SELECT chapter_order, chapter_title, word_count, chapter_variable_json, img_url, base_url
                    FROM shelf_book_chapters
                    WHERE book_id = ? AND source_id = ?
                    """,
                arguments: [bookID, sourceID]
            )
        }

        var storedInfo = [String: (wordCount: String?, variable: JSONValue?, imageURL: String?, baseURL: String?)]()
        for row in storedRows {
            let wordCount: String? = row["word_count"]
            let variable: String? = row["chapter_variable_json"]
            let imageURL: String? = row["img_url"]
            let baseURL: String? = row["base_url"]
            let info = (
                wordCount: Self.nonEmpty(wordCount),
                variable: Self.nonEmpty(variable).flatMap(optionalJSONValue(_:)),
                imageURL: Self.nonEmpty(imageURL),
                baseURL: Self.nonEmpty(baseURL)
            )
            if info.wordCount != nil || info.variable != nil || info.imageURL != nil || info.baseURL != nil {
                storedInfo[Self.chapterInfoKey(order: row["chapter_order"], title: row["chapter_title"])] = info
            }
        }
        guard !storedInfo.isEmpty else {
            return rows
        }

        return rows.map { row in
            var updated = row
            if let stored = storedInfo[Self.chapterInfoKey(order: row.order, title: row.chapterTitle)] {
                if let wordCount = stored.wordCount {
                    updated.wordCount = wordCount
                }
                if let variable = stored.variable {
                    updated.variable = variable
                }
                if let imageURL = stored.imageURL {
                    updated.imageURL = imageURL
                }
                if updated.baseURL == nil, let baseURL = stored.baseURL {
                    updated.baseURL = baseURL
                }
            }
            return updated
        }
    }

    private static func chapterInfoKey(order: Int, title: String) -> String {
        "\(order)_\(title)"
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    public func saveShelfBookChapters(_ chapters: [ShelfBookChapter]) throws {
        guard !chapters.isEmpty else {
            return
        }
        try queue.write { db in
            for chapter in chapters {
                try db.execute(
                    sql: """
                        INSERT INTO shelf_book_chapters (
                            id, book_id, source_id, chapter_url, chapter_title,
                            chapter_order, is_volume, is_vip, is_pay,
                            chapter_tag, word_count, chapter_variable_json,
                            img_url, base_url, cached_at, updated_at
                        )
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
                        ON CONFLICT(id) DO UPDATE SET
                            book_id = excluded.book_id,
                            source_id = excluded.source_id,
                            chapter_url = excluded.chapter_url,
                            chapter_title = excluded.chapter_title,
                            chapter_order = excluded.chapter_order,
                            is_volume = excluded.is_volume,
                            is_vip = excluded.is_vip,
                            is_pay = excluded.is_pay,
                            chapter_tag = excluded.chapter_tag,
                            word_count = excluded.word_count,
                            chapter_variable_json = excluded.chapter_variable_json,
                            img_url = excluded.img_url,
                            base_url = excluded.base_url,
                            cached_at = excluded.cached_at,
                            updated_at = CURRENT_TIMESTAMP
                        """,
                    arguments: [
                        chapter.id,
                        chapter.bookID,
                        chapter.sourceID,
                        chapter.chapterURL,
                        chapter.chapterTitle,
                        chapter.order,
                        chapter.isVolume,
                        chapter.isVIP,
                        chapter.isPay,
                        chapter.tag,
                        chapter.wordCount,
                        try chapter.variable.map { try jsonString(jsonData($0)) },
                        chapter.imageURL,
                        chapter.baseURL,
                        chapter.cachedAt
                    ]
                )
            }
        }
    }

    public func shelfBookChapters(bookID: String? = nil, sourceID: String? = nil) throws -> [ShelfBookChapter] {
        try queue.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT * FROM shelf_book_chapters
                    WHERE (? IS NULL OR book_id = ?)
                      AND (? IS NULL OR source_id = ?)
                    ORDER BY chapter_order ASC, chapter_title COLLATE NOCASE ASC, id ASC
                    """,
                arguments: [bookID, bookID, sourceID, sourceID]
            )
            return rows.map(shelfBookChapter(row:))
        }
    }

    public func cachedChapter(bookID: String, chapterURL: String) throws -> CachedChapter? {
        try queue.read { db in
            guard let row = try Row.fetchOne(
                db,
                sql: "SELECT * FROM chapter_cache WHERE book_id = ? AND chapter_url = ?",
                arguments: [bookID, chapterURL]
            ) else {
                return nil
            }
            return cachedChapter(row: row)
        }
    }

    public func cachedChapters(bookID: String? = nil, sourceID: String? = nil) throws -> [CachedChapter] {
        try queue.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT * FROM chapter_cache
                    WHERE (? IS NULL OR book_id = ?)
                      AND (? IS NULL OR source_id = ?)
                    ORDER BY cached_at DESC, chapter_title COLLATE NOCASE ASC, id ASC
                    """,
                arguments: [bookID, bookID, sourceID, sourceID]
            )
            return rows.map(cachedChapter(row:))
        }
    }

    public func deleteCachedChapters(
        bookID: String? = nil,
        sourceID: String? = nil,
        cachedBefore: String? = nil
    ) throws -> Int {
        try queue.write { db in
            let before = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM chapter_cache") ?? 0
            try db.execute(
                sql: """
                    DELETE FROM chapter_cache
                    WHERE (? IS NULL OR book_id = ?)
                      AND (? IS NULL OR source_id = ?)
                      AND (? IS NULL OR cached_at < ?)
                    """,
                arguments: [bookID, bookID, sourceID, sourceID, cachedBefore, cachedBefore]
            )
            let after = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM chapter_cache") ?? 0
            return before - after
        }
    }

    public func deleteCachedChapters(ids: Set<String>) throws -> Int {
        guard !ids.isEmpty else {
            return 0
        }
        return try queue.write { db in
            var deleted = 0
            for id in ids {
                try db.execute(sql: "DELETE FROM chapter_cache WHERE id = ?", arguments: [id])
                deleted += db.changesCount
            }
            return deleted
        }
    }

    public func cacheByteCount() throws -> Int {
        try queue.read { db in
            try Int.fetchOne(db, sql: "SELECT COALESCE(SUM(byte_count), 0) FROM chapter_cache") ?? 0
        }
    }

    public func pruneCachedChapters(maxTotalBytes: Int) throws -> Int {
        try queue.write { db in
            let rows = try Row.fetchAll(
                db,
                sql: "SELECT id, byte_count FROM chapter_cache ORDER BY cached_at DESC, id ASC"
            )
            var keptBytes = 0
            var idsToDelete = [String]()
            for row in rows {
                let id: String = row["id"]
                let byteCount: Int = row["byte_count"]
                if keptBytes + byteCount <= maxTotalBytes {
                    keptBytes += byteCount
                } else {
                    idsToDelete.append(id)
                }
            }
            for id in idsToDelete {
                try db.execute(sql: "DELETE FROM chapter_cache WHERE id = ?", arguments: [id])
            }
            return idsToDelete.count
        }
    }

    public func saveCachedImage(_ image: CachedImageAsset) throws {
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO image_cache (
                        id, source_id, url, content_type, body_base64,
                        byte_count, cached_at, updated_at
                    )
                    VALUES (?, ?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
                    ON CONFLICT(url) DO UPDATE SET
                        source_id = excluded.source_id,
                        content_type = excluded.content_type,
                        body_base64 = excluded.body_base64,
                        byte_count = excluded.byte_count,
                        cached_at = excluded.cached_at,
                        updated_at = CURRENT_TIMESTAMP
                    """,
                arguments: [
                    image.id,
                    image.sourceID,
                    image.url,
                    image.contentType,
                    image.data.base64EncodedString(),
                    image.byteCount,
                    image.cachedAt
                ]
            )
        }
    }

    public func cachedImage(url: String) throws -> CachedImageAsset? {
        try queue.read { db in
            guard let row = try Row.fetchOne(db, sql: "SELECT * FROM image_cache WHERE url = ?", arguments: [url]) else {
                return nil
            }
            return cachedImage(row: row)
        }
    }

    public func cachedImages(sourceID: String? = nil) throws -> [CachedImageAsset] {
        try queue.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT * FROM image_cache
                    WHERE (? IS NULL OR source_id = ?)
                    ORDER BY cached_at DESC, id ASC
                    """,
                arguments: [sourceID, sourceID]
            )
            return rows.map(cachedImage(row:))
        }
    }

    public func deleteCachedImages(sourceID: String? = nil, cachedBefore: String? = nil) throws -> Int {
        try queue.write { db in
            let before = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM image_cache") ?? 0
            try db.execute(
                sql: """
                    DELETE FROM image_cache
                    WHERE (? IS NULL OR source_id = ?)
                      AND (? IS NULL OR cached_at < ?)
                    """,
                arguments: [sourceID, sourceID, cachedBefore, cachedBefore]
            )
            let after = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM image_cache") ?? 0
            return before - after
        }
    }

    public func imageCacheByteCount() throws -> Int {
        try queue.read { db in
            try Int.fetchOne(db, sql: "SELECT COALESCE(SUM(byte_count), 0) FROM image_cache") ?? 0
        }
    }

    public func pruneCachedImages(maxTotalBytes: Int) throws -> Int {
        try queue.write { db in
            let rows = try Row.fetchAll(db, sql: "SELECT id, byte_count FROM image_cache ORDER BY cached_at DESC, id ASC")
            var keptBytes = 0
            var idsToDelete = [String]()
            for row in rows {
                let id: String = row["id"]
                let byteCount: Int = row["byte_count"]
                if keptBytes + byteCount <= maxTotalBytes {
                    keptBytes += byteCount
                } else {
                    idsToDelete.append(id)
                }
            }
            for id in idsToDelete {
                try db.execute(sql: "DELETE FROM image_cache WHERE id = ?", arguments: [id])
            }
            return idsToDelete.count
        }
    }

    private struct LocalBookMetadata: Codable, Equatable {
        var originalData: Data? = nil
        var charset: String? = nil
        var cover: LocalBookResource? = nil
        var resources: [LocalBookResource]? = nil
        var navigationLinks: [LocalBookNavigationLink]? = nil
        var remoteResources: [LocalBookRemoteResource]? = nil
        var protectionInfo: LocalBookProtectionInfo? = nil
    }

    private func localBookMetadataJSON(_ book: LocalBookDocument) throws -> String? {
        guard book.originalData != nil
            || book.charset != nil
            || book.cover != nil
            || book.resources != nil
            || book.navigationLinks != nil
            || book.remoteResources != nil
            || book.protectionInfo != nil
        else {
            return nil
        }
        return try jsonString(jsonData(LocalBookMetadata(
            originalData: book.originalData,
            charset: book.charset,
            cover: book.cover,
            resources: book.resources,
            navigationLinks: book.navigationLinks,
            remoteResources: book.remoteResources,
            protectionInfo: book.protectionInfo
        )))
    }

    private func localBookMetadata(row: Row) throws -> LocalBookMetadata {
        let rawJSON: String? = row["metadata_json"]
        guard let rawJSON, !rawJSON.isEmpty else {
            return LocalBookMetadata()
        }
        return try JSONDecoder().decode(LocalBookMetadata.self, from: Data(rawJSON.utf8))
    }

    private func migratedSourceSwitchProgress(
        from source: SourceSwitchPointer,
        to target: SourceSwitchPointer,
        fallbackTitle: String,
        fallbackAuthor: String?,
        chapters: [SourceChapter]
    ) throws -> ReaderProgressEnvelope? {
        guard let targetBookURL = trimmedNonEmpty(target.bookURL) else {
            return nil
        }
        let sourceTitle = trimmedNonEmpty(source.bookTitle) ?? fallbackTitle
        let sourceAuthor = trimmedNonEmpty(source.author) ?? fallbackAuthor
        let targetTitle = trimmedNonEmpty(target.bookTitle) ?? sourceTitle
        let targetAuthor = trimmedNonEmpty(target.author) ?? sourceAuthor

        let resolver = ReaderProgressResumeResolver()
        guard let latestProgress = resolver.latestProgress(
            from: try readerProgressRecords(),
            bookTitle: sourceTitle,
            author: sourceAuthor
        ) else {
            return nil
        }

        var migrated = latestProgress.copyingBookIdentity(
            title: targetTitle,
            author: targetAuthor,
            bookURL: targetBookURL
        )
        if !chapters.isEmpty {
            migrated = migrated.copyingResumePlan(resolver.plan(progress: latestProgress, chapters: chapters))
        }
        return migrated
    }

    private func sourceSearchHitStorageID(_ hit: SourceSearchHit) -> String {
        [
            hit.sourceID,
            trimmedNonEmpty(hit.result.bookURL) ?? hit.result.name,
            hit.result.author ?? ""
        ].joined(separator: "\u{1F}")
    }

    private func currentSourceRecordsBySearchID(
        groups: Set<String>,
        enabledOnly: Bool
    ) throws -> [String: StoredBookSource] {
        let requestedGroups = Set(groups.flatMap(Self.sourceSearchGroupNames(in:)))
        var recordsByID = [String: StoredBookSource]()
        for record in try bookSourceRecords() {
            if enabledOnly, !record.source.isEnabled {
                continue
            }
            if !requestedGroups.isEmpty {
                let sourceGroups = Set(Self.sourceSearchGroupNames(in: record.source.group ?? ""))
                guard !sourceGroups.isDisjoint(with: requestedGroups) else {
                    continue
                }
            }
            for id in sourceSearchIDs(for: record) {
                recordsByID[id] = record
            }
        }
        return recordsByID
    }

    private func sourceSearchIDs(for record: StoredBookSource) -> [String] {
        [
            record.storageID,
            record.source.sourceURL,
            record.source.name
        ].compactMap(trimmedNonEmpty(_:))
    }

    private static func sourceSearchCacheKey(_ value: String) -> String {
        value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .lowercased()
    }

    private static func sourceSearchGroupNames(in value: String) -> [String] {
        value
            .components(separatedBy: CharacterSet(charactersIn: ",，;；\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private static func searchKeywordStorageID(_ keyword: String) -> String {
        "search-keyword::\(keyword)"
    }

    private static func searchHistoryKey(_ value: String) -> String {
        value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .lowercased()
    }

    private static func unixMillisecondsNow() -> Int64 {
        Int64((Date().timeIntervalSince1970 * 1000).rounded())
    }

    private static func iso8601Now() -> String {
        ISO8601DateFormatter().string(from: Date())
    }

    private func trimmedNonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private func jsonString(_ data: Data) throws -> String {
        guard let value = String(data: data, encoding: .utf8) else {
            throw CompatibilityRepositoryError.invalidUTF8JSON
        }
        return value
    }

    private func jsonData<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(value)
    }

    private func jsonValue<T: Encodable>(_ value: T) throws -> JSONValue {
        try RoundTrip.decodeValue(jsonData(value))
    }

    private func readerAppearanceRawForExport(_ appearance: ReaderAppearanceEnvelope) -> [String: JSONValue] {
        var raw = appearance.raw
        raw.removeValue(forKey: ReaderAppearanceEnvelope.iOSBackgroundImageDataURLKey)
        raw.removeValue(forKey: ReaderAppearanceEnvelope.iOSBackgroundImageDataURLNightKey)
        raw.removeValue(forKey: ReaderAppearanceEnvelope.iOSBackgroundImageDataURLEInkKey)
        raw["kind"] = raw["kind"] ?? .string(appearance.kind.rawValue)
        return raw
    }

    private func readerFontAsset(row: Row) throws -> ReaderFontAsset {
        let bodyBase64: String = row["body_base64"]
        let rawJSON: String = row["raw_json"]
        let data = Data(base64Encoded: bodyBase64) ?? Data()
        let raw = try RoundTrip.decodeObject(Data(rawJSON.utf8))
        return ReaderFontAsset(
            id: row["id"],
            displayName: row["display_name"],
            fileName: row["file_name"],
            format: ReaderFontFormat(rawValue: row["format"]) ?? .unknown,
            contentType: row["content_type"],
            data: data,
            byteCount: row["byte_count"],
            raw: raw
        )
    }

    private func orderClause(for sortMode: BookshelfSortMode) -> String {
        switch sortMode {
        case .custom:
            return "is_pinned DESC, custom_order ASC, title COLLATE NOCASE ASC, id ASC"
        case .title:
            return "is_pinned DESC, title COLLATE NOCASE ASC, custom_order ASC, id ASC"
        case .updatedAt:
            return "is_pinned DESC, book_updated_at DESC, custom_order ASC, title COLLATE NOCASE ASC"
        case .lastReadAt:
            return "is_pinned DESC, last_read_at DESC, custom_order ASC, title COLLATE NOCASE ASC"
        }
    }

    private func shelfBooks(ids: [String], db: Database) throws -> [ShelfBook] {
        guard !ids.isEmpty else {
            return []
        }
        let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ",")
        let rows = try Row.fetchAll(
            db,
            sql: "SELECT * FROM shelf_books WHERE id IN (\(placeholders)) ORDER BY \(orderClause(for: .custom))",
            arguments: StatementArguments(ids)
        )
        return rows.map(shelfBook(row:))
    }

    public static func bookshelfGroupID(_ storedGroupID: String?, contains groupID: String) -> Bool {
        let target = groupID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else {
            return storedGroupID?.trimmedNilIfEmpty == nil
        }
        return bookshelfGroupTokens(storedGroupID).contains { token in
            token == target || numericGroupContains(token, target)
        }
    }

    public static func addingBookshelfGroup(_ groupID: String, to storedGroupID: String?) -> String? {
        let target = groupID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else {
            return storedGroupID?.trimmedNilIfEmpty
        }
        let tokens = bookshelfGroupTokens(storedGroupID)
        guard !tokens.isEmpty else {
            return target
        }
        if bookshelfGroupID(storedGroupID, contains: target) {
            return joinedBookshelfGroupTokens(tokens)
        }
        if tokens.count == 1,
           let currentNumber = positiveGroupNumber(tokens[0]),
           let targetNumber = positiveGroupNumber(target) {
            return String(currentNumber | targetNumber)
        }
        return joinedBookshelfGroupTokens(tokens + [target])
    }

    public static func removingBookshelfGroup(_ groupID: String, from storedGroupID: String?) -> String? {
        let target = groupID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else {
            return storedGroupID?.trimmedNilIfEmpty
        }
        let targetNumber = positiveGroupNumber(target)
        var result = [String]()
        for token in bookshelfGroupTokens(storedGroupID) {
            if token == target {
                continue
            }
            if let tokenNumber = positiveGroupNumber(token),
               let targetNumber,
               tokenNumber & targetNumber != 0 {
                let remainder = tokenNumber & ~targetNumber
                if remainder > 0 {
                    result.append(String(remainder))
                }
                continue
            }
            result.append(token)
        }
        return joinedBookshelfGroupTokens(result)
    }

    private static func bookshelfGroupTokens(_ storedGroupID: String?) -> [String] {
        (storedGroupID ?? "")
            .split { character in
                character == "," || character == ";" || character == "，" || character == "；"
            }
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private static func joinedBookshelfGroupTokens(_ tokens: [String]) -> String? {
        var seen = Set<String>()
        var result = [String]()
        for token in tokens where !seen.contains(token) {
            seen.insert(token)
            result.append(token)
        }
        return result.isEmpty ? nil : result.joined(separator: ",")
    }

    private static func numericGroupContains(_ stored: String, _ target: String) -> Bool {
        guard let storedNumber = positiveGroupNumber(stored),
              let targetNumber = positiveGroupNumber(target) else {
            return false
        }
        return storedNumber & targetNumber != 0
    }

    private static func positiveGroupNumber(_ value: String) -> Int64? {
        guard let number = Int64(value.trimmingCharacters(in: .whitespacesAndNewlines)),
              number > 0 else {
            return nil
        }
        return number
    }

    private func shelfBook(row: Row) -> ShelfBook {
        let isPinned: Int = row["is_pinned"]
        let canUpdate: Int? = row["can_update"]
        return ShelfBook(
            id: row["id"],
            title: row["title"],
            author: row["author"],
            sourceID: row["source_id"],
            sourceName: row["source_name"],
            bookURL: row["book_url"],
            groupID: row["group_id"],
            kind: row["kind"],
            coverURL: row["cover_url"],
            intro: row["intro"],
            wordCount: row["word_count"],
            customCoverURL: row["custom_cover_url"],
            customIntro: row["custom_intro"],
            customTag: row["custom_tag"],
            canUpdate: canUpdate.map { $0 != 0 },
            readConfig: optionalJSONValue(row["read_config_json"]),
            variable: optionalJSONValue(row["variable_json"]),
            rawAndroidJSON: optionalJSONValue(row["raw_android_json"]),
            isPinned: isPinned != 0,
            customOrder: row["custom_order"],
            latestChapterTitle: row["latest_chapter_title"],
            updatedAt: row["book_updated_at"],
            lastReadAt: row["last_read_at"]
        )
    }

    private func optionalJSONValue(_ rawJSON: String?) -> JSONValue? {
        guard let rawJSON, !rawJSON.isEmpty else {
            return nil
        }
        return try? RoundTrip.decodeValue(Data(rawJSON.utf8))
    }

    private func updateQueueItem(row: Row) -> BookUpdateQueueItem {
        BookUpdateQueueItem(
            id: row["id"],
            bookID: row["book_id"],
            priority: row["priority"],
            status: BookUpdateStatus(rawValue: row["status"]) ?? .pending,
            enqueuedAt: row["enqueued_at"],
            startedAt: row["started_at"],
            finishedAt: row["finished_at"],
            message: row["message"]
        )
    }

    private func updateLog(row: Row) -> BookUpdateLog {
        BookUpdateLog(
            id: row["id"],
            bookID: row["book_id"],
            status: BookUpdateStatus(rawValue: row["status"]) ?? .pending,
            oldLatestChapterTitle: row["old_latest_chapter_title"],
            newLatestChapterTitle: row["new_latest_chapter_title"],
            checkedAt: row["checked_at"],
            message: row["message"]
        )
    }

    private func subscriptionFeedItem(row: Row) -> SubscriptionFeedItemRecord {
        let isRead: Int = row["is_read"]
        return SubscriptionFeedItemRecord(
            id: row["id"],
            sourceID: row["source_id"],
            title: row["title"],
            url: row["url"],
            summary: row["summary"],
            publishedAt: row["published_at"],
            fetchedAt: row["fetched_at"],
            isRead: isRead != 0,
            readAt: row["read_at"]
        )
    }

    private func subscriptionRefreshQueueItem(row: Row) -> SubscriptionRefreshQueueItem {
        SubscriptionRefreshQueueItem(
            id: row["id"],
            sourceID: row["source_id"],
            priority: row["priority"],
            status: BookUpdateStatus(rawValue: row["status"]) ?? .pending,
            enqueuedAt: row["enqueued_at"],
            startedAt: row["started_at"],
            finishedAt: row["finished_at"],
            message: row["message"]
        )
    }

    private func subscriptionRefreshLog(row: Row) -> SubscriptionRefreshLog {
        SubscriptionRefreshLog(
            id: row["id"],
            sourceID: row["source_id"],
            status: BookUpdateStatus(rawValue: row["status"]) ?? .pending,
            itemCount: row["item_count"],
            newItemCount: row["new_item_count"],
            checkedAt: row["checked_at"],
            message: row["message"]
        )
    }

    private func setChapterCacheQueueItem(id: String, status: ChapterCacheStatus, message: String?) throws {
        try queue.write { db in
            try db.execute(
                sql: """
                    UPDATE chapter_cache_queue
                    SET status = ?, message = ?, updated_at = CURRENT_TIMESTAMP
                    WHERE id = ?
                    """,
                arguments: [status.rawValue, message, id]
            )
        }
    }

    private func chapterCacheQueueItem(row: Row) -> ChapterCacheQueueItem {
        ChapterCacheQueueItem(
            id: row["id"],
            bookID: row["book_id"],
            sourceID: row["source_id"],
            chapterURL: row["chapter_url"],
            chapterTitle: row["chapter_title"],
            priority: row["priority"],
            status: ChapterCacheStatus(rawValue: row["status"]) ?? .pending,
            retryCount: row["retry_count"],
            enqueuedAt: row["enqueued_at"],
            startedAt: row["started_at"],
            finishedAt: row["finished_at"],
            message: row["message"]
        )
    }

    private func cachedChapter(row: Row) -> CachedChapter {
        let imageURLsJSON: String = row["image_urls_json"]
        let imageURLs = (try? JSONDecoder().decode([String].self, from: Data(imageURLsJSON.utf8))) ?? []
        let imageClickURLsJSON: String = row["image_click_urls_json"]
        let imageClickURLs = (try? JSONDecoder().decode([String].self, from: Data(imageClickURLsJSON.utf8))) ?? []
        let contentTypeRaw: String = row["content_type"]
        return CachedChapter(
            id: row["id"],
            bookID: row["book_id"],
            sourceID: row["source_id"],
            chapterURL: row["chapter_url"],
            chapterTitle: row["chapter_title"],
            contentType: SourceChapterContentKind(rawValue: contentTypeRaw) ?? .text,
            text: row["text"],
            imageURLs: imageURLs,
            imageClickURLs: imageClickURLs,
            cachedAt: row["cached_at"],
            byteCount: row["byte_count"]
        )
    }

    private func shelfBookChapter(row: Row) -> ShelfBookChapter {
        ShelfBookChapter(
            id: row["id"],
            bookID: row["book_id"],
            sourceID: row["source_id"],
            chapterURL: row["chapter_url"],
            chapterTitle: row["chapter_title"],
            order: row["chapter_order"],
            isVolume: row["is_volume"],
            isVIP: row["is_vip"],
            isPay: row["is_pay"],
            tag: row["chapter_tag"],
            wordCount: row["word_count"],
            variable: optionalJSONValue(row["chapter_variable_json"]),
            imageURL: row["img_url"],
            baseURL: row["base_url"],
            cachedAt: row["cached_at"]
        )
    }

    private func cachedImage(row: Row) -> CachedImageAsset {
        let bodyBase64: String = row["body_base64"]
        return CachedImageAsset(
            id: row["id"],
            sourceID: row["source_id"],
            url: row["url"],
            contentType: row["content_type"],
            data: Data(base64Encoded: bodyBase64) ?? Data(),
            cachedAt: row["cached_at"]
        )
    }

    private func localBookChapter(row: Row) -> LocalBookChapter {
        let imageURLsJSON: String = row["image_urls_json"]
        let imageURLs = (try? JSONDecoder().decode([String].self, from: Data(imageURLsJSON.utf8))) ?? []
        let imageClickURLsJSON: String = row["image_click_urls_json"]
        let imageClickURLs = (try? JSONDecoder().decode([String].self, from: Data(imageClickURLsJSON.utf8))) ?? []
        let anchorsJSON: String? = row["anchor_offsets_json"]
        let anchors = anchorsJSON.flatMap { try? JSONDecoder().decode([LocalBookAnchor].self, from: Data($0.utf8)) }
        return LocalBookChapter(
            title: row["title"],
            content: SourceChapterContent(
                text: row["content_text"],
                imageURLs: imageURLs,
                imageClickURLs: imageClickURLs
            ),
            order: row["chapter_order"],
            href: row["href"],
            anchors: anchors
        )
    }
}

extension ShelfBook {
    mutating func mergeAndroidCustomMetadata(from previous: ShelfBook) {
        groupID = groupID ?? previous.groupID
        if !isPinned {
            isPinned = previous.isPinned
        }
        customCoverURL = customCoverURL ?? previous.customCoverURL
        customIntro = customIntro ?? previous.customIntro
        customTag = customTag ?? previous.customTag
        canUpdate = canUpdate ?? previous.canUpdate
        readConfig = readConfig ?? previous.readConfig
        if variable == nil || variable?.objectValue?.isEmpty == true {
            variable = previous.variable
        }
        rawAndroidJSON = rawAndroidJSON ?? previous.rawAndroidJSON
    }

    func applyingInheritedProgress(_ progress: ReaderProgressEnvelope) -> ShelfBook {
        var updated = self
        var raw = updated.rawAndroidJSON?.objectValue ?? [:]
        raw["name"] = .string(updated.title)
        Self.setOptionalString(&raw, key: "bookUrl", value: updated.bookURL)
        Self.setOptionalString(&raw, key: "origin", value: updated.sourceID)
        Self.setOptionalString(&raw, key: "originName", value: updated.sourceName)
        raw["durChapterIndex"] = .number(Double(progress.chapterIndex))
        raw["durChapterPos"] = .number(Double(progress.chapterPosition))
        raw["durChapterTitle"] = progress.chapterTitle.map(JSONValue.string) ?? .null
        updated.rawAndroidJSON = .object(raw)
        return updated
    }

    private static func setOptionalString(
        _ raw: inout [String: JSONValue],
        key: String,
        value: String?
    ) {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            raw.removeValue(forKey: key)
            return
        }
        raw[key] = .string(value)
    }
}

public enum CompatibilityRepositoryError: Error, Equatable, Sendable {
    case invalidUTF8JSON
    case bookSourceNotFound(String)
}

public enum BookSourceOrderPlacement: String, Codable, Equatable, Sendable {
    case top
    case bottom
}

private extension String {
    var trimmedNilIfEmpty: String? {
        let value = trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}
