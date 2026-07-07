import Combine
import Foundation
import ReadCompatibility
import ReadData
import ReadSpeech
import SwiftUI
import UniformTypeIdentifiers

public struct TtsEngineRowState: Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var url: String
    public var method: String
    public var voice: String?
    public var isEnabled: Bool

    public init(engine: TtsEngineConfig) {
        self.init(id: engine.id, engine: engine)
    }

    public init(id: String, engine: TtsEngineConfig) {
        self.id = id
        self.name = engine.name ?? "Unnamed TTS"
        self.url = engine.urlTemplate
        self.method = engine.method
        self.voice = engine.voiceParameters.voice
        self.isEnabled = engine.isEnabled
    }
}

public struct TtsEngineImportSummary: Equatable, Sendable {
    public var importedCount: Int

    public init(importedCount: Int) {
        self.importedCount = importedCount
    }
}

public struct TtsEngineEditorDraft: Equatable, Sendable {
    public var id: String?
    public var name: String
    public var url: String
    public var method: String
    public var body: String
    public var charset: String
    public var contentType: String
    public var voice: String
    public var speed: Double
    public var pitch: Double
    public var volume: Double
    public var isEnabled: Bool
    public var raw: [String: JSONValue]

    public init(engine: TtsEngineConfig? = nil, storageID: String? = nil) {
        let engine = engine ?? TtsEngineConfig(raw: [:])
        let voiceParameters = engine.voiceParameters
        self.id = storageID
        self.name = engine.name ?? ""
        self.url = engine.urlTemplate
        self.method = engine.method
        self.body = TtsEngineFieldAccess.body(in: engine.raw) ?? ""
        self.charset = engine.charset
        self.contentType = engine.contentType ?? ""
        self.voice = voiceParameters.voice ?? ""
        self.speed = voiceParameters.speed ?? 1
        self.pitch = voiceParameters.pitch ?? 1
        self.volume = voiceParameters.volume ?? 1
        self.isEnabled = engine.isEnabled
        self.raw = engine.raw
    }

    public func makeEngine() -> TtsEngineConfig {
        var updated = raw
        TtsEngineFieldAccess.setText(&updated, keys: ["name"], fallbackKey: "name", value: name)
        TtsEngineFieldAccess.setText(
            &updated,
            keys: ["url", "ttsUrl", "requestUrl"],
            fallbackKey: "url",
            value: url
        )
        TtsEngineFieldAccess.setText(
            &updated,
            keys: ["method", "requestMethod", "httpMethod"],
            fallbackKey: "method",
            value: method.uppercased()
        )
        TtsEngineFieldAccess.setOptionalText(
            &updated,
            keys: ["body", "requestBody", "bodyTemplate"],
            fallbackKey: "body",
            value: body
        )
        TtsEngineFieldAccess.setText(
            &updated,
            keys: ["charset", "encoding"],
            fallbackKey: "charset",
            value: charset
        )
        TtsEngineFieldAccess.setOptionalText(
            &updated,
            keys: ["contentType", "content-type", "content_type"],
            fallbackKey: "contentType",
            value: contentType
        )
        TtsEngineFieldAccess.setOptionalText(
            &updated,
            keys: ["voice", "speaker", "voiceName", "voiceId", "speakerName"],
            fallbackKey: "voice",
            value: voice
        )
        TtsEngineFieldAccess.setNumber(
            &updated,
            keys: ["speed", "rate", "speechRate", "ttsSpeechRate"],
            fallbackKey: "speed",
            value: speed
        )
        TtsEngineFieldAccess.setNumber(
            &updated,
            keys: ["pitch", "speechPitch", "ttsPitch"],
            fallbackKey: "pitch",
            value: pitch
        )
        TtsEngineFieldAccess.setNumber(
            &updated,
            keys: ["volume", "speechVolume", "ttsVolume"],
            fallbackKey: "volume",
            value: volume
        )
        TtsEngineFieldAccess.setBool(&updated, keys: ["enabled", "isEnabled", "enable"], fallbackKey: "enabled", value: isEnabled)
        return TtsEngineConfig(raw: updated)
    }
}

