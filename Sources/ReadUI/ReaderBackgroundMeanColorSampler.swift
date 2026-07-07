import Foundation
import ReadSourceEngine
#if canImport(CoreGraphics) && canImport(ImageIO)
import CoreGraphics
import ImageIO
#endif

public enum ReaderBackgroundMeanColorSampler {
    public static func pageBackingColorHex(for background: ReaderResolvedPageBackground) -> String {
        guard let source = background.imageSource,
              let sampledHex = bottomMeanColorHex(from: source) else {
            return background.baseColorHex
        }
        return sampledHex
    }

    public static func pageBackingIsDark(for background: ReaderResolvedPageBackground) -> Bool {
        let backingHex = pageBackingColorHex(for: background)
        if backingHex == background.baseColorHex {
            return background.isDark
        }
        return isDarkColorHex(backingHex)
    }

    public static func pageBackingCacheKey(for background: ReaderResolvedPageBackground) -> String {
        let backingHex = pageBackingColorHex(for: background)
        if backingHex == background.baseColorHex {
            return background.cacheKey
        }
        return "\(background.cacheKey)|mean:\(backingHex)"
    }

    public static func bottomMeanColorHex(from source: String?) -> String? {
        #if canImport(CoreGraphics) && canImport(ImageIO)
        guard let data = imageData(from: source),
              let imageSource = CGImageSourceCreateWithData(data as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(imageSource, 0, nil) else {
            return nil
        }
        return bottomMeanColorHex(from: cgImage)
        #else
        return nil
        #endif
    }

    public static func isDarkColorHex(_ value: String) -> Bool {
        guard let luminance = colorLuminance(value) else {
            return false
        }
        return luminance <= 0.58
    }

    #if canImport(CoreGraphics) && canImport(ImageIO)
    private static func bottomMeanColorHex(from cgImage: CGImage) -> String? {
        guard let rgba = rgbaPixels(from: cgImage) else {
            return nil
        }
        let width = cgImage.width
        let height = cgImage.height
        guard width > 0, height > 0 else {
            return nil
        }

        var redSum = 0
        var greenSum = 0
        var blueSum = 0
        var sampleCount = 0

        for xPercent in 0..<100 {
            let x = clampedPixelIndex(
                Int((Double(xPercent) * Double(width) / 100).rounded()),
                upperBound: width
            )
            for yPercent in 70..<100 {
                let y = clampedPixelIndex(
                    Int((Double(yPercent) * Double(height) / 100).rounded()),
                    upperBound: height
                )
                let offset = (y * width + x) * 4
                redSum += Int(rgba[offset])
                greenSum += Int(rgba[offset + 1])
                blueSum += Int(rgba[offset + 2])
                sampleCount += 1
            }
        }

        guard sampleCount > 0 else {
            return nil
        }
        let red = clampedColorChannel(redSum / sampleCount + 3)
        let green = clampedColorChannel(greenSum / sampleCount + 3)
        let blue = clampedColorChannel(blueSum / sampleCount + 3)
        return String(format: "#%02X%02X%02X", red, green, blue)
    }

    private static func imageData(from source: String?) -> Data? {
        guard let source else {
            return nil
        }
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }
        if let dataURL = imageData(fromDataURL: trimmed) {
            return dataURL
        }
        if let path = localFilePath(from: trimmed) {
            return try? Data(contentsOf: URL(fileURLWithPath: path))
        }
        return nil
    }

    private static func imageData(fromDataURL source: String) -> Data? {
        guard source.lowercased().hasPrefix("data:image/"),
              let commaIndex = source.firstIndex(of: ",") else {
            return nil
        }
        let metadata = source[..<commaIndex].lowercased()
        let payload = String(source[source.index(after: commaIndex)...])
        if metadata.contains(";base64") {
            return Data(base64Encoded: payload, options: [.ignoreUnknownCharacters])
        }
        return payload.removingPercentEncoding?.data(using: .utf8)
    }

    private static func localFilePath(from source: String) -> String? {
        if let url = URL(string: source), url.isFileURL {
            return url.path
        }
        guard source.hasPrefix("/") || source.hasPrefix("~") else {
            return nil
        }
        return (source as NSString).expandingTildeInPath
    }

    private static func rgbaPixels(from cgImage: CGImage) -> [UInt8]? {
        let width = cgImage.width
        let height = cgImage.height
        guard width > 0, height > 0 else {
            return nil
        }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let context = CGContext(
            data: &bytes,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        return bytes
    }

    private static func clampedPixelIndex(_ value: Int, upperBound: Int) -> Int {
        min(max(value, 0), max(upperBound - 1, 0))
    }

    private static func clampedColorChannel(_ value: Int) -> Int {
        min(max(value, 0), 255)
    }
    #endif

    private static func colorLuminance(_ value: String) -> Double? {
        guard let raw = colorRawValue(from: value) else {
            return nil
        }
        let red = Double((raw >> 16) & 0xFF) / 255
        let green = Double((raw >> 8) & 0xFF) / 255
        let blue = Double(raw & 0xFF) / 255
        return red * 0.299 + green * 0.587 + blue * 0.114
    }

    private static func colorRawValue(from value: String) -> UInt64? {
        var normalized = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if normalized.hasPrefix("#") {
            normalized.removeFirst()
        }
        if normalized.lowercased().hasPrefix("0x") {
            normalized.removeFirst(2)
        }
        if normalized.count == 3 {
            var expanded = ""
            for character in normalized {
                expanded.append(character)
                expanded.append(character)
            }
            normalized = expanded
        }
        guard normalized.count == 6 || normalized.count == 8,
              let raw = UInt64(normalized, radix: 16) else {
            return nil
        }
        return raw
    }
}
