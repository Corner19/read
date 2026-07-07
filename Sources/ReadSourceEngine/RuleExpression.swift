import Foundation
import ReadCompatibility

public enum RuleParserKind: String, Codable, Equatable, Sendable {
    case defaultRule
    case css
    case xpath
    case jsonPath
    case regex
    case javascript
    case unknown
}

public enum SourceRuleError: Error, Equatable, LocalizedError, Sendable {
    case unsupportedRuleSyntax(String)
    case missingRule(String)
    case nonObjectRule(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedRuleSyntax(let rule):
            return "当前暂不支持该书源规则：\(rule)"
        case .missingRule(let rule):
            return "书源缺少必要规则：\(rule)"
        case .nonObjectRule(let rule):
            return "书源规则格式错误，应为对象：\(rule)"
        }
    }
}

public struct RuleContext: Codable, Equatable, Sendable {
    public var variables: [String: String]
    public var rawResult: String?
    private let variableStore: RuleVariableStore

    public init(
        variables: [String: String] = [:],
        page: Int? = nil,
        storedVariables: [String: String] = [:],
        rawResult: String? = nil
    ) {
        var mergedVariables = variables
        if let page {
            mergedVariables["page"] = String(page)
            mergedVariables["pageNo"] = String(page)
            mergedVariables["pageIndex"] = String(max(page - 1, 0))
        }
        self.variables = mergedVariables
        self.rawResult = rawResult
        self.variableStore = RuleVariableStore(storedVariables)
    }

    public var storedVariables: [String: String] {
        variableStore.snapshot
    }

    public var templateVariables: [String: String] {
        variables.merging(storedVariables) { _, stored in stored }
    }

    public func put(_ key: String, value: String) {
        variableStore.put(key, value: value)
    }

    public func get(_ key: String) -> String {
        variableStore.get(key).flatMap { $0.isEmpty ? nil : $0 }
            ?? variables[key]
            ?? ""
    }

    public func withRawResult(_ rawResult: String?) -> RuleContext {
        RuleContext(variables: variables, storedVariables: storedVariables, rawResult: rawResult)
    }

    public static func == (lhs: RuleContext, rhs: RuleContext) -> Bool {
        lhs.variables == rhs.variables
            && lhs.storedVariables == rhs.storedVariables
            && lhs.rawResult == rhs.rawResult
    }

    private enum CodingKeys: String, CodingKey {
        case variables
        case storedVariables
        case rawResult
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.variables = try container.decode([String: String].self, forKey: .variables)
        self.rawResult = try container.decodeIfPresent(String.self, forKey: .rawResult)
        self.variableStore = RuleVariableStore(
            try container.decodeIfPresent([String: String].self, forKey: .storedVariables) ?? [:]
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(variables, forKey: .variables)
        try container.encode(storedVariables, forKey: .storedVariables)
        try container.encodeIfPresent(rawResult, forKey: .rawResult)
    }
}

public final class RuleVariableStore: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: String]

    public init(_ values: [String: String] = [:]) {
        self.values = values
    }

    public var snapshot: [String: String] {
        lock.lock()
        defer { lock.unlock() }
        return values
    }

    public func put(_ key: String, value: String) {
        lock.lock()
        values[key] = value
        lock.unlock()
    }

    public func get(_ key: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return values[key]
    }
}

public enum RuleTemplate {
    public static func render(_ value: String, context: RuleContext) -> String {
        render(value, context: context, root: nil)
    }

    public static func render(_ value: String, context: RuleContext, root: JSONValue?) -> String {
        let replacedJSONMarkers = renderJSONPathMarkers(value, root: root)
        let replacedGetMarkers = renderGetMarkers(replacedJSONMarkers, context: context)
        let replacements = context.templateVariables.flatMap { key, value in
            [
                ("{{\(key)}}", value),
                ("{\(key)}", value)
            ]
        }
        return replacements
            .sorted { lhs, rhs in lhs.0.count > rhs.0.count }
            .reduce(replacedGetMarkers) { result, pair in
                result.replacingOccurrences(of: pair.0, with: pair.1)
        }
    }

    private static func renderJSONPathMarkers(_ value: String, root: JSONValue?) -> String {
        guard let root,
              let regex = try? NSRegularExpression(
                pattern: #"\{\{\s*(\$[^{}]+?)\s*\}\}|\{\s*(\$[^{}]+?)\s*\}"#
              ) else {
            return value
        }

        let evaluator = JSONPathEvaluator()
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        var rendered = value
        for match in regex.matches(in: value, options: [], range: range).reversed() {
            guard let fullRange = Range(match.range(at: 0), in: rendered) else {
                continue
            }
            let pathRange = match.range(at: 1).location != NSNotFound ? match.range(at: 1) : match.range(at: 2)
            guard let path = Range(pathRange, in: value).map({ String(value[$0]) }) else {
                continue
            }
            let replacement = (try? evaluator.firstString(in: root, rule: path)) ?? ""
            rendered.replaceSubrange(fullRange, with: replacement)
        }
        return rendered
    }

    private static func renderGetMarkers(_ value: String, context: RuleContext) -> String {
        guard let regex = try? NSRegularExpression(
            pattern: #"@get:\{([^}]+)\}|@get:([A-Za-z0-9_.-]+)"#,
            options: [.caseInsensitive]
        ) else {
            return value
        }

        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        var rendered = value
        for match in regex.matches(in: value, options: [], range: range).reversed() {
            let keyRange = match.range(at: 1).location != NSNotFound ? match.range(at: 1) : match.range(at: 2)
            guard
                let fullRange = Range(match.range(at: 0), in: rendered),
                let keyStringRange = Range(keyRange, in: value)
            else {
                continue
            }
            rendered.replaceSubrange(fullRange, with: context.get(String(value[keyStringRange])))
        }
        return rendered
    }
}

public struct RuleExpression: Codable, Equatable, Sendable {
    public var raw: String
    public var kind: RuleParserKind

    public init(raw: String, kind: RuleParserKind? = nil) {
        self.raw = raw
        self.kind = kind ?? Self.detectKind(raw)
    }

    public static func detectKind(_ raw: String) -> RuleParserKind {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowercased = trimmed.lowercased()
        if trimmed.hasPrefix("@@") {
            return .defaultRule
        }
        if trimmed.hasPrefix("$.") || trimmed.hasPrefix("$[") || trimmed == "$" {
            return .jsonPath
        }
        if lowercased.hasPrefix("@json:") {
            return .jsonPath
        }
        if trimmed.hasPrefix("//")
            || trimmed.hasPrefix("./")
            || lowercased.hasPrefix("@xpath:")
            || lowercased.hasPrefix("normalize-space(") {
            return .xpath
        }
        if lowercased.hasPrefix("js:") || lowercased.hasPrefix("@js:") {
            return .javascript
        }
        if lowercased.hasPrefix("<js>") {
            return .javascript
        }
        if lowercased.hasPrefix("regex:") {
            return .regex
        }
        if lowercased.hasPrefix("@css:") {
            return .css
        }
        if looksLikeCSSRule(trimmed) {
            return .css
        }
        if trimmed.isEmpty {
            return .unknown
        }
        return .defaultRule
    }

    public static func normalizedRule(_ raw: String, for kind: RuleParserKind? = nil) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let kind = kind ?? detectKind(trimmed)
        switch kind {
        case .jsonPath:
            return dropCaseInsensitivePrefix("@json:", from: trimmed)
        case .xpath:
            return dropCaseInsensitivePrefix("@xpath:", from: trimmed)
        case .css:
            return dropCaseInsensitivePrefix("@css:", from: trimmed)
        case .regex:
            return dropCaseInsensitivePrefix("regex:", from: trimmed)
        case .javascript:
            if trimmed.lowercased().hasPrefix("@js:") {
                return dropCaseInsensitivePrefix("@js:", from: trimmed)
            }
            if trimmed.lowercased().hasPrefix("<js>"),
               let script = javaScriptBlockScript(from: trimmed) {
                return script
            }
            return dropCaseInsensitivePrefix("js:", from: trimmed)
        case .defaultRule:
            return raw.hasPrefix("@@") ? String(raw.dropFirst(2)) : raw
        case .unknown:
            return trimmed
        }
    }

    private static func dropCaseInsensitivePrefix(_ prefix: String, from value: String) -> String {
        value.lowercased().hasPrefix(prefix.lowercased())
            ? String(value.dropFirst(prefix.count))
            : value
    }

    private static func javaScriptBlockScript(from value: String) -> String? {
        let lowercased = value.lowercased()
        guard lowercased.hasPrefix("<js>"),
              let endRange = lowercased.range(of: "</js>") else {
            return nil
        }
        let start = value.index(value.startIndex, offsetBy: "<js>".count)
        return String(value[start..<endRange.lowerBound])
    }

    private static func looksLikeCSSRule(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowercased = trimmed.lowercased()
        guard !trimmed.isEmpty, !trimmed.hasPrefix("@") else {
            return false
        }
        if lowercased.hasPrefix("class.")
            || lowercased.hasPrefix("id.")
            || lowercased.hasPrefix("tag.")
            || trimmed.hasPrefix(".")
            || trimmed.hasPrefix("#") {
            return true
        }
        if trimmed.contains("[") && trimmed.contains("]") {
            return true
        }
        if let attribute = selectorOutputAttribute(in: trimmed), isCSSOutputAttribute(attribute) {
            return true
        }
        return trimmed.range(
            of: #"^[A-Za-z][A-Za-z0-9_-]*(?:[#.:][A-Za-z0-9_-]+)"#,
            options: .regularExpression
        ) != nil
    }

    private static func selectorOutputAttribute(in value: String) -> String? {
        guard let atIndex = value.lastIndex(of: "@") else {
            return nil
        }
        let attribute = value[value.index(after: atIndex)...]
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return attribute.isEmpty ? nil : attribute
    }

    private static func isCSSOutputAttribute(_ value: String) -> Bool {
        let lowercased = value.lowercased()
        if [
            "text",
            "owntext",
            "textnodes",
            "html",
            "innerhtml",
            "inner-html",
            "outerhtml",
            "outer-html",
            "all"
        ].contains(lowercased) {
            return true
        }
        return lowercased.range(of: #"^[a-z_:][-a-z0-9_:]*$"#, options: .regularExpression) != nil
    }
}

private enum RuleScriptSegment: Equatable, Sendable {
    case rule(String)
    case javaScript(String)
}

private enum RuleScriptSegmenter {
    static func containsJavaScriptBlock(_ rule: String) -> Bool {
        rule.range(of: "<js>", options: [.caseInsensitive]) != nil
            && rule.range(of: "</js>", options: [.caseInsensitive]) != nil
    }

    static func segments(in rule: String) -> [RuleScriptSegment] {
        var segments = [RuleScriptSegment]()
        var cursor = rule.startIndex
        let lowercased = rule.lowercased()

        while cursor < rule.endIndex,
              let startRange = lowercased.range(of: "<js>", range: cursor..<rule.endIndex),
              let endRange = lowercased.range(of: "</js>", range: startRange.upperBound..<rule.endIndex) {
            let prefix = String(rule[cursor..<startRange.lowerBound])
            if !prefix.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                segments.append(.rule(prefix))
            }
            segments.append(.javaScript(String(rule[startRange.upperBound..<endRange.lowerBound])))
            cursor = endRange.upperBound
        }

        let suffix = String(rule[cursor...])
        if !suffix.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            segments.append(.rule(suffix))
        }
        return segments
    }
}

