import Combine
import Foundation
import ReadData
import SwiftUI
import UniformTypeIdentifiers

public struct CompatibilityImportSummaryRow: Identifiable, Equatable, Sendable {
    public var id: String { label }
    public var label: String
    public var count: Int

    public init(label: String, count: Int) {
        self.label = label
        self.count = count
    }
}

public struct CompatibilityImportCenterResult: Equatable, Sendable {
    public var kind: CompatibilityImportKind
    public var fileName: String?
    public var rows: [CompatibilityImportSummaryRow]
    public var diffCount: Int

    public init(result: CompatibilityImportResult) {
        self.kind = result.kind
        self.fileName = result.fileName
        self.rows = Self.rows(from: result.report)
        self.diffCount = result.report.diffReport.entries.count
    }

    private static func rows(from report: MigrationReport) -> [CompatibilityImportSummaryRow] {
        [
            CompatibilityImportSummaryRow(label: "书源", count: report.importedBookSourceCount),
            CompatibilityImportSummaryRow(label: "TTS 引擎", count: report.importedTtsEngineCount),
            CompatibilityImportSummaryRow(label: "净化规则", count: report.importedReplaceRuleCount),
            CompatibilityImportSummaryRow(label: "书签", count: report.importedBookmarkCount),
            CompatibilityImportSummaryRow(label: "阅读进度", count: report.importedReadProgressCount),
            CompatibilityImportSummaryRow(label: "设置", count: report.importedSettingsCount),
            CompatibilityImportSummaryRow(label: "WebDAV", count: report.importedWebDAVConfigCount)
        ].filter { $0.count > 0 }
    }
}

public struct CompatibilityImportCenterPendingImport: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var data: Data
    public var fileName: String?
    public var preview: CompatibilityImportPreview

    public init(
        id: UUID = UUID(),
        data: Data,
        fileName: String?,
        preview: CompatibilityImportPreview
    ) {
        self.id = id
        self.data = data
        self.fileName = fileName
        self.preview = preview
    }
}

public enum CompatibilityImportCenterError: LocalizedError, Equatable, Sendable {
    case complianceConfirmationRequired
    case missingPendingImport

    public var errorDescription: String? {
        switch self {
        case .complianceConfirmationRequired:
            return "导入前请确认内容已获授权。"
        case .missingPendingImport:
            return "请先选择要导入的文件。"
        }
    }
}

@MainActor
public final class CompatibilityImportCenterViewModel: ObservableObject {
    @Published public private(set) var lastResult: CompatibilityImportCenterResult?
    @Published public private(set) var pendingImport: CompatibilityImportCenterPendingImport?
    @Published public var lastIngress: CompatibilityImportIngressRecord?
    @Published public private(set) var hasAcceptedImportNotice: Bool
    @Published public var errorMessage: String?

    private let router: CompatibilityImportRouter

    public init(repository: CompatibilityRepository, hasAcceptedImportNotice: Bool = false) {
        self.router = CompatibilityImportRouter(repository: repository)
        self.hasAcceptedImportNotice = hasAcceptedImportNotice
    }

    public func acceptImportNotice() {
        setImportNoticeAccepted(true)
    }

    public func setImportNoticeAccepted(_ isAccepted: Bool) {
        hasAcceptedImportNotice = isAccepted
        if isAccepted, errorMessage == CompatibilityImportCenterError.complianceConfirmationRequired.localizedDescription {
            errorMessage = nil
        }
    }

    @discardableResult
    public func prepareImportData(_ data: Data, fileName: String? = nil) throws -> CompatibilityImportPreview {
        try requireImportNotice()
        let preview = try router.previewData(data, fileName: fileName)
        pendingImport = CompatibilityImportCenterPendingImport(data: data, fileName: fileName, preview: preview)
        errorMessage = nil
        return preview
    }

    @discardableResult
    public func importData(
        _ data: Data,
        fileName: String? = nil,
        strategy: CompatibilityImportStrategy = .overwrite
    ) throws -> CompatibilityImportCenterResult {
        try requireImportNotice()
        let result = try router.importData(data, fileName: fileName, strategy: strategy)
        let displayResult = CompatibilityImportCenterResult(result: result)
        lastResult = displayResult
        pendingImport = nil
        errorMessage = nil
        return displayResult
    }

    @discardableResult
    public func commitPendingImport(
        strategy: CompatibilityImportStrategy = .overwrite
    ) throws -> CompatibilityImportCenterResult {
        try requireImportNotice()
        guard let pendingImport else {
            throw CompatibilityImportCenterError.missingPendingImport
        }
        return try importData(pendingImport.data, fileName: pendingImport.fileName, strategy: strategy)
    }

    public func cancelPendingImport() {
        pendingImport = nil
    }

