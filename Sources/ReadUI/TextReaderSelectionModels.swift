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
#if canImport(WebKit)
import WebKit
#endif
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

public struct ReaderTextSelection: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var text: String
    public var pageIndex: Int
    public var lineIndex: Int
    public var characterOffset: Int
    public var localOffset: Int
    public var length: Int
    public var endPageIndex: Int
    public var endLineIndex: Int
    public var endCharacterOffset: Int
    public var endLocalOffset: Int

    public init(
        id: String,
        text: String,
        pageIndex: Int,
        lineIndex: Int,
        characterOffset: Int,
        localOffset: Int = 0,
        length: Int? = nil,
        endPageIndex: Int? = nil,
        endLineIndex: Int? = nil,
        endCharacterOffset: Int? = nil,
        endLocalOffset: Int? = nil
    ) {
        let normalizedPageIndex = max(pageIndex, 0)
        let normalizedLineIndex = max(lineIndex, 0)
        let normalizedCharacterOffset = max(characterOffset, 0)
        let normalizedLocalOffset = max(localOffset, 0)
        let normalizedLength = max(length ?? text.count, 0)
        self.id = id
        self.text = text
        self.pageIndex = normalizedPageIndex
        self.lineIndex = normalizedLineIndex
        self.characterOffset = normalizedCharacterOffset
        self.localOffset = normalizedLocalOffset
        self.length = normalizedLength
        self.endPageIndex = max(endPageIndex ?? normalizedPageIndex, 0)
        self.endLineIndex = max(endLineIndex ?? normalizedLineIndex, 0)
        self.endCharacterOffset = max(endCharacterOffset ?? (normalizedCharacterOffset + normalizedLength), 0)
        self.endLocalOffset = max(endLocalOffset ?? (normalizedLocalOffset + normalizedLength), 0)
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case text
        case pageIndex
        case lineIndex
        case characterOffset
        case localOffset
        case length
        case endPageIndex
        case endLineIndex
        case endCharacterOffset
        case endLocalOffset
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let text = try container.decodeIfPresent(String.self, forKey: .text) ?? ""
        self.init(
            id: try container.decodeIfPresent(String.self, forKey: .id) ?? "",
            text: text,
            pageIndex: try container.decodeIfPresent(Int.self, forKey: .pageIndex) ?? 0,
            lineIndex: try container.decodeIfPresent(Int.self, forKey: .lineIndex) ?? 0,
            characterOffset: try container.decodeIfPresent(Int.self, forKey: .characterOffset) ?? 0,
            localOffset: try container.decodeIfPresent(Int.self, forKey: .localOffset) ?? 0,
            length: try container.decodeIfPresent(Int.self, forKey: .length) ?? text.count,
            endPageIndex: try container.decodeIfPresent(Int.self, forKey: .endPageIndex),
            endLineIndex: try container.decodeIfPresent(Int.self, forKey: .endLineIndex),
            endCharacterOffset: try container.decodeIfPresent(Int.self, forKey: .endCharacterOffset),
            endLocalOffset: try container.decodeIfPresent(Int.self, forKey: .endLocalOffset)
        )
    }
}

struct ReaderTextSelectionPoint: Equatable, Sendable {
    var pageIndex: Int
    var lineIndex: Int
    var localOffset: Int
    var characterOffset: Int
}

public struct ReaderSearchMatch: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var query: String
    public var pageIndex: Int
    public var lineIndex: Int
    public var characterOffset: Int
    public var length: Int
    public var preview: String

    public init(
        id: String,
        query: String,
        pageIndex: Int,
        lineIndex: Int,
        characterOffset: Int,
        length: Int,
        preview: String
    ) {
        self.id = id
        self.query = query
        self.pageIndex = max(pageIndex, 0)
        self.lineIndex = max(lineIndex, 0)
        self.characterOffset = max(characterOffset, 0)
        self.length = max(length, 0)
        self.preview = preview
    }
}

public struct ReaderLineSearchHighlight: Equatable, Sendable {
    public var localOffset: Int
    public var length: Int
    public var isSelected: Bool

    public init(localOffset: Int, length: Int, isSelected: Bool = false) {
        self.localOffset = max(localOffset, 0)
        self.length = max(length, 0)
        self.isSelected = isSelected
    }
}

public enum ReaderLineSelectionGranularity: String, Codable, Equatable, Sendable {
    case character
    case word
}

public enum ReaderTextSelectionHandle: String, Codable, Equatable, Sendable {
    case start
    case end
}

