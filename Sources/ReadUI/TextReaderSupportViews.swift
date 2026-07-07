import Combine
#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if canImport(CoreText)
import CoreText
#endif
import Foundation
import ReadCompatibility
import ReadData
import ReadPurify
import ReadSourceEngine
import ReadSpeech
import SwiftUI
import UniformTypeIdentifiers
#if canImport(AVFoundation) && os(iOS)
import AVFoundation
#endif
#if canImport(WebKit)
import WebKit
#endif
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

struct ReaderImagePreview: Identifiable, Equatable {
    var urlString: String
    var url: URL?

    var id: String {
        url?.absoluteString ?? urlString
    }
}

struct ReaderDisplayedImage: Equatable, Identifiable {
    var index: Int
    var urlString: String
    var clickURLString: String?

    var id: String {
        "\(index):\(urlString):\(clickURLString ?? "")"
    }
}

struct ReaderImageTap: Equatable {
    var urlString: String
    var date: Date
}

#if canImport(AppKit)
struct ReaderMouseWheelCaptureLayer: NSViewRepresentable {
    var onScroll: (Double) -> Void

    func makeNSView(context: Context) -> ReaderMouseWheelCaptureNSView {
        let view = ReaderMouseWheelCaptureNSView()
        view.onScroll = onScroll
        return view
    }

    func updateNSView(_ nsView: ReaderMouseWheelCaptureNSView, context: Context) {
        nsView.onScroll = onScroll
    }
}

final class ReaderMouseWheelCaptureNSView: NSView {
    var onScroll: ((Double) -> Void)?
    private var scrollWheelMonitor: Any?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateScrollWheelMonitor()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            removeScrollWheelMonitor()
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    private func updateScrollWheelMonitor() {
        removeScrollWheelMonitor()
        guard window != nil else {
            return
        }
        scrollWheelMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            self?.handleScrollWheel(event)
            return event
        }
    }

    private func removeScrollWheelMonitor() {
        if let scrollWheelMonitor {
            NSEvent.removeMonitor(scrollWheelMonitor)
            self.scrollWheelMonitor = nil
        }
    }

    private func handleScrollWheel(_ event: NSEvent) {
        guard let window,
              event.window === window,
              !isHidden,
              alphaValue > 0
        else {
            return
        }
        let location = convert(event.locationInWindow, from: nil)
        guard bounds.contains(location) else {
            return
        }
        let deltaY = event.scrollingDeltaY
        guard deltaY != 0 else {
            return
        }
        onScroll?(Double(deltaY))
    }
}
#else
struct ReaderMouseWheelCaptureLayer: View {
    var onScroll: (Double) -> Void

    var body: some View {
        Color.clear
    }
}
#endif

struct ReaderBackgroundImageLayer: View {
    var source: String
    var remoteURL: URL?
    var blurRadius: Double = 0