public struct RuleReplacementFilter: Codable, Equatable, Sendable {
    public var pattern: String
    public var replacement: String

    public init(pattern: String, replacement: String) {
        self.pattern = pattern
        self.replacement = replacement
    }
}

public struct RuleAtomNode: Codable, Equatable, Sendable {
    public var expression: RuleExpression
    public var filters: [RuleReplacementFilter]

    public init(expression: RuleExpression, filters: [RuleReplacementFilter] = []) {
        self.expression = expression
        self.filters = filters
    }
}

public struct RuleConcatNode: Codable, Equatable, Sendable {
    public var atoms: [RuleAtomNode]

    public init(atoms: [RuleAtomNode]) {
        self.atoms = atoms
    }
}

public struct RuleAST: Codable, Equatable, Sendable {
    public var raw: String
    public var fallbacks: [RuleConcatNode]

    public init(raw: String, fallbacks: [RuleConcatNode]) {
        self.raw = raw
        self.fallbacks = fallbacks
    }

    public var parserKinds: [RuleParserKind] {
        fallbacks.flatMap { group in
            group.atoms.map(\.expression.kind)
        }
    }
}

public struct RuleDebugEvent: Codable, Equatable, Sendable {
    public var rule: String
    public var parserKinds: [RuleParserKind]
    public var outputCount: Int
    public var message: String
    public var error: String?

    public init(
        rule: String,
        parserKinds: [RuleParserKind],
        outputCount: Int,
        message: String,
        error: String? = nil
    ) {
        self.rule = rule
        self.parserKinds = parserKinds
        self.outputCount = outputCount
        self.message = message
        self.error = error
    }
}

public struct RuleDebugTrace: Codable, Equatable, Sendable {
    public private(set) var events: [RuleDebugEvent]

    public init(events: [RuleDebugEvent] = []) {
        self.events = events
    }

    public mutating func record(_ event: RuleDebugEvent) {
        events.append(event)
    }
}

public struct RuleDebugResult: Codable, Equatable, Sendable {
    public var values: [String]
    public var trace: RuleDebugTrace
    public var error: String?

    public init(values: [String], trace: RuleDebugTrace, error: String? = nil) {
        self.values = values
        self.trace = trace
        self.error = error
    }
}

public struct RuleTokenizer: Sendable {
    public init() {}

    public func parse(_ rule: String, context: RuleContext = RuleContext()) -> RuleAST {
        let preparedRule = RuleTemplate.render(rule, context: context)
        if RuleExpression.detectKind(preparedRule) == .javascript {
            return RuleAST(
                raw: preparedRule,
                fallbacks: [RuleConcatNode(atoms: [parseAtom(preparedRule)])]
            )
        }

        let fallbackNodes = split(preparedRule, by: "||").map { fallback in
            RuleConcatNode(atoms: split(fallback, by: "&&").map(parseAtom(_:)))
        }
        return RuleAST(raw: preparedRule, fallbacks: fallbackNodes)
    }

    private func parseAtom(_ raw: String) -> RuleAtomNode {
        let parts = split(raw, by: "##")
        let expression = RuleExpression(raw: parts.first ?? "")
        var filters = [RuleReplacementFilter]()
        var index = 1
        while index < parts.count {
            filters.append(RuleReplacementFilter(
                pattern: parts[index],
                replacement: index + 1 < parts.count ? parts[index + 1] : ""
            ))
            index += 2
        }
        return RuleAtomNode(expression: expression, filters: filters)
    }

    private func split(_ rule: String, by marker: String) -> [String] {
        var parts = [String]()
        var buffer = ""
        var index = rule.startIndex
        var singleQuoted = false
        var doubleQuoted = false
        var squareDepth = 0
        var roundDepth = 0
        var curlyDepth = 0
        var escaped = false

        while index < rule.endIndex {
            let nextIndex = rule.index(after: index)
            if rule[index] == "\\", nextIndex < rule.endIndex, rule[nextIndex...].hasPrefix(marker) {
                buffer.append(marker)
                index = rule.index(nextIndex, offsetBy: marker.count)
                continue
            }

            let character = rule[index]
            if escaped {
                buffer.append(character)
                escaped = false
                index = nextIndex
                continue
            }
            if character == "\\" {
                buffer.append(character)
                escaped = true
                index = nextIndex
                continue
            }
            if character == "'", !doubleQuoted {
                singleQuoted.toggle()
            } else if character == "\"", !singleQuoted {
                doubleQuoted.toggle()
            } else if !singleQuoted, !doubleQuoted {
                switch character {
                case "[":
                    squareDepth += 1
                case "]":
                    squareDepth = max(squareDepth - 1, 0)
                case "(":
                    roundDepth += 1
                case ")":
                    roundDepth = max(roundDepth - 1, 0)
                case "{":
                    curlyDepth += 1
                case "}":
                    curlyDepth = max(curlyDepth - 1, 0)
                default:
                    break
                }
            }

            if !singleQuoted,
               !doubleQuoted,
               squareDepth == 0,
               roundDepth == 0,
               curlyDepth == 0,
               rule[index...].hasPrefix(marker) {
                parts.append(buffer)
                buffer = ""
                index = rule.index(index, offsetBy: marker.count)
                continue
            }

            buffer.append(character)
            index = nextIndex
        }

        parts.append(buffer)
        return parts
    }
}

public struct JSONPathEvaluator: Sendable {
    private enum ArraySelector: Equatable, Sendable {
        case all
        case index(Int)
        case indices([Int])
        case keys([String])
        case slice(start: Int?, end: Int?)
        case filter(JSONPathFilter)
    }

    private enum FilterComparison: Equatable, Sendable {
        case equals
        case notEquals
        case greaterThan
        case greaterThanOrEqual
        case lessThan
        case lessThanOrEqual
    }

    private enum FilterOperation: Equatable, Sendable {
        case truthy
        case compare(FilterComparison, JSONValue)
    }

    private struct JSONPathFilter: Equatable, Sendable {
        var path: [String]
        var operation: FilterOperation
    }

    private struct Segment: Equatable, Sendable {
        var key: String?
        var selector: ArraySelector?
        var recursive: Bool = false
    }

    public init() {}

    public func values(in root: JSONValue, rule: String) throws -> [JSONValue] {
        guard rule == "$" || rule.hasPrefix("$.") || rule.hasPrefix("$[") else {
            throw SourceRuleError.unsupportedRuleSyntax(rule)
        }
        if rule == "$" {
            return [root]
        }

        let segments = try parseSegments(rule)
        return try segments.reduce([root]) { values, segment in
            try values.flatMap { value in
                try descend(value, segment: segment, rule: rule)
            }
        }
    }

    public func firstString(in root: JSONValue, rule: String) throws -> String? {
        try values(in: root, rule: rule).compactMap(\.textValue).first
    }

    private func parseSegments(_ rule: String) throws -> [Segment] {
        var segments = [Segment]()
        var index = rule.index(after: rule.startIndex)

        while index < rule.endIndex {
            var key: String?
            var recursive = false
            if rule[index] == "." {
                index = rule.index(after: index)
                if index < rule.endIndex, rule[index] == "." {
                    recursive = true
                    index = rule.index(after: index)
                }
                let keyStart = index
                while index < rule.endIndex, rule[index] != ".", rule[index] != "[" {
                    index = rule.index(after: index)
                }
                guard keyStart < index else {
                    throw SourceRuleError.unsupportedRuleSyntax(rule)
                }
                key = String(rule[keyStart..<index])
            } else if rule[index] != "[" {
                throw SourceRuleError.unsupportedRuleSyntax(rule)
            }

            var selector: ArraySelector?
            if index < rule.endIndex, rule[index] == "[" {
                let selectorStart = rule.index(after: index)
                guard let selectorEnd = matchingBracketEnd(in: rule, openingIndex: index) else {
                    throw SourceRuleError.unsupportedRuleSyntax(rule)
                }
                let rawSelector = String(rule[selectorStart..<selectorEnd])
                if let selectorKey = quotedSelectorKey(rawSelector) {
                    guard selector == nil else {
                        throw SourceRuleError.unsupportedRuleSyntax(rule)
                    }
                    if key == nil {
                        key = selectorKey
                    } else {
                        selector = .keys([selectorKey])
                    }
                } else if rawSelector == "*" || rawSelector.isEmpty {
                    selector = .all
                } else if let union = unionSelector(rawSelector) {
                    selector = union
                } else if let slice = sliceSelector(rawSelector) {
                    selector = slice
                } else if let filter = filterSelector(rawSelector) {
                    selector = .filter(filter)
                } else if let itemIndex = Int(rawSelector) {
                    selector = .index(itemIndex)
                } else {
                    throw SourceRuleError.unsupportedRuleSyntax(rule)
                }
                index = rule.index(after: selectorEnd)
            }

            segments.append(Segment(key: key, selector: selector, recursive: recursive))
        }

        return segments
    }

