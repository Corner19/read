import Combine
import Foundation
import ReadCompatibility
import ReadData
import ReadPurify
import SwiftUI
import UniformTypeIdentifiers

public struct ReplaceRuleRowState: Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var pattern: String
    public var replacement: String
    public var order: Int
    public var scopes: [String]
    public var group: String?
    public var isRegex: Bool
    public var isEnabled: Bool

    public init(rule: ReplaceRule) {
        self.init(id: rule.id, rule: rule)
    }

    public init(id: String, rule: ReplaceRule) {
        self.id = id
        self.name = rule.name ?? "Unnamed Replace Rule"
        self.pattern = rule.pattern
        self.replacement = rule.replacement
        self.order = rule.order
        self.scopes = rule.scopes
        self.group = ReplaceRuleFieldAccess.group(in: rule.raw)
        self.isRegex = rule.isRegex
        self.isEnabled = rule.isEnabled
    }
}

public struct ReplaceRuleGroupSummary: Identifiable, Equatable, Sendable {
    public var id: String { name }
    public var name: String
    public var totalCount: Int
    public var enabledCount: Int

    public init(name: String, totalCount: Int, enabledCount: Int) {
        self.name = name
        self.totalCount = totalCount
        self.enabledCount = enabledCount
    }
}

public struct ReplaceRuleEditorDraft: Equatable, Sendable {
    public var id: String?
    public var name: String
    public var pattern: String
    public var replacement: String
    public var order: Int
    public var scopes: [String]
    public var group: String
    public var isRegex: Bool
    public var isEnabled: Bool
    public var raw: [String: JSONValue]

    public init(rule: ReplaceRule? = nil, storageID: String? = nil) {
        let rule = rule ?? ReplaceRule(raw: [:])
        self.id = storageID
        self.name = rule.name ?? ""
        self.pattern = rule.pattern
        self.replacement = rule.replacement
        self.order = rule.order
        self.scopes = rule.scopes.isEmpty ? ["content"] : rule.scopes
        self.group = ReplaceRuleFieldAccess.group(in: rule.raw) ?? ""
        self.isRegex = rule.isRegex
        self.isEnabled = rule.isEnabled
        self.raw = rule.raw
    }

    public func makeRule() -> ReplaceRule {
        var updated = raw
        ReplaceRuleFieldAccess.setText(&updated, keys: ["name", "replaceSummary"], fallbackKey: "name", value: name)
        ReplaceRuleFieldAccess.setText(
            &updated,
            keys: ["pattern", "replaceRule", "replaceRegex"],
            fallbackKey: "pattern",
            value: pattern
        )
        ReplaceRuleFieldAccess.setText(
            &updated,
            keys: ["replacement", "replaceWith", "replaceTo"],
            fallbackKey: "replacement",
            value: replacement
        )
        ReplaceRuleFieldAccess.setBool(&updated, keys: ["isRegex", "regex", "isRegexp"], fallbackKey: "isRegex", value: isRegex)
        ReplaceRuleFieldAccess.setBool(&updated, keys: ["isEnabled", "enabled", "enable"], fallbackKey: "enabled", value: isEnabled)
        ReplaceRuleFieldAccess.setNumber(
            &updated,
            keys: ["order", "sortOrder", "serialNumber"],
            fallbackKey: "order",
            value: order
        )
        ReplaceRuleFieldAccess.setScopes(&updated, scopes: scopes)
        ReplaceRuleFieldAccess.setGroup(&updated, value: group)
        return ReplaceRule(raw: updated)
    }
}

public struct ReplaceRuleImportConflict: Identifiable, Equatable, Sendable {
    public enum Resolution: String, Codable, Equatable, Sendable {
        case create
        case overwrite
    }

    public var id: String
    public var incomingName: String
    public var existingName: String?
    public var resolution: Resolution

    public init(id: String, incomingName: String, existingName: String?, resolution: Resolution) {
        self.id = id
        self.incomingName = incomingName
        self.existingName = existingName
        self.resolution = resolution
    }
}

