import Foundation

public struct CachedImageAsset: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var sourceID: String?
    public var url: String
    public var contentType: String?
    public var data: Data
    public var cachedAt: String

    public init(
        id: String,
        sourceID: String? = nil,
        url: String,
        contentType: String? = nil,
        data: Data,
        cachedAt: String
    ) {
        self.id = id
        self.sourceID = sourceID
        self.url = url
        self.contentType = contentType
        self.data = data
        self.cachedAt = cachedAt
    }

    public var byteCount: Int {
        data.count
    }
}

public final class ImageMemoryCache: @unchecked Sendable {
    public let maxTotalBytes: Int
    private let lock = NSLock()
    private var entries: [String: MemoryEntry]
    private var accessCounter: Int
    private var storedByteCount: Int

    public init(maxTotalBytes: Int) {
        self.maxTotalBytes = max(maxTotalBytes, 0)
        self.entries = [:]
        self.accessCounter = 0
        self.storedByteCount = 0
    }

    public var byteCount: Int {
        lock.lock()
        let value = storedByteCount
        lock.unlock()
        return value
    }

    public var count: Int {
        lock.lock()
        let value = entries.count
        lock.unlock()
        return value
    }

    public func image(url: String) -> CachedImageAsset? {
        lock.lock()
        defer { lock.unlock() }

        guard var entry = entries[url] else {
            return nil
        }
        accessCounter += 1
        entry.lastAccess = accessCounter
        entries[url] = entry
        return entry.asset
    }

    public func store(_ asset: CachedImageAsset) {
        lock.lock()
        defer { lock.unlock() }

        if let existing = entries.removeValue(forKey: asset.url) {
            storedByteCount -= existing.asset.byteCount
        }

        guard maxTotalBytes > 0, asset.byteCount <= maxTotalBytes else {
            return
        }

        accessCounter += 1
        entries[asset.url] = MemoryEntry(asset: asset, lastAccess: accessCounter)
        storedByteCount += asset.byteCount
        pruneLocked()
    }

    public func remove(url: String) {
        lock.lock()
        if let removed = entries.removeValue(forKey: url) {
            storedByteCount -= removed.asset.byteCount
        }
        lock.unlock()
    }

    public func removeAll() {
        lock.lock()
        entries.removeAll()
        storedByteCount = 0
        lock.unlock()
    }

    public func URLsByMostRecentAccess() -> [String] {
        lock.lock()
        let urls = entries.values
            .sorted {
                if $0.lastAccess == $1.lastAccess {
                    return $0.asset.url < $1.asset.url
                }
                return $0.lastAccess > $1.lastAccess
            }
            .map(\.asset.url)
        lock.unlock()
        return urls
    }

    private func pruneLocked() {
        while storedByteCount > maxTotalBytes, let oldest = entries.values.min(by: { lhs, rhs in
            if lhs.lastAccess == rhs.lastAccess {
                return lhs.asset.url < rhs.asset.url
            }
            return lhs.lastAccess < rhs.lastAccess
        }) {
            entries.removeValue(forKey: oldest.asset.url)
            storedByteCount -= oldest.asset.byteCount
        }
    }

    private struct MemoryEntry {
        var asset: CachedImageAsset
        var lastAccess: Int
    }
}

public enum ImageProgressiveLoadSource: String, Codable, Equatable, Sendable {
    case memory
    case disk
    case networkRequired
}

public struct ImageProgressiveLoadResult: Codable, Equatable, Sendable {
    public var url: String
    public var source: ImageProgressiveLoadSource
    public var image: CachedImageAsset?
    public var memoryByteCount: Int

    public init(
        url: String,
        source: ImageProgressiveLoadSource,
        image: CachedImageAsset? = nil,
        memoryByteCount: Int
    ) {
        self.url = url
        self.source = source
        self.image = image
        self.memoryByteCount = max(memoryByteCount, 0)
    }
}

public struct ImageProgressiveLoader: Sendable {
    public var memoryCache: ImageMemoryCache

    public init(memoryCache: ImageMemoryCache) {
        self.memoryCache = memoryCache
    }

