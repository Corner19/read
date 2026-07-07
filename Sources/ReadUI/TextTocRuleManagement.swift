import Combine
import Foundation
import ReadCompatibility
import ReadData
import SwiftUI
import UniformTypeIdentifiers

public struct TextTocRuleRowState: Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var rule: String
    public var example: String?
    public var serialNumber: Int
    public var isEnabled: Bool

    public init(rule: TextTocRuleEnvelope) {
        self.id = rule.id
        self.name = rule.name ?? "Unnamed TXT TOC Rule"
        self.rule = rule.rule ?? ""
        self.example = rule.example
        self.serialNumber = rule.serialNumber
        self.isEnabled = rule.isEnabled
    }
}

public struct TextTocRuleImportSummary: Equatable, Sendable {
    public var importedCount: Int

    public init(importedCount: Int) {
        self.importedCount = importedCount
    }
}

public struct TextTocRuleEditorDraft: Equatable, Sendable {
    public var id: String?
    public var name: String
    public var rule: String
    public var example: String
    public var serialNumber: Int
    public var isEnabled: Bool
    public var raw: [String: JSONValue]

    public init(rule: TextTocRuleEnvelope? = nil) {
        let rule = rule ?? TextTocRuleEnvelope(raw: [:])
        self.id = rule.id
        self.name = rule.name ?? ""
        self.rule = rule.rule ?? ""
        self.example = rule.example ?? ""
        self.serialNumber = rule.serialNumber
        self.isEnabled = rule.isEnabled
        self.raw = rule.raw
    }

    public func makeRule() -> TextTocRuleEnvelope {
        var updated = raw
        TextTocRuleFieldAccess.setText(&updated, keys: ["id"], fallbackKey: "id", value: id ?? name)
        TextTocRuleFieldAccess.setText(&updated, keys: ["name", "ruleName", "title"], fallbackKey: "name", value: name)
        TextTocRuleFieldAccess.setText(&updated, keys: ["rule", "pattern", "regex"], fallbackKey: "rule", value: rule)
        TextTocRuleFieldAccess.setOptionalText(&updated, keys: ["example", "sample"], fallbackKey: "example", value: example)
        TextTocRuleFieldAccess.setNumber(
            &updated,
            keys: ["serialNumber", "order", "sortOrder"],
            fallbackKey: "serialNumber",
            value: serialNumber
        )
        TextTocRuleFieldAccess.setBool(&updated, keys: ["enable", "enabled", "isEnabled"], fallbackKey: "enable", value: isEnabled)
        return TextTocRuleEnvelope(raw: updated)
    }
}

public struct TextTocRuleTestResult: Equatable, Sendable {
    public var selectedRuleID: String?
    public var selectedRuleName: String?
    public var attemptedRuleIDs: [String]
    public var attempts: [TextTocRuleAttempt]
    public var chapterTitles: [String]

    public init(result: TextTocRuleImportResult) {
        self.selectedRuleID = result.selectedRuleID
        self.selectedRuleName = result.selectedRuleName
        self.attemptedRuleIDs = result.attemptedRuleIDs
        self.attempts = result.attempts
        self.chapterTitles = result.document.chapters.map(\.title)
    }
}