public struct ReaderLineTextSelectionRange: Equatable, Sendable {
    public var localOffset: Int
    public var length: Int

    public init(localOffset: Int, length: Int) {
        self.localOffset = max(localOffset, 0)
        self.length = max(length, 0)
    }
}

public struct ReaderLineSelectionHitResolver: Sendable {
    public init() {}

    public func selectionRange(
        in text: String,
        x: Double,
        width: Double,
        granularity: ReaderLineSelectionGranularity = .character
    ) -> ReaderLineTextSelectionRange? {
        guard let offset = characterOffset(in: text, x: x, width: width) else {
            return nil
        }
        switch granularity {
        case .character:
            return ReaderLineTextSelectionRange(localOffset: offset, length: 1)
        case .word:
            return wordRange(in: text, containing: offset)
        }
    }

    public func characterOffset(in text: String, x: Double, width: Double) -> Int? {
        let characterCount = text.count
        guard characterCount > 0, width > 0, x.isFinite else {
            return nil
        }
        let ratio = min(max(x / width, 0), 1)
        return min(max(Int((ratio * Double(characterCount)).rounded(.down)), 0), characterCount - 1)
    }

    public func estimatedTextWidth(text: String, fontSize: Double, letterSpacing: Double) -> Double {
        let characterCount = max(text.count, 1)
        let tracking = fontSize * letterSpacing
        return max(Double(characterCount) * max(fontSize + tracking, 1), 1)
    }

    private func wordRange(in text: String, containing offset: Int) -> ReaderLineTextSelectionRange? {
        let characters = Array(text)
        guard characters.indices.contains(offset) else {
            return nil
        }
        guard isWordCharacter(characters[offset]) else {
            return ReaderLineTextSelectionRange(localOffset: offset, length: 1)
        }
        var start = offset
        while start > characters.startIndex, isWordCharacter(characters[start - 1]) {
            start -= 1
        }
        var end = offset + 1
        while end < characters.endIndex, isWordCharacter(characters[end]) {
            end += 1
        }
        return ReaderLineTextSelectionRange(localOffset: start, length: end - start)
    }

    private func isWordCharacter(_ character: Character) -> Bool {
        character.unicodeScalars.allSatisfy { scalar in
            CharacterSet.alphanumerics.contains(scalar) || scalar == "_"
        }
    }
}

public struct ReaderSelectionDragLineLayout: Codable, Equatable, Sendable {
    public var pageIndex: Int
    public var lineIndex: Int
    public var leadingPadding: Double
    public var topPadding: Double
    public var textWidth: Double

    public init(
        pageIndex: Int,
        lineIndex: Int,
        leadingPadding: Double = 0,
        topPadding: Double = 0,
        textWidth: Double
    ) {
        self.pageIndex = pageIndex
        self.lineIndex = lineIndex
        self.leadingPadding = leadingPadding.isFinite ? max(leadingPadding, 0) : 0
        self.topPadding = topPadding.isFinite ? max(topPadding, 0) : 0
        self.textWidth = textWidth.isFinite ? max(textWidth, 1) : 1
    }
}

public struct ReaderSelectionDragTarget: Equatable, Sendable {
    public var pageIndex: Int
    public var lineIndex: Int
    public var localOffset: Int

    public init(pageIndex: Int, lineIndex: Int, localOffset: Int) {
        self.pageIndex = pageIndex
        self.lineIndex = lineIndex
        self.localOffset = max(localOffset, 0)
    }
}

public struct ReaderSelectionDragHitResolver: Sendable {
    public init() {}