    public func load(
        url: String,
        repository: CompatibilityRepository
    ) throws -> ImageProgressiveLoadResult {
        if let memoryImage = memoryCache.image(url: url) {
            return ImageProgressiveLoadResult(
                url: url,
                source: .memory,
                image: memoryImage,
                memoryByteCount: memoryCache.byteCount
            )
        }

        if let diskImage = try repository.cachedImage(url: url) {
            memoryCache.store(diskImage)
            return ImageProgressiveLoadResult(
                url: url,
                source: .disk,
                image: diskImage,
                memoryByteCount: memoryCache.byteCount
            )
        }

        return ImageProgressiveLoadResult(
            url: url,
            source: .networkRequired,
            memoryByteCount: memoryCache.byteCount
        )
    }

    public func storeFetchedImage(_ image: CachedImageAsset) -> ImageProgressiveLoadResult {
        memoryCache.store(image)
        return ImageProgressiveLoadResult(
            url: image.url,
            source: .memory,
            image: memoryCache.image(url: image.url),
            memoryByteCount: memoryCache.byteCount
        )
    }
}

public enum ImageCacheDiskPressureLevel: String, Codable, Equatable, Sendable {
    case normal
    case warning
    case critical
}

public struct ImageCacheDiskPressurePolicy: Codable, Equatable, Sendable {
    public var normalMaxBytes: Int
    public var warningMaxBytes: Int
    public var criticalMaxBytes: Int

    public init(
        normalMaxBytes: Int,
        warningMaxBytes: Int? = nil,
        criticalMaxBytes: Int? = nil
    ) {
        let normal = max(normalMaxBytes, 0)
        let warning = min(max(warningMaxBytes ?? normal / 2, 0), normal)
        let critical = min(max(criticalMaxBytes ?? normal / 4, 0), warning)
        self.normalMaxBytes = normal
        self.warningMaxBytes = warning
        self.criticalMaxBytes = critical
    }

    public func targetBytes(for level: ImageCacheDiskPressureLevel) -> Int {
        switch level {
        case .normal:
            return normalMaxBytes
        case .warning:
            return warningMaxBytes
        case .critical:
            return criticalMaxBytes
        }
    }
}

public struct ImageCacheDiskPressurePlan: Codable, Equatable, Sendable {
    public var level: ImageCacheDiskPressureLevel
    public var currentByteCount: Int
    public var targetByteCount: Int
    public var bytesToFree: Int

    public init(
        level: ImageCacheDiskPressureLevel,
        currentByteCount: Int,
        targetByteCount: Int
    ) {
        self.level = level
        self.currentByteCount = max(currentByteCount, 0)
        self.targetByteCount = max(targetByteCount, 0)
        self.bytesToFree = max(self.currentByteCount - self.targetByteCount, 0)
    }

    public var shouldPrune: Bool {
        bytesToFree > 0
    }
}

public struct ImageCacheDiskPressureReport: Codable, Equatable, Sendable {
    public var plan: ImageCacheDiskPressurePlan
    public var prunedCount: Int
    public var remainingByteCount: Int

    public init(
        plan: ImageCacheDiskPressurePlan,
        prunedCount: Int,
        remainingByteCount: Int
    ) {
        self.plan = plan
        self.prunedCount = max(prunedCount, 0)
        self.remainingByteCount = max(remainingByteCount, 0)
    }
}

public struct ImageCacheDiskPressurePruner: Sendable {
    public init() {}

    public func plan(
        currentByteCount: Int,
        level: ImageCacheDiskPressureLevel,
        policy: ImageCacheDiskPressurePolicy
    ) -> ImageCacheDiskPressurePlan {
        ImageCacheDiskPressurePlan(
            level: level,
            currentByteCount: currentByteCount,
            targetByteCount: policy.targetBytes(for: level)
        )
    }

    public func prune(
        repository: CompatibilityRepository,
        level: ImageCacheDiskPressureLevel,
        policy: ImageCacheDiskPressurePolicy
    ) throws -> ImageCacheDiskPressureReport {
        let currentByteCount = try repository.imageCacheByteCount()
        let plan = plan(
            currentByteCount: currentByteCount,
            level: level,
            policy: policy
        )
        let prunedCount = plan.shouldPrune
            ? try repository.pruneCachedImages(maxTotalBytes: plan.targetByteCount)
            : 0
        let remainingByteCount = try repository.imageCacheByteCount()
        return ImageCacheDiskPressureReport(
            plan: plan,
            prunedCount: prunedCount,
            remainingByteCount: remainingByteCount
        )
    }
}
