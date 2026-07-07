import Foundation
import ReadSourceEngine

public struct SubscriptionFeedItemRecord: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var sourceID: String
    public var title: String
    public var url: String?
    public var summary: String?
    public var publishedAt: String?
    public var fetchedAt: String
    public var isRead: Bool
    public var readAt: String?

    public init(
        id: String,
        sourceID: String,
        title: String,
        url: String? = nil,
        summary: String? = nil,
        publishedAt: String? = nil,
        fetchedAt: String,
        isRead: Bool = false,
        readAt: String? = nil
    ) {
        self.id = id
        self.sourceID = sourceID
        self.title = title
        self.url = url
        self.summary = summary
        self.publishedAt = publishedAt
        self.fetchedAt = fetchedAt
        self.isRead = isRead
        self.readAt = readAt
    }

    public init(sourceID: String, item: SubscriptionItem, fetchedAt: String) {
        self.init(
            id: Self.stableID(sourceID: sourceID, item: item),
            sourceID: sourceID,
            title: item.title,
            url: item.url,
            summary: item.summary,
            publishedAt: item.publishedAt,
            fetchedAt: fetchedAt
        )
    }

    public static func stableID(sourceID: String, item: SubscriptionItem) -> String {
        let key = item.url?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            ?? item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(sourceID)::\(key)"
    }
}

public struct SubscriptionFeedSaveResult: Codable, Equatable, Sendable {
    public var sourceID: String
    public var fetchedCount: Int
    public var insertedCount: Int
    public var updatedCount: Int
    public var itemIDs: [String]

    public init(
        sourceID: String,
        fetchedCount: Int,
        insertedCount: Int,
        updatedCount: Int,
        itemIDs: [String]
    ) {
        self.sourceID = sourceID
        self.fetchedCount = fetchedCount
        self.insertedCount = insertedCount
        self.updatedCount = updatedCount
        self.itemIDs = itemIDs
    }
}

public struct SubscriptionRefreshQueueItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var sourceID: String
    public var priority: Int
    public var status: BookUpdateStatus
    public var enqueuedAt: String
    public var startedAt: String?
    public var finishedAt: String?
    public var message: String?

    public init(
        id: String,
        sourceID: String,
        priority: Int = 0,
        status: BookUpdateStatus = .pending,
        enqueuedAt: String,
        startedAt: String? = nil,
        finishedAt: String? = nil,
        message: String? = nil
    ) {
        self.id = id
        self.sourceID = sourceID
        self.priority = priority
        self.status = status
        self.enqueuedAt = enqueuedAt
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.message = message
    }
}

public struct SubscriptionRefreshLog: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var sourceID: String
    public var status: BookUpdateStatus
    public var itemCount: Int
    public var newItemCount: Int
    public var checkedAt: String
    public var message: String?

    public init(
        id: String,
        sourceID: String,
        status: BookUpdateStatus,
        itemCount: Int,
        newItemCount: Int,
        checkedAt: String,
        message: String? = nil
    ) {
        self.id = id
        self.sourceID = sourceID
        self.status = status
        self.itemCount = itemCount
        self.newItemCount = newItemCount
        self.checkedAt = checkedAt
        self.message = message
    }
}

public enum SubscriptionRefreshError: Error, LocalizedError, Equatable {
    case sourceNotFound(String)
    case disabledSource(String)

    public var errorDescription: String? {
        switch self {
        case .sourceNotFound(let id):
            return "Subscription source not found: \(id)"
        case .disabledSource(let id):
            return "Subscription source is disabled: \(id)"
        }
    }
}

public typealias SubscriptionFeedFetcher = @Sendable (SubscriptionSourceEnvelope) throws -> Data

public struct SubscriptionRefreshService: Sendable {
    public var repository: CompatibilityRepository
    public var fetcher: SubscriptionFeedFetcher
    public var parser: SubscriptionFeedParser

    public init(
        repository: CompatibilityRepository,
        fetcher: @escaping SubscriptionFeedFetcher,
        parser: SubscriptionFeedParser = SubscriptionFeedParser()
    ) {
        self.repository = repository
        self.fetcher = fetcher
        self.parser = parser
    }

    @discardableResult
    public func refresh(sourceID: String, fetchedAt: String) throws -> SubscriptionFeedSaveResult {
        guard let source = try repository.subscriptionSource(id: sourceID) else {
            throw SubscriptionRefreshError.sourceNotFound(sourceID)
        }
        guard source.isEnabled else {
            throw SubscriptionRefreshError.disabledSource(sourceID)
        }

        do {
            let data = try fetcher(source)
            let feed = try parser.parse(data: data, kind: source.kind)
            let result = try repository.saveSubscriptionFeedItems(
                feed.items,
                sourceID: sourceID,
                fetchedAt: fetchedAt
            )
            try repository.saveSubscriptionRefreshLog(SubscriptionRefreshLog(
                id: "\(sourceID):\(fetchedAt)",
                sourceID: sourceID,
                status: .succeeded,
                itemCount: result.fetchedCount,
                newItemCount: result.insertedCount,
                checkedAt: fetchedAt,
                message: feed.title
            ))
            return result
        } catch {
            try? repository.saveSubscriptionRefreshLog(SubscriptionRefreshLog(
                id: "\(sourceID):\(fetchedAt)",
                sourceID: sourceID,
                status: .failed,
                itemCount: 0,
                newItemCount: 0,
                checkedAt: fetchedAt,
                message: error.localizedDescription
            ))
            throw error
        }
    }

    @discardableResult
    public func runNext(startedAt: String, finishedAt: String) throws -> SubscriptionFeedSaveResult? {
        guard let item = try repository.claimNextSubscriptionRefresh(startedAt: startedAt) else {
            return nil
        }
        do {
            let result = try refresh(sourceID: item.sourceID, fetchedAt: finishedAt)
            try repository.finishSubscriptionRefresh(
                id: item.id,
                status: .succeeded,
                finishedAt: finishedAt,
                message: "\(result.insertedCount) new item(s)"
            )
            return result
        } catch {
            try repository.finishSubscriptionRefresh(
                id: item.id,
                status: .failed,
                finishedAt: finishedAt,
                message: error.localizedDescription
            )
            throw error
        }
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
