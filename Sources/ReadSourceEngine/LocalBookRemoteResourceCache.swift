import Foundation

public enum LocalBookRemoteResourceCacheStatus: String, Codable, Equatable, Sendable {
    case cached
    case pending
    case blocked
}

public enum LocalBookRemoteResourceCacheBlockReason: String, Codable, Equatable, Sendable {
    case insecureHTTP
    case unsupportedScheme
    case unsupportedRole
    case pendingLimitReached
}

public struct LocalBookRemoteResourceCacheOptions: Codable, Equatable, Sendable {
    public var allowsInsecureHTTP: Bool
    public var allowedRoles: Set<LocalBookResourceRole>
    public var maxPendingCount: Int?

    public init(
        allowsInsecureHTTP: Bool = false,
        allowedRoles: Set<LocalBookResourceRole> = [.stylesheet, .image, .font],
        maxPendingCount: Int? = nil
    ) {
        self.allowsInsecureHTTP = allowsInsecureHTTP
        self.allowedRoles = allowedRoles
        self.maxPendingCount = maxPendingCount.map { max($0, 0) }
    }
}

public struct LocalBookRemoteResourceCacheEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: String { resource.url }
    public var resource: LocalBookRemoteResource
    public var status: LocalBookRemoteResourceCacheStatus
    public var blockReason: LocalBookRemoteResourceCacheBlockReason?
    public var order: Int

    public init(
        resource: LocalBookRemoteResource,
        status: LocalBookRemoteResourceCacheStatus,
        blockReason: LocalBookRemoteResourceCacheBlockReason? = nil,
        order: Int
    ) {
        self.resource = resource
        self.status = status
        self.blockReason = blockReason
        self.order = max(order, 0)
    }
}

public struct LocalBookRemoteResourceCachePlan: Codable, Equatable, Sendable {
    public var entries: [LocalBookRemoteResourceCacheEntry]

    public init(entries: [LocalBookRemoteResourceCacheEntry]) {
        self.entries = entries
    }

    public var cachedURLs: [String] {
        entries
            .filter { $0.status == .cached }
            .map { $0.resource.url }
    }

    public var URLsToFetch: [String] {
        entries
            .filter { $0.status == .pending }
            .map { $0.resource.url }
    }

    public var blockedURLs: [String] {
        entries
            .filter { $0.status == .blocked }
            .map { $0.resource.url }
    }
}

public struct LocalBookRemoteResourceCachePlanner: Sendable {
    public init() {}

    public func plan(
        for book: LocalBookDocument,
        cachedURLs: Set<String> = [],
        options: LocalBookRemoteResourceCacheOptions = LocalBookRemoteResourceCacheOptions()
    ) -> LocalBookRemoteResourceCachePlan {
        plan(
            resources: book.remoteResources ?? [],
            cachedURLs: cachedURLs,
            options: options
        )
    }

    public func plan(
        resources: [LocalBookRemoteResource],
        cachedURLs: Set<String> = [],
        options: LocalBookRemoteResourceCacheOptions = LocalBookRemoteResourceCacheOptions()
    ) -> LocalBookRemoteResourceCachePlan {
        var pendingCount = 0
        let entries = resources
            .sorted { lhs, rhs in lhs.order < rhs.order }
            .enumerated()
            .map { index, resource in
                entry(
                    resource: resource,
                    cachedURLs: cachedURLs,
                    options: options,
                    pendingCount: &pendingCount,
                    order: index
                )
            }
        return LocalBookRemoteResourceCachePlan(entries: entries)
    }

    private func entry(
        resource: LocalBookRemoteResource,
        cachedURLs: Set<String>,
        options: LocalBookRemoteResourceCacheOptions,
        pendingCount: inout Int,
        order: Int
    ) -> LocalBookRemoteResourceCacheEntry {
        guard options.allowedRoles.contains(resource.role) else {
            return LocalBookRemoteResourceCacheEntry(
                resource: resource,
                status: .blocked,
                blockReason: .unsupportedRole,
                order: order
            )
        }

        switch scheme(for: resource.url) {
        case "https":
            break
        case "http":
            guard options.allowsInsecureHTTP else {
                return LocalBookRemoteResourceCacheEntry(
                    resource: resource,
                    status: .blocked,
                    blockReason: .insecureHTTP,
                    order: order
                )
            }
        default:
            return LocalBookRemoteResourceCacheEntry(
                resource: resource,
                status: .blocked,
                blockReason: .unsupportedScheme,
                order: order
            )
        }

        if cachedURLs.contains(resource.url) {
            return LocalBookRemoteResourceCacheEntry(
                resource: resource,
                status: .cached,
                order: order
            )
        }

        if let maxPendingCount = options.maxPendingCount, pendingCount >= maxPendingCount {
            return LocalBookRemoteResourceCacheEntry(
                resource: resource,
                status: .blocked,
                blockReason: .pendingLimitReached,
                order: order
            )
        }

        pendingCount += 1
        return LocalBookRemoteResourceCacheEntry(
            resource: resource,
            status: .pending,
            order: order
        )
    }

    private func scheme(for url: String) -> String? {
        URL(string: url)?.scheme?.lowercased()
    }
}