public struct ReplaceRuleImportSummary: Equatable, Sendable {
    public var importedCount: Int

    public init(importedCount: Int) {
        self.importedCount = importedCount
    }
}

public struct ReplaceRuleTestResult: Equatable, Sendable {
    public var input: String
    public var output: String
    public var scope: String
    public var conversionMode: TextConversionMode

    public init(
        input: String,
        output: String,
        scope: String,
        conversionMode: TextConversionMode
    ) {
        self.input = input
        self.output = output
        self.scope = scope
        self.conversionMode = conversionMode
    }
}

public struct ReplaceRuleDebugResult: Equatable, Sendable {
    public var ruleID: String
    public var input: String
    public var output: String
    public var scope: String
    public var applied: Bool
    public var skippedReason: String?
    public var trace: [String]

    public init(
        ruleID: String,
        input: String,
        output: String,
        scope: String,
        applied: Bool,
        skippedReason: String? = nil,
        trace: [String] = []
    ) {
        self.ruleID = ruleID
        self.input = input
        self.output = output
        self.scope = scope
        self.applied = applied
        self.skippedReason = skippedReason
        self.trace = trace
    }
}

private enum ReplaceRuleFieldAccess {
    static func group(in raw: [String: JSONValue]) -> String? {
        firstText(["group", "groupName", "replaceGroup"], in: raw)
    }

    static func setText(_ raw: inout [String: JSONValue], keys: [String], fallbackKey: String, value: String) {
        raw[existingKey(keys, in: raw) ?? fallbackKey] = .string(value)
    }

    static func setBool(_ raw: inout [String: JSONValue], keys: [String], fallbackKey: String, value: Bool) {
        raw[existingKey(keys, in: raw) ?? fallbackKey] = .bool(value)
    }

    static func setNumber(_ raw: inout [String: JSONValue], keys: [String], fallbackKey: String, value: Int) {
        raw[existingKey(keys, in: raw) ?? fallbackKey] = .number(Double(value))
    }

    static func setScopes(_ raw: inout [String: JSONValue], scopes: [String]) {
        let normalizedScopes = scopes
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if raw["scope"]?.arrayValue != nil {
            raw["scope"] = .array(normalizedScopes.map(JSONValue.string))
        } else {
            raw["scope"] = .string(normalizedScopes.joined(separator: ","))
        }
        if raw["scopeTitle"] != nil {
            raw["scopeTitle"] = .bool(normalizedScopes.contains { $0.caseInsensitiveCompare("title") == .orderedSame })
        }
        if raw["scopeContent"] != nil {
            raw["scopeContent"] = .bool(normalizedScopes.contains { $0.caseInsensitiveCompare("content") == .orderedSame })
        }
    }

    static func setGroup(_ raw: inout [String: JSONValue], value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            if let key = existingKey(["group", "groupName", "replaceGroup"], in: raw) {
                raw[key] = .string("")
            }
            return
        }
        raw[existingKey(["group", "groupName", "replaceGroup"], in: raw) ?? "group"] = .string(trimmed)
    }

    private static func firstText(_ keys: [String], in raw: [String: JSONValue]) -> String? {
        keys.lazy.compactMap { raw[$0]?.textValue }.first
    }

    private static func existingKey(_ keys: [String], in raw: [String: JSONValue]) -> String? {
        keys.first { raw[$0] != nil }
    }
}

public struct ReplaceRuleJSONDocument: FileDocument, Equatable {
    public static var readableContentTypes: [UTType] { [.json] }
    public static var writableContentTypes: [UTType] { [.json] }

    public var data: Data

    public init(data: Data = Data("[]".utf8)) {
        self.data = data
    }

    public init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data("[]".utf8)
    }

    public func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

