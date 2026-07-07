import Foundation
import CoreFoundation
import ReadCompatibility
import ReadSourceEngine
import ReadSpeech
import ReadPurify
import ReadData
import ReadShareImport
import ReadUI
import ReadAppShell
import ZIPFoundation

func testParityItemCodable() throws {
    let item = ParityItem(
        id: "SRC-001",
        androidFeature: "Book source JSON import",
        iosRequirement: "Import without manual edits",
        compatibility: CompatibilityState(formatCompatible: true),
        validation: "round-trip fixture"
    )
    let data = try JSONEncoder().encode(item)
    let decoded = try JSONDecoder().decode(ParityItem.self, from: data)
    try expect(decoded == item, "ParityItem did not round-trip")
}

func testJSONValueTextValueFormatsNumbersWithoutIntOverflow() throws {
    try expect(JSONValue.number(42).textValue == "42", "JSONValue integer text mismatch")
    try expect(JSONValue.number(42.5).textValue == "42.5", "JSONValue decimal text mismatch")
    try expect(
        JSONValue.number(1e20).textValue == "100000000000000000000",
        "JSONValue large integer text should not require Int conversion"
    )
}

func testBookSourceEnvelopePreservesUnknownFields() throws {
    let data = try fixtureData("book-source.seed")
    let envelope = try BookSourceEnvelope(data: data)
    let exported = try envelope.exportedData()
    let decoded = try BookSourceEnvelope(data: exported)

    try expect(decoded.raw == envelope.raw, "BookSourceEnvelope raw fields changed")
    try expect(decoded.name == "Synthetic Source", "BookSourceEnvelope known field failed")
    try expect(
        decoded.raw["unknownCompatibilityField"] == envelope.raw["unknownCompatibilityField"],
        "BookSourceEnvelope unknown field was not preserved"
    )
    try expect(
        BookSourceEnvelope(raw: ["customButton": .bool(true)]).hasCustomButton,
        "BookSourceEnvelope custom button bool flag mismatch"
    )
    try expect(
        BookSourceEnvelope(raw: ["customButton": .number(1)]).hasCustomButton,
        "BookSourceEnvelope custom button numeric flag mismatch"
    )
    try expect(
        BookSourceEnvelope(raw: ["customButton": .string("yes")]).hasCustomButton,
        "BookSourceEnvelope custom button string flag mismatch"
    )
    try expect(
        !BookSourceEnvelope(raw: ["customButton": .string("0")]).hasCustomButton,
        "BookSourceEnvelope custom button falsey flag mismatch"
    )
    let loginSource = BookSourceEnvelope(raw: [
        "loginUrl": .string("/account/login"),
        "loginUi": .string("[{\"name\":\"token\"}]"),
        "loginCheckJs": .string("result.includes('ok')")
    ])
    try expect(loginSource.loginURL == "/account/login", "BookSourceEnvelope loginUrl alias mismatch")
    try expect(loginSource.loginUI == "[{\"name\":\"token\"}]", "BookSourceEnvelope loginUi alias mismatch")
    try expect(loginSource.loginCheckScript == "result.includes('ok')", "BookSourceEnvelope loginCheckJs alias mismatch")
}

func testSourceChapterBaseURLCodable() throws {
    let androidData = Data("""
    {
      "title": "Android Chapter",
      "url": "/chapter/1",
      "baseUrl": "https://chapter-base.example.invalid/toc",
      "order": 1
    }
    """.utf8)
    let decoded = try JSONDecoder().decode(SourceChapter.self, from: androidData)
    try expect(
        decoded.baseURL == "https://chapter-base.example.invalid/toc",
        "SourceChapter should decode Android baseUrl"
    )

    let exported = try JSONEncoder().encode(decoded)
    let exportedValue = try RoundTrip.decodeObject(exported)
    try expect(
        exportedValue["baseUrl"] == .string("https://chapter-base.example.invalid/toc"),
        "SourceChapter should encode Android baseUrl"
    )
}

