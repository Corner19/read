import Foundation

public struct ReaderNinePatchInsets: Codable, Equatable, Sendable {
    public var top: Double
    public var leading: Double
    public var bottom: Double
    public var trailing: Double

    public init(top: Double, leading: Double, bottom: Double, trailing: Double) {
        self.top = max(top, 0)
        self.leading = max(leading, 0)
        self.bottom = max(bottom, 0)
        self.trailing = max(trailing, 0)
    }
}

public enum ReaderNinePatchParser {
    public static func stretchInsets(width: Int, height: Int, rgba: [UInt8]) -> ReaderNinePatchInsets? {
        guard width > 2,
              height > 2,
              rgba.count >= width * height * 4,
              let horizontal = markerRange(width: width, height: height, rgba: rgba, edge: .top),
              let vertical = markerRange(width: width, height: height, rgba: rgba, edge: .leading) else {
            return nil
        }
        let contentWidth = width - 2
        let contentHeight = height - 2
        let leading = horizontal.lowerBound - 1
        let trailing = contentWidth - horizontal.upperBound
        let top = vertical.lowerBound - 1
        let bottom = contentHeight - vertical.upperBound
        return ReaderNinePatchInsets(
            top: Double(max(top, 0)),
            leading: Double(max(leading, 0)),
            bottom: Double(max(bottom, 0)),
            trailing: Double(max(trailing, 0))
        )
    }

    private enum Edge {
        case top
        case leading
    }

    private static func markerRange(width: Int, height: Int, rgba: [UInt8], edge: Edge) -> Range<Int>? {
        let indices: [Int]
        switch edge {
        case .top:
            indices = Array(1..<(width - 1)).filter { x in
                isMarkerPixel(x: x, y: 0, width: width, rgba: rgba)
            }
        case .leading:
            indices = Array(1..<(height - 1)).filter { y in
                isMarkerPixel(x: 0, y: y, width: width, rgba: rgba)
            }
        }
        guard let first = indices.first, let last = indices.last else {
            return nil
        }
        return first..<(last + 1)
    }

    private static func isMarkerPixel(x: Int, y: Int, width: Int, rgba: [UInt8]) -> Bool {
        let offset = ((y * width) + x) * 4
        guard offset + 3 < rgba.count else {
            return false
        }
        return rgba[offset] <= 16
            && rgba[offset + 1] <= 16
            && rgba[offset + 2] <= 16
            && rgba[offset + 3] >= 128
    }
}