    var body: some View {
        GeometryReader { proxy in
            Group {
                if let localImage = Self.localPlatformImageAsset(from: source) {
                    #if canImport(UIKit)
                    if let capInsets = localImage.capInsets {
                        Image(uiImage: localImage.image)
                            .resizable(capInsets: capInsets, resizingMode: .stretch)
                    } else {
                        Image(uiImage: localImage.image)
                            .resizable()
                            .scaledToFill()
                    }
                    #elseif canImport(AppKit)
                    if let capInsets = localImage.capInsets {
                        Image(nsImage: localImage.image)
                            .resizable(capInsets: capInsets, resizingMode: .stretch)
                    } else {
                        Image(nsImage: localImage.image)
                            .resizable()
                            .scaledToFill()
                    }
                    #else
                    Color.clear
                    #endif
                } else if let remoteURL {
                    AsyncImage(url: remoteURL) { phase in
                        if let image = phase.image {
                            image
                                .resizable()
                                .scaledToFill()
                        } else {
                            Color.clear
                        }
                    }
                } else {
                    Color.clear
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .blur(radius: min(max(blurRadius, 0), 25))
            .clipped()
        }
        .allowsHitTesting(false)
    }

    private static func localPlatformImageAsset(from source: String) -> ReaderBackgroundPlatformImage? {
        let image: ReaderPlatformImage?
        if let data = imageData(fromDataURL: source) {
            #if canImport(UIKit)
            image = UIImage(data: data)
            #elseif canImport(AppKit)
            image = NSImage(data: data)
            #else
            image = nil
            #endif
        } else if let path = localFilePath(from: source) {
            #if canImport(UIKit)
            image = UIImage(contentsOfFile: path)
            #elseif canImport(AppKit)
            image = NSImage(contentsOf: URL(fileURLWithPath: path))
            #else
            image = nil
            #endif
        } else {
            return nil
        }
        guard let image else {
            return nil
        }
        if let ninePatch = ninePatchImageAsset(image: image, source: source) {
            return ninePatch
        }
        return ReaderBackgroundPlatformImage(image: image, capInsets: nil)
    }

    private static func ninePatchImageAsset(
        image: ReaderPlatformImage,
        source: String
    ) -> ReaderBackgroundPlatformImage? {
        guard sourceFileName(from: source)?.lowercased().hasSuffix(".9.png") == true else {
            return nil
        }
        #if canImport(UIKit)
        guard let cgImage = image.cgImage,
              let rgba = rgbaPixels(from: cgImage),
              let insets = ReaderNinePatchParser.stretchInsets(width: cgImage.width, height: cgImage.height, rgba: rgba),
              let cropped = cropNinePatchBorder(cgImage),
              let renderedImage = Optional(UIImage(cgImage: cropped, scale: image.scale, orientation: image.imageOrientation)) else {
            return nil
        }
        let scale = max(image.scale, 1)
        return ReaderBackgroundPlatformImage(
            image: renderedImage,
            capInsets: edgeInsets(from: insets, scale: scale)
        )
        #elseif canImport(AppKit)
        var proposedRect = CGRect(origin: .zero, size: image.size)
        guard let cgImage = image.cgImage(forProposedRect: &proposedRect, context: nil, hints: nil),
              let rgba = rgbaPixels(from: cgImage),
              let insets = ReaderNinePatchParser.stretchInsets(width: cgImage.width, height: cgImage.height, rgba: rgba),
              let cropped = cropNinePatchBorder(cgImage) else {
            return nil
        }
        let scale = max(CGFloat(cgImage.width) / max(image.size.width, 1), 1)
        let renderedImage = NSImage(
            cgImage: cropped,
            size: CGSize(width: CGFloat(cropped.width) / scale, height: CGFloat(cropped.height) / scale)
        )
        return ReaderBackgroundPlatformImage(
            image: renderedImage,
            capInsets: edgeInsets(from: insets, scale: scale)
        )
        #else
        return nil
        #endif
    }

    private static func cropNinePatchBorder(_ cgImage: CGImage) -> CGImage? {
        guard cgImage.width > 2, cgImage.height > 2 else {
            return nil
        }
        return cgImage.cropping(to: CGRect(x: 1, y: 1, width: cgImage.width - 2, height: cgImage.height - 2))
    }

    private static func edgeInsets(from insets: ReaderNinePatchInsets, scale: CGFloat) -> EdgeInsets {
        EdgeInsets(
            top: CGFloat(insets.top) / scale,
            leading: CGFloat(insets.leading) / scale,
            bottom: CGFloat(insets.bottom) / scale,
            trailing: CGFloat(insets.trailing) / scale
        )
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

    private static func imageData(fromDataURL source: String) -> Data? {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.lowercased().hasPrefix("data:image/"),
              let commaIndex = trimmed.firstIndex(of: ",") else {
            return nil
        }
        let metadata = trimmed[..<commaIndex].lowercased()
        let payload = String(trimmed[trimmed.index(after: commaIndex)...])
        if metadata.contains(";base64") {
            return Data(base64Encoded: payload, options: [.ignoreUnknownCharacters])
        }
        return payload.removingPercentEncoding?.data(using: .utf8)
    }

    private static func sourceFileName(from source: String) -> String? {
        if let dataURLFileName = dataURLFileName(from: source) {
            return dataURLFileName
        }
        if let path = localFilePath(from: source) {
            return (path as NSString).lastPathComponent
        }
        if let url = URL(string: source.trimmingCharacters(in: .whitespacesAndNewlines)),
           let lastPathComponent = url.pathComponents.last,
           !lastPathComponent.isEmpty {
            return lastPathComponent
        }
        let normalized = source.replacingOccurrences(of: "\\", with: "/")
        let fileName = (normalized as NSString).lastPathComponent
        return fileName.isEmpty ? nil : fileName
    }

    private static func dataURLFileName(from source: String) -> String? {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.lowercased().hasPrefix("data:image/"),
              let commaIndex = trimmed.firstIndex(of: ",") else {
            return nil
        }
        let metadata = trimmed[..<commaIndex]
        for component in metadata.split(separator: ";") {
            let text = String(component)
            if text.lowercased().hasPrefix("filename=") {
                let rawValue = String(text.dropFirst("filename=".count))
                return rawValue.removingPercentEncoding ?? rawValue
            }
        }
        return nil
    }

    private static func localFilePath(from source: String) -> String? {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }
        if let url = URL(string: trimmed), url.isFileURL {
            return url.path
        }
        guard trimmed.hasPrefix("/") || trimmed.hasPrefix("~") else {
            return nil
        }
        return (trimmed as NSString).expandingTildeInPath
    }
}

#if canImport(UIKit)
typealias ReaderPlatformImage = UIImage
#elseif canImport(AppKit)
typealias ReaderPlatformImage = NSImage
#else
typealias ReaderPlatformImage = Never
#endif

struct ReaderBackgroundPlatformImage {
    var image: ReaderPlatformImage
    var capInsets: EdgeInsets?
}

struct ReaderChapterWebPanel: View {
    var link: ReaderChapterLink
    var url: URL
    var openExternal: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(link.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(url.absoluteString)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider()

            ReaderChapterEmbeddedWebView(url: url)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(action: openExternal) {
                    Image(systemName: "globe")
                }
                .accessibilityLabel("用浏览器打开")
            }
        }
    }
}

#if canImport(WebKit)
#if os(iOS)
struct ReaderChapterEmbeddedWebView: UIViewRepresentable {
    var url: URL

    func makeUIView(context: Context) -> WKWebView {
        makeReaderChapterWebView(url: url)
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        reloadReaderChapterWebView(webView, url: url)
    }
}
#elseif os(macOS)
struct ReaderChapterEmbeddedWebView: NSViewRepresentable {
    var url: URL

    func makeNSView(context: Context) -> WKWebView {
        makeReaderChapterWebView(url: url)
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        reloadReaderChapterWebView(webView, url: url)
    }
}
#endif

@MainActor
func makeReaderChapterWebView(url: URL) -> WKWebView {
    let webView = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
    webView.load(URLRequest(url: url))
    return webView
}

@MainActor
func reloadReaderChapterWebView(_ webView: WKWebView, url: URL) {
    guard webView.url != url else {
        return
    }
    webView.load(URLRequest(url: url))
}
#else
struct ReaderChapterEmbeddedWebView: View {
    var url: URL

    var body: some View {
        Text("当前平台不支持应用内网页。")
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
#endif

enum ReaderControlPanel: String, Identifiable {
    case bookInfo
    case sourceActions
    case chapters
    case search
    case textSelection
    case readAloud
    case autoPage
    case bookmarks
    case offlineCache
    case currentChapterLink
    case currentChapterWeb
    case localTextCharset
    case simulatedReading
    case dictionary
    case replaces
    case contentEdit
    case quickReplaceRule
    case style
    case pageTurn
    case help
    case more

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bookInfo:
            return "书籍信息"
        case .sourceActions:
            return "书源操作"
        case .chapters:
            return "目录"
        case .search:
            return "搜索"
        case .textSelection:
            return "选文"
        case .readAloud:
            return "朗读"
        case .autoPage:
            return "自动翻页"
        case .bookmarks:
            return "书签"
        case .offlineCache:
            return "离线缓存"
        case .currentChapterLink:
            return "章节链接"
        case .currentChapterWeb:
            return "章节网页"
        case .localTextCharset:
            return "设置编码"
        case .simulatedReading:
            return "模拟追读"
        case .dictionary:
            return "词典"
        case .replaces:
            return "净化替换"
        case .contentEdit:
            return "编辑正文"
        case .quickReplaceRule:
            return "创建净化规则"
        case .style:
            return "外观"
        case .pageTurn:
            return "翻页"
        case .help:
            return "帮助"
        case .more:
            return "更多"
        }
    }
}

