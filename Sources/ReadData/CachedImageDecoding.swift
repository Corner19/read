import Foundation
import ImageIO
import ReadSourceEngine

public enum CachedImageSizeDecodeError: Error, Equatable, CustomStringConvertible, Sendable {
    case emptyData
    case unsupportedImageData(contentType: String?)
    case missingDimensions
    case invalidDimensions(width: Int, height: Int)

    public var description: String {
        switch self {
        case .emptyData:
            return "Cached image has no data"
        case .unsupportedImageData(let contentType):
            return "Cached image data is not decodable as an image: \(contentType ?? "unknown content type")"
        case .missingDimensions:
            return "Cached image dimensions are missing"
        case .invalidDimensions(let width, let height):
            return "Cached image dimensions are invalid: \(width)x\(height)"
        }
    }
}

public struct CachedImageSizeDecoder: Sendable {
    public init() {}

    public func decode(_ asset: CachedImageAsset) throws -> ComicImageSize {
        try decode(data: asset.data, contentType: asset.contentType)
    }

    public func decode(data: Data, contentType: String? = nil) throws -> ComicImageSize {
        guard !data.isEmpty else {
            throw CachedImageSizeDecodeError.emptyData
        }

        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard
            let source = CGImageSourceCreateWithData(data as CFData, options),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as NSDictionary?
        else {
            throw CachedImageSizeDecodeError.unsupportedImageData(contentType: contentType)
        }

        guard
            let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
            let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue
        else {
            throw CachedImageSizeDecodeError.missingDimensions
        }

        guard width > 0, height > 0 else {
            throw CachedImageSizeDecodeError.invalidDimensions(width: width, height: height)
        }

        return ComicImageSize(width: width, height: height)
    }
}

public enum ComicCachedImageSlicePlanningIssueReason: String, Codable, Equatable, Sendable {
    case missingCache
    case undecodableImage
}

public struct ComicCachedImageSlicePlanningIssue: Codable, Equatable, Identifiable, Sendable {
    public var id: String { "\(url)#\(reason.rawValue)" }
    public var pageIndex: Int
    public var url: String
    public var reason: ComicCachedImageSlicePlanningIssueReason
    public var detail: String?

    public init(
        pageIndex: Int,
        url: String,
        reason: ComicCachedImageSlicePlanningIssueReason,
        detail: String? = nil
    ) {
        self.pageIndex = pageIndex
        self.url = url
        self.reason = reason
        self.detail = detail
    }
}

public struct ComicCachedImageSlicePlanningReport: Codable, Equatable, Sendable {
    public var slicePlans: [ComicLongImageSlicePlan]
    public var decodedSizesByURL: [String: ComicImageSize]
    public var issues: [ComicCachedImageSlicePlanningIssue]

    public init(
        slicePlans: [ComicLongImageSlicePlan],
        decodedSizesByURL: [String: ComicImageSize],
        issues: [ComicCachedImageSlicePlanningIssue]
    ) {
        self.slicePlans = slicePlans
        self.decodedSizesByURL = decodedSizesByURL
        self.issues = issues
    }
}

public struct ComicCachedImageSlicePlanner: Sendable {
    public var decoder: CachedImageSizeDecoder
    public var slicer: ComicLongImageSlicer

    public init(
        decoder: CachedImageSizeDecoder = CachedImageSizeDecoder(),
        slicer: ComicLongImageSlicer = ComicLongImageSlicer()
    ) {
        self.decoder = decoder
        self.slicer = slicer
    }

    public func plan(
        for document: ComicReaderDocument,
        repository: CompatibilityRepository
    ) throws -> ComicCachedImageSlicePlanningReport {
        var decodedSizesByURL = [String: ComicImageSize]()
        var issues = [ComicCachedImageSlicePlanningIssue]()

        for page in document.pages {
            guard let asset = try repository.cachedImage(url: page.url) else {
                issues.append(ComicCachedImageSlicePlanningIssue(
                    pageIndex: page.index,
                    url: page.url,
                    reason: .missingCache
                ))
                continue
            }

            do {
                decodedSizesByURL[page.url] = try decoder.decode(asset)
            } catch {
                issues.append(ComicCachedImageSlicePlanningIssue(
                    pageIndex: page.index,
                    url: page.url,
                    reason: .undecodableImage,
                    detail: String(describing: error)
                ))
            }
        }

        return ComicCachedImageSlicePlanningReport(
            slicePlans: slicer.plans(for: document, imageSizesByURL: decodedSizesByURL),
            decodedSizesByURL: decodedSizesByURL,
            issues: issues
        )
    }
}
