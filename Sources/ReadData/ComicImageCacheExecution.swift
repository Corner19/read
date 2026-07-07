import Foundation
import ReadSourceEngine

public enum ComicImageCacheExecutionStatus: String, Codable, Equatable, Sendable {
    case skippedCached
    case saved
    case failed
}

public struct ComicImageCacheExecutionEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: String { url }
    public var pageIndex: Int
    public var url: String
    public var status: ComicImageCacheExecutionStatus
    public var byteCount: Int
    public var message: String?

    public init(
        pageIndex: Int,
        url: String,
        status: ComicImageCacheExecutionStatus,
        byteCount: Int = 0,
        message: String? = nil
    ) {
        self.pageIndex = max(pageIndex, 0)
        self.url = url
        self.status = status
        self.byteCount = max(byteCount, 0)
        self.message = message
    }
}

public struct ComicImageCacheExecutionReport: Codable, Equatable, Sendable {
    public var entries: [ComicImageCacheExecutionEntry]

    public init(entries: [ComicImageCacheExecutionEntry]) {
        self.entries = entries
    }

    public var savedURLs: [String] {
        entries.filter { $0.status == .saved }.map(\.url)
    }

    public var failedURLs: [String] {
        entries.filter { $0.status == .failed }.map(\.url)
    }

    public var skippedURLs: [String] {
        entries.filter { $0.status == .skippedCached }.map(\.url)
    }
}

public struct ComicImageCacheExecutor: Sendable {
    public init() {}

    public func execute<Fetcher: LocalBookRemoteResourceFetching>(
        plan: ComicImagePrefetchPlan,
        repository: CompatibilityRepository,
        fetcher: Fetcher,
        sourceID: String = "comic-image",
        cachedAt: String
    ) throws -> ComicImageCacheExecutionReport {
        var entries = [ComicImageCacheExecutionEntry]()

        for state in plan.cacheStates.sorted(by: { $0.index < $1.index }) {
            switch state.status {
            case .cached:
                entries.append(ComicImageCacheExecutionEntry(
                    pageIndex: state.index,
                    url: state.url,
                    status: .skippedCached
                ))
            case .pending:
                do {
                    let resource = LocalBookRemoteResource(
                        url: state.url,
                        role: .image,
                        referencedBy: "comic-page:\(state.index)",
                        order: state.index
                    )
                    let result = try fetcher.fetch(resource)
                    try repository.saveCachedImage(CachedImageAsset(
                        id: "comic-image:\(state.url)",
                        sourceID: sourceID,
                        url: state.url,
                        contentType: result.contentType,
                        data: result.data,
                        cachedAt: cachedAt
                    ))
                    entries.append(ComicImageCacheExecutionEntry(
                        pageIndex: state.index,
                        url: state.url,
                        status: .saved,
                        byteCount: result.data.count
                    ))
                } catch {
                    entries.append(ComicImageCacheExecutionEntry(
                        pageIndex: state.index,
                        url: state.url,
                        status: .failed,
                        message: String(describing: error)
                    ))
                }
            }
        }

        return ComicImageCacheExecutionReport(entries: entries)
    }
}
