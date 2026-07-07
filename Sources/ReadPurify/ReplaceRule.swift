import Foundation
import ReadCompatibility

public struct ReplaceRule: Codable, Equatable, RawJSONRoundTrippable, Sendable {
    public var raw: [String: JSONValue]

    public init(raw: [String: JSONValue]) {
        self.raw = raw
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.raw = try container.decode([String: JSONValue].self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(raw)
    }

    public var name: String? {
        raw["name"]?.stringValue ?? raw["replaceSummary"]?.stringValue
    }

    public var id: String {
        raw["id"]?.textValue ?? "\(order):\(name ?? pattern)"
    }

    public var pattern: String {
        raw["pattern"]?.stringValue
            ?? raw["replaceRule"]?.stringValue
            ?? raw["replaceRegex"]?.stringValue
            ?? ""
    }

    public var replacement: String {
        raw["replacement"]?.stringValue
            ?? raw["replaceWith"]?.stringValue
            ?? raw["replaceTo"]?.stringValue
            ?? ""
    }

    public var isRegex: Bool {
        raw["isRegex"]?.boolValue
            ?? raw["regex"]?.boolValue
            ?? raw["isRegexp"]?.boolValue
            ?? false
    }

    public var regexOptions: NSRegularExpression.Options {
        var options: NSRegularExpression.Options = []
        if firstBool(["caseInsensitive", "ignoreCase", "isIgnoreCase", "regexIgnoreCase"]) == true {
            options.insert(.caseInsensitive)
        }
        if firstBool(["anchorsMatchLines", "multiline", "isMultiline", "regexMultiline"]) == true {
            options.insert(.anchorsMatchLines)
        }
        if firstBool(["dotMatchesLineSeparators", "dotAll", "singleLine", "regexDotAll"]) == true {
            options.insert(.dotMatchesLineSeparators)
        }
        return options
    }

    public var isEnabled: Bool {
        raw["isEnabled"]?.boolValue ?? raw["enabled"]?.boolValue ?? raw["enable"]?.boolValue ?? true
    }

    public var order: Int {
        Int(raw["order"]?.numberValue ?? raw["sortOrder"]?.numberValue ?? raw["serialNumber"]?.numberValue ?? 0)
    }

    public var scopes: [String] {
        if let scopes = stringList(raw["scope"]) ?? stringList(raw["scopes"]) {
            return scopes
        }

        var scopes = [String]()
        if raw["scopeTitle"]?.boolValue == true {
            scopes.append("title")
        }
        if raw["scopeContent"]?.boolValue == true {
            scopes.append("content")
        }
        return scopes
    }

    public func applies(to scope: String) -> Bool {
        let normalizedScope = scope.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if excludedScopes.contains(normalizedScope) {
            return false
        }
        if hasAndroidScopeFlags {
            switch normalizedScope {
            case "title":
                return raw["scopeTitle"]?.boolValue == true
            case "content":
                return raw["scopeContent"]?.boolValue ?? true
            default:
                break
            }
        }
        let normalizedScopes = scopes.map { $0.lowercased() }
        if normalizedScopes.isEmpty || normalizedScopes.contains("all") {
            return true
        }
        return normalizedScopes.contains(normalizedScope)
    }

    public func applies(to scope: String, bookName: String?, origin: String?) -> Bool {
        guard applies(to: scope) else {
            return false
        }
        let matchValues = [bookName, origin]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !matchesAndroidScopeFilter(raw["excludeScope"], values: matchValues)
                && !matchesAndroidScopeFilter(raw["excludeScopes"], values: matchValues) else {
            return false
        }
        guard hasAndroidBookScopeFilter else {
            return true
        }
        return matchesAndroidScopeFilter(raw["scope"], values: matchValues)
            || matchesAndroidScopeFilter(raw["scopes"], values: matchValues)
    }

    public func exportedData() throws -> Data {
        try RoundTrip.encodeObject(raw)
    }

    private var hasAndroidScopeFlags: Bool {
        raw["scopeTitle"]?.boolValue != nil || raw["scopeContent"]?.boolValue != nil
    }

    private var hasAndroidBookScopeFilter: Bool {
        let filterScopes = (stringList(raw["scope"]) ?? []) + (stringList(raw["scopes"]) ?? [])
        return filterScopes.contains { !Self.functionalScopes.contains($0.lowercased()) }
    }

    private var excludedScopes: [String] {
        ((stringList(raw["excludeScope"]) ?? [])
            + (stringList(raw["excludeScopes"]) ?? []))
            .map { $0.lowercased() }
    }

    private static let functionalScopes: Set<String> = ["all", "content", "title"]

    private func firstBool(_ keys: [String]) -> Bool? {
        keys.lazy.compactMap { raw[$0]?.boolValue }.first
    }

    private func stringList(_ value: JSONValue?) -> [String]? {
        if let scope = value?.stringValue {
            return splitScopeString(scope)
        }
        if let array = value?.arrayValue {
            return array
                .compactMap(\.textValue)
                .flatMap(splitScopeString)
        }
        return nil
    }

    private func splitScopeString(_ value: String) -> [String] {
        value
            .split { character in
                character == "," || character == ";"
            }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private func matchesAndroidScopeFilter(_ value: JSONValue?, values: [String]) -> Bool {
        guard !values.isEmpty else {
            return false
        }
        if let scope = value?.stringValue {
            return values.contains { scope.localizedCaseInsensitiveContains($0) }
        }
        if let array = value?.arrayValue {
            let textValues = array.compactMap(\.textValue)
            return values.contains { expected in
                textValues.contains { $0.localizedCaseInsensitiveContains(expected) }
            }
        }
        return false
    }
}

public struct PurifyEngine: Sendable {
    public init() {}

    public func apply(_ rules: [ReplaceRule], to input: String) -> String {
        apply(rules, to: input, scope: "content")
    }

    public func apply(_ rules: [ReplaceRule], to input: String, scope: String) -> String {
        apply(rules, to: input, options: PurifyOptions(scope: scope))
    }

    public func apply(_ rules: [ReplaceRule], to input: String, options: PurifyOptions) -> String {
        applyWithEffectiveRules(rules, to: input, options: options).output
    }

    public func applyWithEffectiveRules(
        _ rules: [ReplaceRule],
        to input: String,
        options: PurifyOptions = PurifyOptions()
    ) -> PurifyApplicationResult {
        let result = applyRules(rules, to: input, scope: options.scope)
        return PurifyApplicationResult(
            output: ChineseTextConverter().convert(result.output, mode: options.conversionMode),
            effectiveRules: result.effectiveRules
        )
    }

    private func applyRules(_ rules: [ReplaceRule], to input: String, scope: String) -> PurifyApplicationResult {
        rules
            .enumerated()
            .filter { $0.element.isEnabled }
            .filter { $0.element.applies(to: scope) }
            .sorted { lhs, rhs in
                if lhs.element.order != rhs.element.order {
                    return lhs.element.order < rhs.element.order
                }
                return lhs.offset < rhs.offset
            }
            .reduce(PurifyApplicationResult(output: input, effectiveRules: [])) { result, rule in
                let output = apply(rule.element, to: result.output)
                guard output != result.output else {
                    return result
                }
                return PurifyApplicationResult(
                    output: output,
                    effectiveRules: result.effectiveRules + [rule.element]
                )
            }
    }

    private func apply(_ rule: ReplaceRule, to input: String) -> String {
        guard !rule.pattern.isEmpty else {
            return input
        }
        if rule.isRegex {
            return (try? NSRegularExpression(pattern: rule.pattern, options: rule.regexOptions))
                .map {
                    let range = NSRange(input.startIndex..<input.endIndex, in: input)
                    return $0.stringByReplacingMatches(
                        in: input,
                        options: [],
                        range: range,
                        withTemplate: rule.replacement
                    )
                } ?? input
        }
        return input.replacingOccurrences(of: rule.pattern, with: rule.replacement)
    }
}

public struct PurifyApplicationResult: Codable, Equatable, Sendable {
    public var output: String
    public var effectiveRules: [ReplaceRule]

    public init(output: String, effectiveRules: [ReplaceRule]) {
        self.output = output
        self.effectiveRules = effectiveRules
    }
}

public enum TextConversionMode: String, Codable, Equatable, Sendable {
    case none
    case simplified
    case traditional
}

public struct PurifyOptions: Codable, Equatable, Sendable {
    public var scope: String
    public var conversionMode: TextConversionMode

    public init(scope: String = "content", conversionMode: TextConversionMode = .none) {
        self.scope = scope
        self.conversionMode = conversionMode
    }
}

public struct ChineseTextConverter: Sendable {
    public init() {}

    public func convert(_ input: String, mode: TextConversionMode) -> String {
        switch mode {
        case .none:
            return input
        case .simplified:
            return transform(input, rawValue: "Hant-Hans") ?? fallbackSimplified(input)
        case .traditional:
            return transform(input, rawValue: "Hans-Hant") ?? fallbackTraditional(input)
        }
    }

    private func transform(_ input: String, rawValue: String) -> String? {
        input.applyingTransform(StringTransform(rawValue: rawValue), reverse: false)
    }

    private func fallbackSimplified(_ input: String) -> String {
        replaceCharacters(in: input, table: [
            "體": "体",
            "後": "后",
            "臺": "台",
            "發": "发",
            "佈": "布",
            "讀": "读",
            "書": "书",
            "淨": "净"
        ])
    }

    private func fallbackTraditional(_ input: String) -> String {
        replaceCharacters(in: input, table: [
            "体": "體",
            "后": "後",
            "台": "臺",
            "发": "發",
            "布": "佈",
            "读": "讀",
            "书": "書",
            "净": "淨"
        ])
    }

    private func replaceCharacters(in input: String, table: [Character: Character]) -> String {
        String(input.map { table[$0] ?? $0 })
    }
}

public struct ReplaceGoldenRunner: Sendable {
    public init() {}

    public func run(
        rules: [ReplaceRule],
        fixture: [String: JSONValue],
        options: PurifyOptions = PurifyOptions()
    ) -> DiffReport {
        guard
            let expected = fixture["androidExpected"]?.stringValue
        else {
            return DiffReport(entries: [
                DiffEntry(kind: .body, path: "$", expected: "valid replace fixture", actual: "invalid replace fixture")
            ])
        }

        let request = replacementRequest(from: fixture["input"], fallbackRules: rules, fallbackOptions: options)
        guard let request else {
            return DiffReport(entries: [
                DiffEntry(kind: .body, path: "$", expected: "valid replace fixture", actual: "invalid replace fixture")
            ])
        }

        let actual = PurifyEngine().apply(request.rules, to: request.text, options: request.options)
        return CompatibilityGoldenSuite().diff(expected: expected, actual: actual, kind: .body)
    }

    private func replacementRequest(
        from input: JSONValue?,
        fallbackRules: [ReplaceRule],
        fallbackOptions: PurifyOptions
    ) -> (rules: [ReplaceRule], text: String, options: PurifyOptions)? {
        if let text = input?.stringValue {
            return (fallbackRules, text, fallbackOptions)
        }
        guard let object = input?.objectValue, let text = object["text"]?.stringValue else {
            return nil
        }

        let rules = object["rules"]
            .flatMap { try? RoundTrip.encodeValue($0) }
            .flatMap { try? JSONDecoder().decode([ReplaceRule].self, from: $0) }
            ?? fallbackRules
        let scope = object["scope"]?.stringValue ?? fallbackOptions.scope
        let conversionMode = object["conversionMode"]?.stringValue
            .flatMap(TextConversionMode.init(rawValue:))
            ?? fallbackOptions.conversionMode
        return (rules, text, PurifyOptions(scope: scope, conversionMode: conversionMode))
    }
}