    private func matchingBracketEnd(in rule: String, openingIndex: String.Index) -> String.Index? {
        var index = rule.index(after: openingIndex)
        var singleQuoted = false
        var doubleQuoted = false
        var escaped = false
        var depth = 0

        while index < rule.endIndex {
            let character = rule[index]
            if escaped {
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "'", !doubleQuoted {
                singleQuoted.toggle()
            } else if character == "\"", !singleQuoted {
                doubleQuoted.toggle()
            } else if !singleQuoted, !doubleQuoted {
                if character == "[" {
                    depth += 1
                } else if character == "]" {
                    if depth == 0 {
                        return index
                    }
                    depth -= 1
                }
            }
            index = rule.index(after: index)
        }
        return nil
    }

    private func sliceSelector(_ rawSelector: String) -> ArraySelector? {
        guard rawSelector.contains(":") else {
            return nil
        }
        let parts = rawSelector.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2 else {
            return nil
        }

        func parseBound(_ value: String) -> Int? {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : Int(trimmed)
        }

        let start = parseBound(parts[0])
        let end = parseBound(parts[1])
        guard start != nil || parts[0].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        guard end != nil || parts[1].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return .slice(start: start, end: end)
    }

    private func unionSelector(_ rawSelector: String) -> ArraySelector? {
        let parts = splitSelectorList(rawSelector)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard parts.count > 1 else {
            return nil
        }

        let indices = parts.compactMap(Int.init)
        if indices.count == parts.count {
            return .indices(indices)
        }

        let keys = parts.compactMap(quotedSelectorKey(_:))
        if keys.count == parts.count {
            return .keys(keys)
        }
        return nil
    }

    private func splitSelectorList(_ rawSelector: String) -> [String] {
        var parts = [String]()
        var buffer = ""
        var singleQuoted = false
        var doubleQuoted = false
        var escaped = false

        for character in rawSelector {
            if escaped {
                buffer.append(character)
                escaped = false
                continue
            }
            if character == "\\" {
                buffer.append(character)
                escaped = true
                continue
            }
            if character == "'", !doubleQuoted {
                singleQuoted.toggle()
            } else if character == "\"", !singleQuoted {
                doubleQuoted.toggle()
            }

            if character == ",", !singleQuoted, !doubleQuoted {
                parts.append(buffer)
                buffer = ""
            } else {
                buffer.append(character)
            }
        }
        parts.append(buffer)
        return parts
    }

    private func filterSelector(_ rawSelector: String) -> JSONPathFilter? {
        let trimmed = rawSelector.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("?("), trimmed.hasSuffix(")") else {
            return nil
        }
        let expression = String(trimmed.dropFirst(2).dropLast())
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !expression.isEmpty else {
            return nil
        }

        let operators: [(String, FilterComparison)] = [
            (">=", .greaterThanOrEqual),
            ("<=", .lessThanOrEqual),
            ("==", .equals),
            ("!=", .notEquals),
            (">", .greaterThan),
            ("<", .lessThan)
        ]
        for (marker, comparison) in operators {
            guard let range = topLevelRange(of: marker, in: expression) else {
                continue
            }
            let lhs = expression[..<range.lowerBound]
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let rhs = expression[range.upperBound...]
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard let path = filterPath(String(lhs)),
                  let literal = filterLiteral(String(rhs))
            else {
                return nil
            }
            return JSONPathFilter(path: path, operation: .compare(comparison, literal))
        }

        guard let path = filterPath(expression) else {
            return nil
        }
        return JSONPathFilter(path: path, operation: .truthy)
    }

    private func topLevelRange(of marker: String, in expression: String) -> Range<String.Index>? {
        var index = expression.startIndex
        var singleQuoted = false
        var doubleQuoted = false
        var escaped = false

        while index < expression.endIndex {
            let character = expression[index]
            if escaped {
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "'", !doubleQuoted {
                singleQuoted.toggle()
            } else if character == "\"", !singleQuoted {
                doubleQuoted.toggle()
            } else if !singleQuoted,
                      !doubleQuoted,
                      expression[index...].hasPrefix(marker) {
                return index..<expression.index(index, offsetBy: marker.count)
            }
            index = expression.index(after: index)
        }
        return nil
    }

    private func filterPath(_ expression: String) -> [String]? {
        let trimmed = expression.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("@") else {
            return nil
        }
        var index = trimmed.index(after: trimmed.startIndex)
        var path = [String]()

        while index < trimmed.endIndex {
            if trimmed[index] == "." {
                index = trimmed.index(after: index)
                let start = index
                while index < trimmed.endIndex,
                      trimmed[index] != ".",
                      trimmed[index] != "[" {
                    index = trimmed.index(after: index)
                }
                guard start < index else {
                    return nil
                }
                path.append(String(trimmed[start..<index]))
            } else if trimmed[index] == "[" {
                let selectorStart = trimmed.index(after: index)
                guard let selectorEnd = matchingBracketEnd(in: trimmed, openingIndex: index),
                      let key = quotedSelectorKey(String(trimmed[selectorStart..<selectorEnd]))
                else {
                    return nil
                }
                path.append(key)
                index = trimmed.index(after: selectorEnd)
            } else {
                return nil
            }
        }
        return path.isEmpty ? nil : path
    }

    private func filterLiteral(_ rawLiteral: String) -> JSONValue? {
        let trimmed = rawLiteral.trimmingCharacters(in: .whitespacesAndNewlines)
        if let string = quotedSelectorKey(trimmed) {
            return .string(string)
        }
        switch trimmed.lowercased() {
        case "true":
            return .bool(true)
        case "false":
            return .bool(false)
        case "null":
            return .null
        default:
            if let number = Double(trimmed) {
                return .number(number)
            }
            return trimmed.isEmpty ? nil : .string(trimmed)
        }
    }

    private func quotedSelectorKey(_ rawSelector: String) -> String? {
        guard rawSelector.count >= 2,
              let quote = rawSelector.first,
              quote == "'" || quote == "\"",
              rawSelector.last == quote
        else {
            return nil
        }

        let body = rawSelector.dropFirst().dropLast()
        var value = ""
        var escaping = false
        for character in body {
            if escaping {
                value.append(character)
                escaping = false
            } else if character == "\\" {
                escaping = true
            } else if character == quote {
                return nil
            } else {
                value.append(character)
            }
        }
        if escaping {
            value.append("\\")
        }
        return value
    }

    private func descend(_ value: JSONValue, segment: Segment, rule: String) throws -> [JSONValue] {
        if segment.recursive {
            guard let key = segment.key else {
                throw SourceRuleError.unsupportedRuleSyntax(rule)
            }
            let recursiveValues = valuesRecursively(named: key, in: value)
            guard let selector = segment.selector else {
                return recursiveValues
            }
            return recursiveValues.flatMap { selectedValues(from: $0, selector: selector) }
        }

        let keyedValues: [JSONValue]
        if let key = segment.key {
            if key == "*" {
                keyedValues = childValues(of: value)
            } else {
                guard let object = value.objectValue else {
                    return []
                }
                keyedValues = object[key].map { [$0] } ?? []
            }
        } else {
            keyedValues = [value]
        }

        guard let selector = segment.selector else {
            return keyedValues
        }

        return keyedValues.flatMap { selectedValues(from: $0, selector: selector) }
    }

    private func selectedValues(from value: JSONValue, selector: ArraySelector) -> [JSONValue] {
        switch selector {
        case .all:
            return childValues(of: value)
        case .index(let rawIndex):
            guard let array = value.arrayValue else {
                return []
            }
            let resolvedIndex = rawIndex >= 0 ? rawIndex : array.count + rawIndex
            guard array.indices.contains(resolvedIndex) else {
                return []
            }
            return [array[resolvedIndex]]
        case .indices(let rawIndices):
            guard let array = value.arrayValue else {
                return []
            }
            return rawIndices.compactMap { rawIndex in
                let resolvedIndex = rawIndex >= 0 ? rawIndex : array.count + rawIndex
                guard array.indices.contains(resolvedIndex) else {
                    return nil
                }
                return array[resolvedIndex]
            }
        case .keys(let keys):
            guard let object = value.objectValue else {
                return []
            }
            return keys.compactMap { object[$0] }
        case .slice(let start, let end):
            guard let array = value.arrayValue else {
                return []
            }
            let bounds = sliceBounds(count: array.count, start: start, end: end)
            guard bounds.lower < bounds.upper else {
                return []
            }
            return Array(array[bounds.lower..<bounds.upper])
        case .filter(let filter):
            return childValues(of: value).filter { item in
                filterMatches(filter, item: item)
            }
        }
    }

    private func filterMatches(_ filter: JSONPathFilter, item: JSONValue) -> Bool {
        guard let candidate = value(at: filter.path, in: item) else {
            return false
        }
        switch filter.operation {
        case .truthy:
            return isTruthy(candidate)
        case .compare(let comparison, let literal):
            return compare(candidate, literal: literal, comparison: comparison)
        }
    }

    private func value(at path: [String], in root: JSONValue) -> JSONValue? {
        path.reduce(Optional(root)) { value, key in
            guard let object = value?.objectValue else {
                return nil
            }
            return object[key]
        }
    }

    private func isTruthy(_ value: JSONValue) -> Bool {
        switch value {
        case .null:
            return false
        case .bool(let bool):
            return bool
        case .number(let number):
            return number != 0
        case .string(let string):
            return !string.isEmpty
        case .array(let array):
            return !array.isEmpty
        case .object(let object):
            return !object.isEmpty
        }
    }

    private func compare(_ value: JSONValue, literal: JSONValue, comparison: FilterComparison) -> Bool {
        switch comparison {
        case .equals:
            return valuesEqual(value, literal)
        case .notEquals:
            return !valuesEqual(value, literal)
        case .greaterThan, .greaterThanOrEqual, .lessThan, .lessThanOrEqual:
            guard let lhs = numericValue(value), let rhs = numericValue(literal) else {
                return false
            }
            switch comparison {
            case .greaterThan:
                return lhs > rhs
            case .greaterThanOrEqual:
                return lhs >= rhs
            case .lessThan:
                return lhs < rhs
            case .lessThanOrEqual:
                return lhs <= rhs
            case .equals, .notEquals:
                return false
            }
        }
    }

    private func valuesEqual(_ lhs: JSONValue, _ rhs: JSONValue) -> Bool {
        if let lhsNumber = numericValue(lhs), let rhsNumber = numericValue(rhs) {
            return lhsNumber == rhsNumber
        }
        return lhs.textValue == rhs.textValue
    }

    private func numericValue(_ value: JSONValue) -> Double? {
        if let number = value.numberValue {
            return number
        }
        if let string = value.stringValue {
            return Double(string)
        }
        return nil
    }

    private func childValues(of value: JSONValue) -> [JSONValue] {
        switch value {
        case .array(let array):
            return array
        case .object(let object):
            return object.keys.sorted().compactMap { object[$0] }
        case .null, .string, .number, .bool:
            return []
        }
    }

    private func sliceBounds(count: Int, start: Int?, end: Int?) -> (lower: Int, upper: Int) {
        func resolve(_ value: Int?, default defaultValue: Int) -> Int {
            guard let value else {
                return defaultValue
            }
            let resolved = value >= 0 ? value : count + value
            return min(max(resolved, 0), count)
        }

        let lower = resolve(start, default: 0)
        let upper = resolve(end, default: count)
        return (lower, upper)
    }

    private func valuesRecursively(named key: String, in value: JSONValue) -> [JSONValue] {
        switch value {
        case .object(let object):
            var values = [JSONValue]()
            if key == "*" {
                values.append(contentsOf: childValues(of: value))
            } else if let directValue = object[key] {
                values.append(directValue)
            }
            for childKey in object.keys.sorted() {
                if let child = object[childKey] {
                    values.append(contentsOf: valuesRecursively(named: key, in: child))
                }
            }
            return values
        case .array(let array):
            if key == "*" {
                return array + array.flatMap { valuesRecursively(named: key, in: $0) }
            }
            return array.flatMap { valuesRecursively(named: key, in: $0) }
        case .null, .string, .number, .bool:
            return []
        }
    }
}

public struct RuleEvaluator: Sendable {
    private let jsonPath = JSONPathEvaluator()
    private let tokenizer = RuleTokenizer()
    private let javaScriptSandbox: JavaScriptRuleSandbox
    private let ajaxHandler: JavaScriptAjaxHandler?

    public init(
        javaScriptSandbox: JavaScriptRuleSandbox = JavaScriptRuleSandbox(),
        ajaxHandler: JavaScriptAjaxHandler? = nil
    ) {
        self.javaScriptSandbox = javaScriptSandbox
        self.ajaxHandler = ajaxHandler
    }

    public func firstString(
        in root: JSONValue,
        rule: String,
        context: RuleContext = RuleContext()
    ) throws -> String? {
        let values = try strings(in: root, rule: rule, context: context)
        return values.first { !$0.isEmpty }
    }

    public func strings(
        in root: JSONValue,
        rule: String,
        context: RuleContext = RuleContext()
    ) throws -> [String] {
        if RuleScriptSegmenter.containsJavaScriptBlock(rule) {
            return try sequentialStrings(in: root, rule: rule, context: context)
        }
        let prepared = try prepareRule(rule, root: root, context: context)
        let ast = tokenizer.parse(prepared, context: context)
        for fallbackRule in ast.fallbacks {
            let values = try evaluateConcat(root: root, node: fallbackRule, context: context)
                .filter { !$0.isEmpty }
            if !values.isEmpty {
                return values
            }
        }
        return []
    }

    private func sequentialStrings(
        in root: JSONValue,
        rule: String,
        context: RuleContext
    ) throws -> [String] {
        let segments = RuleScriptSegmenter.segments(in: rule)
        guard !segments.isEmpty else {
            return []
        }

        var values = [root]
        for (index, segment) in segments.enumerated() {
            let hasRemainingRule = segments[(index + 1)...].contains { segment in
                if case .rule = segment {
                    return true
                }
                return false
            }
            switch segment {
            case .rule(let ruleText):
                let trimmedRule = ruleText.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmedRule.isEmpty else {
                    continue
                }
                values = try values.flatMap { value in
                    try strings(in: parsedJSONIfNeeded(value), rule: trimmedRule, context: context)
                        .map(JSONValue.string)
                }
            case .javaScript(let script):
                values = try values.flatMap { value in
                    let output = try javaScriptSandbox.evaluate(
                        script: script,
                        input: value,
                        context: context,
                        ajaxHandler: ajaxHandler
                    )
                    return sequentialJavaScriptValues(output, keepsContainers: hasRemainingRule)
                }
            }
        }
        return values.flatMap(finalStringValues(from:))
    }

    public func debugStrings(
        in root: JSONValue,
        rule: String,
        context: RuleContext = RuleContext()
    ) -> RuleDebugResult {
        var trace = RuleDebugTrace()

        do {
            let prepared = try prepareRule(rule, root: root, context: context)
            let ast = tokenizer.parse(prepared, context: context)
            let values = try strings(in: root, rule: rule, context: context)
            trace.record(RuleDebugEvent(
                rule: ast.raw,
                parserKinds: ast.parserKinds,
                outputCount: values.count,
                message: "success"
            ))
            return RuleDebugResult(values: values, trace: trace)
        } catch {
            let ast = tokenizer.parse(rule, context: context)
            trace.record(RuleDebugEvent(
                rule: ast.raw,
                parserKinds: ast.parserKinds,
                outputCount: 0,
                message: "error",
                error: String(describing: error)
            ))
            return RuleDebugResult(values: [], trace: trace, error: String(describing: error))
        }
    }

    private func prepareRule(_ rule: String, root: JSONValue, context: RuleContext) throws -> String {
        let extracted = extractPutRules(from: rule)
        for (key, valueRule) in extracted.putRules {
            let value = try firstString(in: root, rule: valueRule, context: context) ?? ""
            context.put(key, value: value)
        }
        return extracted.rule
    }

    private func extractPutRules(from rule: String) -> (rule: String, putRules: [(key: String, valueRule: String)]) {
        guard let regex = try? NSRegularExpression(
            pattern: #"@put:(\{[^}]+?\})"#,
            options: [.caseInsensitive]
        ) else {
            return (rule, [])
        }

        let range = NSRange(rule.startIndex..<rule.endIndex, in: rule)
        let matches = regex.matches(in: rule, options: [], range: range)
        guard !matches.isEmpty else {
            return (rule, [])
        }

        var strippedRule = rule
        var putRules = [(key: String, valueRule: String)]()
        for match in matches.reversed() {
            guard
                let fullRange = Range(match.range(at: 0), in: strippedRule),
                let jsonRange = Range(match.range(at: 1), in: rule)
            else {
                continue
            }
            putRules.append(contentsOf: decodePutRules(String(rule[jsonRange])))
            strippedRule.removeSubrange(fullRange)
        }

        return (strippedRule, putRules.reversed())
    }

    private func decodePutRules(_ json: String) -> [(key: String, valueRule: String)] {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return []
        }

        return object.keys.sorted().compactMap { key in
            guard let value = object[key] else {
                return nil
            }
            return (key, String(describing: value))
        }
    }

    private func evaluateConcat(
        root: JSONValue,
        node: RuleConcatNode,
        context: RuleContext
    ) throws -> [String] {
        if node.atoms.count == 1, let atom = node.atoms.first {
            return try evaluateFiltered(root: root, node: atom, context: context)
        }

        let joined = try node.atoms.map { atom in
            try evaluateFiltered(root: root, node: atom, context: context).first ?? ""
        }.joined()
        return joined.isEmpty ? [] : [joined]
    }

    private func evaluateFiltered(
        root: JSONValue,
        node: RuleAtomNode,
        context: RuleContext
    ) throws -> [String] {
        var values = try evaluateAtom(root: root, expression: node.expression, context: context)

        for filter in node.filters {
            values = values.map { value in
                replace(pattern: filter.pattern, replacement: filter.replacement, in: value)
            }
        }
        return values
    }

    private func evaluateAtom(
        root: JSONValue,
        expression: RuleExpression,
        context: RuleContext
    ) throws -> [String] {
        let trimmed = expression.raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return []
        }
        let normalized = RuleExpression.normalizedRule(expression.raw, for: expression.kind)

        switch expression.kind {
        case .jsonPath:
            return try jsonPath.values(in: root, rule: normalized).compactMap(\.textValue)
        case .css:
            return try markupValues(in: root, rule: normalized, kind: .css)
        case .xpath:
            return try markupValues(in: root, rule: normalized, kind: .xpath)
        case .regex:
            return try regexValues(in: root, rule: normalized)
        case .defaultRule:
            return [RuleTemplate.render(normalized, context: context, root: root)]
        case .unknown:
            return []
        case .javascript:
            return try javaScriptSandbox.strings(
                script: normalized,
                input: root,
                context: context,
                ajaxHandler: ajaxHandler
            )
        }
    }