@MainActor
public final class ReplaceRuleManagementViewModel: ObservableObject {
    @Published public private(set) var rules: [ReplaceRuleRowState] = []
    @Published public var searchText: String = ""
    @Published public private(set) var lastImportSummary: ReplaceRuleImportSummary?
    @Published public private(set) var lastTestResult: ReplaceRuleTestResult?
    @Published public private(set) var lastDebugResult: ReplaceRuleDebugResult?
    @Published public var errorMessage: String?

    private let repository: CompatibilityRepository

    public init(repository: CompatibilityRepository) {
        self.repository = repository
    }

    public var filteredRules: [ReplaceRuleRowState] {
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else {
            return rules
        }
        return rules.filter { rule in
            rule.name.localizedCaseInsensitiveContains(keyword)
                || rule.pattern.localizedCaseInsensitiveContains(keyword)
                || rule.replacement.localizedCaseInsensitiveContains(keyword)
                || (rule.group?.localizedCaseInsensitiveContains(keyword) ?? false)
                || rule.scopes.contains { $0.localizedCaseInsensitiveContains(keyword) }
        }
    }

    public var groupSummaries: [ReplaceRuleGroupSummary] {
        let grouped = Dictionary(grouping: rules) { rule in
            rule.group?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                ? rule.group!
                : "未分组"
        }
        return grouped.keys.sorted().map { name in
            let rows = grouped[name] ?? []
            return ReplaceRuleGroupSummary(
                name: name,
                totalCount: rows.count,
                enabledCount: rows.filter(\.isEnabled).count
            )
        }
    }

