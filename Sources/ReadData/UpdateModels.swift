import Foundation

public enum BookUpdateStatus: String, Codable, Equatable, Sendable {
    case pending
    case running
    case succeeded
    case failed
    case cancelled
}

public struct BookUpdateQueueItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var bookID: String
    public var priority: Int
    public var status: BookUpdateStatus
    public var enqueuedAt: String
    public var startedAt: String?
    public var finishedAt: String?
    public var message: String?

    public init(
        id: String,
        bookID: String,
        priority: Int = 0,
        status: BookUpdateStatus = .pending,
        enqueuedAt: String,
        startedAt: String? = nil,
        finishedAt: String? = nil,
        message: String? = nil
    ) {
        self.id = id
        self.bookID = bookID
        self.priority = priority
        self.status = status
        self.enqueuedAt = enqueuedAt
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.message = message
    }
}

public struct BackgroundSchedulerPolicy: Codable, Equatable, Sendable {
    public var maxConcurrentBookUpdates: Int
    public var maxConcurrentChapterCaches: Int
    public var maxConcurrentSubscriptionRefreshes: Int
    public var maxChapterCacheRetries: Int
    public var chapterCacheRetryBaseDelaySeconds: Int
    public var staleRunningSeconds: Int

    public init(
        maxConcurrentBookUpdates: Int = 2,
        maxConcurrentChapterCaches: Int = 2,
        maxConcurrentSubscriptionRefreshes: Int = 2,
        maxChapterCacheRetries: Int = 3,
        chapterCacheRetryBaseDelaySeconds: Int = 60,
        staleRunningSeconds: Int = 900
    ) {
        self.maxConcurrentBookUpdates = max(maxConcurrentBookUpdates, 0)
        self.maxConcurrentChapterCaches = max(maxConcurrentChapterCaches, 0)
        self.maxConcurrentSubscriptionRefreshes = max(maxConcurrentSubscriptionRefreshes, 0)
        self.maxChapterCacheRetries = max(maxChapterCacheRetries, 0)
        self.chapterCacheRetryBaseDelaySeconds = max(chapterCacheRetryBaseDelaySeconds, 1)
        self.staleRunningSeconds = max(staleRunningSeconds, 1)
    }
}

public struct BackgroundRetryPlan: Codable, Equatable, Sendable {
    public var id: String
    public var enqueuedAt: String
    public var delaySeconds: Int

    public init(id: String, enqueuedAt: String, delaySeconds: Int) {
        self.id = id
        self.enqueuedAt = enqueuedAt
        self.delaySeconds = delaySeconds
    }
}

public struct BackgroundSchedulePlan: Codable, Equatable, Sendable {
    public var bookUpdateClaims: [String]
    public var chapterCacheClaims: [String]
    public var subscriptionRefreshClaims: [String]
    public var chapterCacheRetries: [BackgroundRetryPlan]
    public var cancelledBookUpdates: [String]
    public var cancelledChapterCaches: [String]
    public var cancelledSubscriptionRefreshes: [String]

    public init(
        bookUpdateClaims: [String] = [],
        chapterCacheClaims: [String] = [],
        subscriptionRefreshClaims: [String] = [],
        chapterCacheRetries: [BackgroundRetryPlan] = [],
        cancelledBookUpdates: [String] = [],
        cancelledChapterCaches: [String] = [],
        cancelledSubscriptionRefreshes: [String] = []
    ) {
        self.bookUpdateClaims = bookUpdateClaims
        self.chapterCacheClaims = chapterCacheClaims
        self.subscriptionRefreshClaims = subscriptionRefreshClaims
        self.chapterCacheRetries = chapterCacheRetries
        self.cancelledBookUpdates = cancelledBookUpdates
        self.cancelledChapterCaches = cancelledChapterCaches
        self.cancelledSubscriptionRefreshes = cancelledSubscriptionRefreshes
    }
}

public struct BackgroundScheduler: Sendable {
    public var policy: BackgroundSchedulerPolicy

    public init(policy: BackgroundSchedulerPolicy = BackgroundSchedulerPolicy()) {
        self.policy = policy
    }

    public func plan(
        bookUpdates: [BookUpdateQueueItem],
        chapterCaches: [ChapterCacheQueueItem],
        subscriptionRefreshes: [SubscriptionRefreshQueueItem] = [],
        now: Date
    ) -> BackgroundSchedulePlan {
        let staleBookUpdates = bookUpdates
            .filter { $0.status == .running && isStale(startedAt: $0.startedAt, now: now) }
            .map(\.id)
        let staleChapterCaches = chapterCaches
            .filter { $0.status == .running && isStale(startedAt: $0.startedAt, now: now) }
            .map(\.id)
        let staleSubscriptionRefreshes = subscriptionRefreshes
            .filter { $0.status == .running && isStale(startedAt: $0.startedAt, now: now) }
            .map(\.id)

        let runningBookUpdates = bookUpdates.filter { $0.status == .running && !staleBookUpdates.contains($0.id) }.count
        let runningChapterCaches = chapterCaches.filter { $0.status == .running && !staleChapterCaches.contains($0.id) }.count
        let runningSubscriptionRefreshes = subscriptionRefreshes
            .filter { $0.status == .running && !staleSubscriptionRefreshes.contains($0.id) }
            .count

        let bookSlots = max(policy.maxConcurrentBookUpdates - runningBookUpdates, 0)
        let chapterSlots = max(policy.maxConcurrentChapterCaches - runningChapterCaches, 0)
        let subscriptionSlots = max(policy.maxConcurrentSubscriptionRefreshes - runningSubscriptionRefreshes, 0)

        return BackgroundSchedulePlan(
            bookUpdateClaims: sortedPendingBookUpdates(bookUpdates).prefix(bookSlots).map(\.id),
            chapterCacheClaims: sortedPendingChapterCaches(chapterCaches).prefix(chapterSlots).map(\.id),
            subscriptionRefreshClaims: sortedPendingSubscriptionRefreshes(subscriptionRefreshes)
                .prefix(subscriptionSlots)
                .map(\.id),
            chapterCacheRetries: retryPlans(for: chapterCaches, now: now),
            cancelledBookUpdates: staleBookUpdates,
            cancelledChapterCaches: staleChapterCaches,
            cancelledSubscriptionRefreshes: staleSubscriptionRefreshes
        )
    }