func testBookSourceCollectionRoundTrip() throws {
    let collection = try BookSourceCollection(data: fixtureData("book-sources.seed"))
    let roundTripped = try BookSourceCollection(data: collection.exportedData())

    try expect(collection.root == .array, "BookSourceCollection root mismatch")
    try expect(!collection.recoveredFromTruncatedJSON, "BookSourceCollection should not mark complete import as recovered")
    try expect(collection.sources.count == 2, "BookSourceCollection source count mismatch")
    try expect(roundTripped == collection, "BookSourceCollection did not round-trip")
    try expect(roundTripped.sources[1].name == "Synthetic Source Two", "BookSourceCollection item decode failed")

    let wrapped = try BookSourceCollection(data: Data("""
    \u{FEFF}
    {
      "bookSources": [
        {
          "bookSourceName": "Wrapped Source",
          "bookSourceUrl": "https://wrapped.example.invalid/source"
        }
      ]
    }
    """.utf8))
    try expect(wrapped.root == .array, "BookSourceCollection wrapped root mismatch")
    try expect(wrapped.sources.first?.sourceURL == "https://wrapped.example.invalid/source", "BookSourceCollection wrapped item mismatch")

    let unescapedControlCharacters = try BookSourceCollection(data: Data("""
    [
      {
        "bookSourceName": "Control Character Source",
        "bookSourceUrl": "https://control-character.example.invalid/source",
        "ruleContent": {
          "content": "@js:
    var value = 1;
    return value;"
        }
      }
    ]
    """.utf8))
    try expect(
        !unescapedControlCharacters.recoveredFromTruncatedJSON,
        "BookSourceCollection should repair control characters without truncating the import"
    )
    let unescapedRule = try expectValue(
        unescapedControlCharacters.sources.first?.raw["ruleContent"]?.objectValue?["content"]?.stringValue,
        "BookSourceCollection repaired control-character rule missing"
    )
    try expect(
        unescapedRule == "@js:\nvar value = 1;\nreturn value;",
        "BookSourceCollection should preserve repaired rule newlines"
    )

    let repairedPrefixWithTruncatedTail = try BookSourceCollection(data: Data("""
    [
      {
        "bookSourceName": "Prefix Source",
        "bookSourceUrl": "https://prefix-repaired.example.invalid/source",
        "ruleContent": {
          "content": "@js:
    var value = 1;
    return value;"
        }
      },
      {
        "bookSourceName": "Broken Tail",
        "bookSourceUrl": "https://prefix-repaired-broken.example.invalid/source",
        "ruleContent": {"content": "unterminated
    """.utf8))
    try expect(
        repairedPrefixWithTruncatedTail.recoveredFromTruncatedJSON,
        "BookSourceCollection should mark repaired-prefix truncated-tail recovery"
    )
    try expect(
        repairedPrefixWithTruncatedTail.sources.map(\.sourceURL) == ["https://prefix-repaired.example.invalid/source"],
        "BookSourceCollection should keep repaired complete sources before a truncated tail"
    )

    let subscribed = try BookSourceCollection(data: Data("""
    {
      "sourceUrls": [
        "https://subscriptions.example.invalid/a.json",
        "https://subscriptions.example.invalid/b.json"
      ]
    }
    """.utf8)) { url in
        switch url {
        case "https://subscriptions.example.invalid/a.json":
            return Data("""
            [
              {
                "bookSourceName": "Subscribed A",
                "bookSourceUrl": "https://subscribed-a.example.invalid/source"
              }
            ]
            """.utf8)
        case "https://subscriptions.example.invalid/b.json":
            return Data("""
            {
              "bookSources": [
                {
                  "bookSourceName": "Subscribed B",
                  "bookSourceUrl": "https://subscribed-b.example.invalid/source"
                }
              ]
            }
            """.utf8)
        default:
            throw SmokeTestError.failed("Unexpected source subscription URL: \(url)")
        }
    }
    try expect(
        subscribed.sources.map(\.sourceURL) == [
            "https://subscribed-a.example.invalid/source",
            "https://subscribed-b.example.invalid/source"
        ],
        "BookSourceCollection sourceUrls subscription import mismatch"
    )

    let legacy = try BookSourceCollection(data: Data("""
    [
      {
        "bookSourceName": "Legacy Source",
        "bookSourceUrl": "https://legacy-source.example.invalid/source",
        "bookSourceGroup": "legacy",
        "serialNumber": 42,
        "httpUserAgent": "LegacyUA/1.0",
        "ruleSearchUrl": "https://legacy-source.example.invalid/search?kw=searchKey&page=searchPage@q=searchKey|charset=GBK",
        "ruleFindUrl": "https://legacy-source.example.invalid/find/searchKey&&https://legacy-source.example.invalid/page/searchPage",
        "ruleSearchList": "div.book|li&span",
        "ruleSearchName": ".title@text",
        "ruleSearchAuthor": ".author@text",
        "ruleSearchNoteUrl": "a@href",
        "ruleBookName": "h1@text",
        "ruleChapterUrl": "a.toc@href",
        "ruleChapterList": "ul.chapter-list li",
        "ruleChapterName": "a@text",
        "ruleContentUrl": "a@href",
        "ruleBookContent": "$id.content",
        "ruleBookContentReplace": "广告#.*",
        "ruleContentUrlNext": ".next@href",
        "ruleBookUrlPattern": "https://legacy-source.example.invalid/book/.*",
        "bookSourceType": "AUDIO",
        "enable": false
      }
    ]
    """.utf8))
    let legacySource = try expectValue(legacy.sources.first, "Legacy BookSourceCollection source missing")
    try expect(legacySource.name == "Legacy Source", "Legacy book source name mismatch")
    try expect(legacySource.sourceURL == "https://legacy-source.example.invalid/source", "Legacy book source URL mismatch")
    try expect(legacySource.raw["ruleSearchUrl"]?.stringValue != nil, "Legacy import should preserve old ruleSearchUrl")
    try expect(legacySource.raw["customOrder"] == .number(42), "Legacy import serialNumber customOrder mismatch")
    try expect(
        legacySource.raw["header"] == .string(#"{"User-Agent":"LegacyUA/1.0"}"#),
        "Legacy import httpUserAgent header mismatch"
    )
    try expect(
        legacySource.raw["searchUrl"] == .string(#"https://legacy-source.example.invalid/search?kw={{key}}&page={{page}},{"body":"q={{key}}","charset":"GBK","method":"POST"}"#),
        "Legacy import searchUrl conversion mismatch: \(legacySource.raw["searchUrl"]?.textValue ?? "")"
    )
    try expect(
        legacySource.raw["exploreUrl"] == .string("""
        https://legacy-source.example.invalid/find/{{key}}
        https://legacy-source.example.invalid/page/{{page}}
        """),
        "Legacy import exploreUrl conversion mismatch"
    )
    try expect(legacySource.raw["bookUrlPattern"] == .string("https://legacy-source.example.invalid/book/.*"), "Legacy import book URL pattern mismatch")
    try expect(legacySource.raw["bookSourceType"] == .number(1), "Legacy import audio source type mismatch")
    try expect(legacySource.raw["enabled"] == .bool(false), "Legacy import enable flag mismatch")
    try expect(
        legacySource.raw["ruleSearch"]?.objectValue?["bookList"] == .string("div.book||li&&span"),
        "Legacy import search list rule conversion mismatch"
    )
    try expect(
        legacySource.raw["ruleSearch"]?.objectValue?["bookUrl"] == .string("a@href"),
        "Legacy import search book URL rule mismatch"
    )
    try expect(
        legacySource.raw["ruleBookInfo"]?.objectValue?["tocUrl"] == .string("a.toc@href"),
        "Legacy import book info toc rule mismatch"
    )
    try expect(
        legacySource.raw["ruleToc"]?.objectValue?["chapterUrl"] == .string("a@href"),
        "Legacy import toc chapter URL rule mismatch"
    )
    try expect(
        legacySource.raw["ruleContent"]?.objectValue?["content"] == .string("id.content"),
        "Legacy import content rule should strip old leading $"
    )
    try expect(
        legacySource.raw["ruleContent"]?.objectValue?["replaceRegex"] == .string("广告##.*"),
        "Legacy import content replace rule conversion mismatch"
    )

    do {
        _ = try BookSourceCollection(data: Data(#"{"bookSourceName":"Missing URL"}"#.utf8))
        throw SmokeTestError.failed("BookSourceCollection should reject objects without bookSourceUrl")
    } catch let error as BookSourceImportError {
        try expect(
            error.localizedDescription == "不是书源：缺少 bookSourceUrl。",
            "BookSourceCollection missing URL error mismatch"
        )
    }

    do {
        _ = try BookSourceCollection(data: Data(#"[{"bookSourceUrl":"https://broken.example.invalid/source"}"#.utf8))
        throw SmokeTestError.failed("BookSourceCollection should reject truncated JSON")
    } catch let error as BookSourceImportError {
        try expect(
            error.localizedDescription == "书源 JSON 格式不正确：文件不是完整 JSON，可能下载或复制被截断。",
            "BookSourceCollection truncated JSON error mismatch"
        )
    }

    let truncatedTail = try BookSourceCollection(data: Data("""
    [
      {
        "bookSourceName": "Prefix Source One",
        "bookSourceUrl": "https://prefix-one.example.invalid/source"
      },
      {
        "bookSourceName": "Prefix Source Two",
        "bookSourceUrl": "https://prefix-two.example.invalid/source"
      },
      {
        "bookSourceName": "Broken Tail",
        "bookSourceUrl": "https://prefix-broken.example.invalid/source",
        "ruleContent": {"content": "unterminated
    """.utf8))
    try expect(truncatedTail.root == .array, "BookSourceCollection truncated prefix root mismatch")
    try expect(
        truncatedTail.recoveredFromTruncatedJSON,
        "BookSourceCollection should mark truncated prefix recovery"
    )
    try expect(
        truncatedTail.sources.map(\.sourceURL) == [
            "https://prefix-one.example.invalid/source",
            "https://prefix-two.example.invalid/source"
        ],
        "BookSourceCollection should preserve complete sources before a truncated tail"
    )

    let malformedTail = try BookSourceCollection(data: Data("""
    [
      {
        "bookSourceName": "Prefix Source",
        "bookSourceUrl": "https://prefix.example.invalid/source"
      },
      {
        "bookSourceName": ],
    """.utf8))
    try expect(
        malformedTail.recoveredFromTruncatedJSON,
        "BookSourceCollection should mark malformed tail prefix recovery"
    )
    try expect(
        malformedTail.sources.map(\.sourceURL) == ["https://prefix.example.invalid/source"],
        "BookSourceCollection should preserve complete sources before a malformed tail"
    )

    let largeTruncatedTail = try BookSourceCollection(data: syntheticTruncatedBookSourceArray(completeCount: 120))
    try expect(
        largeTruncatedTail.recoveredFromTruncatedJSON,
        "BookSourceCollection should recover large truncated source arrays"
    )
    try expect(
        largeTruncatedTail.sources.count == 120,
        "BookSourceCollection large truncated prefix count mismatch"
    )
    try expect(
        largeTruncatedTail.sources.first?.name == "Synthetic Prefix Source 1",
        "BookSourceCollection large truncated first source mismatch"
    )
    try expect(
        largeTruncatedTail.sources.last?.sourceURL == "https://prefix-120.example.invalid/source",
        "BookSourceCollection large truncated last source mismatch"
    )
}

func syntheticTruncatedBookSourceArray(completeCount: Int) -> Data {
    let completeItems = (1...completeCount).map { index in
        """
          {
            "bookSourceName": "Synthetic Prefix Source \(index)",
            "bookSourceUrl": "https://prefix-\(index).example.invalid/source",
            "enabled": true
          }
        """
    }
    .joined(separator: ",\n")
    let text = """
    [
    \(completeItems),
      {
        "bookSourceName": "Broken Tail",
        "bookSourceUrl": "https://prefix-broken.example.invalid/source",
        "ruleContent": {"content": "unterminated
    """
    return Data(text.utf8)
}

func bookSourceRoundTripGoldenSummary(input: JSONValue) throws -> JSONValue {
    let collection = try BookSourceCollection(data: RoundTrip.encodeValue(input))
    let roundTripped = try BookSourceCollection(data: collection.exportedData())
    return .object([
        "root": .string(roundTripped.root.rawValue),
        "sourceCount": .number(Double(roundTripped.sources.count)),
        "rawPreserved": .bool(roundTripped == collection),
        "sources": .array(roundTripped.sources.map(bookSourceGoldenSummary))
    ])
}

func bookSourceGoldenSummary(_ source: BookSourceEnvelope) -> JSONValue {
    .object([
        "name": source.name.map(JSONValue.string) ?? .null,
        "url": source.sourceURL.map(JSONValue.string) ?? .null,
        "group": source.group.map(JSONValue.string) ?? .null,
        "enabled": .bool(source.isEnabled),
        "customOrder": source.customOrder.map { .number(Double($0)) } ?? .null,
        "unknownCompatibilityField": source.raw["unknownCompatibilityField"] ?? .null,
        "rawKeys": .array(source.raw.keys.sorted().map { .string($0) })
    ])
}

func ttsEngineRoundTripGoldenSummary(input: JSONValue) throws -> JSONValue {
    let config = try TtsEngineConfig(data: RoundTrip.encodeValue(input))
    let roundTripped = try TtsEngineConfig(data: config.exportedData())
    let parameters = roundTripped.voiceParameters
    let variables = roundTripped.variables.keys.sorted().reduce(into: [String: JSONValue]()) { result, key in
        result[key] = roundTripped.variables[key].map(JSONValue.string)
    }

    return .object([
        "name": roundTripped.name.map(JSONValue.string) ?? .null,
        "id": .string(roundTripped.id),
        "method": .string(roundTripped.method),
        "urlTemplate": .string(roundTripped.urlTemplate),
        "charset": .string(roundTripped.charset),
        "contentType": roundTripped.contentType.map(JSONValue.string) ?? .null,
        "enabled": .bool(roundTripped.isEnabled),
        "voiceParameters": .object([
            "voice": parameters.voice.map(JSONValue.string) ?? .null,
            "speed": parameters.speed.map { .number($0) } ?? .null,
            "pitch": parameters.pitch.map { .number($0) } ?? .null,
            "volume": parameters.volume.map { .number($0) } ?? .null
        ]),
        "variables": .object(variables),
        "unknownCompatibilityField": roundTripped.raw["unknownCompatibilityField"] ?? .null,
        "rawPreserved": .bool(roundTripped.raw == config.raw),
        "rawKeys": .array(roundTripped.raw.keys.sorted().map { .string($0) })
    ])
}

func replaceRulesRoundTripGoldenSummary(input: JSONValue) throws -> JSONValue {
    let data = try RoundTrip.encodeValue(input)
    let rules = try JSONDecoder().decode([ReplaceRule].self, from: data)
    let exported = try RoundTrip.encodeArray(rules.map { .object($0.raw) })
    let roundTripped = try JSONDecoder().decode([ReplaceRule].self, from: exported)

    return .object([
        "ruleCount": .number(Double(roundTripped.count)),
        "rawPreserved": .bool(roundTripped.map(\.raw) == rules.map(\.raw)),
        "rules": .array(roundTripped.map(replaceRuleGoldenSummary))
    ])
}

func replaceRuleGoldenSummary(_ rule: ReplaceRule) -> JSONValue {
    .object([
        "name": rule.name.map(JSONValue.string) ?? .null,
        "id": .string(rule.id),
        "pattern": .string(rule.pattern),
        "replacement": .string(rule.replacement),
        "regex": .bool(rule.isRegex),
        "enabled": .bool(rule.isEnabled),
        "order": .number(Double(rule.order)),
        "scopes": .array(rule.scopes.map { .string($0) }),
        "unknownCompatibilityField": rule.raw["unknownCompatibilityField"] ?? .null,
        "rawKeys": .array(rule.raw.keys.sorted().map { .string($0) })
    ])
}

func replaceAdvancedGoldenSummary(input: JSONValue) throws -> JSONValue {
    guard
        let object = input.objectValue,
        let replaceFixture = object["replaceFixture"]?.objectValue,
        let flagFixture = object["flagFixture"]?.objectValue,
        let mismatchExpected = object["mismatchExpected"]?.stringValue,
        let managementInput = object["management"]?.objectValue
    else {
        throw SmokeTestError.failed("Invalid replace advanced golden fixture input")
    }

    let runner = ReplaceGoldenRunner()
    let report = runner.run(rules: [], fixture: replaceFixture)
    let flagReport = runner.run(rules: [], fixture: flagFixture)

    var mismatchFixture = replaceFixture
    mismatchFixture["androidExpected"] = .string(mismatchExpected)
    let mismatchReport = runner.run(rules: [], fixture: mismatchFixture)

    return .object([
        "goldenRunner": .object([
            "isEmpty": .bool(report.isEmpty),
            "diffCount": .number(Double(report.entries.count)),
            "flagIsEmpty": .bool(flagReport.isEmpty),
            "flagDiffCount": .number(Double(flagReport.entries.count)),
            "mismatchIsEmpty": .bool(mismatchReport.isEmpty),
            "mismatchDiffCount": .number(Double(mismatchReport.entries.count)),
            "mismatchFirstPath": mismatchReport.entries.first.map { .string($0.path) } ?? .null
        ]),
        "management": try replaceRuleManagementGoldenSummary(input: managementInput)
    ])
}

func replaceRuleManagementGoldenSummary(input: [String: JSONValue]) throws -> JSONValue {
    try MainActor.assumeIsolated { () throws -> JSONValue in
        guard let initialRules = input["initialRules"] else {
            throw SmokeTestError.failed("Replace advanced fixture missing initialRules")
        }

        let path = temporaryDatabasePath()
        defer { removeTemporaryDatabase(path: path) }

        let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
        let viewModel = ReplaceRuleManagementViewModel(repository: repository)
        let imported = try viewModel.importRules(data: RoundTrip.encodeValue(initialRules))
        let initialRows = viewModel.rules.map(replaceRuleRowStateGoldenSummary)

        viewModel.searchText = input["searchText"]?.stringValue ?? ""
        let filteredRows = viewModel.filteredRules.map(replaceRuleRowStateGoldenSummary)

        let toggle = try requiredObject(input["toggle"], "Replace advanced fixture missing toggle")
        let toggleID = try requiredString(toggle["id"], "Replace advanced fixture missing toggle id")
        let toggledEnabled = toggle["enabled"]?.boolValue ?? false
        try viewModel.setEnabled(ruleID: toggleID, enabled: toggledEnabled)
        let toggledRule = try expectValue(repository.replaceRule(id: toggleID), "Replace advanced toggled rule missing")
        try viewModel.setEnabled(ruleID: toggleID, enabled: true)

        let test = try requiredObject(input["test"], "Replace advanced fixture missing test")
        let testText = try requiredString(test["text"], "Replace advanced fixture missing test text")
        let testScope = test["scope"]?.stringValue ?? "content"
        let testConversion = test["conversionMode"]?.stringValue.flatMap(TextConversionMode.init(rawValue:)) ?? .none
        let testResult = try viewModel.testRules(text: testText, scope: testScope, conversionMode: testConversion)

        let edit = try requiredObject(input["edit"], "Replace advanced fixture missing edit")
        let editID = try requiredString(edit["id"], "Replace advanced fixture missing edit id")
        var draft = try viewModel.draft(for: editID)
        draft.name = edit["name"]?.stringValue ?? draft.name
        draft.pattern = edit["pattern"]?.stringValue ?? draft.pattern
        draft.replacement = edit["replacement"]?.stringValue ?? draft.replacement
        draft.order = Int(edit["order"]?.numberValue ?? Double(draft.order))
        draft.scopes = edit["scopes"]?.arrayValue?.compactMap(\.stringValue) ?? draft.scopes
        draft.group = edit["group"]?.stringValue ?? draft.group
        draft.isRegex = edit["isRegex"]?.boolValue ?? draft.isRegex
        draft.isEnabled = edit["isEnabled"]?.boolValue ?? draft.isEnabled
        let editedID = try viewModel.saveDraft(draft)
        let editedRule = try expectValue(repository.replaceRule(id: editedID), "Replace advanced edited rule missing")
        let groupSummaries = viewModel.groupSummaries.map(replaceRuleGroupGoldenSummary)

        let debug = try requiredObject(input["debug"], "Replace advanced fixture missing debug")
        let debugText = try requiredString(debug["text"], "Replace advanced fixture missing debug text")
        let debugScope = debug["scope"]?.stringValue ?? "content"
        let debugResult = try viewModel.debugRule(ruleID: editedID, text: debugText, scope: debugScope)

        let conflictRules = try expectValue(input["conflictRules"], "Replace advanced fixture missing conflictRules")
        let conflicts = try viewModel.previewImportConflicts(data: RoundTrip.encodeValue(conflictRules))

        let exportedRules = try JSONDecoder().decode([ReplaceRule].self, from: viewModel.exportRules())
        let documentRules = try JSONDecoder().decode([ReplaceRule].self, from: viewModel.exportRulesDocument().data)

        let deleteIDs = Set(input["deleteIDs"]?.arrayValue?.compactMap(\.stringValue) ?? [])
        try viewModel.deleteRules(ids: deleteIDs)
        let countAfterDelete = viewModel.rules.count
        let deletedMissing = try deleteIDs.allSatisfy { try repository.replaceRule(id: $0) == nil }

        if let singleDocumentRule = input["singleDocumentRule"] {
            viewModel.importRules(document: ReplaceRuleJSONDocument(data: try RoundTrip.encodeValue(singleDocumentRule)))
        }
        let countAfterSingleDocumentImport = viewModel.rules.count

        viewModel.importRules(document: ReplaceRuleJSONDocument(data: Data("not-json".utf8)))
        let invalidImportHasError = viewModel.errorMessage != nil

        return .object([
            "importedCount": .number(Double(imported.importedCount)),
            "initialRows": .array(initialRows),
            "filteredRows": .array(filteredRows),
            "toggledEnabled": .bool(toggledRule.isEnabled),
            "test": replaceRuleTestResultGoldenSummary(testResult),
            "edited": replaceRuleStoredGoldenSummary(id: editedID, rule: editedRule),
            "groupSummaries": .array(groupSummaries),
            "debug": replaceRuleDebugGoldenSummary(debugResult),
            "conflicts": .array(conflicts.map(replaceRuleConflictGoldenSummary)),
            "exportedCount": .number(Double(exportedRules.count)),
            "documentExportedCount": .number(Double(documentRules.count)),
            "countAfterDelete": .number(Double(countAfterDelete)),
            "deletedMissing": .bool(deletedMissing),
            "countAfterSingleDocumentImport": .number(Double(countAfterSingleDocumentImport)),
            "invalidImportHasError": .bool(invalidImportHasError)
        ])
    }
}

func replaceRuleRowStateGoldenSummary(_ row: ReplaceRuleRowState) -> JSONValue {
    .object([
        "id": .string(row.id),
        "name": .string(row.name),
        "pattern": .string(row.pattern),
        "replacement": .string(row.replacement),
        "order": .number(Double(row.order)),
        "scopes": .array(row.scopes.map { .string($0) }),
        "group": row.group.map(JSONValue.string) ?? .null,
        "regex": .bool(row.isRegex),
        "enabled": .bool(row.isEnabled)
    ])
}

func replaceRuleStoredGoldenSummary(id: String, rule: ReplaceRule) -> JSONValue {
    .object([
        "storageID": .string(id),
        "name": rule.name.map(JSONValue.string) ?? .null,
        "pattern": .string(rule.pattern),
        "replacement": .string(rule.replacement),
        "order": .number(Double(rule.order)),
        "scopes": .array(rule.scopes.map { .string($0) }),
        "group": replaceRuleGroupName(rule).map(JSONValue.string) ?? .null,
        "regex": .bool(rule.isRegex),
        "enabled": .bool(rule.isEnabled),
        "unknownCompatibilityField": rule.raw["unknownCompatibilityField"] ?? .null
    ])
}

func replaceRuleGroupName(_ rule: ReplaceRule) -> String? {
    rule.raw["group"]?.stringValue
        ?? rule.raw["groupName"]?.stringValue
        ?? rule.raw["replaceGroup"]?.stringValue
}

func replaceRuleGroupGoldenSummary(_ group: ReplaceRuleGroupSummary) -> JSONValue {
    .object([
        "name": .string(group.name),
        "totalCount": .number(Double(group.totalCount)),
        "enabledCount": .number(Double(group.enabledCount))
    ])
}

func replaceRuleTestResultGoldenSummary(_ result: ReplaceRuleTestResult) -> JSONValue {
    .object([
        "input": .string(result.input),
        "output": .string(result.output),
        "scope": .string(result.scope),
        "conversionMode": .string(result.conversionMode.rawValue)
    ])
}

func replaceRuleDebugGoldenSummary(_ result: ReplaceRuleDebugResult) -> JSONValue {
    .object([
        "ruleID": .string(result.ruleID),
        "input": .string(result.input),
        "output": .string(result.output),
        "scope": .string(result.scope),
        "applied": .bool(result.applied),
        "skippedReason": result.skippedReason.map(JSONValue.string) ?? .null,
        "trace": .array(result.trace.map { .string($0) })
    ])
}

func replaceRuleConflictGoldenSummary(_ conflict: ReplaceRuleImportConflict) -> JSONValue {
    .object([
        "id": .string(conflict.id),
        "incomingName": .string(conflict.incomingName),
        "existingName": conflict.existingName.map(JSONValue.string) ?? .null,
        "resolution": .string(conflict.resolution.rawValue)
    ])
}

func requiredObject(_ value: JSONValue?, _ message: String) throws -> [String: JSONValue] {
    guard let object = value?.objectValue else {
        throw SmokeTestError.failed(message)
    }
    return object
}

func requiredString(_ value: JSONValue?, _ message: String) throws -> String {
    guard let string = value?.stringValue else {
        throw SmokeTestError.failed(message)
    }
    return string
}

func decodeSmokeValue<T: Decodable>(_ value: JSONValue?, _ message: String) throws -> T {
    guard let value else {
        throw SmokeTestError.failed(message)
    }
    return try JSONDecoder().decode(T.self, from: RoundTrip.encodeValue(value))
}

func encodeSmokeValue<T: Encodable>(_ value: T) throws -> JSONValue {
    try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(value))
}

func testCoreAssetRoundTripGoldenFixtures() throws {
    let suite = CompatibilityGoldenSuite()

    let sourceFixture = try RoundTrip.decodeObject(fixtureData("book-source-roundtrip.seed", subdirectory: "Fixtures/golden"))
    guard let sourceInput = sourceFixture["input"], let sourceExpected = sourceFixture["androidExpected"] else {
        throw SmokeTestError.failed("Invalid book source round-trip golden fixture")
    }
    let sourceActual = try bookSourceRoundTripGoldenSummary(input: sourceInput)
    try expect(
        suite.diff(
            expected: sourceExpected,
            actual: sourceActual,
            kind: .field
        ).isEmpty,
        "Book source round-trip golden fixture should not report diff"
    )

    let collectionFixture = try RoundTrip.decodeObject(
        fixtureData("book-source-collection-roundtrip.seed", subdirectory: "Fixtures/golden")
    )
    guard let collectionInput = collectionFixture["input"], let collectionExpected = collectionFixture["androidExpected"] else {
        throw SmokeTestError.failed("Invalid book source collection round-trip golden fixture")
    }
    let collectionActual = try bookSourceRoundTripGoldenSummary(input: collectionInput)
    try expect(
        suite.diff(
            expected: collectionExpected,
            actual: collectionActual,
            kind: .field
        ).isEmpty,
        "Book source collection round-trip golden fixture should not report diff"
    )

    let ttsFixture = try RoundTrip.decodeObject(fixtureData("tts-engine-roundtrip.seed", subdirectory: "Fixtures/golden"))
    guard let ttsInput = ttsFixture["input"], let ttsExpected = ttsFixture["androidExpected"] else {
        throw SmokeTestError.failed("Invalid TTS engine round-trip golden fixture")
    }
    let ttsActual = try ttsEngineRoundTripGoldenSummary(input: ttsInput)
    try expect(
        suite.diff(
            expected: ttsExpected,
            actual: ttsActual,
            kind: .field
        ).isEmpty,
        "TTS engine round-trip golden fixture should not report diff"
    )

    let replaceFixture = try RoundTrip.decodeObject(fixtureData("replace-rules-roundtrip.seed", subdirectory: "Fixtures/golden"))
    guard let replaceInput = replaceFixture["input"], let replaceExpected = replaceFixture["androidExpected"] else {
        throw SmokeTestError.failed("Invalid replace rules round-trip golden fixture")
    }
    let replaceActual = try replaceRulesRoundTripGoldenSummary(input: replaceInput)
    try expect(
        suite.diff(
            expected: replaceExpected,
            actual: replaceActual,
            kind: .field
        ).isEmpty,
        "Replace rules round-trip golden fixture should not report diff"
    )
}

func testSourceSearchGoldenFixture() throws {
    let fixture = try RoundTrip.decodeObject(fixtureData("source-search.seed", subdirectory: "Fixtures/golden"))
    guard
        let input = fixture["input"]?.objectValue,
        let sourceRaw = input["source"]?.objectValue,
        let mockResponse = input["mockResponse"],
        let expected = fixture["androidExpected"]?.objectValue,
        let expectedResults = expected["results"]?.arrayValue,
        let expectedFirst = expectedResults.first?.objectValue
    else {
        throw SmokeTestError.failed("Invalid source search golden fixture")
    }

    let source = BookSourceEnvelope(raw: sourceRaw)
    let results = try SourceSearchNormalizer().results(source: source, response: mockResponse)

    try expect(RuleExpression.detectKind("$.items[*]") == .jsonPath, "Rule kind detection failed")
    try expect(results.count == expectedResults.count, "Source search result count mismatch")
    try expect(results.first?.name == expectedFirst["name"]?.stringValue, "Source search name mismatch")
    try expect(results.first?.author == expectedFirst["author"]?.stringValue, "Source search author mismatch")
    try expect(results.first?.kind == expectedFirst["kind"]?.stringValue, "Source search kind mismatch")
    try expect(results.first?.coverURL == expectedFirst["coverURL"]?.stringValue, "Source search cover mismatch")
    try expect(results.first?.intro == expectedFirst["intro"]?.stringValue, "Source search intro mismatch")
    try expect(results.first?.wordCount == expectedFirst["wordCount"]?.stringValue, "Source search word count mismatch")
    try expect(
        results.first?.latestChapterTitle == expectedFirst["latestChapterTitle"]?.stringValue,
        "Source search latest chapter mismatch"
    )
    try expect(results.first?.bookURL == expectedFirst["bookURL"]?.stringValue, "Source search book URL mismatch")
}

func testSourceMarkupListRules() throws {
    let searchSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Markup Search Source"),
        "bookSourceUrl": .string("https://markup-list.example.invalid/search-source"),
        "enabled": .bool(true),
        "ruleSearch": .object([
            "bookList": .string("+@css:li.result"),
            "name": .string("@css:a.title"),
            "author": .string("@css:.author"),
            "kind": .string("@css:.kind"),
            "bookUrl": .string("@css:a.title@href")
        ])
    ])
    let searchHTML = JSONValue.string("""
    <html><body><ul>
      <li class="result"><a class="title" href="https://markup-list.example.invalid/book/1">Markup Book One</a><span class="author">Author One</span><span class="kind">Fantasy</span></li>
      <li class="result"><a class="title" href="https://markup-list.example.invalid/book/2">Markup Book Two</a><span class="author">Author Two</span><span class="kind">Sci-Fi</span></li>
    </ul></body></html>
    """)
    let searchResults = try SourceSearchNormalizer().results(source: searchSource, response: searchHTML)
    try expect(searchResults.map(\.name) == ["Markup Book One", "Markup Book Two"], "Markup search list names mismatch")
    try expect(searchResults.map(\.author) == ["Author One", "Author Two"], "Markup search list authors mismatch")
    try expect(searchResults.map(\.kind) == ["Fantasy", "Sci-Fi"], "Markup search list kinds mismatch")
    try expect(
        searchResults.map(\.bookURL) == [
            "https://markup-list.example.invalid/book/1",
            "https://markup-list.example.invalid/book/2"
        ],
        "Markup search list URLs mismatch"
    )

    let numericWordCountSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Numeric Word Count Source"),
        "bookSourceUrl": .string("https://numeric-word-count.example.invalid/source"),
        "enabled": .bool(true),
        "ruleSearch": .object([
            "bookList": .string("$.items[*]"),
            "name": .string("$.title"),
            "wordCount": .string("$.words")
        ]),
        "ruleBookInfo": .object([
            "name": .string("$.title"),
            "wordCount": .string("$.words")
        ])
    ])
    let numericResponse: JSONValue = .object([
        "items": .array([
            .object([
                "title": .string("Numeric Search Book"),
                "words": .string("12345")
            ])
        ]),
        "title": .string("Numeric Detail Book"),
        "words": .string("120000")
    ])
    let numericResults = try SourceSearchNormalizer().results(source: numericWordCountSource, response: numericResponse)
    try expect(numericResults.first?.wordCount == "1.2万字", "Search numeric word count should match Android formatting")
    let numericInfo = try SourceContentNormalizer().bookInfo(source: numericWordCountSource, response: numericResponse)
    try expect(numericInfo.wordCount == "12万字", "Book info numeric word count should match Android formatting")
    let noisyIntroSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Noisy Intro Source"),
        "bookSourceUrl": .string("https://noisy-intro.example.invalid/source"),
        "enabled": .bool(true),
        "ruleBookInfo": .object([
            "name": .string("$.title"),
            "intro": .string("$.intro")
        ])
    ])
    let noisyIntroInfo = try SourceContentNormalizer().bookInfo(
        source: noisyIntroSource,
        response: .object([
            "title": .string("Noisy Intro Book"),
            "intro": .string("<p>第一段&nbsp;&nbsp;简介</p><br><br><div>第二段</div>\n\n")
        ])
    )
    try expect(
        noisyIntroInfo.intro == "第一段 简介\n第二段",
        "Book info intro should normalize HTML spacing before storage: \(noisyIntroInfo.intro ?? "nil")"
    )

    let pipelineSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Markup Pipeline Source"),
        "bookSourceUrl": .string("https://markup-list.example.invalid/pipeline-source"),
        "enabled": .bool(true),
        "searchUrl": .string("https://markup-list.example.invalid/search?q={key}"),
        "ruleSearch": .object([
            "bookList": .string("@css:li.result"),
            "name": .string("@css:a.title"),
            "author": .string("@css:.author"),
            "bookUrl": .string("@css:a.title@href")
        ])
    ])
    var pipeline = SourcePipeline(transport: MockSourceTransport(responses: [
        "https://markup-list.example.invalid/search?q=markup": SourceResponse(
            headers: ["Content-Type": "text/html; charset=utf-8"],
            bodyString: """
            <ul>
              <li class="result"><a class="title" href="https://markup-list.example.invalid/pipeline/1">Pipeline HTML Book</a><span class="author">Pipeline Author</span></li>
            </ul>
            """
        )
    ]))
    let pipelineResults = try pipeline.search(source: pipelineSource, keyword: "markup")
    try expect(pipelineResults.count == 1, "Pipeline HTML search count mismatch")
    try expect(pipelineResults.first?.name == "Pipeline HTML Book", "Pipeline HTML search name mismatch")
    try expect(pipelineResults.first?.author == "Pipeline Author", "Pipeline HTML search author mismatch")
    try expect(
        pipelineResults.first?.bookURL == "https://markup-list.example.invalid/pipeline/1",
        "Pipeline HTML search URL mismatch"
    )

    let detailFallbackSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Search Detail Fallback Source"),
        "bookSourceUrl": .string("https://detail-fallback.example.invalid/source"),
        "enabled": .bool(true),
        "searchUrl": .string("https://detail-fallback.example.invalid/search?q={key}"),
        "ruleSearch": .object([
            "bookList": .string("@css:.missing")
        ]),
        "ruleBookInfo": .object([
            "name": .string("@css:h1"),
            "author": .string("@css:.author"),
            "kind": .string("@css:.kind"),
            "wordCount": .string("@css:.words"),
            "lastChapter": .string("@css:.latest"),
            "intro": .string("@css:.intro")
        ])
    ])
    var detailFallbackPipeline = SourcePipeline(transport: MockSourceTransport(responses: [
        "https://detail-fallback.example.invalid/search?q=direct": SourceResponse(
            headers: ["Content-Type": "text/html; charset=utf-8"],
            bodyString: """
            <article>
              <h1>Detail Fallback Book</h1>
              <span class="author">Detail Author</span>
              <span class="kind">Mystery</span>
              <span class="words">12万字</span>
              <a class="latest">最新章节</a>
              <p class="intro">Detail intro</p>
            </article>
            """
        )
    ]))
    let detailFallbackResults = try detailFallbackPipeline.search(source: detailFallbackSource, keyword: "direct")
    try expect(detailFallbackResults.count == 1, "Search should parse detail page when list is empty")
    try expect(detailFallbackResults.first?.name == "Detail Fallback Book", "Search detail fallback name mismatch")
    try expect(detailFallbackResults.first?.author == "Detail Author", "Search detail fallback author mismatch")
    try expect(detailFallbackResults.first?.kind == "Mystery", "Search detail fallback kind mismatch")
    try expect(detailFallbackResults.first?.wordCount == "12万字", "Search detail fallback word count mismatch")
    try expect(detailFallbackResults.first?.latestChapterTitle == "最新章节", "Search detail fallback latest mismatch")
    try expect(
        detailFallbackResults.first?.bookURL == "https://detail-fallback.example.invalid/search?q=direct",
        "Search detail fallback should use the search page URL as book URL"
    )

    let patternDetailSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Search Pattern Detail Source"),
        "bookSourceUrl": .string("https://pattern-detail.example.invalid/source"),
        "enabled": .bool(true),
        "searchUrl": .string("https://pattern-detail.example.invalid/book/{key}"),
        "bookUrlPattern": .string("https:" + #"//pattern-detail\.example\.invalid/book/\d+"#),
        "ruleSearch": .object([
            "bookList": .string("@css:.missing"),
            "name": .string("@css:.wrong")
        ]),
        "ruleBookInfo": .object([
            "name": .string("@css:h1"),
            "author": .string("@css:.author")
        ])
    ])
    var patternDetailPipeline = SourcePipeline(transport: MockSourceTransport(responses: [
        "https://pattern-detail.example.invalid/book/42": SourceResponse(
            headers: ["Content-Type": "text/html; charset=utf-8"],
            bodyString: """
            <h1>Pattern Detail Book</h1><span class="author">Pattern Author</span>
            """
        )
    ]))
    let patternDetailResults = try patternDetailPipeline.search(source: patternDetailSource, keyword: "42")
    try expect(patternDetailResults.count == 1, "Search should parse detail page when bookUrlPattern matches")
    try expect(patternDetailResults.first?.name == "Pattern Detail Book", "Search pattern detail name mismatch")
    try expect(patternDetailResults.first?.author == "Pattern Author", "Search pattern detail author mismatch")
    try expect(
        patternDetailResults.first?.bookURL == "https://pattern-detail.example.invalid/book/42",
        "Search pattern detail should keep matched detail URL"
    )
    try expect(
        patternDetailResults.first?.infoHTML?.contains("Pattern Detail Book") == true,
        "Search pattern detail should keep Android infoHtml cache"
    )

    let tocSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Markup TOC Source"),
        "bookSourceUrl": .string("https://markup-list.example.invalid/toc-source"),
        "enabled": .bool(true),
        "ruleToc": .object([
            "chapterList": .string("-//li[contains(@class,'chapter')]"),
            "chapterName": .string("@css:a"),
            "chapterUrl": .string("@css:a@href")
        ])
    ])
    let tocHTML = JSONValue.string("""
    <ol>
      <li class="chapter"><a href="https://markup-list.example.invalid/chapter/1">Chapter One</a></li>
      <li class="chapter"><a href="https://markup-list.example.invalid/chapter/2">Chapter Two</a></li>
    </ol>
    """)
    let chapters = try SourceContentNormalizer().chapters(source: tocSource, response: tocHTML)
    try expect(chapters.map(\.title) == ["Chapter Two", "Chapter One"], "Markup TOC titles mismatch")
    try expect(
        chapters.map(\.url) == [
            "https://markup-list.example.invalid/chapter/2",
            "https://markup-list.example.invalid/chapter/1"
        ],
        "Markup TOC URLs mismatch"
    )
    try expect(chapters.map(\.order) == [0, 1], "Markup TOC order mismatch")

    let exploreSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Markup Explore Source"),
        "bookSourceUrl": .string("https://markup-list.example.invalid/explore-source"),
        "enabled": .bool(true),
        "ruleExplore": .object([
            "exploreList": .string("@css:article.card"),
            "title": .string("@css:h3.title"),
            "url": .string("@css:a.detail@href"),
            "kind": .string("@css:.kind"),
            "coverUrl": .string("@css:img.cover@src"),
            "intro": .string("@css:p.intro##\\s+## "),
            "itemStyle": .string("@css:.style")
        ])
    ])
    let exploreHTML = JSONValue.string("""
    <section>
      <article class="card"><a class="detail" href="https://markup-list.example.invalid/explore/1"><h3 class="title">Explore One</h3></a><span class="kind">Hot</span><img class="cover" src="https://markup-list.example.invalid/cover-1.jpg"></img><p class="intro">Intro   one</p><span class="style">cover</span></article>
      <article class="card"><a class="detail" href="https://markup-list.example.invalid/explore/2"><h3 class="title">Explore Two</h3></a><span class="kind">New</span><img class="cover" src="https://markup-list.example.invalid/cover-2.jpg"></img><p class="intro">Intro   two</p><span class="style">list</span></article>
    </section>
    """)
    let explorePage = try SourceExploreNormalizer().page(source: exploreSource, response: exploreHTML)
    try expect(explorePage.items.map(\.title) == ["Explore One", "Explore Two"], "Markup explore titles mismatch")
    try expect(explorePage.items.map(\.kind) == ["Hot", "New"], "Markup explore kinds mismatch")
    try expect(explorePage.items.map(\.intro) == ["Intro one", "Intro two"], "Markup explore intro cleanup mismatch")
    try expect(explorePage.items.map(\.style) == ["cover", "list"], "Markup explore styles mismatch")
    try expect(
        explorePage.items.map(\.coverURL) == [
            "https://markup-list.example.invalid/cover-1.jpg",
            "https://markup-list.example.invalid/cover-2.jpg"
        ],
        "Markup explore covers mismatch"
    )
}