    public func importReportingErrors(data: Data, fileName: String? = nil) {
        do {
            _ = try importData(data, fileName: fileName)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func requireImportNotice() throws {
        guard hasAcceptedImportNotice else {
            throw CompatibilityImportCenterError.complianceConfirmationRequired
        }
    }
}

public struct CompatibilityImportCenterView: View {
    @ObservedObject private var viewModel: CompatibilityImportCenterViewModel
    @State private var isImporting = false
    @State private var isScanningQRCode = false
    @State private var isResolvingQRCode = false
    @State private var showsError = false
    @State private var selectedStrategy = CompatibilityImportStrategy.overwrite

    public init(viewModel: CompatibilityImportCenterViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        ReadManagementScaffold {
            EmptyView()
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    complianceStep
                    Divider()
                    importStep
                    if let pendingImport = viewModel.pendingImport {
                        Divider()
                        previewStep(pendingImport)
                    }
                    if let result = viewModel.lastResult {
                        Divider()
                        resultStep(result)
                    }
                }
                .padding(16)
                .frame(maxWidth: 720, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .navigationTitle("导入")
        .fileImporter(
            isPresented: $isImporting,
            allowedContentTypes: [.json, .plainText, .data, UTType(filenameExtension: "zip") ?? .data],
            allowsMultipleSelection: false,
            onCompletion: importResult(_:)
        )
        .sheet(isPresented: $isScanningQRCode) {
            NavigationStack {
                ReadQRCodeScannerView { value in
                    isScanningQRCode = false
                    prepareQRCodeImport(value)
                } onError: { message in
                    isScanningQRCode = false
                    viewModel.errorMessage = message
                }
                .ignoresSafeArea()
                .navigationTitle("扫码导入")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") {
                            isScanningQRCode = false
                        }
                    }
                }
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

    private var complianceStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("合规", systemImage: "checkmark.shield")
                .font(.headline)
            Toggle(
                isOn: Binding(
                    get: { viewModel.hasAcceptedImportNotice },
                    set: { viewModel.setImportNoticeAccepted($0) }
                )
            ) {
                Text("仅导入已授权内容")
                Text("导入范围仅限用户控制的来源、规则和备份。")
            }
        }
    }

    private var importStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("导入", systemImage: "square.and.arrow.down")
                .font(.headline)
            Button {
                isImporting = true
            } label: {
                Label("选择文件", systemImage: "square.and.arrow.down")
            }
            .buttonStyle(.borderedProminent)
            .disabled(!viewModel.hasAcceptedImportNotice || isResolvingQRCode)

            Button {
                isScanningQRCode = true
            } label: {
                Label(isResolvingQRCode ? "解析中" : "扫码添加", systemImage: "qrcode.viewfinder")
            }
            .buttonStyle(.bordered)
            .disabled(!viewModel.hasAcceptedImportNotice || isResolvingQRCode)
        }
    }

    private func previewStep(_ pendingImport: CompatibilityImportCenterPendingImport) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("预览", systemImage: "doc.text.magnifyingglass")
                .font(.headline)
            VStack(spacing: 8) {
                ForEach(pendingImport.preview.assets) { asset in
                    HStack {
                        Text(displayLabel(for: asset.label))
                        Spacer()
                        Text("\(asset.createCount)/\(asset.conflictCount)")
                            .monospacedDigit()
                            .foregroundStyle(asset.conflictCount > 0 ? .orange : .secondary)
                    }
                }
            }
            if !pendingImport.preview.details.isEmpty {
                VStack(spacing: 8) {
                    ForEach(pendingImport.preview.details) { detail in
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(detail.displayName)
                                    .lineLimit(1)
                                Text(displayLabel(for: detail.assetLabel))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(displayResolution(detail.resolution))
                                .foregroundStyle(detail.resolution == .overwrite ? .orange : .secondary)
                        }
                    }
                }
            }
            Picker("策略", selection: $selectedStrategy) {
                ForEach(CompatibilityImportStrategy.allCases) { strategy in
                    Text(strategy.title).tag(strategy)
                }
            }
            .pickerStyle(.segmented)
            HStack {
                Button {
                    commitPendingImport()
                } label: {
                    Label("导入", systemImage: "checkmark.circle")
                }
                .buttonStyle(.borderedProminent)

                Button(role: .cancel) {
                    viewModel.cancelPendingImport()
                } label: {
                    Label("取消", systemImage: "xmark.circle")
                }
            }
        }
    }

    private func resultStep(_ result: CompatibilityImportCenterResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(displayKind(result.kind), systemImage: "checkmark.circle")
                .font(.headline)
            ForEach(result.rows) { row in
                HStack {
                    Text(row.label)
                    Spacer()
                    Text(String(row.count))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            if result.diffCount > 0 {
                HStack {
                    Text("迁移备注")
                    Spacer()
                    Text(String(result.diffCount))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func displayLabel(for label: String) -> String {
        switch label {
        case "Book Sources":
            return "书源"
        case "TTS Engines":
            return "TTS 引擎"
        case "Replace Rules":
            return "净化规则"
        default:
            return label
        }
    }

    private func displayResolution(_ resolution: CompatibilityImportAssetDetail.Resolution) -> String {
        switch resolution {
        case .create:
            return "新增"
        case .overwrite:
            return "覆盖"
        }
    }

    private func displayKind(_ kind: CompatibilityImportKind) -> String {
        switch kind {
        case .bookSources:
            return "书源"
        case .ttsEngines:
            return "TTS 引擎"
        case .replaceRules:
            return "净化规则"
        case .androidBackupEnvelope:
            return "Android 备份"
        case .androidBackupFileSet:
            return "Android 备份文件集"
        }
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
            selectedStrategy = .overwrite
            try viewModel.prepareImportData(Data(contentsOf: url), fileName: url.lastPathComponent)
        } catch {
            viewModel.errorMessage = error.localizedDescription
        }
    }

    private func prepareQRCodeImport(_ value: String) {
        selectedStrategy = .overwrite
        isResolvingQRCode = true
        Task {
            do {
                let payload = try await resolvedQRCodeImportPayload(value)
                try await MainActor.run {
                    try viewModel.prepareIngressImport(payload)
                    isResolvingQRCode = false
                }
            } catch {
                await MainActor.run {
                    isResolvingQRCode = false
                    viewModel.errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func commitPendingImport() {
        do {
            _ = try viewModel.commitPendingImport(strategy: selectedStrategy)
        } catch {
            viewModel.errorMessage = error.localizedDescription
        }
    }
}