    public func target(
        in page: ReaderPage,
        currentLine: ReaderTextLine,
        initialX: Double,
        translationX: Double,
        translationY: Double,
        lineHeight: Double,
        lineSpacing: Double,
        layouts: [ReaderSelectionDragLineLayout],
        previousPage: ReaderPage? = nil,
        nextPage: ReaderPage? = nil,
        edgeThreshold: Double? = nil
    ) -> ReaderSelectionDragTarget? {
        guard !page.lines.isEmpty,
              lineHeight.isFinite,
              lineHeight > 0,
              lineSpacing.isFinite,
              initialX.isFinite,
              translationX.isFinite,
              translationY.isFinite else {
            return nil
        }
        let frames = lineFrames(
            for: page,
            lineHeight: lineHeight,
            lineSpacing: max(lineSpacing, 0),
            layouts: layouts
        )
        guard let currentFrame = frames.first(where: { $0.line.id == currentLine.id }) else {
            return nil
        }
        let movedY = currentFrame.midY + translationY
        let resolvedEdgeThreshold = max(edgeThreshold ?? lineHeight, 1)
        let targetFrame: LineFrame?
        if let firstFrame = frames.first,
           movedY < firstFrame.midY - resolvedEdgeThreshold,
           let previousPage {
            targetFrame = lineFrames(
                for: previousPage,
                lineHeight: lineHeight,
                lineSpacing: max(lineSpacing, 0),
                layouts: layouts
            ).last
        } else if let lastFrame = frames.last,
                  movedY > lastFrame.midY + resolvedEdgeThreshold,
                  let nextPage {
            targetFrame = lineFrames(
                for: nextPage,
                lineHeight: lineHeight,
                lineSpacing: max(lineSpacing, 0),
                layouts: layouts
            ).first
        } else {
            targetFrame = frames.min(by: { abs($0.midY - movedY) < abs($1.midY - movedY) })
        }
        guard let targetFrame else {
            return nil
        }
        let movedX = initialX + translationX
        return ReaderSelectionDragTarget(
            pageIndex: targetFrame.line.pageIndex,
            lineIndex: targetFrame.line.lineIndex,
            localOffset: localOffset(in: targetFrame.line, x: movedX, layout: targetFrame.layout)
        )
    }

    private struct LineFrame {
        var line: ReaderTextLine
        var layout: ReaderSelectionDragLineLayout
        var midY: Double
    }

    private func lineFrames(
        for page: ReaderPage,
        lineHeight: Double,
        lineSpacing: Double,
        layouts: [ReaderSelectionDragLineLayout]
    ) -> [LineFrame] {
        let layoutByLine = Dictionary(
            uniqueKeysWithValues: layouts.map { layout in
                (LineKey(pageIndex: layout.pageIndex, lineIndex: layout.lineIndex), layout)
            }
        )
        var frames: [LineFrame] = []
        var y = 0.0
        for line in page.lines {
            let key = LineKey(pageIndex: line.pageIndex, lineIndex: line.lineIndex)
            let layout = layoutByLine[key] ?? ReaderSelectionDragLineLayout(
                pageIndex: line.pageIndex,
                lineIndex: line.lineIndex,
                textWidth: Double(max(line.text.count, 1))
            )
            frames.append(LineFrame(
                line: line,
                layout: layout,
                midY: y + layout.topPadding + lineHeight / 2
            ))
            y += layout.topPadding + lineHeight + lineSpacing
        }
        return frames
    }

    private struct LineKey: Hashable {
        var pageIndex: Int
        var lineIndex: Int
    }

    private func localOffset(
        in line: ReaderTextLine,
        x: Double,
        layout: ReaderSelectionDragLineLayout
    ) -> Int {
        let characterCount = line.text.count
        guard characterCount > 0 else {
            return 0
        }
        let textX = x - layout.leadingPadding
        let ratio = min(max(textX / layout.textWidth, 0), 1)
        return min(max(Int((ratio * Double(characterCount)).rounded()), 0), characterCount)
    }
}

struct ReaderLineLinkTapModifier: ViewModifier {
    var isEnabled: Bool
    var action: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if isEnabled {
            content.highPriorityGesture(TapGesture().onEnded(action))
        } else {
            content
        }
    }
}

struct ReaderLineSelectionHit: Equatable {
    var lineID: String
    var x: Double
}

public struct ReaderReplaceRuleState: Equatable, Identifiable, Sendable {
    public var id: String
    public var rule: ReplaceRule

    public init(id: String, rule: ReplaceRule) {
        self.id = id
        self.rule = rule
    }

    public var name: String {
        let trimmedName = rule.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedName?.isEmpty == false ? trimmedName! : "未命名规则"
    }

    public var pattern: String {
        rule.pattern
    }

    public var isEnabled: Bool {
        rule.isEnabled
    }

    public var isContentRule: Bool {
        rule.applies(to: "content") && !rule.pattern.isEmpty
    }
}

public enum ReaderEffectiveReplaceRuleResolver: Sendable {
    public static func effectiveContentRules(
        states: [ReaderReplaceRuleState],
        effectiveRules: [ReplaceRule]
    ) -> [ReaderReplaceRuleState] {
        let effectiveIDs = Set(effectiveRules.map(\.id))
        return states.filter { state in
            state.isContentRule && effectiveIDs.contains(state.rule.id)
        }
    }

