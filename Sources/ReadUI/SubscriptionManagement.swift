import Combine
import Foundation
import ReadCompatibility
import ReadData
import ReadSourceEngine
import SwiftUI
import UniformTypeIdentifiers

public struct SubscriptionSourceRowState: Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var url: String?
    public var group: String?
    public var kind: SubscriptionSourceKind
    public var isEnabled: Bool

    public init(source: SubscriptionSourceEnvelope) {
        self.id = source.id
        self.name = source.name ?? "Unnamed Subscription"
        self.url = source.url
        self.group = source.group
        self.kind = source.kind
        self.isEnabled = source.isEnabled
    }
}

public struct SubscriptionSourceGroupSummary: Identifiable, Equatable, Sendable {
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

public struct SubscriptionFeedItemRowState: Identifiable, Equatable, Sendable {
    public var id: String
    public var sourceID: String
    public var title: String
    public var url: String?
    public var summary: String?
    public var publishedAt: String?
    public var fetchedAt: String
    public var isRead: Bool

    public init(record: SubscriptionFeedItemRecord) {
        self.id = record.id
        self.sourceID = record.sourceID
        self.title = record.title
        self.url = record.url
        self.summary = record.summary
        self.publishedAt = record.publishedAt
        self.fetchedAt = record.fetchedAt
        self.isRead = record.isRead
    }
}

public struct SubscriptionSourceEditorDraft: Equatable, Sendable {
    public var id: String?
    public var name: String
    public var url: String
    public var group: String
    public var kind: SubscriptionSourceKind
    public var isEnabled: Bool
    public var raw: [String: JSONValue]

    public init(source: SubscriptionSourceEnvelope? = nil, storageID: String? = nil) {
        let source = source ?? SubscriptionSourceEnvelope(raw: [:])
        self.id = storageID
        self.name = source.name ?? ""
        self.url = source.url ?? ""
        self.group = source.group ?? ""
        self.kind = source.kind
        self.isEnabled = source.isEnabled
        self.raw = source.raw
    }

    public func makeSource() -> SubscriptionSourceEnvelope {
        var updated = raw
        SubscriptionSourceFieldAccess.setText(
            &updated,
            keys: ["name", "title", "sourceName"],
            fallbackKey: "name",
            value: name
        )
        SubscriptionSourceFieldAccess.setText(
            &updated,
            keys: ["url", "sourceUrl", "feedUrl"],
            fallbackKey: "url",
            value: url
        )
        SubscriptionSourceFieldAccess.setOptionalText(
            &updated,
            keys: ["sourceGroup", "group", "groupName"],
            fallbackKey: "sourceGroup",
            value: group
        )
        SubscriptionSourceFieldAccess.setKind(&updated, kind: kind)
        SubscriptionSourceFieldAccess.setEnabled(&updated, enabled: isEnabled)
        return SubscriptionSourceEnvelope(raw: updated)
    }
}

public struct SubscriptionSourceImportSummary: Equatable, Sendable {
    public var importedCount: Int

    public init(importedCount: Int) {
        self.importedCount = importedCount
    }
}

public struct SubscriptionSourceImportConflict: Identifiable, Equatable, Sendable {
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

public struct SubscriptionFeedPreview: Equatable, Sendable {
    public var sourceID: String?
    public var kind: SubscriptionSourceKind
    public var title: String?
    public var items: [SubscriptionItem]