func sourceCoordinatorGoldenSummary(input: JSONValue) throws -> JSONValue {
    guard
        let object = input.objectValue,
        let keyword = object["keyword"]?.stringValue,
        let sourceValues = object["sources"]?.arrayValue
    else {
        throw SmokeTestError.failed("Invalid source coordinator golden input")
    }

    let sources = try bookSourceEnvelopes(from: sourceValues, context: "source coordinator")
    let responses = try sourceResponses(from: object["mockResponses"]?.objectValue ?? [:], context: "source coordinator")
    let options = sourceSearchOptions(from: object["options"]?.objectValue ?? [:])

    var coordinator = SourceSearchCoordinator(pipeline: SourcePipeline(transport: MockSourceTransport(responses: responses)))
    let batch = coordinator.search(sources: sources, keyword: keyword, options: options)

    return .object([
        "hits": .array(batch.hits.map(sourceSearchHitGoldenSummary)),
        "failures": .array(batch.failures.map(sourceFailureGoldenSummary)),
        "skippedSourceIDs": .array(batch.skippedSourceIDs.map { .string($0) }),
        "capturedRequests": .array(coordinator.pipeline.transport.capturedRequests.map(sourceRequestGoldenSummary))
    ])
}

func bookSourceEnvelopes(from values: [JSONValue], context: String) throws -> [BookSourceEnvelope] {
    try values.map { value -> BookSourceEnvelope in
        guard let raw = value.objectValue else {
            throw SmokeTestError.failed("Invalid \(context) source")
        }
        return BookSourceEnvelope(raw: raw)
    }
}