public struct TtsEngineImportConflict: Identifiable, Equatable, Sendable {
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

public struct TtsEngineTestResult: Equatable, Sendable {
    public var engineID: String
    public var request: TtsRequest

    public init(engineID: String, request: TtsRequest) {
        self.engineID = engineID
        self.request = request
    }
}

public struct TtsEngineDebugResult: Equatable, Sendable {
    public var engineID: String
    public var request: TtsRequest
    public var trace: [String]

    public init(engineID: String, request: TtsRequest, trace: [String]) {
        self.engineID = engineID
        self.request = request
        self.trace = trace
    }
}

private enum TtsEngineFieldAccess {
    static func body(in raw: [String: JSONValue]) -> String? {
        firstText(["body", "requestBody", "bodyTemplate"], in: raw)
    }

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

    static func setNumber(_ raw: inout [String: JSONValue], keys: [String], fallbackKey: String, value: Double) {
        raw[existingKey(keys, in: raw) ?? fallbackKey] = .number(value)
    }

    static func setBool(_ raw: inout [String: JSONValue], keys: [String], fallbackKey: String, value: Bool) {
        raw[existingKey(keys, in: raw) ?? fallbackKey] = .bool(value)
    }

    private static func firstText(_ keys: [String], in raw: [String: JSONValue]) -> String? {
        keys.lazy.compactMap { raw[$0]?.textValue }.first
    }

    private static func existingKey(_ keys: [String], in raw: [String: JSONValue]) -> String? {
        keys.first { raw[$0] != nil }
    }
}

public struct TtsEngineJSONDocument: FileDocument, Equatable {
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
public final class TtsEngineManagementViewModel: ObservableObject {
    @Published public private(set) var engines: [TtsEngineRowState] = []
    @Published public var searchText: String = ""
    @Published public private(set) var lastImportSummary: TtsEngineImportSummary?
    @Published public private(set) var lastTestResult: TtsEngineTestResult?
    @Published public private(set) var lastDebugResult: TtsEngineDebugResult?
    @Published public var errorMessage: String?

    private let repository: CompatibilityRepository

    public init(repository: CompatibilityRepository) {
        self.repository = repository
    }

    public var filteredEngines: [TtsEngineRowState] {
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else {
            return engines
        }
        return engines.filter { engine in
            engine.name.localizedCaseInsensitiveContains(keyword)
                || engine.url.localizedCaseInsensitiveContains(keyword)
                || (engine.voice?.localizedCaseInsensitiveContains(keyword) ?? false)
        }
    }