    public init(
        sourceID: String? = nil,
        kind: SubscriptionSourceKind,
        title: String? = nil,
        items: [SubscriptionItem]
    ) {
        self.sourceID = sourceID
        self.kind = kind
        self.title = title
        self.items = items
    }
}

private enum SubscriptionSourceFieldAccess {
    static func setText(
        _ raw: inout [String: JSONValue],
        keys: [String],
        fallbackKey: String,
        value: String
    ) {
        raw[existingKey(keys, in: raw) ?? fallbackKey] = .string(value.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func setOptionalText(
        _ raw: inout [String: JSONValue],
        keys: [String],
        fallbackKey: String,
        value: String
    ) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if let key = existingKey(keys, in: raw) {
            raw[key] = .string(trimmed)
        } else if !trimmed.isEmpty {
            raw[fallbackKey] = .string(trimmed)
        }
    }

    static func setKind(_ raw: inout [String: JSONValue], kind: SubscriptionSourceKind) {
        raw[existingKey(["kind", "type", "sourceType"], in: raw) ?? "kind"] = .string(kind.rawValue)
    }

    static func setEnabled(_ raw: inout [String: JSONValue], enabled: Bool) {
        let keys = ["enabled", "isEnabled", "enable"]
        let existingKeys = keys.filter { raw[$0] != nil }
        if existingKeys.isEmpty {
            raw["enabled"] = .bool(enabled)
        } else {
            for key in existingKeys {
                raw[key] = .bool(enabled)
            }
        }
    }

    private static func existingKey(_ keys: [String], in raw: [String: JSONValue]) -> String? {
        keys.first { raw[$0] != nil }
    }
}

public struct SubscriptionSourceJSONDocument: FileDocument, Equatable {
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

public struct SubscriptionOPMLDocument: FileDocument, Equatable {
    public static var readableContentTypes: [UTType] { [.xml] }
    public static var writableContentTypes: [UTType] { [.xml] }

    public var data: Data