func sourceResponses(from values: [String: JSONValue], context: String) throws -> [String: SourceResponse] {
    try values.reduce(into: [String: SourceResponse]()) { result, item in
        guard let responseObject = item.value.objectValue else {
            throw SmokeTestError.failed("Invalid \(context) mock response")
        }
        let statusCode = Int(responseObject["statusCode"]?.numberValue ?? 200)
        let headers = responseObject["headers"]?.objectValue?.compactMapValues(\.textValue) ?? [:]
        let charset = responseObject["charset"]?.stringValue ?? "utf-8"
        let body: Data
        if let rawBody = responseObject["rawBody"]?.stringValue {
            body = Data(rawBody.utf8)
        } else {
            body = try RoundTrip.encodeValue(responseObject["body"] ?? .object([:]))
        }
        result[item.key] = SourceResponse(statusCode: statusCode, headers: headers, body: body, charset: charset)
    }
}

func sourceSearchOptions(from object: [String: JSONValue]) -> SourceSearchOptions {
    SourceSearchOptions(
        page: Int(object["page"]?.numberValue ?? 1),
        enabledOnly: object["enabledOnly"]?.boolValue ?? true,
        groups: Set(object["groups"]?.arrayValue?.compactMap(\.stringValue) ?? []),
        deduplicatesResults: object["deduplicatesResults"]?.boolValue ?? false,
        sortMode: object["sortMode"]?.stringValue.flatMap(SourceSearchSortMode.init(rawValue:)) ?? .sourceOrder,
        precisionSearch: object["precisionSearch"]?.boolValue ?? false
    )
}

func sourceSearchHitGoldenSummary(_ hit: SourceSearchHit) -> JSONValue {
    .object([
        "sourceID": .string(hit.sourceID),
        "sourceName": hit.sourceName.map(JSONValue.string) ?? .null,
        "sourceGroup": hit.sourceGroup.map(JSONValue.string) ?? .null,
        "sourceOrder": .number(Double(hit.sourceOrder)),
        "resultOrder": .number(Double(hit.resultOrder)),
        "name": .string(hit.result.name),
        "author": hit.result.author.map(JSONValue.string) ?? .null,
        "kind": hit.result.kind.map(JSONValue.string) ?? .null,
        "bookURL": hit.result.bookURL.map(JSONValue.string) ?? .null
    ])
}

func sourceFailureGoldenSummary(_ failure: SourceFailure) -> JSONValue {
    .object([
        "sourceID": .string(failure.sourceID),
        "sourceName": failure.sourceName.map(JSONValue.string) ?? .null,
        "message": .string(failure.message),
        "statusCode": failure.statusCode.map { .number(Double($0)) } ?? .null,
        "kind": .string(failure.kind.rawValue)
    ])
}

func sourceRequestGoldenSummary(_ request: SourceRequest) -> JSONValue {
    .object([
        "method": .string(request.method),
        "url": .string(request.url),
        "headers": .object(request.headers.reduce(into: [String: JSONValue]()) { result, item in
            result[item.key] = .string(item.value)
        }),
        "body": request.body.map(JSONValue.string) ?? .null,
        "charset": .string(request.charset)
    ])
}

func testSourceCoordinatorGoldenFixture() throws {
    let fixture = try RoundTrip.decodeObject(fixtureData("source-coordinator.seed", subdirectory: "Fixtures/golden"))
    guard let input = fixture["input"], let expected = fixture["androidExpected"] else {
        throw SmokeTestError.failed("Invalid source coordinator golden fixture")
    }

    let actual = try sourceCoordinatorGoldenSummary(input: input)
    try expect(
        CompatibilityGoldenSuite().diff(expected: expected, actual: actual, kind: .field).isEmpty,
        "Source coordinator golden fixture should not report diff"
    )
}

func testRuleOperatorGoldenFixture() throws {
    let source = try BookSourceEnvelope(data: fixtureData("book-source-rules.seed"))
    let fixture = try RoundTrip.decodeObject(fixtureData("source-search-operators.seed", subdirectory: "Fixtures/golden"))
    guard
        let input = fixture["input"]?.objectValue,
        let keyword = input["keyword"]?.stringValue,
        let mockResponse = input["mockResponse"],
        let expected = fixture["androidExpected"]?.objectValue,
        let expectedResults = expected["results"]?.arrayValue,
        let expectedFirst = expectedResults.first?.objectValue
    else {
        throw SmokeTestError.failed("Invalid source search operators golden fixture")
    }

    let results = try SourceSearchNormalizer().results(
        source: source,
        response: mockResponse,
        context: RuleContext(variables: ["keyword": keyword, "key": keyword])
    )

    try expect(results.count == expectedResults.count, "Operator result count mismatch")
    try expect(results.first?.name == expectedFirst["name"]?.stringValue, "Fallback operator mismatch")
    try expect(
        results.first?.author == expectedFirst["author"]?.stringValue,
        "Concat/replace operator mismatch: actual=\(results.first?.author ?? "nil") expected=\(expectedFirst["author"]?.stringValue ?? "nil")"
    )
    try expect(results.first?.kind == expectedFirst["kind"]?.stringValue, "Template variable operator mismatch")
}