    public static func canDisable(_ state: ReaderReplaceRuleState, handlerAvailable: Bool) -> Bool {
        handlerAvailable && state.isEnabled
    }
}

public enum ReaderQuickReplaceRuleScopeResolver: Sendable {
    public static func scopes(bookTitle: String?, sourceID: String?) -> [String] {
        var seen = Set<String>()
        return [bookTitle, sourceID]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .filter { value in
                let key = value.lowercased()
                guard !seen.contains(key) else {
                    return false
                }
                seen.insert(key)
                return true
            }
    }

    public static func androidScopeString(bookTitle: String?, sourceID: String?) -> String? {
        let scopes = scopes(bookTitle: bookTitle, sourceID: sourceID)
        return scopes.isEmpty ? nil : scopes.joined(separator: ";")
    }
}

public enum ReaderContentEditClipboardFormatter: Sendable {
    public static func text(chapterTitle: String?, content: String) -> String {
        let title = chapterTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !title.isEmpty else {
            return content
        }
        guard !content.isEmpty else {
            return title
        }
        return "\(title)\n\(content)"
    }
}

public struct ReaderDictionaryLookupFailure: Equatable, Identifiable, Sendable {
    public var id: String
    public var ruleName: String?
    public var message: String

    public init(id: String, ruleName: String?, message: String) {
        self.id = id
        self.ruleName = ruleName
        self.message = message
    }
}

public struct ReaderDictionaryLookupState: Equatable, Sendable {
    public var word: String
    public var isLoading: Bool
    public var results: [DictionaryLookupResult]
    public var failures: [ReaderDictionaryLookupFailure]

    public init(
        word: String,
        isLoading: Bool,
        results: [DictionaryLookupResult] = [],
        failures: [ReaderDictionaryLookupFailure] = []
    ) {
        self.word = word
        self.isLoading = isLoading
        self.results = results
        self.failures = failures
    }
}

public enum ReaderSelectionExternalAction: Sendable {
    public static func targetURL(for text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }
        if let absolute = absoluteURL(for: trimmed) {
            return absolute
        }
        var components = URLComponents(string: "https://www.google.com/search")
        components?.queryItems = [URLQueryItem(name: "q", value: trimmed)]
        return components?.url
    }

    public static func absoluteURL(for text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains(where: \.isWhitespace) else {
            return nil
        }
        if let url = URL(string: trimmed),
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            return url
        }
        if trimmed.localizedCaseInsensitiveContains("."),
           let url = URL(string: "https://\(trimmed)") {
            return url
        }
        return nil
    }
}

struct ReaderAutoPageProgressOverlay: View {
    var progress: Double
    var color: Color
    var mode: ReaderPresentationMode

    var body: some View {
        GeometryReader { proxy in
            let clamped = min(max(progress, 0), 1)
            if mode == .verticalScroll {
                Rectangle()
                    .fill(color.opacity(0.72))
                    .frame(width: 3, height: proxy.size.height * clamped)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                ZStack(alignment: .top) {
                    Rectangle()
                        .fill(color.opacity(0.07))
                        .frame(height: proxy.size.height * clamped)
                        .frame(maxWidth: .infinity, alignment: .top)
                    Rectangle()
                        .fill(color.opacity(0.84))
                        .frame(height: 1)
                        .offset(y: proxy.size.height * clamped)
                }
            }
        }
        .ignoresSafeArea()
    }
}

struct ReaderVerticalScrollPageOffsetPreferenceKey: PreferenceKey {
    static let coordinateSpaceName = "reader-vertical-scroll"
    static let defaultValue: [ReaderVerticalScrollPageOffset] = []

    static func reduce(
        value: inout [ReaderVerticalScrollPageOffset],
        nextValue: () -> [ReaderVerticalScrollPageOffset]
    ) {
        value.append(contentsOf: nextValue())
    }
}

struct ReaderAutoPageRevealShape: Shape {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let clamped = min(max(progress, 0), 1)
        let revealRect = CGRect(
            x: rect.minX,
            y: rect.minY,
            width: rect.width,
            height: rect.height * clamped
        )
        return Path(revealRect)
    }
}

struct ReaderAutoPageRevealLine: View {
    var progress: CGFloat
    var color: Color

    var body: some View {
        GeometryReader { proxy in
            let clamped = min(max(progress, 0), 1)
            Rectangle()
                .fill(color.opacity(0.84))
                .frame(height: 1)
                .offset(y: proxy.size.height * clamped)
                .opacity(clamped > 0 ? 1 : 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .allowsHitTesting(false)
    }
}

