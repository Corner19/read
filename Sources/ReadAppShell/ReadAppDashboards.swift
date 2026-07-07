import Foundation
import ReadCompatibility
import ReadData
import ReadPurify
import ReadShareImport
import ReadSourceEngine
import ReadSpeech
import ReadUI
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

struct MeDashboard: View {
    let snapshot: ReadAppSnapshot
    var openSection: (MeDashboardRoute) -> Void

    var body: some View {
        List {
            ForEach(ReadAppSectionGroup.allCases) { group in
                let items = items(for: group)
                if !items.isEmpty {
                    Section(group.title) {
                        ForEach(items) { item in
                            Button {
                                openSection(item.route)
                            } label: {
                                HStack(spacing: 12) {
                                    Label {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(item.title)
                                                .foregroundStyle(.primary)
                                            Text(item.detail)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    } icon: {
                                        Image(systemName: item.systemImage)
                                            .foregroundStyle(.tint)
                                    }
                                    Spacer(minLength: 12)
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .navigationTitle("我")
    }

    private func items(for group: ReadAppSectionGroup) -> [MeDashboardItem] {
        if group == .library {
            return [
                MeDashboardItem(
                    id: "bookshelfManagement",
                    title: "书架管理",
                    detail: "\(snapshot.shelfBookCount) 本书，分组、书架书籍",
                    systemImage: "books.vertical",
                    route: .bookshelfManagement
                ),
                item(for: .reader)
            ]
        }

        return group.sections.map(item(for:))
    }

    private func item(for section: ReadAppSection) -> MeDashboardItem {
        MeDashboardItem(
            id: section.id,
            title: section.title,
            detail: detail(for: section),
            systemImage: section.systemImage,
            route: .section(section)
        )
    }

    private func detail(for section: ReadAppSection) -> String {
        switch section {
        case .bookshelf:
            return "\(snapshot.shelfBookCount) 本书"
        case .reader:
            return "阅读、书签与章节缓存"
        case .sources:
            return "\(snapshot.bookSourceCount) 个书源"
        case .subscriptions:
            return "\(snapshot.subscriptionCount) 个订阅"
        case .tts:
            return "\(snapshot.ttsEngineCount) 个 TTS 引擎"
        case .purify:
            return "\(snapshot.replaceRuleCount) 条净化规则"
        case .backup:
            return "导入、备份与 WebDAV 同步"
        case .settings:
            return "\(snapshot.settingsCount) 项设置"
        case .diagnostics:
            return "追踪与调试信息"
        case .compliance:
            return "隐私、免责声明与版权投诉"
        }
    }
}

public struct ReadAppBootstrapView: View {
    private let bootstrap: ReadAppBootstrap
    private let seedDemoDataOnLaunch: Bool

    public init(bootstrap: ReadAppBootstrap, seedDemoDataOnLaunch: Bool = false) {
        self.bootstrap = bootstrap
        self.seedDemoDataOnLaunch = seedDemoDataOnLaunch
    }

    public var body: some View {
        switch bootstrap {
        case let .ready(store):
            ReadAppRootView(
                viewModel: ReadAppRootViewModel(store: store),
                seedDemoDataOnLaunch: seedDemoDataOnLaunch
            )
        case let .failed(failure):
            ReadAppLaunchFailureView(failure: failure)
        }
    }
}

struct ReadAppLaunchFailureView: View {
    let failure: ReadAppBootstrapFailure

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 36, weight: .semibold))
                    .foregroundStyle(.orange)
                Text(failure.message)
                    .font(.title2.weight(.semibold))
                Text(failure.recoveryHint)
                    .foregroundStyle(.secondary)
                if !failure.debugSummary.isEmpty {
                    Text(failure.debugSummary)
                        .font(.footnote.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
            .padding()
            .frame(maxWidth: 520, alignment: .leading)
            .navigationTitle("阅读")
        }
    }
}

public struct ReadAppShellApp: App {
    private let bootstrap: ReadAppBootstrap

    public init() {
        self.bootstrap = .appSupportStore()
    }

    public init(store: ReadAppStore) {
        self.bootstrap = .ready(store)
    }

    public var body: some Scene {
        WindowGroup {
            ReadAppBootstrapView(bootstrap: bootstrap)
        }
    }
}

enum ReaderDashboardTab: String, Hashable {
    case reader
    case bookmarks
    case cache
}

extension View {
    @ViewBuilder
    func homeReaderPresentation<Content: View>(
        item: Binding<HomeBookReaderDestination?>,
        @ViewBuilder content: @escaping (HomeBookReaderDestination) -> Content
    ) -> some View {
        #if os(macOS)
        sheet(item: item, content: content)
        #else
        fullScreenCover(item: item, content: content)
        #endif
    }
}

struct ReaderDashboard: View {
    @StateObject private var viewModel: ReaderDashboardViewModel
    @State private var selectedTab = ReaderDashboardTab.reader
    private let repository: CompatibilityRepository
    @ObservedObject private var traceStore: ReadSourceTraceStore

    init(repository: CompatibilityRepository, traceStore: ReadSourceTraceStore) {
        self.repository = repository
        self.traceStore = traceStore
        _viewModel = StateObject(wrappedValue: ReaderDashboardViewModel(repository: repository))
    }

    var body: some View {
        ReadManagementScaffold {
            Picker("阅读视图", selection: $selectedTab) {
                Label("阅读", systemImage: "text.book.closed")
                    .tag(ReaderDashboardTab.reader)
                Label("书签", systemImage: "bookmark")
                    .tag(ReaderDashboardTab.bookmarks)
                Label("缓存", systemImage: "tray.full")
                    .tag(ReaderDashboardTab.cache)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        } content: {
            switch selectedTab {
            case .reader:
                readerSurface
            case .bookmarks:
                ReaderBookmarkManagementView(
                    viewModel: ReaderBookmarkManagementViewModel(repository: repository),
                    onSourceTrace: { trace, title in
                        traceStore.append(trace, title: title)
                    }
                )
            case .cache:
                ChapterCacheManagementView(
                    viewModel: ChapterCacheManagementViewModel(repository: repository)
                )
            }
        }
        .navigationTitle("阅读")
        .task {
            viewModel.load()
        }
    }

    @ViewBuilder
    private var readerSurface: some View {
        if let document = viewModel.state.document {
            TextReaderView(viewModel: TextReaderViewModel(document: document))
        } else {
            ReaderEmptyStateView(message: viewModel.state.emptyMessage ?? "暂无可阅读章节。")
        }
    }
}

@MainActor
final class ReaderDashboardViewModel: ObservableObject {
    @Published private(set) var state = ReadAppReaderLaunchState(
        emptyMessage: "添加书籍或导入备份后即可开始阅读。"
    )

    private let repository: CompatibilityRepository
    private let resolver: ReadAppReaderDocumentResolver

    init(
        repository: CompatibilityRepository,
        resolver: ReadAppReaderDocumentResolver = ReadAppReaderDocumentResolver()
    ) {
        self.repository = repository
        self.resolver = resolver
    }

    func load() {
        do {
            state = try resolver.launchState(repository: repository)
        } catch {
            state = ReadAppReaderLaunchState(
                emptyMessage: "无法加载阅读状态：\(error.localizedDescription)"
            )
        }
    }
}

struct ReaderEmptyStateView: View {
    let message: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "text.book.closed")
                .font(.system(size: 36, weight: .semibold))
                .foregroundStyle(.secondary)
            Text("暂无可读内容")
                .font(.title2.weight(.semibold))
            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

enum BackupDashboardTab: String, Hashable {
    case `import`
    case sync
}

struct BackupDashboard: View {
    let snapshot: ReadAppSnapshot
    @ObservedObject private var importViewModel: CompatibilityImportCenterViewModel
    @State private var selectedTab = BackupDashboardTab.import
    @StateObject private var conflictViewModel = WebDAVSyncConflictViewModel(
        local: WebDAVBackupVersion(
            path: "backup/latest.zip",
            byteCount: 24_576,
            modifiedAt: "2026-07-03T10:00:00Z"
        ),
        remote: WebDAVBackupVersion(
            path: "backup/latest.zip",
            byteCount: 18_432,
            modifiedAt: "Fri, 03 Jul 2026 09:30:00 GMT"
        ),
        anchor: WebDAVSyncAnchor(
            local: WebDAVBackupVersion(path: "backup/latest.zip", byteCount: 8_192, modifiedAt: "2026-07-03T08:00:00Z"),
            remote: WebDAVBackupVersion(path: "backup/latest.zip", byteCount: 8_192, modifiedAt: "Fri, 03 Jul 2026 08:00:00 GMT")
        )
    )

    init(snapshot: ReadAppSnapshot, importViewModel: CompatibilityImportCenterViewModel) {
        self.snapshot = snapshot
        self.importViewModel = importViewModel
    }

    var body: some View {
        ReadManagementScaffold {
            Picker("备份视图", selection: $selectedTab) {
                Label("导入", systemImage: "square.and.arrow.down")
                    .tag(BackupDashboardTab.import)
                Label("同步", systemImage: "arrow.triangle.2.circlepath")
                    .tag(BackupDashboardTab.sync)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        } content: {
            switch selectedTab {
            case .import:
                CompatibilityImportCenterView(viewModel: importViewModel)
            case .sync:
                syncDashboard
            }
        }
        .navigationTitle("备份")
    }

    private var syncDashboard: some View {
        List {
            Section("摘要") {
                CountRow(title: "WebDAV 配置", count: snapshot.webDAVConfigCount)
                CountRow(title: "设置", count: snapshot.settingsCount)
                CountRow(title: "净化规则", count: snapshot.replaceRuleCount)
            }
            Section("WebDAV 同步") {
                WebDAVSyncConflictResolutionView(viewModel: conflictViewModel)
            }
        }
    }
}

struct SettingsDashboard: View {
    @StateObject private var viewModel: SettingsDashboardViewModel
    @State private var showsError = false
    private let complianceCatalog = ReadComplianceCatalog()

    init(
        repository: CompatibilityRepository,
        onTraceLoggingPreferenceChanged: (@MainActor (Bool) -> Void)? = nil
    ) {
        _viewModel = StateObject(wrappedValue: SettingsDashboardViewModel(
            repository: repository,
            onTraceLoggingPreferenceChanged: onTraceLoggingPreferenceChanged
        ))
    }

    var body: some View {
        List {
            ForEach(AppSettingsGroup.allCases, id: \.self) { group in
                Section(settingsGroupTitle(group)) {
                    ForEach(viewModel.items(in: group)) { item in
                        NavigationLink {
                            SettingsItemEditorView(viewModel: viewModel, item: item)
                        } label: {
                            SettingsItemRow(
                                item: item,
                                value: viewModel.displayValue(for: item),
                                isEditable: viewModel.canEdit(item)
                            )
                        }
                    }
                }
            }

            Section("合规") {
                ForEach(complianceCatalog.resources) { resource in
                    ComplianceResourceRow(resource: resource)
                }
            }
        }
        .navigationTitle("设置")
        .task {
            viewModel.loadReportingErrors()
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

    private func settingsGroupTitle(_ group: AppSettingsGroup) -> String {
        switch group {
        case .reading:
            return "阅读"
        case .bookshelf:
            return "书架"
        case .search:
            return "搜索"
        case .network:
            return "网络"
        case .cache:
            return "缓存"
        case .tts:
            return "TTS"
        case .backup:
            return "备份"
        case .appearance:
            return "外观"
        case .logs:
            return "日志"
        case .privacy:
            return "隐私"
        }
    }
}

final class SettingsDashboardViewModel: ObservableObject {
    @Published private(set) var settings = AppSettingsEnvelope.defaultEnvelope()
    @Published var errorMessage: String?

    private let repository: CompatibilityRepository
    private let settingsID = "default"
    private let onTraceLoggingPreferenceChanged: (@MainActor (Bool) -> Void)?

    init(
        repository: CompatibilityRepository,
        onTraceLoggingPreferenceChanged: (@MainActor (Bool) -> Void)? = nil
    ) {
        self.repository = repository
        self.onTraceLoggingPreferenceChanged = onTraceLoggingPreferenceChanged
    }

    func loadReportingErrors() {
        do {
            try load()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func items(in group: AppSettingsGroup) -> [AppSettingsItem] {
        settings.catalog.items(in: group)
    }

    func canEdit(_ item: AppSettingsItem) -> Bool {
        item.parityStatus != .androidOnly && item.parityStatus != .blocked
    }

    func value(for item: AppSettingsItem) -> JSONValue? {
        iosValue(for: item.iosKey) ?? item.androidKey.flatMap { settings.raw[$0] }
    }

    func hasIOSValue(for item: AppSettingsItem) -> Bool {
        iosValue(for: item.iosKey) != nil
    }

    func displayValue(for item: AppSettingsItem) -> String {
        guard let value = value(for: item) else {
            return canEdit(item) ? "未设置" : "只读"
        }
        return displayText(for: value)
    }

    func editableText(for item: AppSettingsItem) -> String {
        guard let value = value(for: item) else {
            return ""
        }
        switch value {
        case .string(let value):
            return value
        case .number(let value):
            return displayNumber(value)
        case .bool(let value):
            return value ? "true" : "false"
        case .null:
            return ""
        case .object, .array:
            return rawText(for: value)
        }
    }

    func boolValue(for item: AppSettingsItem) -> Bool {
        guard let value = value(for: item) else {
            return false
        }
        if let bool = value.boolValue {
            return bool
        }
        switch value.textValue?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "true", "1", "yes", "y":
            return true
        default:
            return false
        }
    }

    func saveReportingErrors(_ value: JSONValue, for item: AppSettingsItem) {
        do {
            try save(value, for: item)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func resetReportingErrors(item: AppSettingsItem) {
        do {
            try reset(item: item)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func reportValidationError(_ message: String) {
        errorMessage = message
    }

    private func load() throws {
        settings = try repository.appSettings(id: settingsID) ?? AppSettingsEnvelope.defaultEnvelope(id: settingsID)
        notifyTraceLoggingPreferenceChanged()
    }

    private func save(_ value: JSONValue, for item: AppSettingsItem) throws {
        var next = settings
        set(value, for: item.iosKey, in: &next.raw)
        let id = try repository.saveAppSettings(next)
        settings = try repository.appSettings(id: id) ?? next
        notifyTraceLoggingPreferenceChanged()
    }

    private func reset(item: AppSettingsItem) throws {
        var next = settings
        removeValue(for: item.iosKey, in: &next.raw)
        let id = try repository.saveAppSettings(next)
        settings = try repository.appSettings(id: id) ?? next
        notifyTraceLoggingPreferenceChanged()
    }

    private func notifyTraceLoggingPreferenceChanged() {
        guard let onTraceLoggingPreferenceChanged else {
            return
        }
        let enabled = (try? repository.traceLoggingEnabled(settingsID: settingsID)) ?? true
        Task { @MainActor in
            onTraceLoggingPreferenceChanged(enabled)
        }
    }

    private func iosValue(for key: String) -> JSONValue? {
        if let childKey = sourceSwitchChildKey(for: key),
           let value = settings.raw["sourceSwitch"]?.objectValue?[childKey] {
            return value
        }
        return settings.raw[key]
    }

    private func set(_ value: JSONValue, for key: String, in raw: inout [String: JSONValue]) {
        if let childKey = sourceSwitchChildKey(for: key) {
            var object = raw["sourceSwitch"]?.objectValue ?? [:]
            object[childKey] = value
            raw["sourceSwitch"] = .object(object)
        } else {
            raw[key] = value
        }
    }

    private func removeValue(for key: String, in raw: inout [String: JSONValue]) {
        if let childKey = sourceSwitchChildKey(for: key) {
            var object = raw["sourceSwitch"]?.objectValue ?? [:]
            object.removeValue(forKey: childKey)
            if object.isEmpty {
                raw.removeValue(forKey: "sourceSwitch")
            } else {
                raw["sourceSwitch"] = .object(object)
            }
        } else {
            raw.removeValue(forKey: key)
        }
    }

    private func sourceSwitchChildKey(for key: String) -> String? {
        let prefix = "sourceSwitch."
        guard key.hasPrefix(prefix) else {
            return nil
        }
        return String(key.dropFirst(prefix.count))
    }

    private func displayText(for value: JSONValue) -> String {
        switch value {
        case .string(let value):
            return value.isEmpty ? "空字符串" : value
        case .number(let value):
            return displayNumber(value)
        case .bool(let value):
            return value ? "开启" : "关闭"
        case .null:
            return "空"
        case .object:
            return "JSON 对象"
        case .array:
            return "JSON 数组"
        }
    }

    private func displayNumber(_ value: Double) -> String {
        guard value.isFinite else {
            return String(value)
        }
        if value == 0 {
            return "0"
        }
        if value.rounded(.towardZero) == value {
            return String(format: "%.0f", value)
        }
        return String(value)
    }

    private func rawText(for value: JSONValue) -> String {
        guard let data = try? RoundTrip.encodeValue(value),
              let text = String(data: data, encoding: .utf8) else {
            return ""
        }
        return text
    }
}

struct SettingsItemRow: View {
    var item: AppSettingsItem
    var value: String
    var isEditable: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                Text(item.iosKey)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            Text(value)
                .font(.caption)
                .foregroundStyle(isEditable ? .secondary : .tertiary)
                .lineLimit(1)
        }
    }
}

enum SettingsEditorKind {
    case toggle
    case integer
    case decimal
    case text
    case readOnly

    init(item: AppSettingsItem) {
        if item.parityStatus == .androidOnly || item.parityStatus == .blocked {
            self = .readOnly
            return
        }

        switch item.id {
        case "sourceSwitch.checkAuthor",
             "sourceSwitch.loadInfo",
             "sourceSwitch.loadToc",
             "sourceSwitch.loadWordCount",
             "logs.trace",
             "privacy.disclaimer":
            self = .toggle
        case "reading.textSize",
             "search.concurrent",
             "network.timeout",
             "cache.chapterLimit":
            self = .integer
        case "tts.speed":
            self = .decimal
        default:
            self = .text
        }
    }

    var isEditable: Bool {
        self != .readOnly
    }
}

struct SettingsItemEditorView: View {
    @ObservedObject var viewModel: SettingsDashboardViewModel
    let item: AppSettingsItem

    @State private var textValue = ""
    @State private var boolValue = false
    @State private var showsError = false

    private var kind: SettingsEditorKind {
        SettingsEditorKind(item: item)
    }

    var body: some View {
        Form {
            Section("设置项") {
                SettingsMetadataRow(title: "名称", value: item.title)
                SettingsMetadataRow(title: "iOS 键", value: item.iosKey)
                if let androidKey = item.androidKey {
                    SettingsMetadataRow(title: "Android 键", value: androidKey)
                }
                SettingsMetadataRow(title: "当前值", value: viewModel.displayValue(for: item))
            }

            Section("修改") {
                editorControl
            }

            if let note = item.migrationNote {
                Section("迁移说明") {
                    Text(note)
                        .foregroundStyle(.secondary)
                }
            }

            if kind.isEditable {
                Section {
                    Button(role: .destructive) {
                        viewModel.resetReportingErrors(item: item)
                        refreshDraft()
                    } label: {
                        Label("移除 iOS 覆盖值", systemImage: "arrow.counterclockwise")
                    }
                    .disabled(!viewModel.hasIOSValue(for: item))
                }
            }
        }
        .navigationTitle(item.title)
        .toolbar {
            if kind.isEditable {
                ToolbarItem(placement: .primaryAction) {
                    Button("保存") {
                        save()
                    }
                }
            }
        }
        .onAppear {
            refreshDraft()
        }
        .onChange(of: viewModel.settings) { _ in
            refreshDraft()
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

    @ViewBuilder
    private var editorControl: some View {
        switch kind {
        case .toggle:
            Toggle("启用", isOn: $boolValue)
        case .integer:
            TextField("请输入整数", text: $textValue)
        case .decimal:
            TextField("请输入数字", text: $textValue)
        case .text:
            TextField("请输入值", text: $textValue)
        case .readOnly:
            Text(item.migrationNote ?? "此项没有可写入的 iOS 等价设置。")
                .foregroundStyle(.secondary)
        }
    }

    private func refreshDraft() {
        textValue = viewModel.editableText(for: item)
        boolValue = viewModel.boolValue(for: item)
    }

    private func save() {
        switch kind {
        case .toggle:
            viewModel.saveReportingErrors(.bool(boolValue), for: item)
        case .integer:
            let trimmed = textValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let number = Int(trimmed) else {
                viewModel.reportValidationError("请输入有效整数。")
                return
            }
            viewModel.saveReportingErrors(.number(Double(number)), for: item)
        case .decimal:
            let trimmed = textValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let number = Double(trimmed) else {
                viewModel.reportValidationError("请输入有效数字。")
                return
            }
            viewModel.saveReportingErrors(.number(number), for: item)
        case .text:
            viewModel.saveReportingErrors(textValueJSONValue(), for: item)
        case .readOnly:
            break
        }
    }

    private func textValueJSONValue() -> JSONValue {
        let trimmed = textValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{") || trimmed.hasPrefix("["),
           let data = trimmed.data(using: .utf8),
           let value = try? RoundTrip.decodeValue(data) {
            return value
        }
        return .string(textValue)
    }
}

struct SettingsMetadataRow: View {
    var title: String
    var value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value)
                .multilineTextAlignment(.trailing)
        }
    }
}

struct ComplianceGateView: View {
    var errorMessage: String?
    var accept: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section("合规") {
                    Label("仅导入已授权内容", systemImage: "checkmark.shield")
                    Label("不内置第三方书源", systemImage: "tray")
                    Label("不绕过付费、DRM 或验证码", systemImage: "lock.shield")
                }

                if let errorMessage {
                    Section("错误") {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    Button {
                        accept()
                    } label: {
                        Label("同意", systemImage: "checkmark.circle")
                    }
                }
            }
            .navigationTitle("阅读")
        }
    }
}

struct ComplianceDashboard: View {
    private let catalog = ReadComplianceCatalog()

    var body: some View {
        List {
            Section("边界") {
                Label("不内置第三方书源", systemImage: "checkmark.shield")
                Label("不内置版权文本", systemImage: "doc.text.magnifyingglass")
                Label("不绕过付费、DRM 或验证码", systemImage: "lock.shield")
                Label("仅使用用户配置的备份与来源", systemImage: "person.crop.circle.badge.checkmark")
            }

            Section("资源") {
                ForEach(catalog.resources) { resource in
                    ComplianceResourceRow(resource: resource)
                }
            }
        }
        .navigationTitle("合规")
    }
}

struct ComplianceResourceRow: View {
    var resource: ReadComplianceResource

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text(resource.title)
                Text(resource.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let contact = resource.contact {
                    Text(contact)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if resource.kind == .copyrightComplaint || resource.kind == .supportContact {
                    Text("当前本地构建未配置发布支持联系方式。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } icon: {
            Image(systemName: systemImage)
        }
    }

    private var systemImage: String {
        switch resource.kind {
        case .privacyPolicy:
            return "hand.raised"
        case .disclaimer:
            return "exclamationmark.triangle"
        case .copyrightComplaint:
            return "c.circle"
        case .supportContact:
            return "envelope"
        }
    }
}

struct SummaryList: View {
    var title: String
    var rows: [(String, Int)]

    var body: some View {
        List(rows, id: \.0) { row in
            HStack {
                Text(row.0)
                Spacer()
                Text("\(row.1)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(title)
    }
}

struct CountRow: View {
    var title: String
    var count: Int

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Text("\(count)")
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }
}
