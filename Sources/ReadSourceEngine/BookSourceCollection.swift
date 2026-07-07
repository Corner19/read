import Foundation
import ReadCompatibility

public enum BookSourceCollectionRoot: String, Codable, Equatable, Sendable {
    case singleObject
    case array
}

public enum BookSourceImportError: Error, Equatable, Sendable {
    case invalidJSON
    case unsupportedRoot
    case unsupportedItem(index: Int)
    case missingSourceURL(index: Int?)
    case invalidSubscriptionURL(index: Int)
    case subscriptionURLsUnsupported
    case subscriptionLoop(String)
}

public typealias BookSourceSubscriptionFetcher = @Sendable (String) throws -> Data

public struct BookSourceCollection: Equatable, Sendable {
    public var sources: [BookSourceEnvelope]
    public var root: BookSourceCollectionRoot
    public var recoveredFromTruncatedJSON: Bool

    public init(
        sources: [BookSourceEnvelope],
        root: BookSourceCollectionRoot = .array,
        recoveredFromTruncatedJSON: Bool = false
    ) {
        self.sources = sources
        self.root = root
        self.recoveredFromTruncatedJSON = recoveredFromTruncatedJSON
    }

    public init(data: Data, subscriptionFetcher: BookSourceSubscriptionFetcher? = nil) throws {
        let value: JSONValue
        do {
            value = try Self.decodeImportValue(data)
        } catch BookSourceImportError.invalidJSON {
            if let prefixSources = try Self.completeTopLevelArrayPrefixSources(from: data) {
                self.sources = prefixSources
                self.root = .array
                self.recoveredFromTruncatedJSON = true
                return
            }
            throw BookSourceImportError.invalidJSON
        }
        self.recoveredFromTruncatedJSON = false

        switch value {
        case .object(let object):
            if let subscribed = try Self.subscriptionSources(
                from: object,
                subscriptionFetcher: subscriptionFetcher,
                visitedURLs: []
            ) {
                self.sources = subscribed
                self.root = .array
            } else if let wrapped = try Self.wrappedSources(from: object) {
                self.sources = wrapped
                self.root = .array
            } else {
                self.sources = [try Self.sourceEnvelope(from: object, index: nil)]
                self.root = .singleObject
            }
        case .array(let array):
            self.sources = try array.enumerated().map { index, item in
                guard let object = item.objectValue else {
                    throw BookSourceImportError.unsupportedItem(index: index)
                }
                return try Self.sourceEnvelope(from: object, index: index)
            }
            self.root = .array
        default:
            throw BookSourceImportError.unsupportedRoot
        }
    }

    public func exportedData() throws -> Data {
        switch root {
        case .singleObject:
            return try RoundTrip.encodeObject(sources.first?.raw ?? [:])
        case .array:
            return try RoundTrip.encodeArray(sources.map { .object($0.raw) })
        }
    }

    private static func decodeImportValue(_ data: Data) throws -> JSONValue {
        let normalizedData = normalizedImportData(data)

        do {
            return try RoundTrip.decodeValue(normalizedData)
        } catch {
            if let repairedData = dataByEscapingUnescapedControlCharactersInStrings(normalizedData),
               let repairedValue = try? RoundTrip.decodeValue(repairedData)
            {
                return repairedValue
            }
            throw BookSourceImportError.invalidJSON
        }
    }