    public func load() throws {
        rules = try repository.replaceRuleRecords().map { record in
            ReplaceRuleRowState(id: record.storageID, rule: record.rule)
        }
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
    public func importRules(data: Data) throws -> ReplaceRuleImportSummary {
        let rules = try decodeRules(data)
        _ = try repository.saveReplaceRules(rules)
        try load()
        let summary = ReplaceRuleImportSummary(importedCount: rules.count)
        lastImportSummary = summary
        return summary
    }

    public func importRules(document: ReplaceRuleJSONDocument) {
        do {
            _ = try importRules(data: document.data)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func exportRules() throws -> Data {
        try RoundTrip.encodeArray(repository.replaceRules().map { .object($0.raw) })
    }

    public func exportRulesDocument() throws -> ReplaceRuleJSONDocument {
        ReplaceRuleJSONDocument(data: try exportRules())
    }

    public func draft(for ruleID: String? = nil) throws -> ReplaceRuleEditorDraft {
        guard let ruleID else {
            return ReplaceRuleEditorDraft()
        }
        guard let rule = try repository.replaceRule(id: ruleID) else {
            throw ReplaceRuleManagementError.ruleNotFound(ruleID)
        }
        return ReplaceRuleEditorDraft(rule: rule, storageID: ruleID)
    }

    @discardableResult
    public func saveDraft(_ draft: ReplaceRuleEditorDraft) throws -> String {
        let id = try repository.saveReplaceRule(draft.makeRule(), storageID: draft.id)
        try load()
        return id
    }

    public func saveDraftReportingErrors(_ draft: ReplaceRuleEditorDraft) {
        do {
            _ = try saveDraft(draft)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func previewImportConflicts(data: Data) throws -> [ReplaceRuleImportConflict] {
        let incomingRules = try decodeRules(data)
        return try incomingRules.map { rule in
            let existing = try repository.replaceRule(id: rule.id)
            return ReplaceRuleImportConflict(
                id: rule.id,
                incomingName: rule.name ?? "Unnamed Replace Rule",
                existingName: existing?.name,
                resolution: existing == nil ? .create : .overwrite
            )
        }
    }

    public func setEnabled(ruleID: String, enabled: Bool) throws {
        guard var rule = try repository.replaceRule(id: ruleID) else {
            return
        }
        rule.raw["enabled"] = .bool(enabled)
        rule.raw["isEnabled"] = .bool(enabled)
        _ = try repository.saveReplaceRule(rule, storageID: ruleID)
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
        scope: String = "content",
        conversionMode: TextConversionMode = .none
    ) throws -> ReplaceRuleTestResult {
        let output = PurifyEngine().apply(
            try repository.replaceRules(),
            to: text,
            options: PurifyOptions(scope: scope, conversionMode: conversionMode)
        )
        let result = ReplaceRuleTestResult(
            input: text,
            output: output,
            scope: scope,
            conversionMode: conversionMode
        )
        lastTestResult = result
        return result
    }

    public func testRulesReportingErrors(
        text: String,
        scope: String = "content",
        conversionMode: TextConversionMode = .none
    ) {
        do {
            _ = try testRules(text: text, scope: scope, conversionMode: conversionMode)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    public func debugRule(
        ruleID: String,
        text: String,
        scope: String = "content"
    ) throws -> ReplaceRuleDebugResult {
        guard let rule = try repository.replaceRule(id: ruleID) else {
            throw ReplaceRuleManagementError.ruleNotFound(ruleID)
        }
        let result = debug(rule: rule, ruleID: ruleID, text: text, scope: scope)
        lastDebugResult = result
        return result
    }

    public func debugRuleReportingErrors(
        ruleID: String,
        text: String,
        scope: String = "content"
    ) {
        do {
            _ = try debugRule(ruleID: ruleID, text: text, scope: scope)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func deleteRules(ids: Set<String>) throws {
        for id in ids {
            try repository.deleteReplaceRule(id: id)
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

    private func decodeRules(_ data: Data) throws -> [ReplaceRule] {
        if let rules = try? JSONDecoder().decode([ReplaceRule].self, from: data) {
            return rules
        }
        return [try JSONDecoder().decode(ReplaceRule.self, from: data)]
    }

    private func debug(rule: ReplaceRule, ruleID: String, text: String, scope: String) -> ReplaceRuleDebugResult {
        var trace = [String]()
        trace.append("rule=\(rule.name ?? ruleID)")
        trace.append("scope=\(scope)")
        guard rule.isEnabled else {
            return ReplaceRuleDebugResult(
                ruleID: ruleID,
                input: text,
                output: text,
                scope: scope,
                applied: false,
                skippedReason: "disabled",
                trace: trace + ["skipped=disabled"]
            )
        }
        guard rule.applies(to: scope) else {
            return ReplaceRuleDebugResult(
                ruleID: ruleID,
                input: text,
                output: text,
                scope: scope,
                applied: false,
                skippedReason: "scope",
                trace: trace + ["skipped=scope"]
            )
        }
        guard !rule.pattern.isEmpty else {
            return ReplaceRuleDebugResult(
                ruleID: ruleID,
                input: text,
                output: text,
                scope: scope,
                applied: false,
                skippedReason: "emptyPattern",
                trace: trace + ["skipped=emptyPattern"]
            )
        }
        if rule.isRegex, (try? NSRegularExpression(pattern: rule.pattern)) == nil {
            return ReplaceRuleDebugResult(
                ruleID: ruleID,
                input: text,
                output: text,
                scope: scope,
                applied: false,
                skippedReason: "invalidRegex",
                trace: trace + ["skipped=invalidRegex"]
            )
        }
        let output = PurifyEngine().apply([rule], to: text, scope: scope)
        return ReplaceRuleDebugResult(
            ruleID: ruleID,
            input: text,
            output: output,
            scope: scope,
            applied: output != text,
            skippedReason: output == text ? "noMatch" : nil,
            trace: trace + ["regex=\(rule.isRegex)", "changed=\(output != text)"]
        )
    }
}

public enum ReplaceRuleManagementError: Error, LocalizedError, Equatable {
    case ruleNotFound(String)

    public var errorDescription: String? {
        switch self {
        case .ruleNotFound(let id):
            return "未找到净化规则：\(id)"
        }
    }
}

public struct ReplaceRuleManagementView: View {
    @ObservedObject private var viewModel: ReplaceRuleManagementViewModel
    @State private var selection = Set<String>()
    @State private var isImporting = false
    @State private var isExporting = false
    @State private var isEditing = false
    @State private var showsImportConflicts = false
    @State private var pendingImportData: Data?
    @State private var pendingImportConflicts = [ReplaceRuleImportConflict]()
    @State private var editingDraft = ReplaceRuleEditorDraft()
    @State private var exportDocument = ReplaceRuleJSONDocument()
    @State private var showsError = false

    public init(viewModel: ReplaceRuleManagementViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        Group {
            ReadManagementScaffold {
                ReadManagementSearchBar(text: $viewModel.searchText)
                groupSummaryStrip
            } content: {
                List(selection: $selection) {
                    ForEach(viewModel.filteredRules) { rule in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(rule.name)
                                    .font(.body)
                                    .lineLimit(1)
                                Text(rule.pattern)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 12)
                            Text(String(rule.order))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Toggle("", isOn: binding(for: rule))
                                .labelsHidden()
                        }
                        .padding(.vertical, 3)
                        .tag(rule.id)
                        .swipeActions(edge: .trailing) {
                            Button {
                                viewModel.debugRuleReportingErrors(ruleID: rule.id, text: "test [AD] text")
                            } label: {
                                Label("调试", systemImage: "stethoscope")
                            }
                            Button {
                                edit(ruleID: rule.id)
                            } label: {
                                Label("编辑", systemImage: "pencil")
                            }
                            Button(role: .destructive) {
                                viewModel.deleteRulesReportingErrors(ids: [rule.id])
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                }
            }
            .navigationTitle("净化规则")
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        editingDraft = ReplaceRuleEditorDraft()
                        isEditing = true
                    } label: {
                        Label("新建", systemImage: "plus")
                    }
                    Button {
                        isImporting = true
                    } label: {
                        Label("导入", systemImage: "square.and.arrow.down")
                    }
                    Button {
                        prepareExport()
                    } label: {
                        Label("导出", systemImage: "square.and.arrow.up")
                    }
                    .disabled(viewModel.rules.isEmpty)
                    Button(role: .destructive) {
                        viewModel.deleteRulesReportingErrors(ids: selection)
                        selection.removeAll()
                    } label: {
                        Label("删除", systemImage: "trash")
                    }
                    .disabled(selection.isEmpty)
                }
            }
            .sheet(isPresented: $isEditing) {
                ReplaceRuleEditorView(
                    draft: $editingDraft,
                    onCancel: { isEditing = false },
                    onSave: { draft in
                        viewModel.saveDraftReportingErrors(draft)
                        if viewModel.errorMessage == nil {
                            isEditing = false
                        }
                    }
                )
            }
            .confirmationDialog(
                "导入冲突",
                isPresented: $showsImportConflicts,
                titleVisibility: .visible
            ) {
                Button("覆盖现有规则") {
                    commitPendingImport()
                }
                Button("取消", role: .cancel) {
                    pendingImportData = nil
                    pendingImportConflicts = []
                }
            } message: {
                Text(importConflictMessage)
            }
            .task {
                viewModel.loadReportingErrors()
            }
            .fileImporter(
                isPresented: $isImporting,
                allowedContentTypes: [.json],
                allowsMultipleSelection: false,
                onCompletion: importResult(_:)
            )
            .fileExporter(
                isPresented: $isExporting,
                document: exportDocument,
                contentType: .json,
                defaultFilename: "replaceRule.json"
            ) { result in
                if case .failure(let error) = result {
                    viewModel.errorMessage = error.localizedDescription
                }
            }
            .onChange(of: viewModel.errorMessage) { message in
                showsError = message != nil
            }
            .alert("错误", isPresented: $showsError) {
                Button("确定") {
                    viewModel.errorMessage = nil
                }
            } message: {
                Text(viewModel.errorMessage ?? "")
            }
        }
    }

    private var groupSummaryStrip: some View {
        ReadSummaryStrip(items: viewModel.groupSummaries) { group in
            ReadSummaryTile(
                title: group.name,
                value: "\(group.enabledCount)/\(group.totalCount)",
                systemImage: "folder"
            )
        }
    }

    private func binding(for rule: ReplaceRuleRowState) -> Binding<Bool> {
        Binding(
            get: { rule.isEnabled },
            set: { enabled in
                viewModel.setEnabledReportingErrors(ruleID: rule.id, enabled: enabled)
            }
        )
    }

    private func importResult(_ result: Result<[URL], Error>) {
        do {
            guard let url = try result.get().first else {
                return
            }
            guard url.startAccessingSecurityScopedResource() else {
                viewModel.errorMessage = "无法访问所选文件。"
                return
            }
            defer { url.stopAccessingSecurityScopedResource() }
            prepareImport(data: try Data(contentsOf: url))
        } catch {
            viewModel.errorMessage = error.localizedDescription
        }
    }

    private var importConflictMessage: String {
        let overwritten = pendingImportConflicts.filter { $0.resolution == .overwrite }
        guard !overwritten.isEmpty else {
            return "不会覆盖现有规则。"
        }
        let names = overwritten.prefix(3).map(\.incomingName).joined(separator: ", ")
        let suffix = overwritten.count > 3 ? "，以及另外 \(overwritten.count - 3) 个" : ""
        return "本次导入将覆盖 \(overwritten.count) 个现有规则：\(names)\(suffix)。"
    }

    private func prepareImport(data: Data) {
        do {
            let conflicts = try viewModel.previewImportConflicts(data: data)
            pendingImportConflicts = conflicts
            pendingImportData = data
            if conflicts.contains(where: { $0.resolution == .overwrite }) {
                showsImportConflicts = true
            } else {
                commitPendingImport()
            }
        } catch {
            pendingImportData = nil
            pendingImportConflicts = []
            viewModel.errorMessage = error.localizedDescription
        }
    }

    private func commitPendingImport() {
        guard let data = pendingImportData else {
            return
        }
        viewModel.importRules(document: ReplaceRuleJSONDocument(data: data))
        pendingImportData = nil
        pendingImportConflicts = []
    }

    private func prepareExport() {
        do {
            exportDocument = try viewModel.exportRulesDocument()
            isExporting = true
        } catch {
            viewModel.errorMessage = error.localizedDescription
        }
    }

    private func edit(ruleID: String) {
        do {
            editingDraft = try viewModel.draft(for: ruleID)
            isEditing = true
        } catch {
            viewModel.errorMessage = error.localizedDescription
        }
    }
}

private struct ReplaceRuleEditorView: View {
    @Binding var draft: ReplaceRuleEditorDraft
    var onCancel: () -> Void
    var onSave: (ReplaceRuleEditorDraft) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("规则") {
                    TextField("名称", text: $draft.name)
                    TextField("匹配内容", text: $draft.pattern, axis: .vertical)
                    TextField("替换内容", text: $draft.replacement, axis: .vertical)
                    TextField("分组", text: $draft.group)
                    Stepper(value: $draft.order, in: -10_000...10_000) {
                        Text("排序 \(draft.order)")
                    }
                    Toggle("启用", isOn: $draft.isEnabled)
                    Toggle("正则", isOn: $draft.isRegex)
                }
                Section("作用范围") {
                    Toggle("正文", isOn: scopeBinding("content"))
                    Toggle("标题", isOn: scopeBinding("title"))
                    Toggle("全部", isOn: scopeBinding("all"))
                }
            }
            .navigationTitle(draft.id == nil ? "新建规则" : "编辑规则")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onSave(draft)
                    }
                    .disabled(draft.pattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func scopeBinding(_ scope: String) -> Binding<Bool> {
        Binding(
            get: {
                draft.scopes.contains { $0.caseInsensitiveCompare(scope) == .orderedSame }
            },
            set: { enabled in
                var scopes = draft.scopes.filter { $0.caseInsensitiveCompare(scope) != .orderedSame }
                if enabled {
                    scopes.append(scope)
                }
                draft.scopes = scopes
            }
        )
    }
}