enum ReaderPlatformFontRegistrar {
    static func register(_ asset: ReaderFontAsset) -> String? {
        #if canImport(CoreText) && canImport(CoreGraphics)
        guard let provider = CGDataProvider(data: asset.data as CFData),
              let font = CGFont(provider),
              let postScriptName = font.postScriptName as String? else {
            return nil
        }
        var error: Unmanaged<CFError>?
        _ = CTFontManagerRegisterGraphicsFont(font, &error)
        return postScriptName
        #else
        return nil
        #endif
    }
}

enum ReaderColor {
    static func color(_ value: String) -> Color {
        color(value, fallback: Color(red: 0.95, green: 0.93, blue: 0.87))
    }

    static func canParse(_ value: String) -> Bool {
        colorRawValue(from: value) != nil
    }

    static func opaqueHexString(_ value: String) -> String? {
        guard let parsed = colorRawValue(from: value) else {
            return nil
        }
        return String(format: "#%06X", UInt32(parsed.raw & 0x00FF_FFFF))
    }

    static func opaqueColor(_ value: String, fallback: Color) -> Color {
        guard let hex = opaqueHexString(value) else {
            return fallback
        }
        return color(hex, fallback: fallback)
    }

    static func color(_ value: String, fallback: Color) -> Color {
        guard let parsed = colorRawValue(from: value) else {
            return fallback
        }
        let raw = parsed.raw
        switch parsed.componentCount {
        case 6:
            return Color(
                red: Double((raw >> 16) & 0xFF) / 255,
                green: Double((raw >> 8) & 0xFF) / 255,
                blue: Double(raw & 0xFF) / 255
            )
        case 8:
            return Color(
                red: Double((raw >> 16) & 0xFF) / 255,
                green: Double((raw >> 8) & 0xFF) / 255,
                blue: Double(raw & 0xFF) / 255,
                opacity: Double((raw >> 24) & 0xFF) / 255
            )
        default:
            return fallback
        }
    }

    private static func colorRawValue(from value: String) -> (raw: UInt64, componentCount: Int)? {
        var normalized = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if normalized.hasPrefix("#") {
            normalized.removeFirst()
        }
        if normalized.lowercased().hasPrefix("0x") {
            normalized.removeFirst(2)
        }
        if (normalized.hasPrefix("-") || normalized.hasPrefix("+")),
           let signedValue = Int32(normalized) {
            return (UInt64(UInt32(bitPattern: signedValue)), 8)
        }
        if normalized.count == 3 {
            var expanded = ""
            for character in normalized {
                expanded.append(character)
                expanded.append(character)
            }
            normalized = expanded
        }
        if normalized.count == 6 || normalized.count == 8 {
            guard let raw = UInt64(normalized, radix: 16) else {
                return nil
            }
            return (raw, normalized.count)
        }
        if normalized.allSatisfy(\.isNumber),
           let unsignedValue = UInt32(normalized) {
            return (UInt64(unsignedValue), 8)
        }
        return nil
    }

    static func androidColor(_ value: Int) -> Color {
        let raw = UInt32(bitPattern: Int32(truncatingIfNeeded: value))
        return Color(
            red: Double((raw >> 16) & 0xFF) / 255,
            green: Double((raw >> 8) & 0xFF) / 255,
            blue: Double(raw & 0xFF) / 255,
            opacity: Double((raw >> 24) & 0xFF) / 255
        )
    }

    static func androidColorInt(from color: Color) -> Int? {
        guard let components = components(from: color) else {
            return nil
        }
        return androidColorInt(
            red: components.red,
            green: components.green,
            blue: components.blue,
            alpha: components.alpha
        )
    }

    static func hexString(from color: Color) -> String? {
        guard let components = components(from: color) else {
            return nil
        }
        return String(
            format: "#%02X%02X%02X",
            component(components.red),
            component(components.green),
            component(components.blue)
        )
    }

    private static func components(from color: Color) -> (red: Double, green: Double, blue: Double, alpha: Double)? {
        #if canImport(UIKit)
        let platformColor = UIColor(color)
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard platformColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
            return nil
        }
        return (Double(red), Double(green), Double(blue), Double(alpha))
        #elseif canImport(AppKit)
        let platformColor = NSColor(color)
        guard let rgbColor = platformColor.usingColorSpace(.deviceRGB) ?? platformColor.usingColorSpace(.sRGB) else {
            return nil
        }
        return (
            Double(rgbColor.redComponent),
            Double(rgbColor.greenComponent),
            Double(rgbColor.blueComponent),
            Double(rgbColor.alphaComponent)
        )
        #else
        return nil
        #endif
    }

    static func androidHexString(_ value: Int) -> String {
        let raw = UInt32(bitPattern: Int32(truncatingIfNeeded: value))
        if raw >> 24 == 0xFF {
            return String(format: "#%06X", raw & 0x00FF_FFFF)
        }
        return String(format: "#%08X", raw)
    }

    private static func androidColorInt(red: Double, green: Double, blue: Double, alpha: Double) -> Int {
        let raw = (component(alpha) << 24)
            | (component(red) << 16)
            | (component(green) << 8)
            | component(blue)
        return Int(Int32(bitPattern: raw))
    }

    private static func component(_ value: Double) -> UInt32 {
        UInt32((min(max(value, 0), 1) * 255).rounded())
    }
}

enum ReaderClipboard {
    static func copy(_ text: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        _ = text
        #endif
    }
}

struct ReaderReadAloudSystemInterruptionModifier: ViewModifier {
    var onEvent: (ReaderReadAloudInterruptionEvent) -> Void

    func body(content: Content) -> some View {
        #if canImport(AVFoundation) && os(iOS)
        content
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { notification in
                guard let event = interruptionEvent(from: notification) else {
                    return
                }
                onEvent(event)
            }
        #else
        content
        #endif
    }