    public func load() throws {
        engines = try repository.ttsEngineRecords().map { record in
            TtsEngineRowState(id: record.storageID, engine: record.engine)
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
    public func importEngines(data: Data) throws -> TtsEngineImportSummary {
        let engines = try decodeEngines(data)
        for engine in engines {
            _ = try repository.saveTtsEngine(engine)
        }
        try load()
        let summary = TtsEngineImportSummary(importedCount: engines.count)
        lastImportSummary = summary
        return summary
    }

    public func importEngines(document: TtsEngineJSONDocument) {
        do {
            _ = try importEngines(data: document.data)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func exportEngines() throws -> Data {
        try RoundTrip.encodeArray(repository.ttsEngines().map { .object($0.raw) })
    }

    public func exportEnginesDocument() throws -> TtsEngineJSONDocument {
        TtsEngineJSONDocument(data: try exportEngines())
    }

    public func draft(for engineID: String? = nil) throws -> TtsEngineEditorDraft {
        guard let engineID else {
            return TtsEngineEditorDraft()
        }
        guard let engine = try repository.ttsEngine(id: engineID) else {
            throw TtsEngineManagementError.engineNotFound(engineID)
        }
        return TtsEngineEditorDraft(engine: engine, storageID: engineID)
    }

    @discardableResult
    public func saveDraft(_ draft: TtsEngineEditorDraft) throws -> String {
        let id = try repository.saveTtsEngine(draft.makeEngine(), storageID: draft.id)
        try load()
        return id
    }

    public func saveDraftReportingErrors(_ draft: TtsEngineEditorDraft) {
        do {
            _ = try saveDraft(draft)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func previewImportConflicts(data: Data) throws -> [TtsEngineImportConflict] {
        let incomingEngines = try decodeEngines(data)
        return try incomingEngines.map { engine in
            let existing = try repository.ttsEngine(id: engine.id)
            return TtsEngineImportConflict(
                id: engine.id,
                incomingName: engine.name ?? "Unnamed TTS",
                existingName: existing?.name,
                resolution: existing == nil ? .create : .overwrite
            )
        }
    }

    public func setEnabled(engineID: String, enabled: Bool) throws {
        guard var engine = try repository.ttsEngine(id: engineID) else {
            return
        }
        engine.raw["enabled"] = .bool(enabled)
        engine.raw["isEnabled"] = .bool(enabled)
        engine.raw["enable"] = .bool(enabled)
        _ = try repository.saveTtsEngine(engine, storageID: engineID)
        try load()
    }

    public func setEnabledReportingErrors(engineID: String, enabled: Bool) {
        do {
            try setEnabled(engineID: engineID, enabled: enabled)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    public func testEngine(
        engineID: String,
        text: String,
        voice: String? = nil
    ) throws -> TtsEngineTestResult? {
        guard let engine = try repository.ttsEngine(id: engineID) else {
            return nil
        }
        let request = engine.renderRequest(text: text, voice: voice)
        let result = TtsEngineTestResult(engineID: engineID, request: request)
        lastTestResult = result
        return result
    }

    @discardableResult
    public func debugEngine(
        engineID: String,
        text: String,
        voice: String? = nil
    ) throws -> TtsEngineDebugResult {
        guard let engine = try repository.ttsEngine(id: engineID) else {
            throw TtsEngineManagementError.engineNotFound(engineID)
        }
        let request = engine.renderRequest(text: text, voice: voice)
        let result = TtsEngineDebugResult(
            engineID: engineID,
            request: request,
            trace: [
                "method=\(request.method)",
                "urlLength=\(request.url.count)",
                "headerCount=\(request.headers.count)",
                "bodyBytes=\(request.body?.utf8.count ?? 0)",
                "charset=\(request.charset)"
            ]
        )
        lastDebugResult = result
        return result
    }

    public func debugEngineReportingErrors(engineID: String, text: String, voice: String? = nil) {
        do {
            _ = try debugEngine(engineID: engineID, text: text, voice: voice)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func testEngineReportingErrors(engineID: String, text: String, voice: String? = nil) {
        do {
            _ = try testEngine(engineID: engineID, text: text, voice: voice)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func deleteEngines(ids: Set<String>) throws {
        for id in ids {
            try repository.deleteTtsEngine(id: id)
        }
        try load()
    }

    public func deleteEnginesReportingErrors(ids: Set<String>) {
        do {
            try deleteEngines(ids: ids)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func decodeEngines(_ data: Data) throws -> [TtsEngineConfig] {
        if let array = try? RoundTrip.decodeArray(data) {
            return array.compactMap { value in
                guard case .object(let object) = value else {
                    return nil
                }
                return TtsEngineConfig(raw: object)
            }
        }
        return [try TtsEngineConfig(data: data)]
    }
}

public enum TtsEngineManagementError: Error, LocalizedError, Equatable {
    case engineNotFound(String)

    public var errorDescription: String? {
        switch self {
        case .engineNotFound(let id):
            return "未找到 TTS 引擎：\(id)"
        }
    }
}

public struct TtsEngineManagementView: View {
    @ObservedObject private var viewModel: TtsEngineManagementViewModel
    @State private var selection = Set<String>()
    @State private var isImporting = false
    @State private var isExporting = false
    @State private var isEditing = false
    @State private var showsImportConflicts = false
    @State private var pendingImportData: Data?
    @State private var pendingImportConflicts = [TtsEngineImportConflict]()
    @State private var editingDraft = TtsEngineEditorDraft()
    @State private var exportDocument = TtsEngineJSONDocument()
    @State private var showsError = false

    public init(viewModel: TtsEngineManagementViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        Group {
            ReadManagementScaffold {
                ReadManagementSearchBar(text: $viewModel.searchText)
            } content: {
                List(selection: $selection) {
                    ForEach(viewModel.filteredEngines) { engine in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(engine.name)
                                    .font(.body)
                                    .lineLimit(1)
                                Text(engine.url)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 12)
                            Text(engine.method)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Toggle("", isOn: binding(for: engine))
                                .labelsHidden()
                        }
                        .padding(.vertical, 3)
                        .tag(engine.id)
                        .swipeActions(edge: .trailing) {
                            Button {
                                viewModel.debugEngineReportingErrors(engineID: engine.id, text: "test")
                            } label: {
                                Label("调试", systemImage: "stethoscope")
                            }
                            Button {
                                edit(engineID: engine.id)
                            } label: {
                                Label("编辑", systemImage: "pencil")
                            }
                            Button(role: .destructive) {
                                viewModel.deleteEnginesReportingErrors(ids: [engine.id])
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                }
            }
            .navigationTitle("TTS 引擎")
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        editingDraft = TtsEngineEditorDraft()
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
                    .disabled(viewModel.engines.isEmpty)
                    Button(role: .destructive) {
                        viewModel.deleteEnginesReportingErrors(ids: selection)
                        selection.removeAll()
                    } label: {
                        Label("删除", systemImage: "trash")
                    }
                    .disabled(selection.isEmpty)
                }
            }
            .sheet(isPresented: $isEditing) {
                TtsEngineEditorView(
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
                Button("覆盖现有引擎") {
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
                defaultFilename: "httpTTS.json"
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

    private func binding(for engine: TtsEngineRowState) -> Binding<Bool> {
        Binding(
            get: { engine.isEnabled },
            set: { enabled in
                viewModel.setEnabledReportingErrors(engineID: engine.id, enabled: enabled)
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
            return "不会覆盖现有引擎。"
        }
        let names = overwritten.prefix(3).map(\.incomingName).joined(separator: ", ")
        let suffix = overwritten.count > 3 ? "，以及另外 \(overwritten.count - 3) 个" : ""
        return "本次导入将覆盖 \(overwritten.count) 个现有引擎：\(names)\(suffix)。"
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
        viewModel.importEngines(document: TtsEngineJSONDocument(data: data))
        pendingImportData = nil
        pendingImportConflicts = []
    }

    private func prepareExport() {
        do {
            exportDocument = try viewModel.exportEnginesDocument()
            isExporting = true
        } catch {
            viewModel.errorMessage = error.localizedDescription
        }
    }

    private func edit(engineID: String) {
        do {
            editingDraft = try viewModel.draft(for: engineID)
            isEditing = true
        } catch {
            viewModel.errorMessage = error.localizedDescription
        }
    }
}

private struct TtsEngineEditorView: View {
    @Binding var draft: TtsEngineEditorDraft
    var onCancel: () -> Void
    var onSave: (TtsEngineEditorDraft) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("引擎") {
                    TextField("名称", text: $draft.name)
                    Picker("请求方法", selection: $draft.method) {
                        Text("GET").tag("GET")
                        Text("POST").tag("POST")
                    }
                    TextField("URL", text: $draft.url, axis: .vertical)
                    TextField("请求体", text: $draft.body, axis: .vertical)
                    TextField("字符集", text: $draft.charset)
                    TextField("内容类型", text: $draft.contentType)
                    Toggle("启用", isOn: $draft.isEnabled)
                }
                Section("声音") {
                    TextField("声音", text: $draft.voice)
                    Stepper(value: $draft.speed, in: 0.25...4, step: 0.05) {
                        Text("语速 \(formatted(draft.speed))")
                    }
                    Stepper(value: $draft.pitch, in: 0.25...4, step: 0.05) {
                        Text("音调 \(formatted(draft.pitch))")
                    }
                    Stepper(value: $draft.volume, in: 0...2, step: 0.05) {
                        Text("音量 \(formatted(draft.volume))")
                    }
                }
            }
            .navigationTitle(draft.id == nil ? "新建 TTS" : "编辑 TTS")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onSave(draft)
                    }
                    .disabled(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || draft.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func formatted(_ value: Double) -> String {
        String(format: "%.2f", value)
    }
}