func testRuleTokenizerAST() throws {
    let tokenizer = RuleTokenizer()
    let ast = tokenizer.parse(
        "$.missing||$.title##\\s+## &&{{suffix}}",
        context: RuleContext(variables: ["suffix": "tail"])
    )
    let encoded = try JSONEncoder().encode(ast)
    let decoded = try JSONDecoder().decode(RuleAST.self, from: encoded)

    try expect(decoded == ast, "RuleAST did not round-trip")
    try expect(ast.fallbacks.count == 2, "RuleAST fallback count mismatch")
    try expect(ast.fallbacks[0].atoms.first?.expression.kind == .jsonPath, "RuleAST JSONPath kind mismatch")
    try expect(ast.fallbacks[1].atoms.count == 2, "RuleAST concat atom count mismatch")
    try expect(ast.fallbacks[1].atoms[0].filters.first?.pattern == "\\s+", "RuleAST replacement pattern mismatch")
    try expect(ast.fallbacks[1].atoms[0].filters.first?.replacement == " ", "RuleAST replacement value mismatch")
    try expect(ast.fallbacks[1].atoms[1].expression.raw == "tail", "RuleAST template rendering mismatch")
    try expect(ast.parserKinds.contains(.defaultRule), "RuleAST parser kind list mismatch")

    let nestedOperatorAST = tokenizer.parse("$['pipe||key']||$['concat&&key']&&tail")
    try expect(nestedOperatorAST.fallbacks.count == 2, "RuleAST nested operator fallback count mismatch")
    try expect(
        nestedOperatorAST.fallbacks[0].atoms.first?.expression.raw == "$['pipe||key']",
        "RuleAST should not split fallback markers inside JSONPath bracket keys"
    )
    try expect(nestedOperatorAST.fallbacks[1].atoms.count == 2, "RuleAST top-level concat count mismatch")
    try expect(
        nestedOperatorAST.fallbacks[1].atoms[0].expression.raw == "$['concat&&key']",
        "RuleAST concat marker bracket key mismatch"
    )
    try expect(nestedOperatorAST.fallbacks[1].atoms[1].expression.raw == "tail", "RuleAST top-level concat tail mismatch")

    let replacementAST = tokenizer.parse("$['hash##title']##Value##Replacement")
    try expect(
        replacementAST.fallbacks.first?.atoms.first?.expression.raw == "$['hash##title']",
        "RuleAST should not split replacement markers inside JSONPath bracket keys"
    )
    try expect(
        replacementAST.fallbacks.first?.atoms.first?.filters == [
            RuleReplacementFilter(pattern: "Value", replacement: "Replacement")
        ],
        "RuleAST nested replacement filters mismatch"
    )
}

func testRuleOperatorsExpandedGoldenFixture() throws {
    let fixture = try RoundTrip.decodeObject(fixtureData("rule-operators-expanded.seed", subdirectory: "Fixtures/golden"))
    guard
        let input = fixture["input"]?.objectValue,
        let root = input["json"],
        let variables = input["variables"]?.objectValue,
        let page = input["page"]?.numberValue,
        let expected = fixture["androidExpected"]?.objectValue,
        let rules = expected["rules"]?.arrayValue
    else {
        throw SmokeTestError.failed("Invalid expanded rule operators golden fixture")
    }

    let context = RuleContext(
        variables: variables.compactMapValues(\.stringValue),
        page: Int(page)
    )
    let evaluator = RuleEvaluator()

    for item in rules {
        guard
            let object = item.objectValue,
            let rule = object["rule"]?.stringValue,
            let expectedValues = object["values"]?.arrayValue?.compactMap(\.stringValue)
        else {
            throw SmokeTestError.failed("Invalid expanded rule operator")
        }
        let actualValues = try evaluator.strings(in: root, rule: rule, context: context)
        try expect(
            actualValues == expectedValues,
            "Expanded rule operator mismatch for \(rule): expected \(expectedValues), actual \(actualValues)"
        )
    }
}

func testRulePutGetGoldenFixture() throws {
    let fixture = try RoundTrip.decodeObject(fixtureData("rule-put-get.seed", subdirectory: "Fixtures/golden"))
    guard
        let input = fixture["input"]?.objectValue,
        let root = input["json"],
        let expected = fixture["androidExpected"]?.objectValue,
        let rules = expected["rules"]?.arrayValue
    else {
        throw SmokeTestError.failed("Invalid @put/@get golden fixture")
    }

    let context = RuleContext()
    let evaluator = RuleEvaluator()

    for item in rules {
        guard
            let object = item.objectValue,
            let rule = object["rule"]?.stringValue,
            let expectedValues = object["values"]?.arrayValue?.compactMap(\.stringValue)
        else {
            throw SmokeTestError.failed("Invalid @put/@get golden rule")
        }

        let actualValues = try evaluator.strings(in: root, rule: rule, context: context)
        try expect(actualValues == expectedValues, "@put/@get golden mismatch for \(rule)")
    }

    try expect(context.get("marker") == "chapter-42", "@put did not persist marker in context")
    try expect(context.get("title") == "Synthetic Book", "@put did not persist title in context")

    let encoded = try JSONEncoder().encode(context)
    let decoded = try JSONDecoder().decode(RuleContext.self, from: encoded)
    try expect(decoded == context, "RuleContext stored variables did not round-trip")
}

func testRegexRuleGoldenFixture() throws {
    let source = try BookSourceEnvelope(data: fixtureData("book-source-regex.seed"))
    let fixture = try RoundTrip.decodeObject(fixtureData("source-search-regex.seed", subdirectory: "Fixtures/golden"))
    guard
        let input = fixture["input"]?.objectValue,
        let mockResponse = input["mockResponse"],
        let expected = fixture["androidExpected"]?.objectValue,
        let expectedResults = expected["results"]?.arrayValue,
        let expectedFirst = expectedResults.first?.objectValue
    else {
        throw SmokeTestError.failed("Invalid source search regex golden fixture")
    }

    let direct = try RuleEvaluator().strings(in: .string("Book: Direct Regex"), rule: "regex:Book: (.+)")
    let results = try SourceSearchNormalizer().results(source: source, response: mockResponse)

    try expect(direct == ["Direct Regex"], "Direct regex rule mismatch")
    try expect(results.count == expectedResults.count, "Regex result count mismatch")
    try expect(results.first?.name == expectedFirst["name"]?.stringValue, "Regex name mismatch")
    try expect(results.first?.author == nil, "Regex author should be absent")
}