    private func markupValues(in root: JSONValue, rule: String, kind: RuleParserKind) throws -> [String] {
        guard let markup = root.stringValue else {
            return []
        }
        let extractor = MarkupTextExtractor()
        if kind == .css {
            return extractor.cssValues(markup: markup, selector: rule)
        }
        if kind == .xpath {
            return extractor.xpathValues(markup: markup, xpath: rule)
        }
        throw SourceRuleError.unsupportedRuleSyntax(rule)
    }

    private func regexValues(in root: JSONValue, rule: String) throws -> [String] {
        let pattern = rule
        guard !pattern.isEmpty else {
            return []
        }

        let input = root.textValue ?? root.stringValue ?? ""
        let regex = try NSRegularExpression(pattern: pattern)
        let range = NSRange(input.startIndex..<input.endIndex, in: input)
        return regex.matches(in: input, options: [], range: range).compactMap { match in
            let captureIndex = match.numberOfRanges > 1 ? 1 : 0
            guard let range = Range(match.range(at: captureIndex), in: input) else {
                return nil
            }
            return String(input[range])
        }
    }

    private func replace(pattern: String, replacement: String, in value: String) -> String {
        guard !pattern.isEmpty else {
            return value
        }
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let range = NSRange(value.startIndex..<value.endIndex, in: value)
            return regex.stringByReplacingMatches(
                in: value,
                options: [],
                range: range,
                withTemplate: replacement
            )
        }
        return value.replacingOccurrences(of: pattern, with: replacement)
    }

    private func sequentialJavaScriptValues(_ value: JSONValue, keepsContainers: Bool) -> [JSONValue] {
        let normalized = parsedJSONIfNeeded(value)
        if !keepsContainers, let array = normalized.arrayValue {
            return array.map(parsedJSONIfNeeded)
        }
        return [normalized]
    }

    private func parsedJSONIfNeeded(_ value: JSONValue) -> JSONValue {
        guard let string = value.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              let data = string.data(using: .utf8),
              let parsed = try? RoundTrip.decodeValue(data) else {
            return value
        }
        return parsed
    }

    private func finalStringValues(from value: JSONValue) -> [String] {
        switch value {
        case .array(let values):
            return values.flatMap(finalStringValues(from:))
        case .object:
            guard let data = try? RoundTrip.encodeValue(value),
                  let encoded = String(data: data, encoding: .utf8) else {
                return []
            }
            return [encoded]
        case .null:
            return []
        case .string, .number, .bool:
            return value.textValue.map { [$0] } ?? []
        }
    }
}

public struct SourceListRuleEvaluator: Sendable {
    private let jsonPath = JSONPathEvaluator()
    private let markupExtractor = MarkupTextExtractor()
    private let tokenizer = RuleTokenizer()
    private let javaScriptSandbox: JavaScriptRuleSandbox
    private let ajaxHandler: JavaScriptAjaxHandler?

    public init(
        javaScriptSandbox: JavaScriptRuleSandbox = JavaScriptRuleSandbox(),
        ajaxHandler: JavaScriptAjaxHandler? = nil
    ) {
        self.javaScriptSandbox = javaScriptSandbox
        self.ajaxHandler = ajaxHandler
    }

    public func values(
        in root: JSONValue,
        rule: String,
        context: RuleContext = RuleContext()
    ) throws -> [JSONValue] {
        let listRule = normalizedListRule(rule)
        guard !listRule.rule.isEmpty else {
            return []
        }

        if RuleScriptSegmenter.containsJavaScriptBlock(listRule.rule) {
            let values = try sequentialValues(in: root, rule: listRule.rule, context: context)
            return listRule.reverses ? Array(values.reversed()) : values
        }
        let ast = tokenizer.parse(listRule.rule, context: context)
        var firstError: Error?
        for (index, fallback) in ast.fallbacks.enumerated() {
            guard let atom = fallback.atoms.first else {
                continue
            }
            do {
                let rawValues = try values(in: root, expression: atom.expression, context: context)
                let isLastFallback = index == ast.fallbacks.count - 1
                if let values = listItemValues(from: rawValues, allowContainerOnlyMatch: isLastFallback) {
                    return listRule.reverses ? Array(values.reversed()) : values
                }
            } catch {
                if firstError == nil {
                    firstError = error
                }
            }
        }
        if let firstError {
            throw firstError
        }
        return []
    }

