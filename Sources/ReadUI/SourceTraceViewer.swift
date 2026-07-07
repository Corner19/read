import ReadSourceEngine
import SwiftUI

public struct SourceTraceViewer: View {
    private let rows: [SourceTraceRow]
    private let snapshots: [SourceTracePageSnapshot]

    public init(trace: SourceTrace, formatter: SourceTraceFormatter = SourceTraceFormatter()) {
        self.rows = formatter.printableRows(from: trace)
        self.snapshots = formatter.pageSnapshots(from: trace)
    }

    public init(rows: [SourceTraceRow]) {
        self.init(rows: rows, snapshots: [])
    }

    public init(rows: [SourceTraceRow], snapshots: [SourceTracePageSnapshot]) {
        self.rows = rows
        self.snapshots = snapshots
    }

    public var body: some View {
        Group {
            if rows.isEmpty && snapshots.isEmpty {
                emptyState
            } else {
                List {
                    if !snapshots.isEmpty {
                        Section("页面快照") {
                            ForEach(snapshots) { snapshot in
                                snapshotView(snapshot)
                            }
                        }
                    }
                    if !rows.isEmpty {
                        Section("事件") {
                            ForEach(rows) { row in
                                rowView(row)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("运行轨迹")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    ReaderClipboard.copy(SourceTraceFormatter().exportText(rows: rows, snapshots: snapshots))
                } label: {
                    Label("复制", systemImage: "doc.on.doc")
                }
                .disabled(rows.isEmpty && snapshots.isEmpty)
                .help("复制运行轨迹")
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "waveform.path.ecg")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(.secondary)
            Text("暂无追踪事件")
                .font(.title2.weight(.semibold))
            Text("运行书源请求、网页登录或调试操作后，会在这里显示已脱敏的追踪事件。")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func snapshotView(_ snapshot: SourceTracePageSnapshot) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 8) {
                if let bodyPreview = snapshot.bodyPreview, !bodyPreview.isEmpty {
                    Text(bodyPreview)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                } else {
                    Text("无内容")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.top, 4)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(snapshot.title)
                        .font(.body)
                    Text("state \(snapshot.state)")
                        .font(.caption2)
                        .fontWeight(.semibold)
                        .foregroundStyle(.secondary)
                    if let statusCode = snapshot.statusCode {
                        Text("HTTP \(statusCode)")
                            .font(.caption2)
                            .fontWeight(.semibold)
                            .foregroundStyle((200..<300).contains(statusCode) ? .green : .red)
                    }
                    if let elapsedText = snapshot.elapsedText {
                        Text(elapsedText)
                            .font(.caption2.monospacedDigit())
                            .fontWeight(.semibold)
                            .foregroundStyle(.secondary)
                    }
                }
                Text(snapshot.sourceID)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                HStack(spacing: 8) {
                    if let bodyByteCount = snapshot.bodyByteCount {
                        Text("\(bodyByteCount) bytes")
                    }
                    if snapshot.isTruncated {
                        Text("已截断")
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)
        }
    }

    private func rowView(_ row: SourceTraceRow) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(phaseTitle(row.phase))
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(row.isError ? .red : .secondary)
                if let state = row.state {
                    Text("state \(state)")
                        .font(.caption2)
                        .fontWeight(.semibold)
                        .foregroundStyle(state == 1000 ? .green : (state == -1 ? .red : .secondary))
                }
                if let elapsedText = row.elapsedText {
                    Text(elapsedText)
                        .font(.caption2.monospacedDigit())
                        .fontWeight(.semibold)
                        .foregroundStyle(.secondary)
                }
                Text(row.title)
                    .font(.body)
                    .lineLimit(1)
            }
            Text(row.sourceID)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if !row.detail.isEmpty {
                Text(row.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !row.headers.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(row.headers.keys.sorted(), id: \.self) { key in
                        HStack(alignment: .top, spacing: 6) {
                            Text(key)
                                .font(.caption2)
                                .fontWeight(.semibold)
                                .frame(minWidth: 80, alignment: .leading)
                            Text(row.headers[key] ?? "")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                }
                .padding(.top, 2)
            }
            if let bodyPreview = row.bodyPreview, !bodyPreview.isEmpty {
                Text(bodyPreview)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .lineLimit(12)
                    .padding(.top, 2)
            }
        }
        .padding(.vertical, 4)
    }

    private func phaseTitle(_ phase: SourceTracePhase) -> String {
        switch phase {
        case .debug:
            return "DEBUG"
        default:
            return phase.rawValue.uppercased()
        }
    }
}