func testCssAndXpathRuleSubset() throws {
    let markup = """
    <html>
      <body>
        <div class="title">CSS Synthetic Book</div>
        <article class="title featured">CSS Tagged Synthetic Book</article>
        <span class="author">XPath Fixture Author</span>
        <p id="intro">Synthetic intro</p>
        <p id="spaced">  Spaced <b>Synthetic</b>   Title </p>
        <div id="body"><p>Line <b>One</b></p></div>
        <a class="detail" href="https://markup.example.invalid/book/1">Detail</a>
        <a class="detail featured" data-role="primary" href="https://markup.example.invalid/book/2">Primary</a>
        <h2 id="page-title">裸 CSS 标题</h2>
        <a href="/author/synthetic">裸 CSS 作者</a>
        <a id="newch">裸 CSS 最新章节</a>
        <a href="/cate/urban">都市人生</a>
        <div class="face-info-title">旧式 class 标题</div>
        <div class="v-words flex">阅友小说</div>
        <div class="chapter-entrance flex-item">都市人生</div>
        <section data-kind="summary">Attribute selector text</section>
        <img id="cover" src="https://markup.example.invalid/cover.jpg" />
      </body>
    </html>
    """
    let evaluator = RuleEvaluator()

    let cssTitle = try evaluator.strings(in: .string(markup), rule: "@css:.title")
    let cssIntro = try evaluator.strings(in: .string(markup), rule: "@css:#intro")
    let cssTaggedID = try evaluator.strings(in: .string(markup), rule: "@css:p#intro")
    let cssHref = try evaluator.strings(in: .string(markup), rule: "@css:.detail@href")
    let cssExplicitText = try evaluator.strings(in: .string(markup), rule: "@css:#body@text")
    let cssInnerHTML = try evaluator.strings(in: .string(markup), rule: "@css:#body@html")
    let cssOuterHTML = try evaluator.strings(in: .string(markup), rule: "@css:#body@outerHtml")
    let cssTagged = try evaluator.strings(in: .string(markup), rule: "@css:article.title")
    let cssAttributePredicate = try evaluator.strings(
        in: .string(markup),
        rule: "@css:a[data-role='primary']@href"
    )
    let bareCSSTitle = try evaluator.strings(in: .string(markup), rule: "h2#page-title@text")
    let bareCSSAuthor = try evaluator.strings(in: .string(markup), rule: #"a[href*="author"]@text"#)
    let bareCSSLatest = try evaluator.strings(in: .string(markup), rule: "a#newch@text")
    let bareCSSCategory = try evaluator.strings(in: .string(markup), rule: #"a[href^="/cate/"]@text"#)
    let legacyClassTitle = try evaluator.strings(in: .string(markup), rule: "class.face-info-title@text")
    let legacyClassIndexed = try evaluator.strings(in: .string(markup), rule: "class.v-words flex.0@text")
    let legacyClassMulti = try evaluator.strings(in: .string(markup), rule: "class.chapter-entrance flex-item@text")
    let cssAttributeExists = try evaluator.strings(in: .string(markup), rule: "@css:section[data-kind]")
    let cssUppercasePrefix = try evaluator.strings(in: .string(markup), rule: "@CSS:article.title")
    let cssNotFeatured = try evaluator.strings(in: .string(markup), rule: "@css:a.detail:not(.featured)@href")
    let xpathAuthor = try evaluator.strings(in: .string(markup), rule: "//span[@class='author']")
    let xpathCover = try evaluator.strings(in: .string(markup), rule: "//img[@id='cover']/@src")
    let xpathInnerHTML = try evaluator.strings(in: .string(markup), rule: "//div[@id='body']/@html")
    let xpathOuterHTML = try evaluator.strings(in: .string(markup), rule: "//div[@id='body']/@outerHtml")
    let xpathContains = try evaluator.strings(in: .string(markup), rule: "//a[contains(@class,'featured')]/@href")
    let xpathStartsWith = try evaluator.strings(in: .string(markup), rule: "//section[starts-with(@data-kind,'sum')]")
    let xpathNormalizeSpace = try evaluator.strings(in: .string(markup), rule: "normalize-space(//p[@id='spaced'])")
    let xpathNormalizePredicate = try evaluator.strings(
        in: .string(markup),
        rule: "//p[normalize-space()='Spaced Synthetic Title']"
    )
    let xpathNormalizeContainsPredicate = try evaluator.strings(
        in: .string(markup),
        rule: "//p[contains(normalize-space(),'Synthetic Title')]"
    )
    let xpathPrefixed = try evaluator.strings(in: .string(markup), rule: "@XPath://span[@class='author']")

    try expect(RuleExpression.detectKind("@css:.title") == .css, "CSS rule kind mismatch")
    try expect(RuleExpression.detectKind("@CSS:.title") == .css, "uppercase CSS rule kind mismatch")
    try expect(RuleExpression.detectKind("h2#page-title@text") == .css, "bare CSS id rule kind mismatch")
    try expect(RuleExpression.detectKind(#"a[href*="author"]@text"#) == .css, "bare CSS attribute rule kind mismatch")
    try expect(RuleExpression.detectKind("class.face-info-title@text") == .css, "legacy class rule kind mismatch")
    try expect(RuleExpression.detectKind("@Json:$.items") == .jsonPath, "prefixed JSON rule kind mismatch")
    try expect(RuleExpression.detectKind("@@$.items") == .defaultRule, "escaped default rule kind mismatch")
    try expect(RuleExpression.normalizedRule("@@$.items") == "$.items", "escaped default rule normalization mismatch")
    try expect(RuleExpression.detectKind("//span") == .xpath, "XPath rule kind mismatch")
    try expect(RuleExpression.detectKind("@XPath://span") == .xpath, "prefixed XPath rule kind mismatch")
    try expect(
        RuleExpression.detectKind("normalize-space(//span)") == .xpath,
        "XPath normalize-space kind mismatch"
    )
    try expect(
        cssTitle == ["CSS Synthetic Book", "CSS Tagged Synthetic Book"],
        "CSS class extraction mismatch"
    )
    try expect(cssIntro == ["Synthetic intro"], "CSS id extraction mismatch")
    try expect(cssTaggedID == ["Synthetic intro"], "CSS tag#id extraction mismatch")
    try expect(
        cssHref == ["https://markup.example.invalid/book/1", "https://markup.example.invalid/book/2"],
        "CSS attribute extraction mismatch"
    )
    try expect(cssExplicitText == ["Line One"], "CSS explicit text extraction mismatch")
    try expect(cssInnerHTML == ["<p>Line <b>One</b></p>"], "CSS inner HTML extraction mismatch")
    try expect(
        cssOuterHTML == ["<div id=\"body\"><p>Line <b>One</b></p></div>"],
        "CSS outer HTML extraction mismatch"
    )
    try expect(cssTagged == ["CSS Tagged Synthetic Book"], "CSS tag.class extraction mismatch")
    try expect(
        cssAttributePredicate == ["https://markup.example.invalid/book/2"],
        "CSS attribute predicate extraction mismatch"
    )
    try expect(bareCSSTitle == ["裸 CSS 标题"], "bare CSS id extraction mismatch")
    try expect(bareCSSAuthor == ["裸 CSS 作者"], "bare CSS contains-attribute extraction mismatch")
    try expect(bareCSSLatest == ["裸 CSS 最新章节"], "bare CSS latest chapter extraction mismatch")
    try expect(bareCSSCategory == ["都市人生"], "bare CSS prefix-attribute extraction mismatch")
    try expect(legacyClassTitle == ["旧式 class 标题"], "legacy class selector extraction mismatch")
    try expect(legacyClassIndexed == ["阅友小说"], "legacy class indexed selector extraction mismatch")
    try expect(legacyClassMulti == ["都市人生"], "legacy class multi-name selector extraction mismatch")
    try expect(cssAttributeExists == ["Attribute selector text"], "CSS attribute existence extraction mismatch")
    try expect(cssUppercasePrefix == ["CSS Tagged Synthetic Book"], "uppercase CSS prefix extraction mismatch")
    try expect(
        cssNotFeatured == ["https://markup.example.invalid/book/1"],
        "CSS :not(...) extraction mismatch"
    )
    try expect(xpathAuthor == ["XPath Fixture Author"], "XPath class extraction mismatch")
    try expect(xpathCover == ["https://markup.example.invalid/cover.jpg"], "XPath attribute extraction mismatch")
    try expect(xpathInnerHTML == ["<p>Line <b>One</b></p>"], "XPath inner HTML extraction mismatch")
    try expect(
        xpathOuterHTML == ["<div id=\"body\"><p>Line <b>One</b></p></div>"],
        "XPath outer HTML extraction mismatch"
    )
    try expect(
        xpathContains == ["https://markup.example.invalid/book/2"],
        "XPath contains(@class) attribute extraction mismatch"
    )
    try expect(xpathStartsWith == ["Attribute selector text"], "XPath starts-with(@attr) mismatch")
    try expect(
        xpathNormalizeSpace == ["Spaced Synthetic Title"],
        "XPath normalize-space output mismatch: \(xpathNormalizeSpace)"
    )
    try expect(
        xpathNormalizePredicate == ["Spaced Synthetic Title"],
        "XPath normalize-space predicate mismatch: \(xpathNormalizePredicate)"
    )
    try expect(
        xpathNormalizeContainsPredicate == ["Spaced Synthetic Title"],
        "XPath contains(normalize-space()) predicate mismatch"
    )
    try expect(xpathPrefixed == ["XPath Fixture Author"], "prefixed XPath extraction mismatch")
}

func testJSONPathExpandedSubset() throws {
    let root: JSONValue = .object([
        "items": .array([
            .object([
                "title": .string("First Synthetic"),
                "kind": .string("book"),
                "rank": .number(1),
                "enabled": .bool(true)
            ]),
            .object([
                "title": .string("Second Synthetic"),
                "kind": .string("comic"),
                "rank": .number(2),
                "enabled": .bool(false)
            ]),
            .object([
                "title": .string("Third Synthetic"),
                "kind": .string("book"),
                "rank": .number(3)
            ])
        ]),
        "meta-data": .object([
            "display.title": .string("Bracket Synthetic"),
            "quote'value": .string("Escaped Quote Synthetic")
        ]),
        "nested": .object([
            "sections": .array([
                .object(["name": .string("Section One")]),
                .object(["name": .string("Section Two")])
            ])
        ])
    ])
    let rootArray: JSONValue = .array([
        .object(["title": .string("Root First")]),
        .object(["title": .string("Root Second")])
    ])
    let listRoot: JSONValue = .object([
        "data": .object([
            "chapterlist": .array([
                .object(["title": .string("Empty Selector Chapter")])
            ]),
            "chapters": .array([
                .object(["title": .string("Fallback Chapter")])
            ])
        ])
    ])
    let evaluator = RuleEvaluator()
    let listEvaluator = SourceListRuleEvaluator()

    let wildcard = try evaluator.strings(in: root, rule: "$.items[*].title")
    let indexed = try evaluator.strings(in: root, rule: "$.items[1].title")
    let negativeIndexed = try evaluator.strings(in: root, rule: "$.items[-1].title")
    let unionIndexed = try evaluator.strings(in: root, rule: "$.items[0,2].title")
    let filteredKind = try evaluator.strings(in: root, rule: "$.items[?(@.kind=='book')].title")
    let filteredBracketKind = try evaluator.strings(in: root, rule: "$.items[?(@['kind']!='comic')].title")
    let filteredRank = try evaluator.strings(in: root, rule: "$.items[?(@.rank>=2)].title")
    let filteredTruthy = try evaluator.strings(in: root, rule: "$.items[?(@.enabled)].title")
    let prefixedJson = try evaluator.strings(in: root, rule: "@Json:$.items[0].title")
    let bracketIndexed = try evaluator.strings(in: root, rule: "$['items'][2]['title']")
    let bracketDottedKey = try evaluator.strings(in: root, rule: "$[\"meta-data\"]['display.title']")
    let bracketEscapedQuote = try evaluator.strings(in: root, rule: "$['meta-data']['quote\\'value']")
    let bracketUnionKeys = try evaluator.strings(
        in: root,
        rule: "$['meta-data']['display.title','quote\\'value']"
    )
    let dottedBracketKey = try evaluator.strings(in: root, rule: "$.nested['sections'][1].name")
    let escapedDefault = try evaluator.strings(in: root, rule: "@@$.items[0].title")
    let escapedPrefixedDefault = try evaluator.strings(in: root, rule: "@@@Json:$.items[0].title")
    let rootIndexed = try evaluator.strings(in: rootArray, rule: "$[0].title")
    let prefixedRootJson = try evaluator.strings(in: rootArray, rule: "@JSON:$[1].title")
    let emptyArraySelector = try evaluator.strings(in: listRoot, rule: "$.data.chapterlist[].title")
    let singleArrayList = try listEvaluator.values(in: listRoot, rule: "$.data.chapterlist")
    let fallbackList = try listEvaluator.values(
        in: listRoot,
        rule: "$.data[*]||$.data.items[*]||$.data.list[*]||$.data.chapterlist[]||$.data.chapterList[*]||$.data.chapters[*]"
    )

    try expect(RuleExpression.detectKind("$[0].title") == .jsonPath, "Root array JSONPath kind mismatch")
    try expect(wildcard == ["First Synthetic", "Second Synthetic", "Third Synthetic"], "JSONPath wildcard field mismatch")
    try expect(indexed == ["Second Synthetic"], "JSONPath array index mismatch")
    try expect(negativeIndexed == ["Third Synthetic"], "JSONPath negative array index mismatch")
    try expect(unionIndexed == ["First Synthetic", "Third Synthetic"], "JSONPath array union index mismatch")
    try expect(
        filteredKind == ["First Synthetic", "Third Synthetic"],
        "JSONPath equality filter mismatch"
    )
    try expect(
        filteredBracketKind == ["First Synthetic", "Third Synthetic"],
        "JSONPath bracket-key inequality filter mismatch"
    )
    try expect(
        filteredRank == ["Second Synthetic", "Third Synthetic"],
        "JSONPath numeric comparison filter mismatch"
    )
    try expect(filteredTruthy == ["First Synthetic"], "JSONPath truthy filter mismatch")
    try expect(prefixedJson == ["First Synthetic"], "Prefixed JSONPath field mismatch")
    try expect(bracketIndexed == ["Third Synthetic"], "JSONPath bracket key/index mismatch")
    try expect(bracketDottedKey == ["Bracket Synthetic"], "JSONPath bracket dotted key mismatch")
    try expect(bracketEscapedQuote == ["Escaped Quote Synthetic"], "JSONPath bracket escaped quote key mismatch")
    try expect(
        bracketUnionKeys == ["Bracket Synthetic", "Escaped Quote Synthetic"],
        "JSONPath bracket union key mismatch"
    )
    try expect(dottedBracketKey == ["Section Two"], "JSONPath dot bracket key mismatch")
    try expect(escapedDefault == ["$.items[0].title"], "Escaped default JSONPath mismatch")
    try expect(escapedPrefixedDefault == ["@Json:$.items[0].title"], "Escaped prefixed default mismatch")
    try expect(rootIndexed == ["Root First"], "JSONPath root array index mismatch")
    try expect(prefixedRootJson == ["Root Second"], "Prefixed root array JSONPath mismatch")
    try expect(emptyArraySelector == ["Empty Selector Chapter"], "JSONPath empty array selector mismatch")
    try expect(
        singleArrayList.compactMap { $0.objectValue?["title"]?.stringValue } == ["Empty Selector Chapter"],
        "Source list single array JSONPath mismatch"
    )
    try expect(
        fallbackList.compactMap { $0.objectValue?["title"]?.stringValue } == ["Empty Selector Chapter"],
        "Source list fallback JSONPath mismatch"
    )
}

func testParserSubsetGoldenFixture() throws {
    let fixture = try RoundTrip.decodeObject(fixtureData("parser-subset.seed", subdirectory: "Fixtures/golden"))
    guard
        let input = fixture["input"]?.objectValue,
        let expected = fixture["androidExpected"]?.objectValue,
        let rules = expected["rules"]?.arrayValue
    else {
        throw SmokeTestError.failed("Invalid parser subset golden fixture")
    }

    let evaluator = RuleEvaluator()
    for item in rules {
        guard
            let object = item.objectValue,
            let rootName = object["root"]?.stringValue,
            let rule = object["rule"]?.stringValue,
            let expectedValues = object["values"]?.arrayValue?.compactMap(\.stringValue),
            let root = input[rootName]
        else {
            throw SmokeTestError.failed("Invalid parser subset golden rule")
        }

        let actualValues = try evaluator.strings(in: root, rule: rule)
        try expect(actualValues == expectedValues, "Parser subset golden mismatch for \(rule)")
    }
}

func testJavaScriptShimGoldenFixture() throws {
    let fixture = try RoundTrip.decodeObject(fixtureData("javascript-shim.seed", subdirectory: "Fixtures/golden"))
    guard
        let input = fixture["input"]?.objectValue,
        let root = input["json"],
        let variables = input["variables"]?.objectValue,
        let expected = fixture["androidExpected"]?.objectValue,
        let rules = expected["rules"]?.arrayValue,
        let expectedStoredVariables = expected["storedVariables"]?.objectValue?.compactMapValues(\.stringValue),
        let blockedRules = expected["blockedRules"]?.arrayValue?.compactMap(\.stringValue)
    else {
        throw SmokeTestError.failed("Invalid JavaScript shim golden fixture")
    }

    let context = RuleContext(variables: variables.compactMapValues(\.stringValue))
    let evaluator = RuleEvaluator()
    let sandbox = JavaScriptRuleSandbox()

    for item in rules {
        guard
            let object = item.objectValue,
            let rule = object["rule"]?.stringValue,
            let expectedValues = object["values"]?.arrayValue?.compactMap(\.stringValue)
        else {
            throw SmokeTestError.failed("Invalid JavaScript shim golden rule")
        }
        let actualValues = try evaluator.strings(in: root, rule: rule, context: context)
        try expect(actualValues == expectedValues, "JavaScript shim golden mismatch for \(rule)")
    }
    try expect(
        context.storedVariables == expectedStoredVariables,
        "JavaScript shim stored variables mismatch"
    )
    let sourceContext = RuleContext(variables: ["sourceVariable": "source-region"])
    let sourceValues = try evaluator.strings(
        in: root,
        rule: "js:source.getVariable() + ' ' + input.title",
        context: sourceContext
    )
    try expect(
        sourceValues == ["source-region Synthetic JS"],
        "JavaScript shim source.getVariable mismatch"
    )
    let chapterContext = RuleContext(
        variables: ["title": "章节标题"],
        storedVariables: [
            "token": "book-token",
            "chapterVariable.token": "chapter-token"
        ]
    )
    let chapterValues = try sandbox.strings(
        script: "js:chapter.title + ':' + chapter.getVariable('token') + ':' + java.get('token') + ':' + book.getVariable('token')",
        input: root,
        context: chapterContext
    )
    try expect(
        chapterValues == ["章节标题:chapter-token:chapter-token:book-token"],
        "JavaScript shim chapter variable fallback mismatch"
    )
    let loggedResult = try sandbox.evaluateResult(
        script: #"js:java.log("java-log"); log("global-log"); console.log("console", {value: 1}); "done""#,
        input: root
    )
    try expect(loggedResult.value == .string("done"), "JavaScript shim logged result mismatch")
    try expect(
        loggedResult.logs == ["java-log", "global-log", #"console {"value":1}"#],
        "JavaScript shim should collect java.log/global log/console.log output"
    )

    let jsoupHTML = #"<article><p>Visible</p><aside class="articleHide">Hidden</aside></article>"#
    let cleanedHTML = try sandbox.strings(
        script: #"js:doc=org.jsoup.Jsoup.parse(result); doc.select(".articleHide").remove(); doc"#,
        input: .string(jsoupHTML),
        context: context
    )
    try expect(
        cleanedHTML == ["<article><p>Visible</p></article>"],
        "JavaScript shim org.jsoup remove mismatch"
    )
    let implicitAssignment = try sandbox.strings(
        script: "js:doc='implicit'; doc",
        input: root,
        context: context
    )
    try expect(implicitAssignment == ["implicit"], "JavaScript shim should allow Legado-style implicit globals")
    let putReturnContext = RuleContext()
    let putReturn = try sandbox.strings(
        script: "js:java.put('savedKey', 'savedValue')",
        input: root,
        context: putReturnContext
    )
    try expect(putReturn == ["savedValue"], "JavaScript shim java.put should return stored value like Android")
    try expect(
        putReturnContext.storedVariables["savedKey"] == "savedValue",
        "JavaScript shim java.put should persist stored value"
    )
    let blockJavaScript = try evaluator.strings(
        in: .string(#"<a href="/book/42">cover</a>"#),
        rule: #"a@href<js>'https://img.example.invalid' + result + '.jpg'</js>"#
    )
    try expect(
        blockJavaScript == ["https://img.example.invalid/book/42.jpg"],
        "Rule evaluator should pipe CSS output into <js> block"
    )
    let blockJSONPath = try evaluator.strings(
        in: .string(#"{"data":"第一章"}"#),
        rule: #"<js>JSON.stringify({chapters:[{title: java.getString('$.data')}]})</js>$.chapters[*].title"#
    )
    try expect(
        blockJSONPath == ["第一章"],
        "Rule evaluator should pipe <js> JSON output into JSONPath"
    )

    let formAction = try sandbox.strings(
        script: #"js:org.jsoup.Jsoup.parse(result).select("form[name=search]").attr("action")"#,
        input: .string(#"<form name="search" action="/search.php"><input name="key"></form>"#),
        context: context
    )
    try expect(formAction == ["/search.php"], "JavaScript shim org.jsoup attr mismatch")

    let decodedContent = try sandbox.strings(
        script: #"""
        js:
        var doc = org.jsoup.Jsoup.parse(result);
        var scripts = doc.select('script');
        var encoded = scripts.get(0).data().match(/qsbs\.bb\('([^']+)'\)/)[1];
        var bytes = Packages.java.util.Base64.getDecoder().decode(encoded);
        String(new Packages.java.lang.String(bytes, 'UTF-8'));
        """#,
        input: .string(#"<html><script>qsbs.bb('5L2g5aW9')</script></html>"#),
        context: context
    )
    try expect(decodedContent == ["你好"], "JavaScript shim Packages Base64/String mismatch: \(decodedContent)")

    let globalPackagesContent = try sandbox.strings(
        script: #"""
        js:
        var decode = new Function(
          "value",
          "var bytes = Packages.java.util.Base64.getDecoder().decode(value); return String(new Packages.java.lang.String(bytes, 'UTF-8'));"
        );
        decode('5L2g5aW9');
        """#,
        input: root,
        context: context
    )
    try expect(
        globalPackagesContent == ["你好"],
        "JavaScript shim Packages should be visible to generated functions: \(globalPackagesContent)"
    )

    let javaListValue = try sandbox.evaluate(
        script: #"""
        js:
        var list = new Packages.java.util.ArrayList();
        var map = new Packages.java.util.HashMap();
        map.put("name", "第38章全文完");
        map.put("url", "https://jsoup-nested.example.invalid/kuaishou/7/38.html");
        list.add(map);
        list;
        """#,
        input: root,
        context: context
    )
    guard
        let javaList = javaListValue.arrayValue,
        let firstChapter = javaList.first?.objectValue
    else {
        throw SmokeTestError.failed("JavaScript shim Packages ArrayList/HashMap should serialize as JSON array")
    }
    try expect(
        firstChapter["name"]?.stringValue == "第38章全文完"
            && firstChapter["url"]?.stringValue == "https://jsoup-nested.example.invalid/kuaishou/7/38.html",
        "JavaScript shim Packages ArrayList/HashMap mismatch"
    )

    let nestedJsoupContext = RuleContext(variables: [
        "baseUrl": "https://jsoup-nested.example.invalid/kuaishou/7/index.html"
    ])
    let nestedHref = try sandbox.strings(
        script: #"""
        js:
        var doc = org.jsoup.Jsoup.parse(result);
        var section = doc.select('div.info_dv3').get(0);
        section.select('a[href*=/kuaishou/]').get(0).attr('abs:href');
        """#,
        input: .string(#"<div class="info_dv3"><div class="title">章节列表</div><a href="/kuaishou/7/38.html">第38章全文完</a></div>"#),
        context: nestedJsoupContext
    )
    try expect(
        nestedHref == ["https://jsoup-nested.example.invalid/kuaishou/7/38.html"],
        "JavaScript shim org.jsoup nested select abs:href mismatch"
    )

    let baseURLContext = RuleContext(variables: [
        "baseUrl": "https://api.example.invalid/toc/index?book=7",
        "bookUrl": "https://site.example.invalid/kuaishouv12345/"
    ])
    let baseURLMatch = try sandbox.strings(
        script: #"js:baseUrl.match(/kuaishouv(\d+)/)[1]"#,
        input: root,
        context: baseURLContext
    )
    try expect(baseURLMatch == ["12345"], "JavaScript shim baseUrl match should fall back to bookUrl")
    let baseURLReplace = try sandbox.strings(
        script: #"js:baseUrl.replace("index", "show")"#,
        input: root,
        context: baseURLContext
    )
    try expect(
        baseURLReplace == ["https://api.example.invalid/toc/show?book=7"],
        "JavaScript shim baseUrl replace should keep primary URL"
    )

    for rule in blockedRules {
        do {
            _ = try sandbox.strings(script: rule, input: root, context: context)
            throw SmokeTestError.failed("JavaScript sandbox should block disabled API")
        } catch JavaScriptRuleError.exception {
            continue
        }
    }

    let longButValidRule = "js:" + "1" + String(repeating: " + 0", count: 3_000)
    let longValues = try sandbox.strings(script: longButValidRule, input: root, context: context)
    try expect(longValues == ["1"], "JavaScript sandbox should allow long compatible rules")

    do {
        _ = try JavaScriptRuleSandbox(maxScriptLength: 16).strings(
            script: "js:" + String(repeating: "1", count: 32),
            input: root,
            context: context
        )
        throw SmokeTestError.failed("JavaScript sandbox should report localized too-large errors")
    } catch let error as JavaScriptRuleError {
        try expect(
            error.localizedDescription.contains("书源 JavaScript 规则过长"),
            "JavaScript too-large error should be localized"
        )
    }
}

func testRuleDebugTraceAndSourceTraceViewer() throws {
    let evaluator = RuleEvaluator()
    let success = evaluator.debugStrings(
        in: .object(["title": .string("Debug Synthetic")]),
        rule: "$.title"
    )

    try expect(success.values == ["Debug Synthetic"], "Rule debug values mismatch")
    try expect(success.error == nil, "Rule debug should not report error")
    try expect(success.trace.events.count == 1, "Rule debug event count mismatch")
    try expect(success.trace.events.first?.parserKinds == [.jsonPath], "Rule debug parser kind mismatch")
    try expect(success.trace.events.first?.outputCount == 1, "Rule debug output count mismatch")

    let failure = evaluator.debugStrings(
        in: .object([:]),
        rule: "js:java.ajax('https://network.example.invalid')"
    )
    try expect(failure.values.isEmpty, "Rule debug failure should not return values")
    try expect(failure.error != nil, "Rule debug failure should report error")
    try expect(failure.trace.events.first?.message == "error", "Rule debug failure message mismatch")

    var trace = SourceTrace()
    trace.recordRequest(
        SourceRequest(
            method: "POST",
            url: "https://trace.example.invalid/search",
            headers: ["Cookie": "sid=synthetic", "X-Test": "visible"],
            body: "q=synthetic&token=secret-token&password=secret-password"
        ),
        sourceID: "https://trace.example.invalid/source"
    )
    trace.recordResponse(
        SourceResponse(headers: ["Set-Cookie": "sid=synthetic; Path=/"], bodyString: "{}"),
        sourceID: "https://trace.example.invalid/source",
        state: 10
    )
    trace.recordError(sourceID: "https://trace.example.invalid/source", message: "httpStatus", statusCode: 503)

    let rows = SourceTraceFormatter().rows(from: trace)
    try expect(rows.count == 3, "Source trace row count mismatch")
    try expect(rows[0].headers["Cookie"] == "<redacted>", "Trace formatter should keep Cookie redacted")
    try expect(rows[0].headers["X-Test"] == "visible", "Trace formatter should keep visible header")
    try expect(
        rows[0].bodyPreview == "q=synthetic&token=<redacted>&password=<redacted>",
        "Trace formatter should expose redacted request body preview"
    )
    var jsonTrace = SourceTrace()
    jsonTrace.recordRequest(
        SourceRequest(
            method: "POST",
            url: "https://trace.example.invalid/json",
            body: #"{"query":"synthetic","token":12345,"nested":{"password":true,"safe":"ok"},"items":[{"session":"abc","value":1}]}"#
        ),
        sourceID: "https://trace.example.invalid/source"
    )
    let jsonPreview = try expectValue(
        SourceTraceFormatter().rows(from: jsonTrace).first?.bodyPreview,
        "Trace formatter JSON request body preview missing"
    )
    let redactedJSONPreview = try RoundTrip.decodeValue(Data(jsonPreview.utf8))
    try expect(
        redactedJSONPreview.objectValue?["token"] == .string("<redacted>"),
        "Trace formatter should redact numeric JSON token values"
    )
    try expect(
        redactedJSONPreview.objectValue?["nested"]?.objectValue?["password"] == .string("<redacted>"),
        "Trace formatter should redact nested JSON password values"
    )
    try expect(
        redactedJSONPreview.objectValue?["nested"]?.objectValue?["safe"] == .string("ok"),
        "Trace formatter should keep non-sensitive nested JSON values"
    )
    try expect(
        redactedJSONPreview.objectValue?["items"]?.arrayValue?.first?.objectValue?["session"] == .string("<redacted>"),
        "Trace formatter should redact sensitive JSON keys inside arrays"
    )
    try expect(
        redactedJSONPreview.objectValue?["items"]?.arrayValue?.first?.objectValue?["value"] == .number(1),
        "Trace formatter should keep non-sensitive JSON values inside arrays"
    )
    var jsonResponseTrace = SourceTrace()
    jsonResponseTrace.recordResponse(
        SourceResponse(bodyString: #"{"title":"Visible","access_token":"secret","meta":{"cookie":"sid=secret","count":2}}"#),
        sourceID: "https://trace.example.invalid/source",
        state: 20
    )
    let jsonResponsePreview = try expectValue(
        SourceTraceFormatter().rows(from: jsonResponseTrace).first?.bodyPreview,
        "Trace formatter JSON response body preview missing"
    )
    let redactedJSONResponsePreview = try RoundTrip.decodeValue(Data(jsonResponsePreview.utf8))
    try expect(
        redactedJSONResponsePreview.objectValue?["title"] == .string("Visible"),
        "Trace formatter should keep non-sensitive JSON response values"
    )
    try expect(
        redactedJSONResponsePreview.objectValue?["access_token"] == .string("<redacted>"),
        "Trace formatter should redact JSON response access token values"
    )
    try expect(
        redactedJSONResponsePreview.objectValue?["meta"]?.objectValue?["cookie"] == .string("<redacted>"),
        "Trace formatter should redact nested JSON response cookie values"
    )
    try expect(
        redactedJSONResponsePreview.objectValue?["meta"]?.objectValue?["count"] == .number(2),
        "Trace formatter should keep non-sensitive nested JSON response values"
    )
    try expect(rows[1].headers["Set-Cookie"] == "<redacted>", "Trace formatter should keep Set-Cookie redacted")
    try expect(rows[1].bodyPreview == "{}", "Trace formatter should expose response body preview")
    try expect(rows[1].state == 10, "Trace formatter full rows should preserve Android hidden intermediate states")
    try expect(rows[2].isError, "Trace formatter error flag mismatch")
    let printableRows = SourceTraceFormatter().printableRows(from: trace)
    try expect(
        printableRows.map(\.phase) == [.request, .error],
        "Trace formatter printable rows should hide Android intermediate states"
    )
    let snapshots = SourceTraceFormatter().pageSnapshots(from: trace)
    try expect(snapshots.count == 1, "Trace formatter should expose Android raw page snapshot states separately")
    try expect(snapshots[0].title == "搜索页原文", "Trace formatter search snapshot title mismatch")
    try expect(snapshots[0].state == 10, "Trace formatter search snapshot state mismatch")
    try expect(snapshots[0].bodyPreview == "{}", "Trace formatter search snapshot body mismatch")
    let longBody = String(repeating: "x", count: SourceTrace.responseBodyPreviewCharacterLimit + 1)
    var longTrace = SourceTrace()
    longTrace.recordResponse(
        SourceResponse(bodyString: longBody),
        sourceID: "https://trace.example.invalid/source",
        state: 20
    )
    let longPreview = try expectValue(
        SourceTraceFormatter().rows(from: longTrace).first?.bodyPreview,
        "Source trace long response preview missing"
    )
    try expect(
        longPreview == String(repeating: "x", count: SourceTrace.responseBodyPreviewCharacterLimit) + "\n...<truncated>",
        "Source trace long response preview should be capped"
    )
    let longSnapshots = SourceTraceFormatter().pageSnapshots(from: longTrace)
    try expect(longSnapshots.first?.title == "详情页原文", "Trace formatter detail snapshot title mismatch")
    try expect(longSnapshots.first?.isTruncated == true, "Trace formatter detail snapshot should mark truncated preview")

    var statusTrace = SourceTrace()
    statusTrace.recordDebug(
        sourceID: "https://trace.example.invalid/source",
        message: "开始校验",
        elapsedMilliseconds: 0
    )
    statusTrace.recordDebug(
        sourceID: "https://trace.example.invalid/source",
        message: "⇒开始搜索关键字:synthetic",
        elapsedMilliseconds: 42
    )
    let statusRows = SourceTraceFormatter().rows(from: statusTrace)
    try expect(statusRows[0].elapsedText == "[00:00.000]", "Source trace debug row initial elapsed text mismatch")
    try expect(statusRows[1].elapsedText == "[00:00.042]", "Source trace debug row elapsed text mismatch")
    var statusSummary = try expectValue(
        SourceTraceFormatter().statusSummary(from: statusTrace, sourceID: "https://trace.example.invalid/source"),
        "Source trace status summary missing"
    )
    try expect(statusSummary.displayText == "[00:00.042] 开始搜索关键字:synthetic", "Source trace status summary text mismatch")
    try expect(statusSummary.isError == false, "Source trace status summary error flag mismatch")

    statusTrace.recordDebug(
        sourceID: "https://trace.example.invalid/source",
        message: "搜索URL为空",
        state: -1,
        elapsedMilliseconds: 180
    )
    statusSummary = try expectValue(
        SourceTraceFormatter().statusSummary(from: statusTrace, sourceID: "https://trace.example.invalid/source"),
        "Source trace failure summary missing"
    )
    try expect(statusSummary.displayText == "[00:00.180] 搜索URL为空", "Source trace failure summary text mismatch")
    try expect(statusSummary.isError, "Source trace failure summary error flag mismatch")

    let exportedTrace = SourceTraceFormatter().exportText(from: trace)
    try expect(
        exportedTrace.contains("运行轨迹\n\n事件"),
        "Source trace export should include event section"
    )
    try expect(
        exportedTrace.contains("[REQUEST] POST https://trace.example.invalid/search"),
        "Source trace export should include request row"
    )
    try expect(
        exportedTrace.contains("Cookie: <redacted>")
            && exportedTrace.contains("q=synthetic&token=<redacted>&password=<redacted>"),
        "Source trace export should keep request data redacted"
    )
    try expect(
        exportedTrace.contains("[ERROR] ERROR Error"),
        "Source trace export should include error row"
    )
    try expect(
        exportedTrace.contains("页面快照")
            && exportedTrace.contains("[SNAPSHOT] 搜索页原文 state=10")
            && exportedTrace.contains("body:\n{}"),
        "Source trace export should include Android raw page snapshots"
    )
    try expect(
        !exportedTrace.contains("[RESPONSE]"),
        "Source trace export should not print Android hidden raw page states as events"
    )
    try expect(
        !exportedTrace.contains("secret-token")
            && !exportedTrace.contains("secret-password"),
        "Source trace export should not leak sensitive body values"
    )
    let exportedWithoutSnapshots = SourceTraceFormatter().exportText(from: trace, includesSnapshots: false)
    try expect(
        !exportedWithoutSnapshots.contains("页面快照")
            && !exportedWithoutSnapshots.contains("搜索页原文"),
        "Source trace export should allow snapshot exclusion"
    )

    MainActor.assumeIsolated {
        _ = SourceTraceViewer(rows: rows)
    }
}

func ruleNetAdvancedGoldenSummary(input: JSONValue) throws -> JSONValue {
    guard
        let object = input.objectValue,
        let ruleInput = object["rule"]?.objectValue,
        let networkInput = object["network"]?.objectValue
    else {
        throw SmokeTestError.failed("Invalid rule/net advanced golden fixture input")
    }

    return .object([
        "rule": try ruleNetRuleGoldenSummary(input: ruleInput),
        "network": try ruleNetNetworkGoldenSummary(input: networkInput)
    ])
}

func ruleNetRuleGoldenSummary(input: [String: JSONValue]) throws -> JSONValue {
    guard
        let rawRule = input["rule"]?.stringValue,
        let root = input["json"],
        let variables = input["variables"]?.objectValue,
        let successRule = input["successDebugRule"]?.stringValue,
        let failureRule = input["failureDebugRule"]?.stringValue
    else {
        throw SmokeTestError.failed("Invalid rule/net rule fixture input")
    }

    let context = RuleContext(variables: variables.compactMapValues(\.stringValue))
    let tokenizer = RuleTokenizer()
    let ast = tokenizer.parse(rawRule, context: context)
    let roundTrippedAST = try JSONDecoder().decode(RuleAST.self, from: JSONEncoder().encode(ast))
    let values = try RuleEvaluator().strings(in: root, rule: rawRule, context: context)
    let evaluator = RuleEvaluator()
    let success = evaluator.debugStrings(in: root, rule: successRule)
    let failure = evaluator.debugStrings(in: root, rule: failureRule)
    let secondFallback = ast.fallbacks.dropFirst().first
    let templateAtom = secondFallback?.atoms.dropFirst().first

    return .object([
        "ast": .object([
            "raw": .string(ast.raw),
            "roundTripPreserved": .bool(roundTrippedAST == ast),
            "fallbackCount": .number(Double(ast.fallbacks.count)),
            "parserKinds": .array(ast.parserKinds.map { .string($0.rawValue) }),
            "firstFallbackFirstKind": ast.fallbacks.first?.atoms.first.map { .string($0.expression.kind.rawValue) } ?? .null,
            "secondFallbackAtomCount": secondFallback.map { .number(Double($0.atoms.count)) } ?? .null,
            "firstFilterPattern": secondFallback?.atoms.first?.filters.first.map { .string($0.pattern) } ?? .null,
            "firstFilterReplacement": secondFallback?.atoms.first?.filters.first.map { .string($0.replacement) } ?? .null,
            "templateAtomRaw": templateAtom.map { .string($0.expression.raw) } ?? .null
        ]),
        "evaluation": .object([
            "values": .array(values.map { .string($0) })
        ]),
        "debug": .object([
            "success": .object([
                "values": .array(success.values.map { .string($0) }),
                "message": success.trace.events.first.map { .string($0.message) } ?? .null,
                "parserKinds": .array((success.trace.events.first?.parserKinds ?? []).map { .string($0.rawValue) }),
                "outputCount": .number(Double(success.trace.events.first?.outputCount ?? 0)),
                "hasError": .bool(success.error != nil)
            ]),
            "failure": .object([
                "values": .array(failure.values.map { .string($0) }),
                "message": failure.trace.events.first.map { .string($0.message) } ?? .null,
                "parserKinds": .array((failure.trace.events.first?.parserKinds ?? []).map { .string($0.rawValue) }),
                "outputCount": .number(Double(failure.trace.events.first?.outputCount ?? 0)),
                "hasError": .bool(failure.error != nil)
            ])
        ])
    ])
}

func ruleNetNetworkGoldenSummary(input: [String: JSONValue]) throws -> JSONValue {
    guard
        let keyword = input["keyword"]?.stringValue,
        let cookieSourceObjects = input["cookieSources"]?.arrayValue?.compactMap(\.objectValue),
        cookieSourceObjects.count == input["cookieSources"]?.arrayValue?.count,
        let urlSessionInput = input["urlSession"]?.objectValue
    else {
        throw SmokeTestError.failed("Invalid rule/net network fixture input")
    }

    let cookieSummary = try ruleNetCookieSummary(sourceObjects: cookieSourceObjects, keyword: keyword)
    let urlSessionSummary = try ruleNetURLSessionSummary(input: urlSessionInput)
    let failureSummary = try ruleNetFailureTaxonomySummary(keyword: keyword)

    return .object([
        "sourceCookies": cookieSummary,
        "urlSession": urlSessionSummary,
        "failureTaxonomy": failureSummary
    ])
}

func ruleNetCookieSummary(sourceObjects: [[String: JSONValue]], keyword: String) throws -> JSONValue {
    let sources = sourceObjects.map(BookSourceEnvelope.init(raw:))
    guard sources.count == 2,
          let sourceAURL = sources[0].sourceURL,
          let sourceBURL = sources[1].sourceURL
    else {
        throw SmokeTestError.failed("Invalid rule/net cookie sources")
    }

    let responseBody = Data(#"{"items":[{"title":"Cookie Book"}]}"#.utf8)
    var pipeline = SourcePipeline(transport: MockSourceTransport(responses: [
        "https://cookie-a.example.invalid/search?q=\(keyword)": SourceResponse(
            headers: ["Set-Cookie": "sid=source-a; Path=/"],
            body: responseBody
        ),
        "https://cookie-b.example.invalid/search?q=\(keyword)": SourceResponse(
            headers: ["Set-Cookie": "sid=source-b; Path=/"],
            body: responseBody
        )
    ]))

    _ = try pipeline.search(source: sources[0], keyword: keyword)
    _ = try pipeline.search(source: sources[1], keyword: keyword)
    _ = try pipeline.search(source: sources[0], keyword: keyword)
    _ = try pipeline.search(source: sources[1], keyword: keyword)

    let capturedFlags: [JSONValue] = pipeline.transport.capturedRequests.map { request in
        .bool(request.headers["Cookie"] != nil)
    }

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    try repository.saveCookieStore(pipeline.cookieStore)
    let stored = try repository.cookieStore()
    let sourceIDs = [sourceAURL, sourceBURL].sorted()

    return .object([
        "capturedRequestCount": .number(Double(pipeline.transport.capturedRequests.count)),
        "credentialHeaderFlags": .array(capturedFlags),
        "storedSourceIDs": .array(sourceIDs.map { .string($0) }),
        "storedNameCounts": .array(sourceIDs.map { .number(Double(stored.cookies(for: $0).keys.count)) })
    ])
}

func ruleNetURLSessionSummary(input: [String: JSONValue]) throws -> JSONValue {
    guard
        let method = input["method"]?.stringValue,
        let url = input["url"]?.stringValue,
        let body = input["body"]?.stringValue,
        let charset = input["charset"]?.stringValue,
        let statusCode = input["statusCode"]?.numberValue.map(Int.init),
        let responseText = input["responseText"]?.stringValue
    else {
        throw SmokeTestError.failed("Invalid rule/net URLSession fixture input")
    }

    let transport = URLSessionSourceTransport()
    let request = SourceRequest(
        method: method,
        url: url,
        headers: input["headers"]?.objectValue?.compactMapValues(\.stringValue) ?? [:],
        body: body,
        charset: charset
    )
    let urlRequest = try transport.urlRequest(for: request)
    let responseURL = try expectValue(URL(string: url), "Rule/net URLSession response URL invalid")
    let httpResponse = HTTPURLResponse(
        url: responseURL,
        statusCode: statusCode,
        httpVersion: nil,
        headerFields: ["Content-Type": "application/json; charset=\(charset)"]
    )!
    let sourceResponse = transport.sourceResponse(
        data: SourceCharset.data(from: responseText, charset: charset),
        response: httpResponse
    )
    let normalizedBody = SourceCharset.utf8Data(from: sourceResponse.body, charset: sourceResponse.charset)

    return .object([
        "request": .object([
            "method": .string(urlRequest.httpMethod ?? ""),
            "header": .string(urlRequest.value(forHTTPHeaderField: "X-Test") ?? ""),
            "bodyBytes": .array((urlRequest.httpBody ?? Data()).map { .number(Double($0)) })
        ]),
        "response": .object([
            "statusCode": .number(Double(sourceResponse.statusCode)),
            "charset": .string(sourceResponse.charset),
            "normalizedString": .string(String(data: normalizedBody, encoding: .utf8) ?? "")
        ])
    ])
}

func ruleNetFailureTaxonomySummary(keyword: String) throws -> JSONValue {
    let source = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Rule Net Failing Source"),
        "bookSourceUrl": .string("https://rule-net-failing.example.invalid/source"),
        "enabled": .bool(true),
        "searchUrl": .string("https://rule-net-failing.example.invalid/search?q={keyword}"),
        "ruleSearch": .object([
            "bookList": .string("$.items[*]"),
            "name": .string("$.title")
        ])
    ])
    let classifier = SourcePipeline(transport: MockSourceTransport(responses: [:]))
    let directFailures: [SourceFailure] = [
        classifier.classifyFailure(SourcePipelineError.httpStatus(503), source: source),
        classifier.classifyFailure(SourcePipelineError.decoding("bad json"), source: source),
        classifier.classifyFailure(SourcePipelineError.emptyContent, source: source),
        classifier.classifyFailure(SourcePipelineError.transport("network"), source: source),
        classifier.classifyFailure(SourceRuleError.unsupportedRuleSyntax("bad-rule"), source: source),
        classifier.classifyFailure(SourceRuleError.missingRule("ruleSearch.name"), source: source)
    ]

    var coordinator = SourceSearchCoordinator(pipeline: SourcePipeline(
        transport: SequencedSourceTransport(steps: [.error(.network)])
    ))
    let batch = coordinator.search(sources: [source], keyword: keyword)

    return .object([
        "direct": .array(directFailures.map(ruleNetFailureGoldenSummary)),
        "coordinator": .object([
            "failureCount": .number(Double(batch.failures.count)),
            "kinds": .array(batch.failures.map { .string($0.kind.rawValue) })
        ])
    ])
}

func ruleNetFailureGoldenSummary(_ failure: SourceFailure) -> JSONValue {
    .object([
        "kind": .string(failure.kind.rawValue),
        "statusCode": failure.statusCode.map { .number(Double($0)) } ?? .null
    ])
}

func testRuleNetAdvancedGoldenFixture() throws {
    let fixture = try RoundTrip.decodeObject(fixtureData("rule-net-advanced.seed", subdirectory: "Fixtures/golden"))
    guard let input = fixture["input"], let expected = fixture["androidExpected"] else {
        throw SmokeTestError.failed("Invalid rule/net advanced golden fixture")
    }

    let actual = try ruleNetAdvancedGoldenSummary(input: input)
    let report = CompatibilityGoldenSuite().diff(expected: expected, actual: actual, kind: .field)
    if !report.isEmpty {
        let details = report.entries.prefix(8)
            .map { "\($0.path): expected=\($0.expected) actual=\($0.actual)" }
            .joined(separator: "; ")
        throw SmokeTestError.failed("Rule/net advanced golden fixture diff: \(details)")
    }
}