    #if canImport(AVFoundation) && os(iOS)
    private func interruptionEvent(from notification: Notification) -> ReaderReadAloudInterruptionEvent? {
        guard let rawType = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: rawType) else {
            return nil
        }
        switch type {
        case .began:
            return .audioFocusTransientLoss
        case .ended:
            let rawOptions = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: rawOptions)
            return options.contains(.shouldResume) ? .audioFocusGain : .audioFocusEnded
        @unknown default:
            return nil
        }
    }
    #endif
}

struct ReaderRenderOptimizationModifier: ViewModifier {
    var isEnabled: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isEnabled {
            content
                .transaction { transaction in
                    transaction.animation = nil
                }
                .drawingGroup()
        } else {
            content
        }
    }
}

struct ReaderJustifiedLineView: View {
    var text: String
    var font: Font
    var fontSize: Double
    var letterSpacing: Double
    var lineHeight: Double
    var baseColor: Color
    var accentColor: Color
    var underlineColor: Color
    var underlineMode: ReaderUnderlineMode
    var highlights: [ReaderLineSearchHighlight]
    var selectionHighlights: [ReaderLineSearchHighlight]
    var links: [ReaderLineTextLink]

    private let layoutPolicy = ReaderLineLayoutPolicy()

    var body: some View {
        GeometryReader { proxy in
            let layouts = layoutPolicy.justifiedCharacterLayouts(
                text: text,
                availableWidth: Double(proxy.size.width),
                fontSize: fontSize,
                letterSpacing: letterSpacing
            )
            ZStack(alignment: .topLeading) {
                ForEach(layouts) { layout in
                    let isLinked = contains(index: layout.index, in: links)
                    let isSelected = contains(index: layout.index, in: selectionHighlights)
                    let isHighlighted = contains(index: layout.index, in: highlights)
                    Text(layout.text)
                        .font(font)
                        .tracking(fontSize * letterSpacing)
                        .foregroundStyle(isHighlighted || isLinked ? accentColor : baseColor)
                        .underline(isLinked, color: accentColor)
                        .background(isSelected ? Color.accentColor.opacity(0.26) : Color.clear)
                        .frame(
                            width: CGFloat(layout.width),
                            height: CGFloat(lineHeight),
                            alignment: .leading
                        )
                        .offset(x: CGFloat(layout.x), y: 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .clipped()
        }
        .frame(height: lineHeight, alignment: .topLeading)
        .accessibilityLabel(text)
        .modifier(ReaderLineUnderlineModifier(mode: underlineMode, color: underlineColor))
    }

    private func contains(index: Int, in highlights: [ReaderLineSearchHighlight]) -> Bool {
        highlights.contains { highlight in
            index >= highlight.localOffset && index < highlight.localOffset + highlight.length
        }
    }

    private func contains(index: Int, in links: [ReaderLineTextLink]) -> Bool {
        links.contains { link in
            index >= link.localOffset && index < link.localOffset + link.length
        }
    }
}

struct ReaderLineUnderlineModifier: ViewModifier {
    var mode: ReaderUnderlineMode
    var color: Color

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottomLeading) {
            switch mode {
            case .none:
                EmptyView()
            case .solid:
                Rectangle()
                    .fill(color)
                    .frame(height: 1)
                    .offset(y: 2)
            case .dashed:
                ReaderDashedUnderline()
                    .stroke(color, style: StrokeStyle(lineWidth: 1, dash: [6, 4]))
                    .frame(height: 1)
                    .offset(y: 2)
            }
        }
    }
}

struct ReaderDashedUnderline: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}

extension View {
    @ViewBuilder
    func readerSystemChrome(
        hidesStatusBar: Bool,
        hidesNavigationBar: Bool,
        darkStatusIcon: Bool
    ) -> some View {
        #if canImport(UIKit)
        self
            .statusBar(hidden: hidesStatusBar)
            .persistentSystemOverlays(hidesNavigationBar ? .hidden : .automatic)
            .preferredColorScheme(darkStatusIcon ? .light : .dark)
        #else
        self
        #endif
    }
}

@MainActor
enum ReaderScreenIdleTimer {
    private static var previousValue: Bool?

    static func setDisabled(_ disabled: Bool) {
        #if canImport(UIKit)
        if previousValue == nil {
            previousValue = UIApplication.shared.isIdleTimerDisabled
        }
        UIApplication.shared.isIdleTimerDisabled = disabled
        #else
        _ = disabled
        #endif
    }

    static func restore() {
        #if canImport(UIKit)
        if let previousValue {
            UIApplication.shared.isIdleTimerDisabled = previousValue
            self.previousValue = nil
        }
        #endif
    }
}

@MainActor
enum ReaderScreenBrightness {
    private static var systemBrightnessBeforeManual: Double?

    static var current: Double {
        #if canImport(UIKit)
        Double(UIScreen.main.brightness)
        #else
        1
        #endif
    }

    static func set(_ value: Double) {
        #if canImport(UIKit)
        if systemBrightnessBeforeManual == nil {
            systemBrightnessBeforeManual = current
        }
        UIScreen.main.brightness = CGFloat(min(max(value, 0.004), 1))
        #else
        _ = value
        #endif
    }

    static func followSystem() {
        #if canImport(UIKit)
        if let systemBrightnessBeforeManual {
            UIScreen.main.brightness = CGFloat(min(max(systemBrightnessBeforeManual, 0.004), 1))
            self.systemBrightnessBeforeManual = nil
        }
        #endif
    }
}

struct ReaderVerticalBrightnessSlider: View {
    @Binding var value: Double
    var isEnabled: Bool
    var trackColor: Color
    var fillColor: Color

