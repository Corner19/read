import Combine
import Foundation
import ReadData
import SwiftUI

public struct WebDAVSyncChoice: Identifiable, Equatable, Sendable {
    public var id: WebDAVConflictPolicy { policy }
    public var policy: WebDAVConflictPolicy
    public var title: String
    public var systemImage: String

    public init(policy: WebDAVConflictPolicy, title: String, systemImage: String) {
        self.policy = policy
        self.title = title
        self.systemImage = systemImage
    }
}

@MainActor
public final class WebDAVSyncConflictViewModel: ObservableObject {
    @Published public private(set) var plan: WebDAVSyncPlan
    @Published public private(set) var choices: [WebDAVSyncChoice]
    @Published public var selectedPolicy: WebDAVConflictPolicy {
        didSet {
            plan = planner.plan(
                local: local,
                remote: remote,
                anchor: anchor,
                conflictPolicy: selectedPolicy,
                keepBothSuffix: keepBothSuffix
            )
        }
    }

    public let local: WebDAVBackupVersion?
    public let remote: WebDAVBackupVersion?
    public let anchor: WebDAVSyncAnchor?
    public let keepBothSuffix: String

    private let planner: WebDAVBackupSyncPlanner

    public init(
        local: WebDAVBackupVersion?,
        remote: WebDAVBackupVersion?,
        anchor: WebDAVSyncAnchor? = nil,
        selectedPolicy: WebDAVConflictPolicy = .manual,
        keepBothSuffix: String = "ios",
        planner: WebDAVBackupSyncPlanner = WebDAVBackupSyncPlanner()
    ) {
        self.local = local
        self.remote = remote
        self.anchor = anchor
        self.selectedPolicy = selectedPolicy
        self.keepBothSuffix = keepBothSuffix
        self.planner = planner
        self.choices = Self.defaultChoices
        self.plan = planner.plan(
            local: local,
            remote: remote,
            anchor: anchor,
            conflictPolicy: selectedPolicy,
            keepBothSuffix: keepBothSuffix
        )
    }

    public var hasConflict: Bool {
        plan.action == .conflict
    }

    public var primaryActionTitle: String {
        switch plan.action {
        case .upload:
            return "上传"
        case .download:
            return "下载"
        case .skip:
            return "跳过"
        case .conflict:
            return "解决"
        }
    }

    public var primaryActionSystemImage: String {
        switch plan.action {
        case .upload:
            return "icloud.and.arrow.up"
        case .download:
            return "icloud.and.arrow.down"
        case .skip:
            return "checkmark.circle"
        case .conflict:
            return "exclamationmark.triangle"
        }
    }

    public var localSummary: String {
        summary(for: local, fallback: "暂无本地备份")
    }

    public var remoteSummary: String {
        summary(for: remote, fallback: "暂无远端备份")
    }

    public static let defaultChoices: [WebDAVSyncChoice] = [
        WebDAVSyncChoice(policy: .manual, title: "手动", systemImage: "exclamationmark.triangle"),
        WebDAVSyncChoice(policy: .preferLocal, title: "本地", systemImage: "iphone"),
        WebDAVSyncChoice(policy: .preferRemote, title: "远端", systemImage: "externaldrive"),
        WebDAVSyncChoice(policy: .keepBoth, title: "保留两份", systemImage: "square.on.square")
    ]

    private func summary(for version: WebDAVBackupVersion?, fallback: String) -> String {
        guard let version else {
            return fallback
        }
        var parts = [version.path]
        if let byteCount = version.byteCount {
            parts.append("\(byteCount) bytes")
        }
        if let modifiedAt = version.modifiedAt {
            parts.append(modifiedAt)
        }
        return parts.joined(separator: " · ")
    }
}

public struct WebDAVSyncConflictResolutionView: View {
    @ObservedObject private var viewModel: WebDAVSyncConflictViewModel

    public init(viewModel: WebDAVSyncConflictViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("策略", selection: $viewModel.selectedPolicy) {
                ForEach(viewModel.choices) { choice in
                    Label(choice.title, systemImage: choice.systemImage)
                        .tag(choice.policy)
                }
            }
            .pickerStyle(.segmented)

            VStack(alignment: .leading, spacing: 8) {
                Label(viewModel.localSummary, systemImage: "iphone")
                    .lineLimit(2)
                Label(viewModel.remoteSummary, systemImage: "externaldrive")
                    .lineLimit(2)
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Label(viewModel.plan.reason, systemImage: viewModel.primaryActionSystemImage)
                    .font(.callout)
                    .lineLimit(2)
                Spacer(minLength: 8)
                Button {
                } label: {
                    Label(viewModel.primaryActionTitle, systemImage: viewModel.primaryActionSystemImage)
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.hasConflict)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
    }
}