    private static func normalizedImportData(_ data: Data) -> Data {
        if let string = String(data: data, encoding: .utf8),
           let trimmedData = string
            .trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF}").union(.whitespacesAndNewlines))
            .data(using: .utf8)
        {
            return trimmedData
        }
        return data
    }

    private static func dataByEscapingUnescapedControlCharactersInStrings(_ data: Data) -> Data? {
        let bytes = [UInt8](data)
        var output = [UInt8]()
        output.reserveCapacity(bytes.count)

        var inString = false
        var isEscaped = false
        var changed = false

        for byte in bytes {
            if inString {
                if isEscaped {
                    output.append(byte)
                    isEscaped = false
                } else if byte == 92 {
                    output.append(byte)
                    isEscaped = true
                } else if byte == 34 {
                    output.append(byte)
                    inString = false
                } else if byte < 32 {
                    appendEscapedControlCharacter(byte, to: &output)
                    changed = true
                } else {
                    output.append(byte)
                }
            } else {
                output.append(byte)
                if byte == 34 {
                    inString = true
                }
            }
        }

        return changed ? Data(output) : nil
    }

    private static func appendEscapedControlCharacter(_ byte: UInt8, to output: inout [UInt8]) {
        switch byte {
        case 8:
            output.append(contentsOf: [92, 98])
        case 9:
            output.append(contentsOf: [92, 116])
        case 10:
            output.append(contentsOf: [92, 110])
        case 12:
            output.append(contentsOf: [92, 102])
        case 13:
            output.append(contentsOf: [92, 114])
        default:
            let hex = Array(String(format: "%02X", byte).utf8)
            output.append(contentsOf: [92, 117, 48, 48])
            output.append(contentsOf: hex)
        }
    }

    private static func completeTopLevelArrayPrefixSources(from data: Data) throws -> [BookSourceEnvelope]? {
        let normalizedData = normalizedImportData(data)
        let bytes = [UInt8](normalizedData)
        guard !bytes.isEmpty else {
            return nil
        }

        var index = skipWhitespace(in: bytes, from: 0)
        guard index < bytes.count, bytes[index] == 91 else {
            return nil
        }
        index += 1

        var sources = [BookSourceEnvelope]()
        var sawItemSeparator = false

        while true {
            index = skipWhitespace(in: bytes, from: index)
            guard index < bytes.count else {
                return sawItemSeparator && !sources.isEmpty ? sources : nil
            }

            if bytes[index] == 93 {
                return nil
            }

            guard bytes[index] == 123 else {
                return nil
            }

            let start = index
            guard let end = completeJSONObjectEnd(in: bytes, from: start) else {
                return sawItemSeparator && !sources.isEmpty ? sources : nil
            }

            let itemData = normalizedData.subdata(in: start..<(end + 1))
            let itemValue: JSONValue
            do {
                itemValue = try decodeImportValue(itemData)
            } catch {
                return sawItemSeparator && !sources.isEmpty ? sources : nil
            }
            guard let object = itemValue.objectValue else {
                throw BookSourceImportError.unsupportedItem(index: sources.count)
            }
            sources.append(try sourceEnvelope(from: object, index: sources.count))

            index = skipWhitespace(in: bytes, from: end + 1)
            guard index < bytes.count else {
                return nil
            }

            if bytes[index] == 44 {
                sawItemSeparator = true
                index += 1
                continue
            }

            if bytes[index] == 93 {
                return nil
            }

            return nil
        }
    }

    private static func completeJSONObjectEnd(in bytes: [UInt8], from start: Int) -> Int? {
        guard start < bytes.count, bytes[start] == 123 else {
            return nil
        }

        var depth = 0
        var inString = false
        var isEscaped = false
        var index = start

        while index < bytes.count {
            let byte = bytes[index]
            if inString {
                if isEscaped {
                    isEscaped = false
                } else if byte == 92 {
                    isEscaped = true
                } else if byte == 34 {
                    inString = false
                }
            } else {
                switch byte {
                case 34:
                    inString = true
                case 123, 91:
                    depth += 1
                case 125, 93:
                    depth -= 1
                    if depth == 0 {
                        return index
                    }
                    if depth < 0 {
                        return nil
                    }
                default:
                    break
                }
            }
            index += 1
        }

        return nil
    }

    private static func skipWhitespace(in bytes: [UInt8], from start: Int) -> Int {
        var index = start
        while index < bytes.count {
            switch bytes[index] {
            case 9, 10, 13, 32:
                index += 1
            default:
                return index
            }
        }
        return index
    }

    private static func wrappedSources(from object: [String: JSONValue]) throws -> [BookSourceEnvelope]? {
        for key in ["bookSources", "bookSource", "sources", "data", "items"] {
            guard let value = object[key] else {
                continue
            }
            if let nestedObject = value.objectValue {
                return [try sourceEnvelope(from: nestedObject, index: nil)]
            }
            if let array = value.arrayValue {
                return try array.enumerated().map { index, item in
                    guard let object = item.objectValue else {
                        throw BookSourceImportError.unsupportedItem(index: index)
                    }
                    return try sourceEnvelope(from: object, index: index)
                }
            }
        }
        return nil
    }

    private static func subscriptionSources(
        from object: [String: JSONValue],
        subscriptionFetcher: BookSourceSubscriptionFetcher?,
        visitedURLs: Set<String>
    ) throws -> [BookSourceEnvelope]? {
        guard let array = object["sourceUrls"]?.arrayValue else {
            return nil
        }
        guard let subscriptionFetcher else {
            throw BookSourceImportError.subscriptionURLsUnsupported
        }

        var sources = [BookSourceEnvelope]()
        for (index, value) in array.enumerated() {
            guard let url = value.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !url.isEmpty
            else {
                throw BookSourceImportError.invalidSubscriptionURL(index: index)
            }
            guard !visitedURLs.contains(url) else {
                throw BookSourceImportError.subscriptionLoop(url)
            }
            let data = try subscriptionFetcher(url)
            let nested = try Self.sources(
                from: Self.decodeImportValue(data),
                subscriptionFetcher: subscriptionFetcher,
                visitedURLs: visitedURLs.union([url])
            )
            sources.append(contentsOf: nested)
        }
        return sources
    }

    private static func sources(
        from value: JSONValue,
        subscriptionFetcher: BookSourceSubscriptionFetcher?,
        visitedURLs: Set<String>
    ) throws -> [BookSourceEnvelope] {
        switch value {
        case .object(let object):
            if let subscribed = try subscriptionSources(
                from: object,
                subscriptionFetcher: subscriptionFetcher,
                visitedURLs: visitedURLs
            ) {
                return subscribed
            }
            if let wrapped = try wrappedSources(from: object) {
                return wrapped
            }
            return [try sourceEnvelope(from: object, index: nil)]
        case .array(let array):
            return try array.enumerated().map { index, item in
                guard let object = item.objectValue else {
                    throw BookSourceImportError.unsupportedItem(index: index)
                }
                return try sourceEnvelope(from: object, index: index)
            }
        default:
            throw BookSourceImportError.unsupportedRoot
        }
    }

    private static func sourceEnvelope(from object: [String: JSONValue], index: Int?) throws -> BookSourceEnvelope {
        let normalized = legacyBookSourceObject(from: object)
        try validateSourceObject(normalized, index: index)
        return BookSourceEnvelope(raw: normalized)
    }

    private static func validateSourceObject(_ object: [String: JSONValue], index: Int?) throws {
        let sourceURL = object["bookSourceUrl"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard sourceURL?.isEmpty == false else {
            throw BookSourceImportError.missingSourceURL(index: index)
        }
    }

    private static func legacyBookSourceObject(from object: [String: JSONValue]) -> [String: JSONValue] {
        guard object["ruleSearchUrl"] != nil || object["ruleFindUrl"] != nil else {
            return object
        }

        var migrated = object
        copyText(from: "ruleBookUrlPattern", to: "bookUrlPattern", in: &migrated)
        copyNumber(from: "serialNumber", to: "customOrder", in: &migrated)
        if let userAgent = text(object["httpUserAgent"]) {
            migrated["header"] = .string(#"{"User-Agent":"\#(escapedJSONString(userAgent))"}"#)
        }
        if let searchURL = legacyURL(text(object["ruleSearchUrl"])) {
            migrated["searchUrl"] = .string(searchURL)
        }
        if let exploreURL = legacyURLs(text(object["ruleFindUrl"])) {
            migrated["exploreUrl"] = .string(exploreURL)
        }
        if object["bookSourceType"]?.stringValue?.uppercased() == "AUDIO" {
            migrated["bookSourceType"] = .number(1)
        }
        if let enabled = object["enable"]?.boolValue {
            migrated["enabled"] = .bool(enabled)
        }
        if text(migrated["exploreUrl"]) == nil {
            migrated["enabledExplore"] = .bool(false)
        }

        migrated["ruleSearch"] = .object(compactRuleObject([
            "bookList": legacyRule(text(object["ruleSearchList"])),
            "name": legacyRule(text(object["ruleSearchName"])),
            "author": legacyRule(text(object["ruleSearchAuthor"])),
            "intro": legacyRule(text(object["ruleSearchIntroduce"])),
            "kind": legacyRule(text(object["ruleSearchKind"])),
            "bookUrl": legacyRule(text(object["ruleSearchNoteUrl"])),
            "coverUrl": legacyRule(text(object["ruleSearchCoverUrl"])),
            "lastChapter": legacyRule(text(object["ruleSearchLastChapter"]))
        ]))
        migrated["ruleExplore"] = .object(compactRuleObject([
            "bookList": legacyRule(text(object["ruleFindList"])),
            "name": legacyRule(text(object["ruleFindName"])),
            "author": legacyRule(text(object["ruleFindAuthor"])),
            "intro": legacyRule(text(object["ruleFindIntroduce"])),
            "kind": legacyRule(text(object["ruleFindKind"])),
            "bookUrl": legacyRule(text(object["ruleFindNoteUrl"])),
            "coverUrl": legacyRule(text(object["ruleFindCoverUrl"])),
            "lastChapter": legacyRule(text(object["ruleFindLastChapter"]))
        ]))
        migrated["ruleBookInfo"] = .object(compactRuleObject([
            "init": legacyRule(text(object["ruleBookInfoInit"])),
            "name": legacyRule(text(object["ruleBookName"])),
            "author": legacyRule(text(object["ruleBookAuthor"])),
            "intro": legacyRule(text(object["ruleIntroduce"])),
            "kind": legacyRule(text(object["ruleBookKind"])),
            "coverUrl": legacyRule(text(object["ruleCoverUrl"])),
            "lastChapter": legacyRule(text(object["ruleBookLastChapter"])),
            "tocUrl": legacyRule(text(object["ruleChapterUrl"]))
        ]))
        migrated["ruleToc"] = .object(compactRuleObject([
            "chapterList": legacyRule(text(object["ruleChapterList"])),
            "chapterName": legacyRule(text(object["ruleChapterName"])),
            "chapterUrl": legacyRule(text(object["ruleContentUrl"])),
            "nextTocUrl": legacyRule(text(object["ruleChapterUrlNext"]))
        ]))

        var content = legacyRule(text(object["ruleBookContent"])) ?? ""
        if content.hasPrefix("$"), !content.hasPrefix("$.") {
            content.removeFirst()
        }
        migrated["ruleContent"] = .object(compactRuleObject([
            "content": content.isEmpty ? nil : content,
            "replaceRegex": legacyRule(text(object["ruleBookContentReplace"])),
            "nextContentUrl": legacyRule(text(object["ruleContentUrlNext"]))
        ]))
        return migrated
    }

    private static func compactRuleObject(_ values: [String: String?]) -> [String: JSONValue] {
        values.reduce(into: [:]) { output, item in
            if let value = item.value, !value.isEmpty {
                output[item.key] = .string(value)
            }
        }
    }

    private static func copyText(from oldKey: String, to newKey: String, in object: inout [String: JSONValue]) {
        guard let value = text(object[oldKey]) else {
            return
        }
        object[newKey] = .string(value)
    }

    private static func copyNumber(from oldKey: String, to newKey: String, in object: inout [String: JSONValue]) {
        guard let value = object[oldKey]?.numberValue else {
            return
        }
        object[newKey] = .number(value)
    }

    private static func text(_ value: JSONValue?) -> String? {
        let trimmed = value?.textValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func legacyRule(_ oldRule: String?) -> String? {
        guard var rule = oldRule, !rule.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        let reversed = rule.hasPrefix("-")
        if reversed {
            rule.removeFirst()
        }
        let allInOne = rule.hasPrefix("+")
        if allInOne {
            rule.removeFirst()
        }
        let lowercased = rule.lowercased()
        if !lowercased.hasPrefix("@css:"),
           !lowercased.hasPrefix("@xpath:"),
           !rule.hasPrefix("//"),
           !rule.hasPrefix("##"),
           !rule.hasPrefix(":"),
           !lowercased.contains("@js:"),
           !lowercased.contains("<js>")
        {
            if rule.contains("#"), !rule.contains("##") {
                rule = rule.replacingOccurrences(of: "#", with: "##")
            }
            if rule.contains("|"), !rule.contains("||") {
                if rule.contains("##") {
                    var parts = rule.components(separatedBy: "##")
                    if parts.first?.contains("|") == true {
                        parts[0] = parts[0].replacingOccurrences(of: "|", with: "||")
                        rule = parts.joined(separator: "##")
                    }
                } else {
                    rule = rule.replacingOccurrences(of: "|", with: "||")
                }
            }
            if rule.contains("&"), !rule.contains("&&"), !rule.contains("http"), !rule.hasPrefix("/") {
                rule = rule.replacingOccurrences(of: "&", with: "&&")
            }
        }
        return (reversed ? "-" : "") + (allInOne ? "+" : "") + rule
    }

    private static func legacyURLs(_ oldURLs: String?) -> String? {
        guard let oldURLs else {
            return nil
        }
        if oldURLs.lowercased().hasPrefix("@js:") || oldURLs.lowercased().hasPrefix("<js>") {
            return oldURLs
        }
        if !oldURLs.contains("\n"), !oldURLs.contains("&&") {
            return legacyURL(oldURLs)
        }
        let parts = oldURLs
            .components(separatedBy: CharacterSet.newlines)
            .flatMap { $0.components(separatedBy: "&&") }
        let migrated = parts.compactMap { legacyURL($0)?.replacingOccurrences(of: #"\n\s*"#, with: "", options: .regularExpression) }
        return migrated.isEmpty ? nil : migrated.joined(separator: "\n")
    }

    private static func legacyURL(_ oldURL: String?) -> String? {
        guard var url = oldURL?.trimmingCharacters(in: .whitespacesAndNewlines), !url.isEmpty else {
            return nil
        }
        if url.lowercased().hasPrefix("<js>") {
            return url
                .replacingOccurrences(of: "=searchKey", with: "={{key}}")
                .replacingOccurrences(of: "=searchPage", with: "={{page}}")
        }

        var options = [String: JSONValue]()
        if let headerRange = url.range(of: #"@Header:\{.+?\}"#, options: [.regularExpression, .caseInsensitive]) {
            let header = String(url[headerRange])
            url.removeSubrange(headerRange)
            options["headers"] = .string(String(header.dropFirst("@Header:".count)))
        }

        var pipeParts = url.components(separatedBy: "|")
        url = pipeParts.removeFirst()
        if let charsetPart = pipeParts.first,
           let charset = charsetPart.components(separatedBy: "=").last,
           !charset.isEmpty
        {
            options["charset"] = .string(charset)
        }

        var jsPlaceholders = [String]()
        while let range = url.range(of: #"\{\{.+?\}\}"#, options: .regularExpression) {
            jsPlaceholders.append(String(url[range]))
            url.replaceSubrange(range, with: "$\(jsPlaceholders.count - 1)")
        }
        url = url.replacingOccurrences(of: "{", with: "<")
            .replacingOccurrences(of: "}", with: ">")
            .replacingOccurrences(of: "searchKey", with: "{{key}}")
        url = url.replacingOccurrences(
            of: #"<searchPage([-+]1)>"#,
            with: #"{{page$1}}"#,
            options: .regularExpression
        )
        url = url.replacingOccurrences(
            of: #"searchPage([-+]1)"#,
            with: #"{{page$1}}"#,
            options: .regularExpression
        )
        url = url.replacingOccurrences(of: "searchPage", with: "{{page}}")
        for (index, placeholder) in jsPlaceholders.enumerated() {
            let migrated = placeholder
                .replacingOccurrences(of: "searchKey", with: "key")
                .replacingOccurrences(of: "searchPage", with: "page")
            url = url.replacingOccurrences(of: "$\(index)", with: migrated)
        }

        let postParts = url.components(separatedBy: "@")
        if postParts.count > 1 {
            url = postParts[0]
            options["method"] = .string("POST")
            options["body"] = .string(postParts[1])
        }
        guard !options.isEmpty else {
            return url
        }
        return "\(url),\(legacyURLOptionsJSON(options))"
    }

    private static func legacyURLOptionsJSON(_ options: [String: JSONValue]) -> String {
        let fields = options.keys.sorted().compactMap { key -> String? in
            guard let value = options[key] else {
                return nil
            }
            switch value {
            case .string(let text):
                return #""\#(escapedJSONString(key))":"\#(escapedJSONString(text))""#
            default:
                return nil
            }
        }
        return "{\(fields.joined(separator: ","))}"
    }

    private static func escapedJSONString(_ value: String) -> String {
        var output = ""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\"":
                output += "\\\""
            case "\\":
                output += "\\\\"
            case "\n":
                output += "\\n"
            case "\r":
                output += "\\r"
            case "\t":
                output += "\\t"
            default:
                output.unicodeScalars.append(scalar)
            }
        }
        return output
    }
}

extension BookSourceImportError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .invalidJSON:
            return "书源 JSON 格式不正确：文件不是完整 JSON，可能下载或复制被截断。"
        case .unsupportedRoot:
            return "书源 JSON 格式不正确：顶层必须是书源对象、书源数组，或包含 bookSources/sources/data/items 的对象。"
        case .unsupportedItem(let index):
            return "书源 JSON 格式不正确：第 \(index + 1) 项不是对象。"
        case .missingSourceURL(let index):
            if let index {
                return "不是书源：第 \(index + 1) 项缺少 bookSourceUrl。"
            }
            return "不是书源：缺少 bookSourceUrl。"
        case .invalidSubscriptionURL(let index):
            return "书源订阅链接格式不正确：第 \(index + 1) 项不是有效 URL。"
        case .subscriptionURLsUnsupported:
            return "这是书源订阅链接集合，需要提供下载处理器后才能导入。"
        case .subscriptionLoop(let url):
            return "书源订阅链接存在循环引用：\(url)"
        }
    }
}