    private func normalizedListRule(_ rule: String) -> (rule: String, reverses: Bool) {
        var normalized = rule.trimmingCharacters(in: .whitespacesAndNewlines)
        var reverses = false

        if normalized.hasPrefix("-") {
            reverses = true
            normalized = String(normalized.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if normalized.hasPrefix("+") {
            normalized = String(normalized.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return (normalized, reverses)
    }

    private func sequentialValues(
        in root: JSONValue,
        rule: String,
        context: RuleContext
    ) throws -> [JSONValue] {
        let segments = RuleScriptSegmenter.segments(in: rule)
        guard !segments.isEmpty else {
            return []
        }

        var values = [root]
        for (index, segment) in segments.enumerated() {
            let hasRemainingRule = segments[(index + 1)...].contains { segment in
                if case .rule = segment {
                    return true
                }
                return false
            }
            switch segment {
            case .rule(let ruleText):
                let trimmedRule = ruleText.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmedRule.isEmpty else {
                    continue
                }
                values = try values.flatMap { value in
                    try self.values(in: parsedJSONIfNeeded(value), rule: trimmedRule, context: context)
                }
            case .javaScript(let script):
                values = try values.flatMap { value in
                    let output = try javaScriptSandbox.evaluate(
                        script: script,
                        input: value,
                        context: context,
                        ajaxHandler: ajaxHandler
                    )
                    return sequentialJavaScriptValues(output, keepsContainers: hasRemainingRule)
                }
            }
        }
        return listItemValues(from: values, allowContainerOnlyMatch: true) ?? values
    }

    private func listItemValues(from values: [JSONValue], allowContainerOnlyMatch: Bool) -> [JSONValue]? {
        guard !values.isEmpty else {
            return nil
        }

        if values.count == 1, let array = values[0].arrayValue {
            return array.isEmpty ? nil : array
        }

        let arrays = values.compactMap { $0.arrayValue }
        if arrays.count == values.count {
            guard allowContainerOnlyMatch else {
                return nil
            }
            let flattened = arrays.flatMap { $0 }
            return flattened.isEmpty ? nil : flattened
        }

        return values
    }

    private func values(
        in root: JSONValue,
        expression: RuleExpression,
        context: RuleContext
    ) throws -> [JSONValue] {
        let normalized = RuleExpression.normalizedRule(expression.raw, for: expression.kind)
        switch expression.kind {
        case .jsonPath:
            return try jsonPath.values(in: root, rule: normalized)
        case .css:
            guard let markup = root.stringValue else {
                return []
            }
            let listRule = normalized.contains("@") ? normalized : "\(normalized)@outerHtml"
            return markupExtractor.cssValues(markup: markup, selector: listRule).map(JSONValue.string)
        case .xpath:
            guard let markup = root.stringValue else {
                return []
            }
            let listRule = normalized.contains("/@") ? normalized : "\(normalized)/@outerHtml"
            return markupExtractor.xpathValues(markup: markup, xpath: listRule).map(JSONValue.string)
        case .javascript:
            return [
                try javaScriptSandbox.evaluate(
                    script: normalized,
                    input: root,
                    context: context,
                    ajaxHandler: ajaxHandler
                )
            ]
        case .defaultRule, .regex, .unknown:
            throw SourceRuleError.unsupportedRuleSyntax(expression.raw)
        }
    }

    private func sequentialJavaScriptValues(_ value: JSONValue, keepsContainers: Bool) -> [JSONValue] {
        let normalized = parsedJSONIfNeeded(value)
        if !keepsContainers, let array = normalized.arrayValue {
            return array.map(parsedJSONIfNeeded)
        }
        return [normalized]
    }

    private func parsedJSONIfNeeded(_ value: JSONValue) -> JSONValue {
        guard let string = value.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              let data = string.data(using: .utf8),
              let parsed = try? RoundTrip.decodeValue(data) else {
            return value
        }
        return parsed
    }
}

enum DirectRuleFieldReader {
    static func firstString(rule: String, acceptedFields: [String], root: JSONValue) -> String? {
        strings(rule: rule, acceptedFields: acceptedFields, root: root)?.first
    }

    static func strings(rule: String, acceptedFields: [String], root: JSONValue) -> [String]? {
        let key = rule.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isSimpleFieldKey(key) else {
            return nil
        }
        guard let object = root.objectValue else {
            return nil
        }
        guard acceptedFields.contains(key) || object[key] != nil else {
            return nil
        }
        guard let value = object[key] else {
            return []
        }
        return stringValues(from: value)
    }

    private static func isSimpleFieldKey(_ value: String) -> Bool {
        value.range(of: #"^[A-Za-z_][A-Za-z0-9_:-]*$"#, options: .regularExpression) != nil
    }

    private static func stringValues(from value: JSONValue) -> [String] {
        switch value {
        case .array(let values):
            return values.flatMap(stringValues(from:))
        case .object:
            guard let data = try? RoundTrip.encodeValue(value),
                  let encoded = String(data: data, encoding: .utf8) else {
                return []
            }
            return [encoded]
        case .null:
            return []
        case .string, .number, .bool:
            guard let text = value.textValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else {
                return []
            }
            return [text]
        }
    }
}

private struct MarkupTextExtractor: Sendable {
    private enum ElementOutputMode: Equatable, Sendable {
        case text
        case innerHTML
        case outerHTML
    }

    func cssValues(markup: String, selector: String) -> [String] {
        let parsed = selectorAndAttribute(selector)
        let selector = normalizedLegacySelector(parsed.selector)
        guard !selector.isEmpty else {
            return []
        }
        let selectorChain = cssSelectorChain(selector)
        if selectorChain.count > 1 {
            return cssValuesForChain(markup: markup, selectors: selectorChain, attribute: parsed.attribute)
        }

        let cssSelector = CSSSelector.parse(selector)
        if let attribute = parsed.attribute {
            if let mode = elementOutputMode(attribute) {
                return elementValues(for: cssSelector, in: markup, mode: mode)
            }
            return attributeValues(for: cssSelector, attribute: attribute, in: markup)
        }
        return elementValues(for: cssSelector, in: markup, mode: .text)
    }

    func xpathValues(markup: String, xpath: String) -> [String] {
        let expression = xpath
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "./", with: "//")
        if let normalizeSpaceArgument = xpathNormalizeSpaceArgument(expression) {
            guard !normalizeSpaceArgument.isEmpty else {
                return []
            }
            return xpathValues(markup: markup, xpath: normalizeSpaceArgument)
                .map(xpathNormalizeSpace)
                .filter { !$0.isEmpty }
        }
        guard expression.hasPrefix("//") else {
            return []
        }
        let parsed = xpathAndAttribute(String(expression.dropFirst(2)))
        let body = parsed.xpath
        let tag = body
            .split(separator: "[", maxSplits: 1)
            .first?
            .split(separator: "/", maxSplits: 1)
            .first
            .map(String.init) ?? ""
        guard !tag.isEmpty else {
            return []
        }

        if let predicate = xpathAttributePredicate(body) {
            return xpathValuesForPredicate(
                markup: markup,
                tag: tag,
                predicate: predicate,
                outputAttribute: parsed.attribute
            )
        }

        if (body.contains("@class=") || body.contains("contains(@class")), let className = quotedPredicateValue(body) {
            if let attribute = parsed.attribute {
                if let mode = elementOutputMode(attribute) {
                    return elementValues(
                        matching: #"<\#(escaped(tag))\b[^>]*\bclass\s*=\s*["'][^"']*\#(escaped(className))[^"']*["'][^>]*>(.*?)</\#(escaped(tag))>"#,
                        in: markup,
                        mode: mode
                    )
                }
                return attributeValues(
                    matching: #"<\#(escaped(tag))\b[^>]*\bclass\s*=\s*["'][^"']*\#(escaped(className))[^"']*["'][^>]*>"#,
                    attribute: attribute,
                    in: markup
                )
            }
            return elementValues(
                matching: #"<\#(escaped(tag))\b[^>]*\bclass\s*=\s*["'][^"']*\#(escaped(className))[^"']*["'][^>]*>(.*?)</\#(escaped(tag))>"#,
                in: markup,
                mode: .text
            )
        }
        if body.contains("@id="), let id = quotedPredicateValue(body) {
            if let attribute = parsed.attribute {
                if let mode = elementOutputMode(attribute) {
                    return elementValues(
                        matching: #"<\#(escaped(tag))\b[^>]*\bid\s*=\s*["']\#(escaped(id))["'][^>]*>(.*?)</\#(escaped(tag))>"#,
                        in: markup,
                        mode: mode
                    )
                }
                return attributeValues(
                    matching: #"<\#(escaped(tag))\b[^>]*\bid\s*=\s*["']\#(escaped(id))["'][^>]*>"#,
                    attribute: attribute,
                    in: markup
                )
            }
            return elementValues(
                matching: #"<\#(escaped(tag))\b[^>]*\bid\s*=\s*["']\#(escaped(id))["'][^>]*>(.*?)</\#(escaped(tag))>"#,
                in: markup,
                mode: .text
            )
        }
        if let attribute = parsed.attribute {
            if let mode = elementOutputMode(attribute) {
                return elementValues(
                    matching: #"<\#(escaped(tag))\b[^>]*>(.*?)</\#(escaped(tag))>"#,
                    in: markup,
                    mode: mode
                )
            }
            return attributeValues(matching: #"<\#(escaped(tag))\b[^>]*>"#, attribute: attribute, in: markup)
        }
        return elementValues(matching: #"<\#(escaped(tag))\b[^>]*>(.*?)</\#(escaped(tag))>"#, in: markup, mode: .text)
    }

    private func cssValuesForChain(markup: String, selectors: [String], attribute: String?) -> [String] {
        var scopes = [markup]
        for selector in selectors.dropLast() {
            let cssSelector = CSSSelector.parse(selector)
            scopes = scopes.flatMap {
                elementValues(for: cssSelector, in: $0, mode: .innerHTML)
            }
            if scopes.isEmpty {
                return []
            }
        }

        guard let lastSelector = selectors.last else {
            return []
        }
        let terminalSelector = attribute.map { "\(lastSelector)@\($0)" } ?? lastSelector
        return scopes.flatMap { cssValues(markup: $0, selector: terminalSelector) }
    }

    private func cssSelectorChain(_ selector: String) -> [String] {
        var parts = [String]()
        var buffer = ""
        var quote: Character?
        var bracketDepth = 0

        func flush() {
            let value = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty {
                parts.append(value)
            }
            buffer = ""
        }

        for character in selector {
            if let activeQuote = quote {
                buffer.append(character)
                if character == activeQuote {
                    quote = nil
                }
                continue
            }

            if character == "'" || character == "\"" {
                quote = character
                buffer.append(character)
                continue
            }

            if character == "[" {
                bracketDepth += 1
                buffer.append(character)
                continue
            }
            if character == "]" {
                bracketDepth = max(bracketDepth - 1, 0)
                buffer.append(character)
                continue
            }

            if bracketDepth == 0, character == ">" || (bracketDepth == 0 && character.isWhitespace) {
                flush()
                continue
            }

            buffer.append(character)
        }
        flush()
        return parts
    }

    private func selectorAndAttribute(_ selector: String) -> (selector: String, attribute: String?) {
        let parts = selector.split(separator: "@", maxSplits: 1).map(String.init)
        guard parts.count == 2, !parts[1].isEmpty else {
            return (selector, nil)
        }
        return (parts[0], parts[1])
    }

    private func normalizedLegacySelector(_ selector: String) -> String {
        let trimmed = selector.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowercased = trimmed.lowercased()
        if lowercased.hasPrefix("class.") {
            return normalizedLegacyClassSelector(String(trimmed.dropFirst("class.".count)))
        }
        if lowercased.hasPrefix("id.") {
            return normalizedLegacyNamedSelector(prefix: "#", body: String(trimmed.dropFirst("id.".count)))
        }
        if lowercased.hasPrefix("tag.") {
            return normalizedLegacyNamedSelector(prefix: "", body: String(trimmed.dropFirst("tag.".count)))
        }
        return trimmed
    }

    private func normalizedLegacyClassSelector(_ body: String) -> String {
        let parsed = legacySelectorBodyAndPosition(body)
        let classSelector = parsed.body
            .split { $0.isWhitespace || $0 == "." }
            .map(String.init)
            .filter { !$0.isEmpty }
            .map { ".\($0)" }
            .joined()
        return classSelector + parsed.position
    }

    private func normalizedLegacyNamedSelector(prefix: String, body: String) -> String {
        let parsed = legacySelectorBodyAndPosition(body)
        let name = parsed.body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            return ""
        }
        return "\(prefix)\(name)" + parsed.position
    }

    private func legacySelectorBodyAndPosition(_ body: String) -> (body: String, position: String) {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard
            let range = trimmed.range(of: #"[.!]-?[0-9]+$"#, options: .regularExpression),
            range.lowerBound > trimmed.startIndex
        else {
            return (trimmed, "")
        }

        let separator = trimmed[range.lowerBound]
        let numberStart = trimmed.index(after: range.lowerBound)
        guard let index = Int(trimmed[numberStart..<range.upperBound]) else {
            return (trimmed, "")
        }
        let base = String(trimmed[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        return separator == "." ? (base, ":eq(\(index))") : (base, "")
    }

    private func textPattern(for selector: CSSSelector) -> String {
        let lookaheads = selectorLookaheads(selector)
        if let tag = selector.tag {
            return #"<\#(escaped(tag))\b\#(lookaheads)[^>]*>(.*?)</\#(escaped(tag))>"#
        }
        return #"<([A-Za-z][A-Za-z0-9]*)\b\#(lookaheads)[^>]*>(.*?)</\1>"#
    }

    private func openingTagPattern(for selector: CSSSelector) -> String {
        let lookaheads = selectorLookaheads(selector)
        if let tag = selector.tag {
            return #"<\#(escaped(tag))\b\#(lookaheads)[^>]*>"#
        }
        return #"<([A-Za-z][A-Za-z0-9]*)\b\#(lookaheads)[^>]*>"#
    }

    private func selectorLookaheads(_ selector: CSSSelector) -> String {
        var lookaheads = [String]()
        for className in selector.classNames {
            lookaheads.append(classTokenLookahead(className))
        }
        if let id = selector.id {
            lookaheads.append(#"(?=[^>]*\bid\s*=\s*["']\#(escaped(id))["'])"#)
        }
        if let attributeName = selector.attributeName {
            if let attributeValue = selector.attributeValue {
                lookaheads.append(attributeLookahead(
                    name: attributeName,
                    value: attributeValue,
                    operation: selector.attributeOperator
                ))
            } else {
                lookaheads.append(#"(?=[^>]*\b\#(escaped(attributeName))(?:\s*=|\s|/?>))"#)
            }
        }
        return lookaheads.joined()
    }

    private func attributeLookahead(
        name: String,
        value: String,
        operation: CSSSelector.AttributeOperator
    ) -> String {
        let escapedName = escaped(name)
        let escapedValue = escaped(value)
        switch operation {
        case .exact:
            return #"(?=[^>]*\b\#(escapedName)\s*=\s*["']\#(escapedValue)["'])"#
        case .contains:
            return #"(?=[^>]*\b\#(escapedName)\s*=\s*["'][^"']*\#(escapedValue)[^"']*["'])"#
        case .prefix:
            return #"(?=[^>]*\b\#(escapedName)\s*=\s*["']\#(escapedValue)[^"']*["'])"#
        case .suffix:
            return #"(?=[^>]*\b\#(escapedName)\s*=\s*["'][^"']*\#(escapedValue)["'])"#
        case .word:
            return #"(?=[^>]*\b\#(escapedName)\s*=\s*["'](?:[^"']*\s)?\#(escapedValue)(?:\s|["']))"#
        case .hyphenPrefix:
            return #"(?=[^>]*\b\#(escapedName)\s*=\s*["']\#(escapedValue)(?:-|["']))"#
        }
    }

    private func classTokenLookahead(_ className: String) -> String {
        #"(?=[^>]*\bclass\s*=\s*["'](?:[^"']*\s)?\#(escaped(className))(?:\s|["']))"#
    }

    private func elementValues(for selector: CSSSelector, in markup: String, mode: ElementOutputMode) -> [String] {
        filteredElementMatches(for: selector, in: markup).map { renderedValue(from: $0, mode: mode) }
    }

    private func attributeValues(for selector: CSSSelector, attribute: String, in markup: String) -> [String] {
        filteredElementMatches(for: selector, in: markup).compactMap {
            attributeValue(named: attribute, in: $0.openingTag)
        }
    }

    private func filteredElementMatches(for selector: CSSSelector, in markup: String) -> [MarkupElementMatch] {
        let matches = elementMatches(matching: textPattern(for: selector), in: markup).filter { match in
            if let textContains = selector.textContains, !match.text.contains(textContains) {
                return false
            }
            return !selector.notFilters.contains { $0.matches(match) }
        }
        return applyPositionFilter(selector.positionFilter, to: matches)
    }

    private func applyPositionFilter<T>(_ filter: CSSPositionFilter?, to values: [T]) -> [T] {
        guard let filter else {
            return values
        }
        switch filter {
        case .first:
            return values.first.map { [$0] } ?? []
        case .last:
            return values.last.map { [$0] } ?? []
        case .eq(let index):
            let resolved = index >= 0 ? index : values.count + index
            guard values.indices.contains(resolved) else {
                return []
            }
            return [values[resolved]]
        }
    }

    private func xpathAndAttribute(_ xpath: String) -> (xpath: String, attribute: String?) {
        guard let range = xpath.range(of: "/@", options: .backwards) else {
            return (xpath, nil)
        }
        let attribute = String(xpath[range.upperBound...])
        guard !attribute.isEmpty else {
            return (xpath, nil)
        }
        return (String(xpath[..<range.lowerBound]), attribute)
    }

    private func quotedPredicateValue(_ body: String) -> String? {
        guard
            let start = body.firstIndex(of: "'") ?? body.firstIndex(of: "\""),
            let end = body[body.index(after: start)...].firstIndex(of: body[start])
        else {
            return nil
        }
        return String(body[body.index(after: start)..<end])
    }

    private enum XPathAttributePredicate: Equatable, Sendable {
        case equals(name: String, value: String)
        case contains(name: String, value: String)
        case startsWith(name: String, value: String)
        case textContains(String)
        case textContainsNormalized(String)
        case textEqualsNormalized(String)
    }

    private func xpathAttributePredicate(_ body: String) -> XPathAttributePredicate? {
        if let match = regexGroups(
            pattern: #"contains\(\s*normalize-space\(\s*(?:text\(\)|\.)?\s*\)\s*,\s*(['"])(.*?)\1\s*\)"#,
            in: body
        ), match.count >= 3 {
            return .textContainsNormalized(match[2])
        }

        if let match = regexGroups(
            pattern: #"normalize-space\(\s*(?:text\(\)|\.)?\s*\)\s*=\s*(['"])(.*?)\1"#,
            in: body
        ), match.count >= 3 {
            return .textEqualsNormalized(match[2])
        }

        if let match = regexGroups(
            pattern: #"contains\(\s*(?:text\(\)|\.)\s*,\s*(['"])(.*?)\1\s*\)"#,
            in: body
        ), match.count >= 3 {
            return .textContains(match[2])
        }

        if let match = regexGroups(
            pattern: #"starts-with\(\s*@([A-Za-z_:][-A-Za-z0-9_:]*)\s*,\s*(['"])(.*?)\2\s*\)"#,
            in: body
        ), match.count >= 4 {
            return .startsWith(name: match[1], value: match[3])
        }

        if let match = regexGroups(
            pattern: #"contains\(\s*@([A-Za-z_:][-A-Za-z0-9_:]*)\s*,\s*(['"])(.*?)\2\s*\)"#,
            in: body
        ), match.count >= 4 {
            return .contains(name: match[1], value: match[3])
        }

        if let match = regexGroups(
            pattern: #"@([A-Za-z_:][-A-Za-z0-9_:]*)\s*=\s*(['"])(.*?)\2"#,
            in: body
        ), match.count >= 4 {
            return .equals(name: match[1], value: match[3])
        }

        return nil
    }

    private func xpathValuesForPredicate(
        markup: String,
        tag: String,
        predicate: XPathAttributePredicate,
        outputAttribute: String?
    ) -> [String] {
        switch predicate {
        case .textContains, .textContainsNormalized, .textEqualsNormalized:
            return xpathValuesForTextPredicate(
                markup: markup,
                tag: tag,
                predicate: predicate,
                outputAttribute: outputAttribute
            )
        case .equals, .contains, .startsWith:
            break
        }

        let lookahead = xpathPredicateLookahead(predicate)
        let escapedTag = escaped(tag)
        if let attribute = outputAttribute {
            if let mode = elementOutputMode(attribute) {
                return elementValues(
                    matching: #"<\#(escapedTag)\b\#(lookahead)[^>]*>(.*?)</\#(escapedTag)>"#,
                    in: markup,
                    mode: mode
                )
            }
            return attributeValues(
                matching: #"<\#(escapedTag)\b\#(lookahead)[^>]*>"#,
                attribute: attribute,
                in: markup
            )
        }
        return elementValues(
            matching: #"<\#(escapedTag)\b\#(lookahead)[^>]*>(.*?)</\#(escapedTag)>"#,
            in: markup,
            mode: .text
        )
    }

    private func xpathValuesForTextPredicate(
        markup: String,
        tag: String,
        predicate: XPathAttributePredicate,
        outputAttribute: String?
    ) -> [String] {
        let escapedTag = escaped(tag)
        let matches = elementMatches(
            matching: #"<\#(escapedTag)\b[^>]*>(.*?)</\#(escapedTag)>"#,
            in: markup
        ).filter { match in
            switch predicate {
            case .textContains(let value):
                return match.text.contains(value)
            case .textContainsNormalized(let value):
                return xpathNormalizeSpace(match.text).contains(value)
            case .textEqualsNormalized(let value):
                return xpathNormalizeSpace(match.text) == value
            case .equals, .contains, .startsWith:
                return false
            }
        }

        if let attribute = outputAttribute {
            if let mode = elementOutputMode(attribute) {
                return matches.map { renderedValue(from: $0, mode: mode) }
            }
            return matches.compactMap { attributeValue(named: attribute, in: $0.openingTag) }
        }
        return matches.map { renderedValue(from: $0, mode: .text) }
    }

    private func xpathPredicateLookahead(_ predicate: XPathAttributePredicate) -> String {
        switch predicate {
        case .equals(let name, let value):
            return #"(?=[^>]*\b\#(escaped(name))\s*=\s*["']\#(escaped(value))["'])"#
        case .contains(let name, let value):
            return #"(?=[^>]*\b\#(escaped(name))\s*=\s*["'][^"']*\#(escaped(value))[^"']*["'])"#
        case .startsWith(let name, let value):
            return #"(?=[^>]*\b\#(escaped(name))\s*=\s*["']\#(escaped(value))[^"']*["'])"#
        case .textContains, .textContainsNormalized, .textEqualsNormalized:
            return ""
        }
    }

    private func xpathNormalizeSpaceArgument(_ expression: String) -> String? {
        guard let match = regexGroups(
            pattern: #"(?i)^normalize-space\(\s*(.*?)\s*\)$"#,
            in: expression
        ), match.count >= 2 else {
            return nil
        }
        return match[1].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func xpathNormalizeSpace(_ value: String) -> String {
        value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private func regexGroups(pattern: String, in value: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return nil
        }
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        guard let match = regex.firstMatch(in: value, options: [], range: range) else {
            return nil
        }
        return (0..<match.numberOfRanges).map { index in
            guard let range = Range(match.range(at: index), in: value) else {
                return ""
            }
            return String(value[range])
        }
    }

    private func elementOutputMode(_ attribute: String) -> ElementOutputMode? {
        switch attribute.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "text":
            return .text
        case "html", "innerhtml", "inner-html":
            return .innerHTML
        case "outerhtml", "outer-html":
            return .outerHTML
        default:
            return nil
        }
    }

    private func elementValues(matching pattern: String, in markup: String, mode: ElementOutputMode) -> [String] {
        elementMatches(matching: pattern, in: markup).map { renderedValue(from: $0, mode: mode) }
    }

    private func renderedValue(from match: MarkupElementMatch, mode: ElementOutputMode) -> String {
        switch mode {
        case .outerHTML:
            return match.outerHTML.trimmingCharacters(in: .whitespacesAndNewlines)
        case .innerHTML:
            return match.innerHTML
        case .text:
            return match.text
        }
    }

    private func elementMatches(matching pattern: String, in markup: String) -> [MarkupElementMatch] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else {
            return []
        }
        let range = NSRange(markup.startIndex..<markup.endIndex, in: markup)
        return regex.matches(in: markup, options: [], range: range).compactMap { match in
            guard let outerRange = Range(match.range(at: 0), in: markup) else {
                return nil
            }
            let outerHTML = String(markup[outerRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            let textRangeIndex = match.numberOfRanges > 2 ? 2 : 1
            guard let range = Range(match.range(at: textRangeIndex), in: markup) else {
                return nil
            }
            let innerHTML = String(markup[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let openingTag = openingTag(in: outerHTML) else {
                return nil
            }
            return MarkupElementMatch(
                openingTag: openingTag,
                innerHTML: innerHTML,
                outerHTML: outerHTML,
                text: decodeHTMLEntities(plainText(fromHTML: innerHTML)).trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
    }

    private func attributeValues(matching pattern: String, attribute: String, in markup: String) -> [String] {
        openingTags(matching: pattern, in: markup).compactMap {
            attributeValue(named: attribute, in: $0)
        }
    }

    private func openingTags(matching pattern: String, in markup: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else {
            return []
        }
        let range = NSRange(markup.startIndex..<markup.endIndex, in: markup)
        return regex.matches(in: markup, options: [], range: range).compactMap { match in
            guard let range = Range(match.range(at: 0), in: markup) else {
                return nil
            }
            return String(markup[range])
        }
    }

    private func openingTag(in html: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"^<[^>]+>"#, options: []) else {
            return nil
        }
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        guard
            let match = regex.firstMatch(in: html, options: [], range: range),
            let tagRange = Range(match.range(at: 0), in: html)
        else {
            return nil
        }
        return String(html[tagRange])
    }

    private func attributeValue(named name: String, in tag: String) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: #"\b\#(escaped(name))\s*=\s*["']([^"']*)["']"#,
            options: []
        ) else {
            return nil
        }
        let range = NSRange(tag.startIndex..<tag.endIndex, in: tag)
        guard
            let match = regex.firstMatch(in: tag, options: [], range: range),
            let valueRange = Range(match.range(at: 1), in: tag)
        else {
            return nil
        }
        return decodeHTMLEntities(String(tag[valueRange]))
    }

    private func stripTags(_ value: String) -> String {
        value.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
    }

    private func plainText(fromHTML value: String) -> String {
        let withBreaks = value
            .replacingOccurrences(
                of: #"<\s*br\b[^>]*>"#,
                with: "\n",
                options: [.regularExpression, .caseInsensitive]
            )
            .replacingOccurrences(
                of: #"</\s*(p|div|section|article|li|tr|h[1-6])\s*>"#,
                with: "\n",
                options: [.regularExpression, .caseInsensitive]
            )
        return normalizePlainText(stripTags(withBreaks))
    }

    private func normalizePlainText(_ value: String) -> String {
        let normalizedNewlines = value
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalizedNewlines
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line in
                String(line)
                    .replacingOccurrences(of: #"[ \t\f]+"#, with: " ", options: .regularExpression)
                    .trimmingCharacters(in: .whitespaces)
            }

        var compacted = [String]()
        var previousWasEmpty = false
        for line in lines {
            if line.isEmpty {
                if !previousWasEmpty {
                    compacted.append(line)
                }
                previousWasEmpty = true
            } else {
                compacted.append(line)
                previousWasEmpty = false
            }
        }

        return compacted.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func decodeHTMLEntities(_ value: String) -> String {
        guard value.contains("&"),
              let regex = try? NSRegularExpression(
                pattern: #"&(#x[0-9A-Fa-f]+|#[0-9]+|[A-Za-z][A-Za-z0-9]+);"#,
                options: []
              )
        else {
            return value
        }

        var decoded = value
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        for match in regex.matches(in: value, options: [], range: range).reversed() {
            guard
                let fullRange = Range(match.range(at: 0), in: decoded),
                let entityRange = Range(match.range(at: 1), in: value)
            else {
                continue
            }
            let rawEntity = String(value[entityRange])
            guard let replacement = htmlEntityReplacement(rawEntity) else {
                continue
            }
            decoded.replaceSubrange(fullRange, with: replacement)
        }
        return decoded
    }

    private func htmlEntityReplacement(_ rawEntity: String) -> String? {
        let lowercased = rawEntity.lowercased()
        if lowercased.hasPrefix("#x"),
           let value = UInt32(lowercased.dropFirst(2), radix: 16) {
            return scalarReplacement(value)
        }
        if lowercased.hasPrefix("#"),
           let value = UInt32(lowercased.dropFirst(), radix: 10) {
            return scalarReplacement(value)
        }

        switch lowercased {
        case "amp":
            return "&"
        case "lt":
            return "<"
        case "gt":
            return ">"
        case "quot":
            return "\""
        case "apos":
            return "'"
        case "nbsp":
            return " "
        default:
            return nil
        }
    }

    private func scalarReplacement(_ value: UInt32) -> String? {
        if value == 160 {
            return " "
        }
        guard let scalar = UnicodeScalar(value) else {
            return nil
        }
        return String(scalar)
    }

    private func escaped(_ value: String) -> String {
        NSRegularExpression.escapedPattern(for: value)
    }
}

private struct MarkupElementMatch: Equatable, Sendable {
    var openingTag: String
    var innerHTML: String
    var outerHTML: String
    var text: String
}

private struct CSSSelector: Sendable {
    enum AttributeOperator: Sendable {
        case exact
        case contains
        case prefix
        case suffix
        case word
        case hyphenPrefix
    }

    var tag: String?
    var classNames: [String] = []
    var id: String?
    var attributeName: String?
    var attributeValue: String?
    var attributeOperator: AttributeOperator = .exact
    var positionFilter: CSSPositionFilter?
    var textContains: String?
    var notFilters: [CSSNotFilter] = []

    static func parse(_ raw: String) -> CSSSelector {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var selector = CSSSelector()

        while let notFilter = parseNotFilter(in: value) {
            selector.notFilters.append(notFilter.filter)
            value.removeSubrange(notFilter.range)
        }

        if let textContains = parseTextContainsFilter(in: value) {
            selector.textContains = textContains.value
            value.removeSubrange(textContains.range)
        }

        if let position = parsePositionFilter(in: value) {
            selector.positionFilter = position.filter
            value.removeSubrange(position.range)
        }

        if let attribute = parseAttributePredicate(in: value) {
            selector.attributeName = attribute.name
            selector.attributeValue = attribute.value
            selector.attributeOperator = attribute.operation
            value.removeSubrange(attribute.range)
        }

        if let idRange = value.range(of: #"#[A-Za-z0-9_-]+"#, options: .regularExpression) {
            selector.id = String(value[value.index(after: idRange.lowerBound)..<idRange.upperBound])
            value.removeSubrange(idRange)
        }

        while let classRange = value.range(of: #"\.[A-Za-z0-9_-]+"#, options: .regularExpression) {
            selector.classNames.append(String(value[value.index(after: classRange.lowerBound)..<classRange.upperBound]))
            value.removeSubrange(classRange)
        }

        let tag = value.trimmingCharacters(in: .whitespacesAndNewlines)
        selector.tag = tag.isEmpty ? nil : tag
        return selector
    }

    private static func parseNotFilter(in value: String) -> (range: Range<String.Index>, filter: CSSNotFilter)? {
        guard let range = value.range(
            of: #":not\(\s*[^)]*?\s*\)"#,
            options: [.regularExpression, .caseInsensitive]
        ) else {
            return nil
        }
        var content = String(value[range])
        content.removeFirst(":not(".count)
        content.removeLast()
        guard let filter = CSSNotFilter.parse(content) else {
            return nil
        }
        return (range, filter)
    }

    private static func parseTextContainsFilter(in value: String) -> (range: Range<String.Index>, value: String)? {
        guard let range = value.range(
            of: #":contains\(\s*(?:'[^']*'|"[^"]*"|[^)]*)\s*\)"#,
            options: [.regularExpression, .caseInsensitive]
        ) else {
            return nil
        }
        var content = String(value[range])
        content.removeFirst(":contains(".count)
        content.removeLast()
        content = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if content.count >= 2,
           let first = content.first,
           (first == "'" || first == "\""),
           content.last == first {
            content = String(content.dropFirst().dropLast())
        }
        return (range, content)
    }

    private static func parsePositionFilter(in value: String) -> (range: Range<String.Index>, filter: CSSPositionFilter)? {
        if let range = value.range(of: #":first\b"#, options: [.regularExpression, .caseInsensitive]) {
            return (range, .first)
        }
        if let range = value.range(of: #":last\b"#, options: [.regularExpression, .caseInsensitive]) {
            return (range, .last)
        }
        guard let range = value.range(of: #":eq\(\s*-?[0-9]+\s*\)"#, options: [.regularExpression, .caseInsensitive]) else {
            return nil
        }
        let content = value[range]
            .dropFirst(4)
            .dropLast()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let index = Int(content) else {
            return nil
        }
        return (range, .eq(index))
    }

    private static func parseAttributePredicate(
        in value: String
    ) -> (
        range: Range<String.Index>,
        name: String,
        value: String?,
        operation: AttributeOperator
    )? {
        guard
            let range = value.range(
                of: #"\[[A-Za-z_:][-A-Za-z0-9_:]*(?:\s*[\*\^\$~|]?=\s*['"][^'"]*['"])?\]"#,
                options: .regularExpression
            )
        else {
            return nil
        }

        let content = value[value.index(after: range.lowerBound)..<value.index(before: range.upperBound)]
        guard let operatorRange = content.range(
            of: #"[\*\^\$~|]?="#,
            options: .regularExpression
        ) else {
            return (range, content.trimmingCharacters(in: .whitespacesAndNewlines), nil, .exact)
        }

        let name = content[..<operatorRange.lowerBound]
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let rawOperator = String(content[operatorRange])
        let predicateValue = content[operatorRange.upperBound...]
            .trimmingCharacters(in: CharacterSet(charactersIn: " \t\n\r'\""))
        return (range, name, predicateValue, attributeOperator(rawOperator))
    }

    private static func attributeOperator(_ raw: String) -> AttributeOperator {
        switch raw {
        case "*=":
            return .contains
        case "^=":
            return .prefix
        case "$=":
            return .suffix
        case "~=":
            return .word
        case "|=":
            return .hyphenPrefix
        default:
            return .exact
        }
    }
}

private enum CSSPositionFilter: Equatable, Sendable {
    case first
    case last
    case eq(Int)
}

private struct CSSNotFilter: Equatable, Sendable {
    var tag: String?
    var classNames: [String] = []
    var id: String?
    var attributeName: String?
    var attributeValue: String?

    static func parse(_ raw: String) -> CSSNotFilter? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else {
            return nil
        }

        var filter = CSSNotFilter()
        if let attribute = parseAttributePredicate(in: value) {
            filter.attributeName = attribute.name
            filter.attributeValue = attribute.value
            value.removeSubrange(attribute.range)
        }

        if let idRange = value.range(of: #"#[A-Za-z0-9_-]+"#, options: .regularExpression) {
            filter.id = String(value[value.index(after: idRange.lowerBound)..<idRange.upperBound])
            value.removeSubrange(idRange)
        }

        while let classRange = value.range(of: #"\.[A-Za-z0-9_-]+"#, options: .regularExpression) {
            filter.classNames.append(String(value[value.index(after: classRange.lowerBound)..<classRange.upperBound]))
            value.removeSubrange(classRange)
        }

        let tag = value.trimmingCharacters(in: .whitespacesAndNewlines)
        filter.tag = tag.isEmpty ? nil : tag
        return filter.hasPredicate ? filter : nil
    }

    func matches(_ match: MarkupElementMatch) -> Bool {
        if let tag, !openingTag(match.openingTag, hasName: tag) {
            return false
        }
        if let id, attributeValue(named: "id", in: match.openingTag) != id {
            return false
        }
        for className in classNames {
            guard classList(in: match.openingTag).contains(className) else {
                return false
            }
        }
        if let attributeName {
            guard let actualValue = attributeValue(named: attributeName, in: match.openingTag) else {
                return false
            }
            if let attributeValue, actualValue != attributeValue {
                return false
            }
        }
        return hasPredicate
    }

    private var hasPredicate: Bool {
        tag != nil || id != nil || !classNames.isEmpty || attributeName != nil
    }

    private static func parseAttributePredicate(
        in value: String
    ) -> (range: Range<String.Index>, name: String, value: String?)? {
        guard
            let range = value.range(
                of: #"\[[A-Za-z_:][-A-Za-z0-9_:]*(?:\s*=\s*['"][^'"]*['"])?\]"#,
                options: .regularExpression
            )
        else {
            return nil
        }

        let content = value[value.index(after: range.lowerBound)..<value.index(before: range.upperBound)]
        let parts = content.split(separator: "=", maxSplits: 1).map(String.init)
        let name = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
        let predicateValue = parts.count == 2
            ? parts[1].trimmingCharacters(in: CharacterSet(charactersIn: " \t\n\r'\""))
            : nil
        return (range, name, predicateValue)
    }

    private func openingTag(_ openingTag: String, hasName tag: String) -> Bool {
        guard
            let regex = try? NSRegularExpression(pattern: #"^<\s*([A-Za-z][A-Za-z0-9]*)\b"#),
            let match = regex.firstMatch(
                in: openingTag,
                options: [],
                range: NSRange(openingTag.startIndex..<openingTag.endIndex, in: openingTag)
            ),
            let range = Range(match.range(at: 1), in: openingTag)
        else {
            return false
        }
        return String(openingTag[range]).caseInsensitiveCompare(tag) == .orderedSame
    }

    private func classList(in openingTag: String) -> Set<String> {
        guard let value = attributeValue(named: "class", in: openingTag) else {
            return []
        }
        return Set(value.split(whereSeparator: \.isWhitespace).map(String.init))
    }

    private func attributeValue(named name: String, in openingTag: String) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: #"\b\#(NSRegularExpression.escapedPattern(for: name))\s*=\s*["']([^"']*)["']"#,
            options: []
        ) else {
            return nil
        }
        let range = NSRange(openingTag.startIndex..<openingTag.endIndex, in: openingTag)
        guard
            let match = regex.firstMatch(in: openingTag, options: [], range: range),
            let valueRange = Range(match.range(at: 1), in: openingTag)
        else {
            return nil
        }
        return String(openingTag[valueRange])
    }
}

public struct SourceSearchResult: Codable, Equatable, Sendable {
    public var name: String
    public var author: String?
    public var kind: String?
    public var coverURL: String?
    public var intro: String?
    public var wordCount: String?
    public var latestChapterTitle: String?
    public var bookURL: String?
    public var tocURL: String?
    public var variable: JSONValue?
    public var infoHTML: String?
    public var tocHTML: String?

    private enum CodingKeys: String, CodingKey {
        case name
        case author
        case kind
        case coverURL
        case intro
        case wordCount
        case latestChapterTitle
        case bookURL
        case tocURL
        case variable
        case infoHTML = "infoHtml"
        case tocHTML = "tocHtml"
    }

    public init(
        name: String,
        author: String? = nil,
        kind: String? = nil,
        coverURL: String? = nil,
        intro: String? = nil,
        wordCount: String? = nil,
        latestChapterTitle: String? = nil,
        bookURL: String? = nil,
        tocURL: String? = nil,
        variable: JSONValue? = nil,
        infoHTML: String? = nil,
        tocHTML: String? = nil
    ) {
        self.name = name
        self.author = author
        self.kind = kind
        self.coverURL = coverURL
        self.intro = intro
        self.wordCount = wordCount
        self.latestChapterTitle = latestChapterTitle
        self.bookURL = bookURL
        self.tocURL = tocURL
        self.variable = variable
        self.infoHTML = infoHTML
        self.tocHTML = tocHTML
    }
}

public struct SourceSearchNormalizer: Sendable {
    private let listEvaluator: SourceListRuleEvaluator
    private let evaluator: RuleEvaluator
    private let ajaxHandler: JavaScriptAjaxHandler?

    public init(ajaxHandler: JavaScriptAjaxHandler? = nil) {
        self.listEvaluator = SourceListRuleEvaluator(ajaxHandler: ajaxHandler)
        self.evaluator = RuleEvaluator(ajaxHandler: ajaxHandler)
        self.ajaxHandler = ajaxHandler
    }

    public func results(
        source: BookSourceEnvelope,
        response: JSONValue,
        context: RuleContext = RuleContext()
    ) throws -> [SourceSearchResult] {
        guard let ruleSearch = source.raw["ruleSearch"]?.objectValue else {
            throw SourceRuleError.missingRule("ruleSearch")
        }
        guard let listRule = ruleSearch["bookList"]?.stringValue else {
            throw SourceRuleError.missingRule("ruleSearch.bookList")
        }

        if matchesDetailURLPattern(source: source, context: context) {
            return try detailSearchResults(source: source, response: response, context: context)
        }

        let items = try listEvaluator.values(in: response, rule: listRule, context: context)
        if items.isEmpty && bookURLPattern(in: source)?.isEmpty != false {
            return try detailSearchResults(source: source, response: response, context: context)
        }

        return try items.compactMap { item in
            let itemContext = RuleContext(
                variables: context.variables,
                storedVariables: context.storedVariables,
                rawResult: context.rawResult
            )
            let initialVariables = itemContext.storedVariables
            let name = try readString(field: "name", from: item, ruleSearch: ruleSearch, context: itemContext)
            guard let name else {
                return nil
            }
            let coverURL = try readFirst(
                fields: ["coverUrl", "coverURL", "cover"],
                from: item,
                ruleSearch: ruleSearch,
                context: itemContext
            )
            let bookURL = try readFirst(
                fields: ["bookUrl", "bookURL", "url", "href", "detailUrl", "detailURL"],
                from: item,
                ruleSearch: ruleSearch,
                context: itemContext
            )
            let tocURL = try readFirst(
                fields: ["tocUrl", "tocURL", "chapterListUrl"],
                from: item,
                ruleSearch: ruleSearch,
                context: itemContext
            )
            return SourceSearchResult(
                name: name,
                author: try readString(field: "author", from: item, ruleSearch: ruleSearch, context: itemContext),
                kind: try readString(field: "kind", from: item, ruleSearch: ruleSearch, context: itemContext),
                coverURL: SourceURLResolver.resolve(coverURL, bases: [itemContext.get("url"), source.sourceURL]),
                intro: try readFirst(
                    fields: ["intro", "description", "desc"],
                    from: item,
                    ruleSearch: ruleSearch,
                    context: itemContext
                ),
                wordCount: SourceWordCountFormatter.androidFormatted(try readFirst(
                    fields: ["wordCount", "wordCountText", "words"],
                    from: item,
                    ruleSearch: ruleSearch,
                    context: itemContext
                )),
                latestChapterTitle: try readFirst(
                    fields: ["latestChapterTitle", "latestChapter", "lastChapter"],
                    from: item,
                    ruleSearch: ruleSearch,
                    context: itemContext
                ),
                bookURL: SourceURLResolver.resolve(bookURL, bases: [itemContext.get("url"), source.sourceURL]),
                tocURL: SourceURLResolver.resolve(tocURL, bases: [bookURL, itemContext.get("url"), source.sourceURL]),
                variable: Self.newVariableValue(initial: initialVariables, current: itemContext.storedVariables)
            )
        }
    }

    private func detailSearchResults(
        source: BookSourceEnvelope,
        response: JSONValue,
        context: RuleContext
    ) throws -> [SourceSearchResult] {
        guard source.raw["ruleBookInfo"]?.objectValue != nil else {
            return []
        }
        let detailContext = searchDetailContext(from: context)
        let info = try SourceContentNormalizer(ajaxHandler: ajaxHandler)
            .bookInfo(source: source, response: response, context: detailContext)
        guard let name = info.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
            return []
        }
        let requestURL = detailContext.get("requestUrl")
        let baseURL = detailContext.get("url")
        let bookURL = SourceURLResolver.resolve(
            requestURL.isEmpty ? baseURL : requestURL,
            bases: [baseURL, source.sourceURL]
        )
        let tocURL = SourceURLResolver.resolve(info.tocURL, bases: [bookURL, baseURL, source.sourceURL])
        let rawBody = context.rawResult?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? context.rawResult
            : nil
        return [
            SourceSearchResult(
                name: name,
                author: info.author,
                kind: info.kind,
                coverURL: info.coverURL,
                intro: info.intro,
                wordCount: info.wordCount,
                latestChapterTitle: info.latestChapterTitle,
                bookURL: bookURL,
                tocURL: tocURL,
                variable: info.variable,
                infoHTML: rawBody,
                tocHTML: tocURL == bookURL ? rawBody : nil
            )
        ]
    }

    private static func newVariableValue(initial: [String: String], current: [String: String]) -> JSONValue? {
        let delta = current.filter { key, value in
            initial[key] != value
        }
        guard !delta.isEmpty else {
            return nil
        }
        return .object(delta.mapValues(JSONValue.string))
    }

    private func searchDetailContext(from context: RuleContext) -> RuleContext {
        let requestURL = context.get("requestUrl")
        guard !requestURL.isEmpty else {
            return context
        }
        var variables = context.variables
        for key in ["baseUrl", "baseURL", "url"] where variables[key] == nil {
            variables[key] = requestURL
        }
        return RuleContext(
            variables: variables,
            storedVariables: context.storedVariables,
            rawResult: context.rawResult
        )
    }

    private func matchesDetailURLPattern(source: BookSourceEnvelope, context: RuleContext) -> Bool {
        guard let pattern = bookURLPattern(in: source),
              !pattern.isEmpty,
              let regex = try? NSRegularExpression(pattern: pattern) else {
            return false
        }
        let candidate = context.get("requestUrl").isEmpty ? context.get("url") : context.get("requestUrl")
        guard !candidate.isEmpty else {
            return false
        }
        let range = NSRange(candidate.startIndex..<candidate.endIndex, in: candidate)
        guard let match = regex.firstMatch(in: candidate, range: range) else {
            return false
        }
        return match.range.location == range.location && match.range.length == range.length
    }

    private func bookURLPattern(in source: BookSourceEnvelope) -> String? {
        source.raw["bookUrlPattern"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func readFirst(
        fields: [String],
        from item: JSONValue,
        ruleSearch: [String: JSONValue],
        context: RuleContext
    ) throws -> String? {
        for field in fields {
            guard let rule = ruleSearch[field]?.stringValue else {
                continue
            }
            if let value = DirectRuleFieldReader.firstString(rule: rule, acceptedFields: fields, root: item) {
                return value
            }
            if DirectRuleFieldReader.strings(rule: rule, acceptedFields: fields, root: item) != nil {
                continue
            }
            if let value = try evaluator.firstString(in: item, rule: rule, context: context) {
                return value
            }
        }
        return nil
    }

    private func readString(
        field: String,
        from item: JSONValue,
        ruleSearch: [String: JSONValue],
        context: RuleContext
    ) throws -> String? {
        guard let rule = ruleSearch[field]?.stringValue else {
            return nil
        }
        if let value = DirectRuleFieldReader.firstString(rule: rule, acceptedFields: [field], root: item) {
            return value
        }
        if DirectRuleFieldReader.strings(rule: rule, acceptedFields: [field], root: item) != nil {
            return nil
        }
        return try evaluator.firstString(in: item, rule: rule, context: context)
    }
}