    var body: some View {
        GeometryReader { proxy in
            let height = max(proxy.size.height, 1)
            let progress = CGFloat((clampedValue - 0.004) / (1 - 0.004))
            ZStack(alignment: .bottom) {
                Capsule()
                    .fill(trackColor)
                Capsule()
                    .fill(fillColor)
                    .frame(height: height * progress)
                Circle()
                    .fill(fillColor)
                    .frame(width: 16, height: 16)
                    .offset(y: -height * progress + 8)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        updateValue(locationY: gesture.location.y, height: height)
                    }
            )
        }
        .frame(width: 18)
        .frame(minHeight: 150)
        .opacity(isEnabled ? 1 : 0.35)
        .allowsHitTesting(isEnabled)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("亮度")
        .accessibilityValue("\(Int((clampedValue * 100).rounded()))%")
    }

    private var clampedValue: Double {
        min(max(value, 0.004), 1)
    }

    private func updateValue(locationY: CGFloat, height: CGFloat) {
        guard isEnabled else {
            return
        }
        let ratio = 1 - min(max(locationY / max(height, 1), 0), 1)
        value = Double(ratio) * (1 - 0.004) + 0.004
    }
}

enum ReaderTipFormatter {
    static func timeString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    static func percentString(_ progress: Double) -> String {
        let percent = min(max(progress, 0), 1) * 100
        if percent >= 99.95 {
            return "100%"
        }
        return String(format: "%.2f%%", percent)
    }

    static func nonEmpty(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

enum ReaderTipPayload: Equatable {
    case text(String)
    case battery(prefix: String?, percentage: Int)
}

struct ReaderBatteryTipView: View {
    var prefix: String?
    var percentage: Int

    private var clampedPercentage: Int {
        min(max(percentage, 0), 100)
    }

    var body: some View {
        HStack(spacing: 4) {
            if let prefix {
                Text(prefix)
                    .lineLimit(1)
            }
            HStack(spacing: 0) {
                Text("\(clampedPercentage)")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, 3)
                    .frame(minWidth: 20, minHeight: 13)
                    .overlay(
                        Rectangle()
                            .stroke(lineWidth: 1)
                    )
                Rectangle()
                    .frame(width: 2, height: 6)
            }
            .fixedSize()
        }
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
    }
}

@MainActor
enum ReaderDeviceStatus {
    static func enableBatteryMonitoring() {
        #if canImport(UIKit)
        UIDevice.current.isBatteryMonitoringEnabled = true
        #endif
    }

    static func batteryPercentageValue() -> Int? {
        #if canImport(UIKit)
        let level = UIDevice.current.batteryLevel
        guard level >= 0 else {
            return nil
        }
        return Int((level * 100).rounded())
        #else
        return nil
        #endif
    }

    static func batteryPercentageText() -> String? {
        ReaderTipBatteryFormatter().batteryPercentageText(batteryPercentageValue())
    }
}

extension ReaderSimulationPageCurlEdge {
    var horizontalEdge: HorizontalEdge {
        switch self {
        case .leading:
            return .leading
        case .trailing:
            return .trailing
        }
    }
}

struct ReaderPageCurlBackground {
    var baseColor: Color
    var baseColorHex: String
    var isDark: Bool
    var imageSource: String?
    var imageRemoteURL: URL?
    var imageOpacity: Double
    var imageBlur: Double
    var cacheKey: String

    init(
        baseColor: Color,
        baseColorHex: String = "",
        isDark: Bool = false,
        imageSource: String? = nil,
        imageRemoteURL: URL? = nil,
        imageOpacity: Double = 1,
        imageBlur: Double = 0,
        cacheKey: String = ""
    ) {
        self.baseColor = baseColor
        self.baseColorHex = baseColorHex
        self.isDark = isDark
        self.imageSource = imageSource
        self.imageRemoteURL = imageRemoteURL
        self.imageOpacity = min(max(imageOpacity, 0), 1)
        self.imageBlur = min(max(imageBlur, 0), 25)
        self.cacheKey = cacheKey
    }
}

struct ReaderPageCurlBackgroundLayer: View {
    var background: ReaderPageCurlBackground