private enum TextTocRuleFieldAccess {
    static func setText(_ raw: inout [String: JSONValue], keys: [String], fallbackKey: String, value: String) {
        raw[existingKey(keys, in: raw) ?? fallbackKey] = .string(value.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func setOptionalText(_ raw: inout [String: JSONValue], keys: [String], fallbackKey: String, value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if let key = existingKey(keys, in: raw) {
            raw[key] = .string(trimmed)
        } else if !trimmed.isEmpty {
            raw[fallbackKey] = .string(trimmed)
        }
    }

    static func setNumber(_ raw: inout [String: JSONValue], keys: [String], fallbackKey: String, value: Int) {
        raw[existingKey(keys, in: raw) ?? fallbackKey] = .number(Double(value))
    }

    static func setBool(_ raw: inout [String: JSONValue], keys: [String], fallbackKey: String, value: Bool) {
        raw[existingKey(keys, in: raw) ?? fallbackKey] = .bool(value)
    }

    private static func existingKey(_ keys: [String], in raw: [String: JSONValue]) -> String? {
        keys.first { raw[$0] != nil }
    }
}

public struct TextTocRuleJSONDocument: FileDocument, Equatable {
    public static var readableContentTypes: [UTType] { [.json] }
    public static var writableContentTypes: [UTType] { [.json] }

    public var data: Data

    public init(data: Data = Data("[]".utf8)) {
        self.data = data
    }

    public init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    public func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

@MainActor
public final class TextTocRuleManagementViewModel: ObservableObject {
    @Published public private(set) var rules: [TextTocRuleRowState] = []
    @Published public var searchText: String = ""
    @Published public private(set) var lastImportSummary: TextTocRuleImportSummary?
    @Published public private(set) var lastTestResult: TextTocRuleTestResult?
    @Published public var errorMessage: String?

    private let repository: CompatibilityRepository

    public init(repository: CompatibilityRepository) {
        self.repository = repository
    }

    public var filteredRules: [TextTocRuleRowState] {
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else {
            return rules
        }
        return rules.filter { rule in
            rule.name.localizedCaseInsensitiveContains(keyword)
                || rule.rule.localizedCaseInsensitiveContains(keyword)
                || (rule.example?.localizedCaseInsensitiveContains(keyword) ?? false)
        }
    }

    public func load() throws {
        rules = try repository.textTocRules().map(TextTocRuleRowState.init(rule:))
    }

    public func loadReportingErrors() {
        do {
            try load()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    public func importRules(data: Data) throws -> TextTocRuleImportSummary {
        let rules = try decodeRules(data)
        for rule in rules {
            _ = try repository.saveTextTocRule(rule)
        }
        try load()
        let summary = TextTocRuleImportSummary(importedCount: rules.count)
        lastImportSummary = summary
        return summary
    }

    public func importRules(document: TextTocRuleJSONDocument) {
        do {
            _ = try importRules(data: document.data)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func exportRules() throws -> Data {
        try RoundTrip.encodeArray(repository.textTocRules().map { .object($0.raw) })
    }

    public func exportRulesDocument() throws -> TextTocRuleJSONDocument {
        TextTocRuleJSONDocument(data: try exportRules())
    }

    public func draft(for ruleID: String? = nil) throws -> TextTocRuleEditorDraft {
        guard let ruleID else {
            return TextTocRuleEditorDraft()
        }
        guard let rule = try repository.textTocRule(id: ruleID) else {
            throw TextTocRuleManagementError.ruleNotFound(ruleID)
        }
        return TextTocRuleEditorDraft(rule: rule)
    }

    @discardableResult
    public func saveDraft(_ draft: TextTocRuleEditorDraft) throws -> String {
        let id = try repository.saveTextTocRule(draft.makeRule())
        try load()
        return id
    }

    public func saveDraftReportingErrors(_ draft: TextTocRuleEditorDraft) {
        do {
            _ = try saveDraft(draft)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func setEnabled(ruleID: String, enabled: Bool) throws {
        guard var rule = try repository.textTocRule(id: ruleID) else {
            return
        }
        rule.raw["enable"] = .bool(enabled)
        rule.raw["enabled"] = .bool(enabled)
        rule.raw["isEnabled"] = .bool(enabled)
        _ = try repository.saveTextTocRule(rule)
        try load()
    }

    public func setEnabledReportingErrors(ruleID: String, enabled: Bool) {
        do {
            try setEnabled(ruleID: ruleID, enabled: enabled)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    public func testRules(
        text: String,
        title: String = "TXT 目录预览",
        author: String? = nil
    ) throws -> TextTocRuleTestResult {
        let result = try TextTocRuleTXTImporter().importBook(
            text: text,
            title: title,
            author: author,
            rules: try repository.textTocRules()
        )
        let testResult = TextTocRuleTestResult(result: result)
        lastTestResult = testResult
        return testResult
    }

    public func testRulesReportingErrors(text: String, title: String = "TXT 目录预览", author: String? = nil) {
        do {
            _ = try testRules(text: text, title: title, author: author)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func deleteRules(ids: Set<String>) throws {
        for id in ids {
            try repository.deleteTextTocRule(id: id)
        }
        try load()
    }

    public func deleteRulesReportingErrors(ids: Set<String>) {
        do {
            try deleteRules(ids: ids)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func decodeRules(_ data: Data) throws -> [TextTocRuleEnvelope] {
        if let array = try? RoundTrip.decodeArray(data) {
            return array.compactMap { value in
                guard case .object(let object) = value else {
                    return nil
                }
                return TextTocRuleEnvelope(raw: object)
            }
        }
        return [try TextTocRuleEnvelope(data: data)]
    }
}

public enum TextTocRuleManagementError: Error, LocalizedError, Equatable {
    case ruleNotFound(String)

    public var errorDescription: String? {
        switch self {
        case .ruleNotFound(let id):
            return "未找到 TXT 目录规则：\(id)"
        }
    }
}

public struct TextTocRuleManagementView: View {
    @ObservedObject private var viewModel: TextTocRuleManagementViewModel
    @State private var selection = Set<String>()
    @State private var isImporting = false
    @State private var isExporting = false
    @State private var exportDocument = TextTocRuleJSONDocument()

    public init(viewModel: TextTocRuleManagementViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        Group {
            ReadManagementScaffold {
                ReadManagementSearchBar(text: $viewModel.searchText)
            } content: {
                List(selection: $selection) {
                    ForEach(viewModel.filteredRules) { rule in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(rule.name)
                                    .font(.body)
                                    .lineLimit(1)
                                Text(rule.rule)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 12)
                            Text("#\(rule.serialNumber)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Toggle("", isOn: binding(for: rule))
                                .labelsHidden()
                        }
                        .padding(.vertical, 3)
                        .tag(rule.id)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                viewModel.deleteRulesReportingErrors(ids: [rule.id])
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                }
            }
            .navigationTitle("TXT 目录规则")
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        isImporting = true
                    } label: {
                        Label("导入", systemImage: "square.and.arrow.down")
                    }
                    Button {
                        do {
                            exportDocument = try viewModel.exportRulesDocument()
                            isExporting = true
                        } catch {
                            viewModel.errorMessage = error.localizedDescription
                        }
                    } label: {
                        Label("导出", systemImage: "square.and.arrow.up")
                    }
                    Button(role: .destructive) {
                        viewModel.deleteRulesReportingErrors(ids: selection)
                        selection.removeAll()
                    } label: {
                        Label("删除", systemImage: "trash")
                    }
                    .disabled(selection.isEmpty)
                }
            }
            .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
                if case .success(let url) = result,
                   let data = try? Data(contentsOf: url) {
                    viewModel.importRules(document: TextTocRuleJSONDocument(data: data))
                }
            }
            .fileExporter(
                isPresented: $isExporting,
                document: exportDocument,
                contentType: .json,
                defaultFilename: "txtTocRule.json"
            ) { _ in }
            .onAppear {
                viewModel.loadReportingErrors()
            }
        }
    }

    private func binding(for rule: TextTocRuleRowState) -> Binding<Bool> {
        Binding(
            get: { viewModel.rules.first { $0.id == rule.id }?.isEnabled ?? rule.isEnabled },
            set: { viewModel.setEnabledReportingErrors(ruleID: rule.id, enabled: $0) }
        )
    }
}