    private func sortedPendingBookUpdates(_ items: [BookUpdateQueueItem]) -> [BookUpdateQueueItem] {
        items
            .filter { $0.status == .pending }
            .sorted { lhs, rhs in
                if lhs.priority != rhs.priority {
                    return lhs.priority > rhs.priority
                }
                if lhs.enqueuedAt != rhs.enqueuedAt {
                    return lhs.enqueuedAt < rhs.enqueuedAt
                }
                return lhs.id < rhs.id
            }
    }

    private func sortedPendingChapterCaches(_ items: [ChapterCacheQueueItem]) -> [ChapterCacheQueueItem] {
        items
            .filter { $0.status == .pending }
            .sorted { lhs, rhs in
                if lhs.priority != rhs.priority {
                    return lhs.priority > rhs.priority
                }
                if lhs.enqueuedAt != rhs.enqueuedAt {
                    return lhs.enqueuedAt < rhs.enqueuedAt
                }
                return lhs.id < rhs.id
            }
    }

    private func sortedPendingSubscriptionRefreshes(_ items: [SubscriptionRefreshQueueItem]) -> [SubscriptionRefreshQueueItem] {
        items
            .filter { $0.status == .pending }
            .sorted { lhs, rhs in
                if lhs.priority != rhs.priority {
                    return lhs.priority > rhs.priority
                }
                if lhs.enqueuedAt != rhs.enqueuedAt {
                    return lhs.enqueuedAt < rhs.enqueuedAt
                }
                return lhs.id < rhs.id
            }
    }

    private func retryPlans(for items: [ChapterCacheQueueItem], now: Date) -> [BackgroundRetryPlan] {
        items
            .filter { $0.status == .failed && $0.retryCount < policy.maxChapterCacheRetries }
            .sorted { lhs, rhs in
                if lhs.priority != rhs.priority {
                    return lhs.priority > rhs.priority
                }
                if lhs.finishedAt != rhs.finishedAt {
                    return (lhs.finishedAt ?? lhs.enqueuedAt) < (rhs.finishedAt ?? rhs.enqueuedAt)
                }
                return lhs.id < rhs.id
            }
            .compactMap { item in
                let delay = retryDelaySeconds(after: item.retryCount)
                let readyAt = referenceDate(for: item).addingTimeInterval(TimeInterval(delay))
                guard readyAt <= now else {
                    return nil
                }
                return BackgroundRetryPlan(
                    id: item.id,
                    enqueuedAt: isoString(now),
                    delaySeconds: delay
                )
            }
    }

    private func retryDelaySeconds(after retryCount: Int) -> Int {
        let exponent = max(retryCount, 0)
        return policy.chapterCacheRetryBaseDelaySeconds * (1 << exponent)
    }

    private func isStale(startedAt: String?, now: Date) -> Bool {
        guard let startedAt, let date = isoDate(startedAt) else {
            return false
        }
        return now.timeIntervalSince(date) >= TimeInterval(policy.staleRunningSeconds)
    }

    private func referenceDate(for item: ChapterCacheQueueItem) -> Date {
        isoDate(item.finishedAt ?? item.enqueuedAt) ?? Date.distantPast
    }

    private func isoDate(_ value: String) -> Date? {
        isoFormatter().date(from: value)
    }

    private func isoString(_ value: Date) -> String {
        isoFormatter().string(from: value)
    }

    private func isoFormatter() -> ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }
}

public struct BookUpdateLog: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var bookID: String
    public var status: BookUpdateStatus
    public var oldLatestChapterTitle: String?
    public var newLatestChapterTitle: String?
    public var checkedAt: String
    public var message: String?

    public init(
        id: String,
        bookID: String,
        status: BookUpdateStatus,
        oldLatestChapterTitle: String? = nil,
        newLatestChapterTitle: String? = nil,
        checkedAt: String,
        message: String? = nil
    ) {
        self.id = id
        self.bookID = bookID
        self.status = status
        self.oldLatestChapterTitle = oldLatestChapterTitle
        self.newLatestChapterTitle = newLatestChapterTitle
        self.checkedAt = checkedAt
        self.message = message
    }
}