    public init(data: Data = Data()) {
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
public final class SubscriptionManagementViewModel: ObservableObject {
    @Published public private(set) var sources: [SubscriptionSourceRowState] = []
    @Published public private(set) var items: [SubscriptionFeedItemRowState] = []
    @Published public var searchText: String = ""
    @Published public var showsUnreadOnly: Bool = false
    @Published public private(set) var lastImportSummary: SubscriptionSourceImportSummary?
    @Published public private(set) var lastPreview: SubscriptionFeedPreview?
    @Published public private(set) var lastDeletedItemCount: Int?
    @Published public var errorMessage: String?

    private let repository: CompatibilityRepository
    private let parser: SubscriptionFeedParser

    public init(
        repository: CompatibilityRepository,
        parser: SubscriptionFeedParser = SubscriptionFeedParser()
    ) {
        self.repository = repository
        self.parser = parser
    }

    public var filteredSources: [SubscriptionSourceRowState] {
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else {
            return sources
        }
        return sources.filter { source in
            source.name.localizedCaseInsensitiveContains(keyword)
                || (source.url?.localizedCaseInsensitiveContains(keyword) ?? false)
                || (source.group?.localizedCaseInsensitiveContains(keyword) ?? false)
                || source.kind.rawValue.localizedCaseInsensitiveContains(keyword)
        }
    }

    public var groupSummaries: [SubscriptionSourceGroupSummary] {
        let grouped = Dictionary(grouping: sources) { source in
            source.group?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                ? source.group!
                : source.kind.rawValue.uppercased()
        }
        return grouped.keys.sorted().map { name in
            let rows = grouped[name] ?? []
            return SubscriptionSourceGroupSummary(
                name: name,
                totalCount: rows.count,
                enabledCount: rows.filter(\.isEnabled).count
            )
        }
    }

    public var filteredItems: [SubscriptionFeedItemRowState] {
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return items.filter { item in
            guard !showsUnreadOnly || !item.isRead else {
                return false
            }
            guard !keyword.isEmpty else {
                return true
            }
            return item.title.localizedCaseInsensitiveContains(keyword)
                || item.sourceID.localizedCaseInsensitiveContains(keyword)
                || (item.url?.localizedCaseInsensitiveContains(keyword) ?? false)
                || (item.summary?.localizedCaseInsensitiveContains(keyword) ?? false)
        }
    }

    public var unreadItemCount: Int {
        items.filter { !$0.isRead }.count
    }

    public func load() throws {
        sources = try repository.subscriptionSources().map(SubscriptionSourceRowState.init(source:))
        items = try repository.subscriptionFeedItems().map(SubscriptionFeedItemRowState.init(record:))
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
    public func importSources(data: Data) throws -> SubscriptionSourceImportSummary {
        let sources = try decodeSources(data)
        for source in sources {
            _ = try repository.saveSubscriptionSource(source)
        }
        try load()
        let summary = SubscriptionSourceImportSummary(importedCount: sources.count)
        lastImportSummary = summary
        return summary
    }

    public func importSources(document: SubscriptionSourceJSONDocument) {
        do {
            _ = try importSources(data: document.data)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func exportSources() throws -> Data {
        try RoundTrip.encodeArray(repository.subscriptionSources().map { .object($0.raw) })
    }

    public func exportSourcesDocument() throws -> SubscriptionSourceJSONDocument {
        SubscriptionSourceJSONDocument(data: try exportSources())
    }

    public func exportSourcesOPML(title: String = "阅读 iOS 订阅") throws -> Data {
        try SubscriptionOPMLCodec().exportSources(repository.subscriptionSources(), title: title)
    }

    public func exportSourcesOPMLDocument(title: String = "阅读 iOS 订阅") throws -> SubscriptionOPMLDocument {
        SubscriptionOPMLDocument(data: try exportSourcesOPML(title: title))
    }

    public func draft(for sourceID: String? = nil) throws -> SubscriptionSourceEditorDraft {
        guard let sourceID else {
            return SubscriptionSourceEditorDraft()
        }
        guard let source = try repository.subscriptionSource(id: sourceID) else {
            throw SubscriptionManagementError.sourceNotFound(sourceID)
        }
        return SubscriptionSourceEditorDraft(source: source, storageID: sourceID)
    }

    @discardableResult
    public func saveDraft(_ draft: SubscriptionSourceEditorDraft) throws -> String {
        let source = draft.makeSource()
        let newID = try repository.saveSubscriptionSource(source)
        if let oldID = draft.id, oldID != newID {
            try repository.deleteSubscriptionSource(id: oldID)
        }
        try load()
        return newID
    }

    public func saveDraftReportingErrors(_ draft: SubscriptionSourceEditorDraft) {
        do {
            _ = try saveDraft(draft)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func previewImportConflicts(data: Data) throws -> [SubscriptionSourceImportConflict] {
        let incomingSources = try decodeSources(data)
        return try incomingSources.map { source in
            let existing = try repository.subscriptionSource(id: source.id)
            return SubscriptionSourceImportConflict(
                id: source.id,
                incomingName: source.name ?? "Unnamed Subscription",
                existingName: existing?.name,
                resolution: existing == nil ? .create : .overwrite
            )
        }
    }

    public func setEnabled(sourceID: String, enabled: Bool) throws {
        guard var source = try repository.subscriptionSource(id: sourceID) else {
            return
        }
        SubscriptionSourceFieldAccess.setEnabled(&source.raw, enabled: enabled)
        _ = try repository.saveSubscriptionSource(source)
        try load()
    }

    public func setEnabledReportingErrors(sourceID: String, enabled: Bool) {
        do {
            try setEnabled(sourceID: sourceID, enabled: enabled)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    public func previewFeed(
        data: Data,
        kind: SubscriptionSourceKind,
        sourceID: String? = nil
    ) throws -> SubscriptionFeedPreview {
        let feed = try parser.parse(data: data, kind: kind)
        let preview = SubscriptionFeedPreview(
            sourceID: sourceID,
            kind: kind,
            title: feed.title,
            items: feed.items
        )
        lastPreview = preview
        return preview
    }

    @discardableResult
    public func previewFeed(
        text: String,
        kind: SubscriptionSourceKind,
        sourceID: String? = nil
    ) throws -> SubscriptionFeedPreview {
        try previewFeed(data: Data(text.utf8), kind: kind, sourceID: sourceID)
    }

    @discardableResult
    public func previewFeedForSource(sourceID: String, data: Data) throws -> SubscriptionFeedPreview {
        guard let source = try repository.subscriptionSource(id: sourceID) else {
            throw SubscriptionManagementError.sourceNotFound(sourceID)
        }
        return try previewFeed(data: data, kind: source.kind, sourceID: sourceID)
    }

    public func previewFeedReportingErrors(
        text: String,
        kind: SubscriptionSourceKind,
        sourceID: String? = nil
    ) {
        do {
            _ = try previewFeed(text: text, kind: kind, sourceID: sourceID)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func resetPreview() {
        lastPreview = nil
    }

    public func deleteSources(ids: Set<String>) throws {
        for id in ids {
            try repository.deleteSubscriptionSource(id: id)
        }
        try load()
    }

    public func deleteSourcesReportingErrors(ids: Set<String>) {
        do {
            try deleteSources(ids: ids)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func markItemRead(id: String, isRead: Bool, readAt: String? = nil) throws {
        try repository.markSubscriptionFeedItemRead(
            id: id,
            isRead: isRead,
            readAt: readAt ?? SubscriptionManagementClock.nowString()
        )
        try load()
    }

    public func markItemReadReportingErrors(id: String, isRead: Bool) {
        do {
            try markItemRead(id: id, isRead: isRead)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    public func deleteItems(ids: Set<String>) throws -> Int {
        let count = try repository.deleteSubscriptionFeedItems(ids: ids)
        try load()
        lastDeletedItemCount = count
        return count
    }

    public func deleteItemsReportingErrors(ids: Set<String>) {
        do {
            _ = try deleteItems(ids: ids)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func decodeSources(_ data: Data) throws -> [SubscriptionSourceEnvelope] {
        if let array = try? RoundTrip.decodeArray(data) {
            return array.compactMap { value in
                guard case .object(let object) = value else {
                    return nil
                }
                return SubscriptionSourceEnvelope(raw: object)
            }
        }
        if let object = try? RoundTrip.decodeObject(data) {
            return [SubscriptionSourceEnvelope(raw: object)]
        }
        let opmlSources = try SubscriptionOPMLCodec().importSources(data: data)
        if !opmlSources.isEmpty {
            return opmlSources
        }
        _ = try RoundTrip.decodeObject(data)
        return []
    }
}

private enum SubscriptionManagementClock {
    static func nowString() -> String {
        ISO8601DateFormatter().string(from: Date())
    }
}

public enum SubscriptionManagementError: Error, LocalizedError, Equatable {
    case sourceNotFound(String)

    public var errorDescription: String? {
        switch self {
        case .sourceNotFound(let id):
            return "未找到订阅来源：\(id)"
        }
    }
}

private enum SubscriptionManagementTab: String, Hashable {
    case sources
    case items
}

public struct SubscriptionManagementView: View {
    @ObservedObject private var viewModel: SubscriptionManagementViewModel
    @State private var selection = Set<String>()
    @State private var itemSelection = Set<String>()
    @State private var selectedTab = SubscriptionManagementTab.sources
    @State private var isImporting = false
    @State private var isExporting = false
    @State private var isEditing = false
    @State private var isPreviewing = false
    @State private var showsImportConflicts = false
    @State private var pendingImportData: Data?
    @State private var pendingImportConflicts = [SubscriptionSourceImportConflict]()
    @State private var editingDraft = SubscriptionSourceEditorDraft()
    @State private var exportDocument = SubscriptionSourceJSONDocument()
    @State private var opmlExportDocument = SubscriptionOPMLDocument()
    @State private var isExportingOPML = false
    @State private var previewInput = ""
    @State private var previewKind: SubscriptionSourceKind = .rss
    @State private var previewSourceID: String?
    @State private var showsError = false

    public init(viewModel: SubscriptionManagementViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        Group {
            ReadManagementScaffold {
                ReadManagementSearchBar(text: $viewModel.searchText)
                Picker("订阅视图", selection: $selectedTab) {
                    Label("来源", systemImage: "dot.radiowaves.left.and.right")
                        .tag(SubscriptionManagementTab.sources)
                    Label("条目", systemImage: "list.bullet")
                        .tag(SubscriptionManagementTab.items)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            } content: {
                switch selectedTab {
                case .sources:
                    sourceList
                case .items:
                    itemList
                }
            }
            .navigationTitle("订阅")
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        editingDraft = SubscriptionSourceEditorDraft()
                        isEditing = true
                    } label: {
                        Label("新建", systemImage: "plus")
                    }
                    Button {
                        preview(source: nil)
                    } label: {
                        Label("预览", systemImage: "doc.text.magnifyingglass")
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
                    .disabled(viewModel.sources.isEmpty)
                    Button {
                        prepareOPMLExport()
                    } label: {
                        Label("OPML", systemImage: "doc.richtext")
                    }
                    .disabled(viewModel.sources.isEmpty)
                    Button(role: .destructive) {
                        deleteSelectedRows()
                    } label: {
                        Label("删除", systemImage: "trash")
                    }
                    .disabled(deleteSelectionIsEmpty)
                }
            }
            .sheet(isPresented: $isEditing) {
                SubscriptionSourceEditorView(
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
            .sheet(isPresented: $isPreviewing) {
                SubscriptionPreviewView(
                    kind: $previewKind,
                    input: $previewInput,
                    preview: viewModel.lastPreview,
                    onCancel: { isPreviewing = false },
                    onRun: { kind, input in
                        viewModel.previewFeedReportingErrors(
                            text: input,
                            kind: kind,
                            sourceID: previewSourceID
                        )
                    }
                )
            }
            .confirmationDialog(
                "导入冲突",
                isPresented: $showsImportConflicts,
                titleVisibility: .visible
            ) {
                Button("覆盖现有订阅") {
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
                allowedContentTypes: [.json, .xml],
                allowsMultipleSelection: false,
                onCompletion: importResult(_:)
            )
            .fileExporter(
                isPresented: $isExporting,
                document: exportDocument,
                contentType: .json,
                defaultFilename: "subscriptionSource.json"
            ) { result in
                if case .failure(let error) = result {
                    viewModel.errorMessage = error.localizedDescription
                }
            }
            .fileExporter(
                isPresented: $isExportingOPML,
                document: opmlExportDocument,
                contentType: .xml,
                defaultFilename: "subscriptionSource.opml"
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

    private var sourceList: some View {
        VStack(spacing: 0) {
            sourceGroupSummaryStrip
            List(selection: $selection) {
                ForEach(viewModel.filteredSources) { source in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(source.name)
                                .font(.body)
                                .lineLimit(1)
                            if let url = source.url {
                                Text(url)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 12)
                        Text(source.kind.rawValue.uppercased())
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Toggle("", isOn: binding(for: source))
                            .labelsHidden()
                    }
                    .padding(.vertical, 3)
                    .tag(source.id)
                    .swipeActions(edge: .trailing) {
                        Button {
                            preview(source: source)
                        } label: {
                            Label("预览", systemImage: "doc.text.magnifyingglass")
                        }
                        Button {
                            edit(sourceID: source.id)
                        } label: {
                            Label("编辑", systemImage: "pencil")
                        }
                        Button(role: .destructive) {
                            viewModel.deleteSourcesReportingErrors(ids: [source.id])
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
            }
        }
    }

    private var sourceGroupSummaryStrip: some View {
        ReadSummaryStrip(items: viewModel.groupSummaries) { group in
            ReadSummaryTile(
                title: group.name,
                value: "\(group.enabledCount)/\(group.totalCount)",
                systemImage: "folder"
            )
        }
    }

    private var itemList: some View {
        VStack(spacing: 0) {
            Toggle(isOn: $viewModel.showsUnreadOnly) {
                Text("仅未读")
                Text("\(viewModel.unreadItemCount) 个未读")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            List(selection: $itemSelection) {
                ForEach(viewModel.filteredItems) { item in
                    HStack(spacing: 10) {
                        Image(systemName: item.isRead ? "checkmark.circle" : "circle.fill")
                            .foregroundStyle(item.isRead ? Color.secondary : Color.accentColor)
                            .frame(width: 20)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.title)
                                .font(.body)
                                .lineLimit(1)
                            Text(item.url ?? item.sourceID)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 12)
                        Text(item.sourceID)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .padding(.vertical, 3)
                    .tag(item.id)
                    .swipeActions(edge: .trailing) {
                        Button {
                            viewModel.markItemReadReportingErrors(id: item.id, isRead: !item.isRead)
                        } label: {
                            Label(item.isRead ? "标为未读" : "标为已读", systemImage: item.isRead ? "circle" : "checkmark.circle")
                        }
                        Button(role: .destructive) {
                            viewModel.deleteItemsReportingErrors(ids: [item.id])
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
            }
        }
    }

    private var deleteSelectionIsEmpty: Bool {
        switch selectedTab {
        case .sources:
            return selection.isEmpty
        case .items:
            return itemSelection.isEmpty
        }
    }

    private func deleteSelectedRows() {
        switch selectedTab {
        case .sources:
            viewModel.deleteSourcesReportingErrors(ids: selection)
            selection.removeAll()
        case .items:
            viewModel.deleteItemsReportingErrors(ids: itemSelection)
            itemSelection.removeAll()
        }
    }

    private func binding(for source: SubscriptionSourceRowState) -> Binding<Bool> {
        Binding(
            get: { source.isEnabled },
            set: { enabled in
                viewModel.setEnabledReportingErrors(sourceID: source.id, enabled: enabled)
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
            return "不会覆盖现有订阅。"
        }
        let names = overwritten.prefix(3).map(\.incomingName).joined(separator: ", ")
        let suffix = overwritten.count > 3 ? "，以及另外 \(overwritten.count - 3) 个" : ""
        return "本次导入将覆盖 \(overwritten.count) 个现有订阅：\(names)\(suffix)。"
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
        viewModel.importSources(document: SubscriptionSourceJSONDocument(data: data))
        pendingImportData = nil
        pendingImportConflicts = []
    }

    private func prepareExport() {
        do {
            exportDocument = try viewModel.exportSourcesDocument()
            isExporting = true
        } catch {
            viewModel.errorMessage = error.localizedDescription
        }
    }

    private func prepareOPMLExport() {
        do {
            opmlExportDocument = try viewModel.exportSourcesOPMLDocument()
            isExportingOPML = true
        } catch {
            viewModel.errorMessage = error.localizedDescription
        }
    }

    private func edit(sourceID: String) {
        do {
            editingDraft = try viewModel.draft(for: sourceID)
            isEditing = true
        } catch {
            viewModel.errorMessage = error.localizedDescription
        }
    }

    private func preview(source: SubscriptionSourceRowState?) {
        viewModel.resetPreview()
        previewSourceID = source?.id
        previewKind = source?.kind ?? .rss
        previewInput = ""
        isPreviewing = true
    }
}

private struct SubscriptionSourceEditorView: View {
    @Binding var draft: SubscriptionSourceEditorDraft
    var onCancel: () -> Void
    var onSave: (SubscriptionSourceEditorDraft) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("订阅") {
                    TextField("名称", text: $draft.name)
                    TextField("URL", text: $draft.url, axis: .vertical)
                    TextField("分组", text: $draft.group)
                    Picker("类型", selection: $draft.kind) {
                        ForEach(SubscriptionSourceKind.allCases, id: \.self) { kind in
                            Text(kind.rawValue.uppercased()).tag(kind)
                        }
                    }
                    Toggle("启用", isOn: $draft.isEnabled)
                }
            }
            .navigationTitle(draft.id == nil ? "新建订阅" : "编辑订阅")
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
}

private struct SubscriptionPreviewView: View {
    @Binding var kind: SubscriptionSourceKind
    @Binding var input: String
    var preview: SubscriptionFeedPreview?
    var onCancel: () -> Void
    var onRun: (SubscriptionSourceKind, String) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("输入") {
                    Picker("类型", selection: $kind) {
                        ForEach(SubscriptionSourceKind.allCases, id: \.self) { kind in
                            Text(kind.rawValue.uppercased()).tag(kind)
                        }
                    }
                    TextEditor(text: $input)
                        .font(.system(.body, design: .monospaced))
                        .frame(minHeight: 180)
                }
                if let preview {
                    Section("预览") {
                        if let title = preview.title {
                            Text(title)
                                .font(.headline)
                        }
                        Text("\(preview.items.count) 个条目")
                            .foregroundStyle(.secondary)
                        ForEach(Array(preview.items.enumerated()), id: \.offset) { _, item in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.title)
                                    .lineLimit(1)
                                if let url = item.url {
                                    Text(url)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("订阅预览")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("运行") {
                        onRun(kind, input)
                    }
                    .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