    var body: some View {
        ZStack {
            Rectangle()
                .fill(background.baseColor)
            if let source = background.imageSource {
                ReaderBackgroundImageLayer(
                    source: source,
                    remoteURL: background.imageRemoteURL,
                    blurRadius: background.imageBlur
                )
                .opacity(background.imageOpacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(background.baseColor)
        .id(background.cacheKey)
    }
}

struct ReaderPageCurlBackedPage<PageContent: View>: View {
    var background: ReaderPageCurlBackground
    var content: PageContent

    init(
        background: ReaderPageCurlBackground,
        @ViewBuilder content: () -> PageContent
    ) {
        self.background = background
        self.content = content()
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ReaderPageCurlBackgroundLayer(background: background)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(background.baseColor)
        .clipped()
    }
}

struct ReaderPageDragPreviewModifier: ViewModifier {
    var preview: ReaderPageDragPreview?
    var pageBackBackground: ReaderPageCurlBackground

    func body(content: Content) -> some View {
        let pageContent = ReaderPageCurlBackedPage(background: pageBackBackground) {
            content
        }
        guard let preview else {
            return AnyView(pageContent)
        }
        let edge = ReaderSimulationPageCurlPolicy().curlEdge(for: preview.action).horizontalEdge
        let progress = CGFloat(preview.progress)
        let verticalAnchor = CGFloat(preview.verticalAnchor)
        let touchXRatio = preview.touchXRatio.map { CGFloat($0) }
        let touchYRatio = preview.touchYRatio.map { CGFloat($0) }

        if preview.action == .nextPage {
            return AnyView(pageContent
                .clipShape(ReaderPageCurlVisibleShape(
                    edge: edge,
                    progress: progress,
                    verticalAnchor: verticalAnchor,
                    touchXRatio: touchXRatio,
                    touchYRatio: touchYRatio
                ))
                .overlay {
                    ReaderPageCurlOverlay(
                        edge: edge,
                        progress: progress,
                        verticalAnchor: verticalAnchor,
                        pageBackBackground: pageBackBackground,
                        touchXRatio: touchXRatio,
                        touchYRatio: touchYRatio
                    )
                })
        }

        return AnyView(pageContent
            .overlay {
                ReaderPageCurlUnderlayShadow(
                    edge: edge,
                    progress: progress,
                    verticalAnchor: verticalAnchor,
                    touchXRatio: touchXRatio,
                    touchYRatio: touchYRatio
                )
            }
            .overlay {
                ReaderPageCurlOverlay(
                    edge: edge,
                    progress: progress,
                    verticalAnchor: verticalAnchor,
                    pageBackBackground: pageBackBackground,
                    touchXRatio: touchXRatio,
                    touchYRatio: touchYRatio
                )
            })
    }
}

struct ReaderPageCurlTransitionModifier: @preconcurrency AnimatableModifier {
    var action: ReaderNavigationAction
    var phase: CGFloat
    var isRemoval: Bool
    var pageBackBackground: ReaderPageCurlBackground

    var animatableData: CGFloat {
        get { phase }
        set { phase = newValue }
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        let pageContent = ReaderPageCurlBackedPage(background: pageBackBackground) {
            content
        }
        if foldsVisiblePage {
            pageContent
                .clipShape(ReaderPageCurlVisibleShape(
                    edge: foldEdge,
                    progress: foldProgress,
                    verticalAnchor: foldVerticalAnchor
                ))
                .overlay {
                    ReaderPageCurlOverlay(
                        edge: foldEdge,
                        progress: foldProgress,
                        verticalAnchor: foldVerticalAnchor,
                        pageBackBackground: pageBackBackground
                    )
                }
        } else {
            pageContent
                .overlay {
                    ReaderPageCurlUnderlayShadow(
                        edge: foldEdge,
                        progress: underlayShadowProgress,
                        verticalAnchor: foldVerticalAnchor
                    )
                }
        }
    }

    private var foldEdge: HorizontalEdge {
        ReaderSimulationPageCurlPolicy().curlEdge(for: action).horizontalEdge
    }

    private var foldsVisiblePage: Bool {
        (action == .nextPage && isRemoval) || (action == .previousPage && !isRemoval)
    }

    private var foldProgress: CGFloat {
        min(max(phase, 0), 1)
    }

    private var underlayShadowProgress: CGFloat {
        min(max(phase, 0), 1)
    }

    private var foldVerticalAnchor: CGFloat {
        1
    }
}

struct ReaderPageCurlOverlay: View {
    private static let activeProgressRange: ClosedRange<CGFloat> = 0.001...0.999

    var edge: HorizontalEdge
    var progress: CGFloat
    var verticalAnchor: CGFloat = 1
    var pageBackBackground: ReaderPageCurlBackground
    var pageBackContent: AnyView?
    var touchXRatio: CGFloat?
    var touchYRatio: CGFloat?

    var body: some View {
        GeometryReader { proxy in
            let progress = min(max(progress, 0), 1)
            let geometry = ReaderPageCurlGeometry(
                rect: CGRect(origin: .zero, size: proxy.size),
                edge: edge,
                progress: progress,
                verticalAnchor: verticalAnchor,
                touchXRatio: touchXRatio,
                touchYRatio: touchYRatio
            )
            let curlShape = ReaderPageCurlShape(
                edge: edge,
                phase: phase,
                verticalAnchor: verticalAnchor,
                touchXRatio: touchXRatio,
                touchYRatio: touchYRatio
            )
            ZStack {
                curlShape
                    .fill(pageBackBackground.baseColor)
                    .shadow(
                        color: .black.opacity(Double(progress) * 0.30),
                        radius: 18 + progress * 12,
                        x: edge == .leading ? 12 : -12,
                        y: verticalAnchor < 0.5 ? 8 : -8
                    )

                ReaderPageCurlBackgroundLayer(background: pageBackBackground)
                    .clipShape(curlShape)

                if let pageBackContent {
                    ZStack {
                        Rectangle()
                            .fill(pageBackBackground.baseColor)
                        ReaderPageCurlBackgroundLayer(background: pageBackBackground)
                        pageBackContent
                    }
                        .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                        .scaleEffect(x: -1, y: 1, anchor: pageBackReflectionAnchor)
                        .clipShape(curlShape)
                        .background(pageBackBackground.baseColor)
                        .allowsHitTesting(false)
                }

                curlShape
                    .fill(pageBackShadeGradient(edge: edge))
                    .opacity(Double(progress))

                ReaderPageCurlCreaseShadow(
                    edge: edge,
                    progress: progress,
                    verticalAnchor: verticalAnchor,
                    touchXRatio: touchXRatio,
                    touchYRatio: touchYRatio,
                    intensity: 0.36,
                    lineWidth: min(max(geometry.foldWidth * 0.18, 24), 86)
                )

                curlShape
                    .stroke(
                        LinearGradient(
                            colors: [pageEdgeHighlightColor, pageEdgeShadowColor],
                            startPoint: verticalAnchor < 0.5 ? .top : .bottom,
                            endPoint: verticalAnchor < 0.5 ? .bottom : .top
                        ),
                        lineWidth: 1
                    )
                    .opacity(Double(progress))
            }
            .opacity(Self.activeProgressRange.contains(progress) ? 1 : 0)
            .id(pageBackBackground.cacheKey)
            .allowsHitTesting(false)
        }
        .allowsHitTesting(false)
    }

    private var phase: CGFloat {
        min(max(progress, 0), 1)
    }

    private var pageBackReflectionAnchor: UnitPoint {
        edge == .leading ? .leading : .trailing
    }

    private var pageEdgeHighlightColor: Color {
        .white.opacity(pageBackBackground.isDark ? 0.18 : 0.54)
    }

    private var pageEdgeShadowColor: Color {
        .black.opacity(pageBackBackground.isDark ? 0.32 : 0.18)
    }

    private func pageBackShadeGradient(edge: HorizontalEdge) -> LinearGradient {
        LinearGradient(
            colors: [
                .black.opacity(0.14),
                .clear,
                .white.opacity(pageBackBackground.isDark ? 0.015 : 0.06)
            ],
            startPoint: edge == .leading ? .trailing : .leading,
            endPoint: edge == .leading ? .leading : .trailing
        )
    }
}

struct ReaderPageCurlUnderlayShadow: View {
    var edge: HorizontalEdge
    var progress: CGFloat
    var verticalAnchor: CGFloat = 1
    var touchXRatio: CGFloat?
    var touchYRatio: CGFloat?

    var body: some View {
        GeometryReader { proxy in
            let geometry = ReaderPageCurlGeometry(
                rect: CGRect(origin: .zero, size: proxy.size),
                edge: edge,
                progress: min(max(progress, 0), 1),
                verticalAnchor: verticalAnchor,
                touchXRatio: touchXRatio,
                touchYRatio: touchYRatio
            )
            ReaderPageCurlCreaseShadow(
                edge: edge,
                progress: progress,
                verticalAnchor: verticalAnchor,
                touchXRatio: touchXRatio,
                touchYRatio: touchYRatio,
                intensity: 0.18,
                lineWidth: min(max(geometry.foldWidth * 0.28, 28), 120)
            )
        }
        .allowsHitTesting(false)
    }
}

struct ReaderPageCurlCreaseShadow: View {
    private static let activeProgressRange: ClosedRange<CGFloat> = 0.001...0.999

    var edge: HorizontalEdge
    var progress: CGFloat
    var verticalAnchor: CGFloat
    var touchXRatio: CGFloat?
    var touchYRatio: CGFloat?
    var intensity: Double
    var lineWidth: CGFloat

    var body: some View {
        GeometryReader { proxy in
            let clampedProgress = min(max(progress, 0), 1)
            let geometry = ReaderPageCurlGeometry(
                rect: CGRect(origin: .zero, size: proxy.size),
                edge: edge,
                progress: clampedProgress,
                verticalAnchor: verticalAnchor,
                touchXRatio: touchXRatio,
                touchYRatio: touchYRatio
            )
            Path { path in
                path.move(to: geometry.creaseBasePoint)
                path.addLine(to: geometry.creaseEdgePoint)
            }
            .stroke(
                LinearGradient(
                    colors: [
                        .clear,
                        .black.opacity(intensity * Double(clampedProgress)),
                        .black.opacity(intensity * 0.22 * Double(clampedProgress)),
                        .clear
                    ],
                    startPoint: edge == .leading ? .leading : .trailing,
                    endPoint: edge == .leading ? .trailing : .leading
                ),
                style: StrokeStyle(lineWidth: max(lineWidth, 1), lineCap: .round)
            )
            .blur(radius: min(max(lineWidth * 0.03, 1), 4))
            .opacity(Self.activeProgressRange.contains(clampedProgress) ? 1 : 0)
            .allowsHitTesting(false)
        }
        .allowsHitTesting(false)
    }
}

struct ReaderPageCurlVisibleShape: Shape {
    var edge: HorizontalEdge
    var progress: CGFloat
    var verticalAnchor: CGFloat = 1
    var touchXRatio: CGFloat?
    var touchYRatio: CGFloat?

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let progress = min(max(progress, 0), 1)
        guard progress > 0 else {
            return Path(rect)
        }
        guard progress < 0.999 else {
            return Path()
        }
        return ReaderPageCurlGeometry(
            rect: rect,
            edge: edge,
            progress: progress,
            verticalAnchor: verticalAnchor,
            touchXRatio: touchXRatio,
            touchYRatio: touchYRatio
        ).currentPageVisiblePath()
    }
}

struct ReaderPageCurlShape: Shape {
    var edge: HorizontalEdge
    var phase: CGFloat
    var verticalAnchor: CGFloat = 1
    var touchXRatio: CGFloat?
    var touchYRatio: CGFloat?

    var animatableData: CGFloat {
        get { phase }
        set { phase = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let progress = max(0, min(phase, 1))
        guard progress > 0.001 && progress < 0.999 else {
            return Path()
        }
        let geometry = ReaderPageCurlGeometry(
            rect: rect,
            edge: edge,
            progress: progress,
            verticalAnchor: verticalAnchor,
            touchXRatio: touchXRatio,
            touchYRatio: touchYRatio
        )
        guard geometry.foldWidth > 0 else {
            return Path()
        }
        return geometry.foldedBackPath()
    }
}

struct ReaderPageCurlGeometry {
    var rect: CGRect
    var edge: HorizontalEdge
    var progress: CGFloat
    var verticalAnchor: CGFloat
    var touchXRatio: CGFloat?
    var touchYRatio: CGFloat?

    var isTopCorner: Bool {
        verticalAnchor < 0.5
    }

    var foldWidth: CGFloat {
        abs(cornerPoint.x - points.start1.x)
    }

    var foldHeight: CGFloat {
        abs(cornerPoint.y - points.start2.y)
    }

    var cornerPoint: CGPoint {
        CGPoint(
            x: edge == .trailing ? rect.maxX : rect.minX,
            y: isTopCorner ? rect.minY : rect.maxY
        )
    }

    var creaseBasePoint: CGPoint {
        points.start1
    }

    var creaseEdgePoint: CGPoint {
        points.start2
    }

    var creaseControlPoint: CGPoint {
        CGPoint(
            x: (points.control1.x + points.control2.x) / 2,
            y: (points.control1.y + points.control2.y) / 2
        )
    }

    var creaseMidpoint: CGPoint {
        CGPoint(
            x: (creaseBasePoint.x + creaseEdgePoint.x) / 2,
            y: (creaseBasePoint.y + creaseEdgePoint.y) / 2
        )
    }

    var creaseAngle: Angle {
        Angle(radians: atan2(
            Double(creaseEdgePoint.y - creaseBasePoint.y),
            Double(creaseEdgePoint.x - creaseBasePoint.x)
        ))
    }

    func currentPageVisiblePath() -> Path {
        let p = points
        var path = Path()
        switch (edge, isTopCorner) {
        case (.trailing, true):
            path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: p.start2)
            path.addQuadCurve(to: p.end2, control: p.control2)
            path.addLine(to: p.touch)
            path.addLine(to: p.end1)
            path.addQuadCurve(to: p.start1, control: p.control1)
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        case (.trailing, false):
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: p.start2)
            path.addQuadCurve(to: p.end2, control: p.control2)
            path.addLine(to: p.touch)
            path.addLine(to: p.end1)
            path.addQuadCurve(to: p.start1, control: p.control1)
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        case (.leading, true):
            path.move(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.addLine(to: p.start2)
            path.addQuadCurve(to: p.end2, control: p.control2)
            path.addLine(to: p.touch)
            path.addLine(to: p.end1)
            path.addQuadCurve(to: p.start1, control: p.control1)
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        case (.leading, false):
            path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: p.start2)
            path.addQuadCurve(to: p.end2, control: p.control2)
            path.addLine(to: p.touch)
            path.addLine(to: p.end1)
            path.addQuadCurve(to: p.start1, control: p.control1)
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        }
        path.closeSubpath()
        return path
    }

    func foldedBackPath() -> Path {
        let p = points
        var path = Path()
        path.move(to: p.vertex2)
        path.addLine(to: p.vertex1)
        path.addLine(to: p.end1)
        path.addLine(to: p.touch)
        path.addLine(to: p.end2)
        path.closeSubpath()
        return path
    }

    private var points: Points {
        let touch = touchPoint()
        let corner = cornerPoint
        var middleX = (touch.x + corner.x) / 2
        var middleY = (touch.y + corner.y) / 2
        var control1 = CGPoint(
            x: middleX - squared(corner.y - middleY) / safeDenominator(corner.x - middleX),
            y: corner.y
        )
        var control2 = CGPoint(
            x: corner.x,
            y: middleY - squared(corner.x - middleX) / safeDenominator(corner.y - middleY)
        )
        var start1 = CGPoint(
            x: control1.x - (corner.x - control1.x) / 2,
            y: corner.y
        )
        if start1.x < rect.minX || start1.x > rect.maxX {
            start1.x = clamped(start1.x, lower: rect.minX, upper: rect.maxX)
            let adjustedTouchX = corner.x + (start1.x - corner.x) * 2
            let ratio = abs(corner.x - touch.x) > 0.001
                ? abs(corner.y - touch.y) / abs(corner.x - touch.x)
                : 0
            let adjustedTouchY = corner.y + (touch.y >= corner.y ? 1 : -1) * abs(corner.x - adjustedTouchX) * ratio
            let adjustedTouch = CGPoint(
                x: clamped(adjustedTouchX, lower: rect.minX + 0.1, upper: rect.maxX - 0.1),
                y: clamped(adjustedTouchY, lower: rect.minY + 0.1, upper: rect.maxY - 0.1)
            )
            middleX = (adjustedTouch.x + corner.x) / 2
            middleY = (adjustedTouch.y + corner.y) / 2
            control1 = CGPoint(
                x: middleX - squared(corner.y - middleY) / safeDenominator(corner.x - middleX),
                y: corner.y
            )
            control2 = CGPoint(
                x: corner.x,
                y: middleY - squared(corner.x - middleX) / safeDenominator(corner.y - middleY)
            )
            start1 = CGPoint(
                x: clamped(control1.x - (corner.x - control1.x) / 2, lower: rect.minX, upper: rect.maxX),
                y: corner.y
            )
        }
        let start2 = CGPoint(
            x: corner.x,
            y: clamped(control2.y - (corner.y - control2.y) / 2, lower: rect.minY, upper: rect.maxY)
        )
        let end1 = lineIntersection(touch, control1, start1, start2)
        let end2 = lineIntersection(touch, control2, start1, start2)
        let vertex1 = CGPoint(
            x: (start1.x + 2 * control1.x + end1.x) / 4,
            y: (start1.y + 2 * control1.y + end1.y) / 4
        )
        let vertex2 = CGPoint(
            x: (start2.x + 2 * control2.x + end2.x) / 4,
            y: (start2.y + 2 * control2.y + end2.y) / 4
        )
        return Points(
            touch: touch,
            start1: start1,
            control1: control1,
            vertex1: vertex1,
            end1: end1,
            start2: start2,
            control2: control2,
            vertex2: vertex2,
            end2: end2
        )
    }

    private func touchPoint() -> CGPoint {
        if let touchXRatio, let touchYRatio {
            return CGPoint(
                x: clamped(rect.minX + rect.width * touchXRatio, lower: rect.minX + 0.1, upper: rect.maxX - 0.1),
                y: clamped(rect.minY + rect.height * touchYRatio, lower: rect.minY + 0.1, upper: rect.maxY - 0.1)
            )
        }
        let clampedProgress = min(max(progress, 0.001), 0.985)
        let x = edge == .trailing
            ? rect.maxX - rect.width * clampedProgress
            : rect.minX + rect.width * clampedProgress
        let inset = max(1, min(rect.height * 0.16, rect.height * (0.16 - 0.06 * clampedProgress)))
        let y = isTopCorner
            ? clamped(rect.minY + inset, lower: rect.minY + 0.1, upper: rect.maxY - 0.1)
            : clamped(rect.maxY - inset, lower: rect.minY + 0.1, upper: rect.maxY - 0.1)
        return CGPoint(x: x, y: y)
    }

    private func lineIntersection(_ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint, _ p4: CGPoint) -> CGPoint {
        let denominator = (p1.x - p2.x) * (p3.y - p4.y) - (p1.y - p2.y) * (p3.x - p4.x)
        guard abs(denominator) > 0.001 else {
            return CGPoint(x: (p3.x + p4.x) / 2, y: (p3.y + p4.y) / 2)
        }
        let a = p1.x * p2.y - p1.y * p2.x
        let b = p3.x * p4.y - p3.y * p4.x
        return CGPoint(
            x: (a * (p3.x - p4.x) - (p1.x - p2.x) * b) / denominator,
            y: (a * (p3.y - p4.y) - (p1.y - p2.y) * b) / denominator
        )
    }

    private func squared(_ value: CGFloat) -> CGFloat {
        value * value
    }

    private func safeDenominator(_ value: CGFloat) -> CGFloat {
        if abs(value) < 0.001 {
            return value < 0 ? -0.001 : 0.001
        }
        return value
    }

    private func clamped(_ value: CGFloat, lower: CGFloat, upper: CGFloat) -> CGFloat {
        min(max(value, lower), upper)
    }

    private struct Points {
        var touch: CGPoint
        var start1: CGPoint
        var control1: CGPoint
        var vertex1: CGPoint
        var end1: CGPoint
        var start2: CGPoint
        var control2: CGPoint
        var vertex2: CGPoint
        var end2: CGPoint
    }
}

extension View {
    @ViewBuilder
    func readerShortcutKeyInputStyle() -> some View {
        #if canImport(UIKit)
        self
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
        #else
        self
        #endif
    }
}
