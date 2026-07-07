import Foundation

public enum ComicReadingDirection: String, Codable, Equatable, Sendable {
    case leftToRight
    case rightToLeft
    case vertical
}

public struct ComicReaderPage: Codable, Equatable, Identifiable, Sendable {
    public var id: String { url }
    public var index: Int
    public var url: String

    public init(index: Int, url: String) {
        self.index = index
        self.url = url
    }
}

public struct ComicReaderDocument: Codable, Equatable, Sendable {
    public var chapterTitle: String?
    public var pages: [ComicReaderPage]
    public var direction: ComicReadingDirection

    public init(
        chapterTitle: String? = nil,
        pages: [ComicReaderPage],
        direction: ComicReadingDirection = .vertical
    ) {
        self.chapterTitle = chapterTitle
        self.pages = pages
        self.direction = direction
    }

    public init(imageChapter: SourceImageChapter, chapterTitle: String? = nil, direction: ComicReadingDirection = .vertical) {
        self.init(
            chapterTitle: chapterTitle,
            pages: imageChapter.pages.map { ComicReaderPage(index: $0.index, url: $0.url) },
            direction: direction
        )
    }
}

public struct ComicPreloadWindow: Codable, Equatable, Sendable {
    public var currentIndex: Int
    public var pageURLs: [String]

    public init(currentIndex: Int, pageURLs: [String]) {
        self.currentIndex = currentIndex
        self.pageURLs = pageURLs
    }
}

public enum ComicPageCacheStatus: String, Codable, Equatable, Sendable {
    case cached
    case pending
}

public struct ComicPageCacheState: Codable, Equatable, Identifiable, Sendable {
    public var id: String { url }
    public var index: Int
    public var url: String
    public var status: ComicPageCacheStatus

    public init(index: Int, url: String, status: ComicPageCacheStatus) {
        self.index = index
        self.url = url
        self.status = status
    }
}

public struct ComicImagePrefetchPlan: Codable, Equatable, Sendable {
    public var currentIndex: Int
    public var cacheStates: [ComicPageCacheState]
    public var URLsToFetch: [String]

    public init(currentIndex: Int, cacheStates: [ComicPageCacheState], URLsToFetch: [String]) {
        self.currentIndex = currentIndex
        self.cacheStates = cacheStates
        self.URLsToFetch = URLsToFetch
    }
}

public struct ComicImageSize: Codable, Equatable, Sendable {
    public var width: Int
    public var height: Int

    public init(width: Int, height: Int) {
        self.width = max(width, 1)
        self.height = max(height, 1)
    }
}

public struct ComicImageSlice: Codable, Equatable, Identifiable, Sendable {
    public var id: String { "\(url)#slice-\(sliceIndex)" }
    public var pageIndex: Int
    public var url: String
    public var sliceIndex: Int
    public var totalSlices: Int
    public var width: Int
    public var y: Int
    public var height: Int

    public init(
        pageIndex: Int,
        url: String,
        sliceIndex: Int,
        totalSlices: Int,
        width: Int,
        y: Int,
        height: Int
    ) {
        self.pageIndex = pageIndex
        self.url = url
        self.sliceIndex = sliceIndex
        self.totalSlices = max(totalSlices, 1)
        self.width = max(width, 1)
        self.y = max(y, 0)
        self.height = max(height, 1)
    }
}

public struct ComicLongImageSlicePlan: Codable, Equatable, Sendable {
    public var page: ComicReaderPage
    public var imageSize: ComicImageSize
    public var slices: [ComicImageSlice]

    public init(page: ComicReaderPage, imageSize: ComicImageSize, slices: [ComicImageSlice]) {
        self.page = page
        self.imageSize = imageSize
        self.slices = slices
    }

    public var isSliced: Bool {
        slices.count > 1
    }
}

public struct ComicLongImageSlicer: Sendable {
    public var maxSliceHeight: Int

    public init(maxSliceHeight: Int = 2048) {
        self.maxSliceHeight = max(maxSliceHeight, 1)
    }

    public func plan(page: ComicReaderPage, imageSize: ComicImageSize) -> ComicLongImageSlicePlan {
        let sliceCount = Int(ceil(Double(imageSize.height) / Double(maxSliceHeight)))
        let slices = (0..<sliceCount).map { index in
            let y = index * maxSliceHeight
            let height = min(maxSliceHeight, imageSize.height - y)
            return ComicImageSlice(
                pageIndex: page.index,
                url: page.url,
                sliceIndex: index,
                totalSlices: sliceCount,
                width: imageSize.width,
                y: y,
                height: height
            )
        }
        return ComicLongImageSlicePlan(page: page, imageSize: imageSize, slices: slices)
    }

    public func plans(
        for document: ComicReaderDocument,
        imageSizesByURL: [String: ComicImageSize]
    ) -> [ComicLongImageSlicePlan] {
        document.pages.compactMap { page in
            guard let imageSize = imageSizesByURL[page.url] else {
                return nil
            }
            return plan(page: page, imageSize: imageSize)
        }
    }
}

public struct ComicReaderState: Codable, Equatable, Sendable {
    public var currentIndex: Int
    public var pageCount: Int
    public var zoomScale: Double

    public init(currentIndex: Int = 0, pageCount: Int, zoomScale: Double = 1) {
        self.pageCount = max(pageCount, 1)
        self.currentIndex = min(max(currentIndex, 0), self.pageCount - 1)
        self.zoomScale = max(1, zoomScale)
    }

    public mutating func moveNext() {
        currentIndex = min(currentIndex + 1, pageCount - 1)
    }

    public mutating func movePrevious() {
        currentIndex = max(currentIndex - 1, 0)
    }

    public mutating func setZoomScale(_ value: Double) {
        zoomScale = min(max(value, 1), 5)
    }
}

public struct ComicReader: Sendable {
    public var preloadRadius: Int

    public init(preloadRadius: Int = 1) {
        self.preloadRadius = max(0, preloadRadius)
    }

    public func state(for document: ComicReaderDocument, startIndex: Int = 0) -> ComicReaderState {
        ComicReaderState(currentIndex: startIndex, pageCount: document.pages.count)
    }

    public func preloadWindow(for document: ComicReaderDocument, currentIndex: Int) -> ComicPreloadWindow {
        guard !document.pages.isEmpty else {
            return ComicPreloadWindow(currentIndex: 0, pageURLs: [])
        }
        let clamped = min(max(currentIndex, 0), document.pages.count - 1)
        let lower = max(clamped - preloadRadius, 0)
        let upper = min(clamped + preloadRadius, document.pages.count - 1)
        let urls = document.pages[lower...upper].map(\.url)
        return ComicPreloadWindow(currentIndex: clamped, pageURLs: urls)
    }

    public func prefetchPlan(
        for document: ComicReaderDocument,
        currentIndex: Int,
        cachedURLs: Set<String>
    ) -> ComicImagePrefetchPlan {
        let window = preloadWindow(for: document, currentIndex: currentIndex)
        let urlToIndex = Dictionary(uniqueKeysWithValues: document.pages.map { ($0.url, $0.index) })
        let states = window.pageURLs.map { url in
            ComicPageCacheState(
                index: urlToIndex[url] ?? 0,
                url: url,
                status: cachedURLs.contains(url) ? .cached : .pending
            )
        }
        return ComicImagePrefetchPlan(
            currentIndex: window.currentIndex,
            cacheStates: states,
            URLsToFetch: states.filter { $0.status == .pending }.map(\.url)
        )
    }
}
