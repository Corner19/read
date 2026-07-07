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

@MainActor
public final class TextReaderViewModel: ObservableObject {
    @Published public private(set) var result: ReaderRenderResult
    @Published public private(set) var pagingState: ReaderPagingState
    @Published public private(set) var documentRevision: Int
    @Published public private(set) var displaySettings: ReaderDisplaySettings
    @Published public private(set) var searchQuery: String = ""
    @Published public private(set) var searchMatches: [ReaderSearchMatch] = []
    @Published public private(set) var selectedSearchMatchIndex: Int?
    @Published public private(set) var selectedTextSelection: ReaderTextSelection?
    @Published public var mode: ReaderPresentationMode
    @Published public var turnStyle: ReaderPageTurnStyle
    @Published public private(set) var lastNavigationAction: ReaderNavigationAction = .none
    @Published public private(set) var isPurifyEnabled = false
    @Published public private(set) var purifyRules: [ReplaceRule] = []
    @Published public private(set) var effectivePurifyRules: [ReplaceRule] = []
    @Published public private(set) var removesDuplicateChapterTitle: Bool
    @Published public private(set) var duplicateChapterTitleRemoved: Bool
    @Published public private(set) var reSegmentsContent: Bool
    @Published public private(set) var contentResegmented: Bool

    private var baseDocument: ReaderTextDocument
    private var document: ReaderTextDocument
    private var options: ReaderRenderOptions
    private let renderer: ReaderTextRenderer
    private let mapper: ReaderInteractionMapper
    private let duplicateTitleRemover = ReaderDuplicateChapterTitleRemover()
    private let contentResegmenter = ReaderContentResegmenter()
    private let chineseTextConverter = ChineseTextConverter()

    public init(
        document: ReaderTextDocument,
        options: ReaderRenderOptions = ReaderRenderOptions(),
        displaySettings: ReaderDisplaySettings = .default,
        mode: ReaderPresentationMode = .paged,
        turnStyle: ReaderPageTurnStyle = .simulation,
        removesDuplicateChapterTitle: Bool = true,
        reSegmentsContent: Bool = false,
        renderer: ReaderTextRenderer = ReaderTextRenderer(),
        mapper: ReaderInteractionMapper = ReaderInteractionMapper()
    ) {
        let duplicateResult = Self.document(
            document,
            removingDuplicateChapterTitle: removesDuplicateChapterTitle,
            remover: ReaderDuplicateChapterTitleRemover()
        )
        let segmentationResult = Self.document(
            duplicateResult.document,
            reSegmenting: reSegmentsContent,
            segmenter: ReaderContentResegmenter()
        )
        let convertedDocument = Self.document(
            segmentationResult.document,
            converting: displaySettings.chineseConversionMode,
            converter: ChineseTextConverter()
        )
        let rendered = renderer.render(document: convertedDocument, options: options)
        self.baseDocument = document
        self.document = convertedDocument
        self.options = options
        self.renderer = renderer
        self.result = rendered
        self.pagingState = ReaderPagingState(pageCount: rendered.pages.count)
        self.documentRevision = 0
        self.displaySettings = displaySettings
        self.mode = mode
        self.turnStyle = turnStyle
        self.removesDuplicateChapterTitle = removesDuplicateChapterTitle
        self.duplicateChapterTitleRemoved = duplicateResult.removed
        self.reSegmentsContent = reSegmentsContent
        self.contentResegmented = segmentationResult.changed
        self.mapper = mapper
    }

    public var currentPage: ReaderPage {
        result.pages[pagingState.pageIndex]
    }

    public var selectedSearchMatch: ReaderSearchMatch? {
        guard let selectedSearchMatchIndex,
              searchMatches.indices.contains(selectedSearchMatchIndex) else {
            return nil
        }
        return searchMatches[selectedSearchMatchIndex]
    }

    public var sourceContent: SourceChapterContent {
        baseDocument.content
    }

    public var sourceContentText: String {
        baseDocument.content.text
    }

    @discardableResult
    public func apply(_ action: ReaderNavigationAction) -> Bool {
        apply(action, step: 1)
    }

    @discardableResult
    public func apply(_ action: ReaderNavigationAction, step: Int) -> Bool {
        lastNavigationAction = action
        guard canApply(action, step: step) else {
            return false
        }
        pagingState.apply(action, step: step)
        return true
    }

    public func canApply(_ action: ReaderNavigationAction) -> Bool {
        canApply(action, step: 1)
    }

    public func canApply(_ action: ReaderNavigationAction, step: Int) -> Bool {
        let step = max(step, 1)
        switch action {
        case .previousPage:
            return pagingState.pageIndex > 0
        case .nextPage:
            return pagingState.pageIndex + step < pagingState.pageCount
        case .toggleControls, .none:
            return true
        }
    }

    public func setPageIndex(_ pageIndex: Int) {
        let clampedPageIndex = min(max(pageIndex, 0), max(pagingState.pageCount - 1, 0))
        pagingState = ReaderPagingState(
            pageIndex: clampedPageIndex,
            pageCount: pagingState.pageCount,
            isControlsVisible: pagingState.isControlsVisible
        )
        lastNavigationAction = .none
    }

    public func pageIndex(containingCharacterOffset offset: Int) -> Int {
        pageIndex(containingCharacterOffset: offset, in: result.pages)
    }

    public func setCharacterOffset(_ offset: Int) {
        setPageIndex(pageIndex(containingCharacterOffset: offset))
    }

    public func characterOffset(for line: ReaderTextLine) -> Int {
        guard let page = result.pages.first(where: { $0.index == line.pageIndex }) else {
            return 0
        }
        let precedingLength = page.lines
            .prefix { $0.lineIndex < line.lineIndex }
            .reduce(0) { total, previous in
                total + previous.text.count + 1
            }
        return page.startCharacterOffset + precedingLength
    }

    private func nonWhitespaceBounds(in text: String) -> (localOffset: Int, length: Int)? {
        let characters = Array(text)
        guard let first = characters.firstIndex(where: { !$0.isWhitespace }),
              let last = characters.lastIndex(where: { !$0.isWhitespace }) else {
            return nil
        }
        return (first, last - first + 1)
    }

    @discardableResult
    public func selectLine(_ line: ReaderTextLine) -> ReaderTextSelection? {
        guard let bounds = nonWhitespaceBounds(in: line.text) else {
            selectedTextSelection = nil
            return nil
        }
        return selectText(in: line, localOffset: bounds.localOffset, length: bounds.length)
    }

    @discardableResult
    public func selectText(
        in line: ReaderTextLine,
        localOffset: Int,
        length: Int
    ) -> ReaderTextSelection? {
        selectText(
            from: line,
            localOffset: localOffset,
            to: line,
            endLocalOffset: localOffset + length
        )
    }

    @discardableResult
    public func selectText(characterOffset: Int, length: Int) -> ReaderTextSelection? {
        guard length > 0,
              let start = selectionPoint(containingCharacterOffset: characterOffset),
              let end = selectionPoint(containingCharacterOffset: characterOffset + length) else {
            selectedTextSelection = nil
            return nil
        }
        return selectText(
            from: start.line,
            localOffset: start.localOffset,
            to: end.line,
            endLocalOffset: end.localOffset
        )
    }

    @discardableResult
    public func selectText(
        from startLine: ReaderTextLine,
        localOffset startLocalOffset: Int,
        to endLine: ReaderTextLine,
        endLocalOffset: Int
    ) -> ReaderTextSelection? {
        let startPoint = selectionPoint(for: startLine, localOffset: startLocalOffset)
        let endPoint = selectionPoint(for: endLine, localOffset: endLocalOffset)
        let orderedStart: ReaderTextSelectionPoint
        let orderedEnd: ReaderTextSelectionPoint
        if startPoint.characterOffset <= endPoint.characterOffset {
            orderedStart = startPoint
            orderedEnd = endPoint
        } else {
            orderedStart = endPoint
            orderedEnd = startPoint
        }
        guard orderedEnd.characterOffset > orderedStart.characterOffset else {
            selectedTextSelection = nil
            return nil
        }
        let text = selectedText(from: orderedStart, to: orderedEnd)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            selectedTextSelection = nil
            return nil
        }
        let selection = ReaderTextSelection(
            id: "\(orderedStart.pageIndex):\(orderedStart.lineIndex):\(orderedStart.localOffset)"
                + ":\(orderedEnd.pageIndex):\(orderedEnd.lineIndex):\(orderedEnd.localOffset)",
            text: text,
            pageIndex: orderedStart.pageIndex,
            lineIndex: orderedStart.lineIndex,
            characterOffset: orderedStart.characterOffset,
            localOffset: orderedStart.localOffset,
            length: orderedEnd.characterOffset - orderedStart.characterOffset,
            endPageIndex: orderedEnd.pageIndex,
            endLineIndex: orderedEnd.lineIndex,
            endCharacterOffset: orderedEnd.characterOffset,
            endLocalOffset: orderedEnd.localOffset
        )
        selectedTextSelection = selection
        return selection
    }

    public func selectionHandleLocalOffset(
        for line: ReaderTextLine,
        handle: ReaderTextSelectionHandle
    ) -> Int? {
        guard let selection = selectedTextSelection else {
            return nil
        }
        switch handle {
        case .start:
            guard selection.pageIndex == line.pageIndex,
                  selection.lineIndex == line.lineIndex else {
                return nil
            }
            return min(max(selection.localOffset, 0), line.text.count)
        case .end:
            guard selection.endPageIndex == line.pageIndex,
                  selection.endLineIndex == line.lineIndex else {
                return nil
            }
            return min(max(selection.endLocalOffset, 0), line.text.count)
        }
    }

    @discardableResult
    public func moveTextSelectionHandle(
        _ handle: ReaderTextSelectionHandle,
        to line: ReaderTextLine,
        localOffset: Int
    ) -> ReaderTextSelection? {
        guard let selection = selectedTextSelection else {
            return nil
        }
        switch handle {
        case .start:
            guard let endLine = readerLine(
                pageIndex: selection.endPageIndex,
                lineIndex: selection.endLineIndex
            ) else {
                return nil
            }
            return selectText(
                from: line,
                localOffset: localOffset,
                to: endLine,
                endLocalOffset: selection.endLocalOffset
            )
        case .end:
            guard let startLine = readerLine(
                pageIndex: selection.pageIndex,
                lineIndex: selection.lineIndex
            ) else {
                return nil
            }
            return selectText(
                from: startLine,
                localOffset: selection.localOffset,
                to: line,
                endLocalOffset: localOffset
            )
        }
    }

    private func selectionPoint(for line: ReaderTextLine, localOffset: Int) -> ReaderTextSelectionPoint {
        let clampedOffset = min(max(localOffset, 0), line.text.count)
        return ReaderTextSelectionPoint(
            pageIndex: line.pageIndex,
            lineIndex: line.lineIndex,
            localOffset: clampedOffset,
            characterOffset: characterOffset(for: line) + clampedOffset
        )
    }

    private func selectionPoint(containingCharacterOffset offset: Int) -> (line: ReaderTextLine, localOffset: Int)? {
        let clampedOffset = max(offset, 0)
        let lines = result.pages.flatMap(\.lines)
        guard !lines.isEmpty else {
            return nil
        }
        for line in lines {
            let lineStart = characterOffset(for: line)
            let lineEnd = lineStart + line.text.count
            if clampedOffset >= lineStart && clampedOffset <= lineEnd {
                return (line, min(max(clampedOffset - lineStart, 0), line.text.count))
            }
        }
        guard let lastLine = lines.last else {
            return nil
        }
        return (lastLine, lastLine.text.count)
    }

    private func readerLine(pageIndex: Int, lineIndex: Int) -> ReaderTextLine? {
        result.pages
            .first { $0.index == pageIndex }?
            .lines
            .first { $0.lineIndex == lineIndex }
    }

    private func selectedText(
        from startPoint: ReaderTextSelectionPoint,
        to endPoint: ReaderTextSelectionPoint
    ) -> String {
        result.pages
            .flatMap(\.lines)
            .compactMap { line in
                selectedSubstring(in: line, from: startPoint, to: endPoint)
            }
            .joined(separator: "\n")
    }

    private func selectedSubstring(
        in line: ReaderTextLine,
        from startPoint: ReaderTextSelectionPoint,
        to endPoint: ReaderTextSelectionPoint
    ) -> String? {
        let lineStart = characterOffset(for: line)
        let lineEnd = lineStart + line.text.count
        let overlapStart = max(startPoint.characterOffset, lineStart)
        let overlapEnd = min(endPoint.characterOffset, lineEnd)
        guard overlapEnd > overlapStart else {
            return nil
        }
        let characters = Array(line.text)
        let localStart = min(max(overlapStart - lineStart, 0), characters.count)
        let localEnd = min(max(overlapEnd - lineStart, localStart), characters.count)
        guard localEnd > localStart else {
            return nil
        }
        return String(characters[localStart..<localEnd])
    }

    public func clearTextSelection() {
        selectedTextSelection = nil
    }

    public func isSelectedTextLine(_ line: ReaderTextLine) -> Bool {
        !selectionHighlights(for: line).isEmpty
    }

    public func actionForTap(x: Double, y: Double, width: Double, height: Double) -> ReaderNavigationAction {
        let point = ReaderTapPoint(x: x, y: y, width: width, height: height)
        return mapper.action(for: point, mode: mode)
    }

    public func tapActionForTap(
        x: Double,
        y: Double,
        width: Double,
        height: Double,
        tapActions: ReaderTapActionMap
    ) -> ReaderTapAction {
        let point = ReaderTapPoint(x: x, y: y, width: width, height: height)
        return mapper.tapAction(for: point, mode: mode, tapActions: tapActions)
    }

    @discardableResult
    public func handleTap(x: Double, y: Double, width: Double, height: Double) -> Bool {
        apply(actionForTap(x: x, y: y, width: width, height: height))
    }

    public func actionForSwipe(deltaX: Double, deltaY: Double) -> ReaderNavigationAction {
        mapper.actionForSwipe(deltaX: deltaX, deltaY: deltaY, mode: mode)
    }

    @discardableResult
    public func handleSwipe(deltaX: Double, deltaY: Double) -> Bool {
        apply(actionForSwipe(deltaX: deltaX, deltaY: deltaY))
    }

    public func replaceDocument(
        _ document: ReaderTextDocument,
        pageIndex: Int? = nil,
        navigationAction: ReaderNavigationAction = .none
    ) {
        let currentPageIndex = pageIndex ?? pagingState.pageIndex
        baseDocument = document
        let displayDocument = displayDocument(from: document)
        replaceRenderedDocument(
            displayDocument,
            pageIndex: currentPageIndex,
            controlsVisible: false,
            navigationAction: navigationAction
        )
    }

    public func renameChapterTitle(_ title: String) {
        let normalized = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else {
            return
        }
        let currentOffset = currentPage.startCharacterOffset
        let controlsVisible = pagingState.isControlsVisible
        baseDocument = ReaderTextDocument(
            bookTitle: baseDocument.bookTitle,
            chapterTitle: normalized,
            content: baseDocument.content
        )
        let displayDocument = displayDocument(from: baseDocument)
        let rendered = renderer.render(document: displayDocument, options: options)
        self.document = displayDocument
        self.result = rendered
        self.pagingState = ReaderPagingState(
            pageIndex: pageIndex(containingCharacterOffset: currentOffset, in: rendered.pages),
            pageCount: rendered.pages.count,
            isControlsVisible: controlsVisible
        )
        self.documentRevision += 1
        self.lastNavigationAction = .none
        clearTextSelection()
        rebuildSearchResults(preferredPageIndex: self.pagingState.pageIndex, jumpsToSelection: false)
    }

    @discardableResult
    public func replaceContentText(_ text: String) -> SourceChapterContent {
        let currentOffset = currentPage.startCharacterOffset
        let controlsVisible = pagingState.isControlsVisible
        var content = baseDocument.content
        content.text = text
        baseDocument = ReaderTextDocument(
            bookTitle: baseDocument.bookTitle,
            chapterTitle: baseDocument.chapterTitle,
            content: content
        )
        let displayDocument = displayDocument(from: baseDocument)
        let rendered = renderer.render(document: displayDocument, options: options)
        self.document = displayDocument
        self.result = rendered
        self.pagingState = ReaderPagingState(
            pageIndex: pageIndex(containingCharacterOffset: currentOffset, in: rendered.pages),
            pageCount: rendered.pages.count,
            isControlsVisible: controlsVisible
        )
        self.documentRevision += 1
        self.lastNavigationAction = .none
        clearTextSelection()
        rebuildSearchResults(preferredPageIndex: self.pagingState.pageIndex, jumpsToSelection: false)
        return content
    }

    @discardableResult
    public func reverseContentLines() -> SourceChapterContent {
        let reversed = baseDocument.content.text
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
            .reversed()
            .joined(separator: "\n")
        return replaceContentText(reversed)
    }

    public func updatePurifyRules(_ rules: [ReplaceRule], enabled: Bool) {
        let currentOffset = currentPage.startCharacterOffset
        let controlsVisible = pagingState.isControlsVisible
        purifyRules = rules
        isPurifyEnabled = enabled
        let displayDocument = displayDocument(from: baseDocument)
        let rendered = renderer.render(document: displayDocument, options: options)
        self.document = displayDocument
        self.result = rendered
        self.pagingState = ReaderPagingState(
            pageIndex: pageIndex(containingCharacterOffset: currentOffset, in: rendered.pages),
            pageCount: rendered.pages.count,
            isControlsVisible: controlsVisible
        )
        self.documentRevision += 1
        self.lastNavigationAction = .none
        clearTextSelection()
        rebuildSearchResults(preferredPageIndex: self.pagingState.pageIndex, jumpsToSelection: false)
    }

    public func updateDuplicateChapterTitleRemoval(enabled: Bool) {
        let currentOffset = currentPage.startCharacterOffset
        let controlsVisible = pagingState.isControlsVisible
        removesDuplicateChapterTitle = enabled
        let displayDocument = displayDocument(from: baseDocument)
        let rendered = renderer.render(document: displayDocument, options: options)
        self.document = displayDocument
        self.result = rendered
        self.pagingState = ReaderPagingState(
            pageIndex: pageIndex(containingCharacterOffset: currentOffset, in: rendered.pages),
            pageCount: rendered.pages.count,
            isControlsVisible: controlsVisible
        )
        self.documentRevision += 1
        self.lastNavigationAction = .none
        clearTextSelection()
        rebuildSearchResults(preferredPageIndex: self.pagingState.pageIndex, jumpsToSelection: false)
    }

    public func updateContentResegmentation(enabled: Bool) {
        let currentOffset = currentPage.startCharacterOffset
        let controlsVisible = pagingState.isControlsVisible
        reSegmentsContent = enabled
        let displayDocument = displayDocument(from: baseDocument)
        let rendered = renderer.render(document: displayDocument, options: options)
        self.document = displayDocument
        self.result = rendered
        self.pagingState = ReaderPagingState(
            pageIndex: pageIndex(containingCharacterOffset: currentOffset, in: rendered.pages),
            pageCount: rendered.pages.count,
            isControlsVisible: controlsVisible
        )
        self.documentRevision += 1
        self.lastNavigationAction = .none
        clearTextSelection()
        rebuildSearchResults(preferredPageIndex: self.pagingState.pageIndex, jumpsToSelection: false)
    }

    public func updateDisplaySettings(_ settings: ReaderDisplaySettings) {
        let currentOffset = currentPage.startCharacterOffset
        let controlsVisible = pagingState.isControlsVisible
        displaySettings = settings
        options = settings.renderOptions
        let displayDocument = displayDocument(from: baseDocument)
        let rendered = renderer.render(document: displayDocument, options: options)
        document = displayDocument
        result = rendered
        pagingState = ReaderPagingState(
            pageIndex: pageIndex(containingCharacterOffset: currentOffset, in: rendered.pages),
            pageCount: rendered.pages.count,
            isControlsVisible: controlsVisible
        )
        documentRevision += 1
        lastNavigationAction = .none
        clearTextSelection()
        rebuildSearchResults(preferredPageIndex: pagingState.pageIndex, jumpsToSelection: false)
    }

    @discardableResult
    public func updateSearch(query: String) -> [ReaderSearchMatch] {
        searchQuery = query
        rebuildSearchResults(preferredPageIndex: pagingState.pageIndex, jumpsToSelection: true)
        return searchMatches
    }

    public func clearSearch() {
        searchQuery = ""
        searchMatches = []
        selectedSearchMatchIndex = nil
        clearTextSelection()
        lastNavigationAction = .none
    }

    @discardableResult
    public func selectSearchMatch(index: Int) -> Bool {
        guard !searchMatches.isEmpty else {
            selectedSearchMatchIndex = nil
            return false
        }
        let clampedIndex = min(max(index, 0), searchMatches.count - 1)
        let match = searchMatches[clampedIndex]
        selectedSearchMatchIndex = clampedIndex
        setPageIndex(match.pageIndex)
        _ = selectText(characterOffset: match.characterOffset, length: match.length)
        return true
    }

    @discardableResult
    public func selectNextSearchMatch() -> Bool {
        guard !searchMatches.isEmpty else {
            selectedSearchMatchIndex = nil
            return false
        }
        let nextIndex = min((selectedSearchMatchIndex ?? -1) + 1, searchMatches.count - 1)
        return selectSearchMatch(index: nextIndex)
    }

    @discardableResult
    public func selectPreviousSearchMatch() -> Bool {
        guard !searchMatches.isEmpty else {
            selectedSearchMatchIndex = nil
            return false
        }
        let previousIndex = max((selectedSearchMatchIndex ?? searchMatches.count) - 1, 0)
        return selectSearchMatch(index: previousIndex)
    }

    public func hasSearchMatch(on line: ReaderTextLine) -> Bool {
        searchMatches.contains { match in
            match.pageIndex == line.pageIndex && match.lineIndex == line.lineIndex
        }
    }

    public func isSelectedSearchMatch(on line: ReaderTextLine) -> Bool {
        guard let selectedSearchMatch else {
            return false
        }
        return selectedSearchMatch.pageIndex == line.pageIndex
            && selectedSearchMatch.lineIndex == line.lineIndex
    }

    public func searchHighlights(for line: ReaderTextLine) -> [ReaderLineSearchHighlight] {
        let lineStart = characterOffset(for: line)
        let lineEnd = lineStart + line.text.count
        guard lineEnd >= lineStart else {
            return []
        }

        return searchMatches
            .filter { $0.pageIndex == line.pageIndex && $0.lineIndex == line.lineIndex }
            .compactMap { match in
                let matchStart = max(match.characterOffset, lineStart)
                let matchEnd = min(match.characterOffset + match.length, lineEnd)
                guard matchEnd > matchStart else {
                    return nil
                }
                return ReaderLineSearchHighlight(
                    localOffset: matchStart - lineStart,
                    length: matchEnd - matchStart,
                    isSelected: match.id == selectedSearchMatch?.id
                )
            }
    }

    public func selectionHighlights(for line: ReaderTextLine) -> [ReaderLineSearchHighlight] {
        guard let selection = selectedTextSelection,
              selection.length > 0 else {
            return []
        }
        let lineStart = characterOffset(for: line)
        let lineEnd = lineStart + line.text.count
        let selectedStart = selection.characterOffset
        let selectedEnd = max(selection.endCharacterOffset, selectedStart)
        let highlightStart = max(selectedStart, lineStart)
        let highlightEnd = min(selectedEnd, lineEnd)
        guard highlightEnd > highlightStart else {
            return []
        }
        return [
            ReaderLineSearchHighlight(
                localOffset: highlightStart - lineStart,
                length: highlightEnd - highlightStart,
                isSelected: true
            )
        ]
    }

    public func positionSnapshot(
        chapterIndex: Int,
        bookAuthor: String? = nil,
        readAt: String? = nil
    ) -> ReaderPositionSnapshot {
        result.positionSnapshot(
            chapterIndex: chapterIndex,
            pageIndex: pagingState.pageIndex,
            bookAuthor: bookAuthor,
            readAt: readAt
        )
    }

    public func positionSnapshot(
        chapterIndex: Int,
        characterOffset: Int,
        bookAuthor: String? = nil,
        readAt: String? = nil
    ) -> ReaderPositionSnapshot {
        let maxOffset = result.pages.map(\.endCharacterOffset).max() ?? 0
        let clampedOffset = min(max(characterOffset, 0), maxOffset)
        let snapshot = result.positionSnapshot(
            chapterIndex: chapterIndex,
            pageIndex: pageIndex(containingCharacterOffset: clampedOffset),
            bookAuthor: bookAuthor,
            readAt: readAt
        )
        return ReaderPositionSnapshot(
            bookTitle: snapshot.bookTitle,
            bookAuthor: snapshot.bookAuthor,
            chapterTitle: snapshot.chapterTitle,
            chapterIndex: snapshot.chapterIndex,
            pageIndex: snapshot.pageIndex,
            pageCount: snapshot.pageCount,
            chapterPosition: clampedOffset,
            progress: snapshot.progress,
            readAt: snapshot.readAt
        )
    }

    private func rebuildSearchResults(preferredPageIndex: Int, jumpsToSelection: Bool) {
        let effectiveQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !effectiveQuery.isEmpty else {
            searchMatches = []
            selectedSearchMatchIndex = nil
            return
        }

        searchMatches = matches(for: effectiveQuery)
        guard !searchMatches.isEmpty else {
            selectedSearchMatchIndex = nil
            return
        }

        let preferredIndex = searchMatches.firstIndex { $0.pageIndex >= preferredPageIndex } ?? 0
        selectedSearchMatchIndex = preferredIndex
        if jumpsToSelection {
            setPageIndex(searchMatches[preferredIndex].pageIndex)
        }
    }

    private func replaceRenderedDocument(
        _ document: ReaderTextDocument,
        pageIndex: Int,
        controlsVisible: Bool = false,
        navigationAction: ReaderNavigationAction
    ) {
        let rendered = renderer.render(document: document, options: options)
        self.document = document
        self.result = rendered
        self.pagingState = ReaderPagingState(
            pageIndex: min(pageIndex, max(rendered.pages.count - 1, 0)),
            pageCount: rendered.pages.count,
            isControlsVisible: controlsVisible
        )
        self.documentRevision += 1
        self.lastNavigationAction = navigationAction
        clearTextSelection()
        rebuildSearchResults(preferredPageIndex: self.pagingState.pageIndex, jumpsToSelection: false)
    }

    private func displayDocument(from document: ReaderTextDocument) -> ReaderTextDocument {
        documentApplyingPurify(
            to: documentApplyingChineseConversion(
                to: documentApplyingContentResegmentation(
                    to: documentApplyingDuplicateTitleRemoval(to: document)
                )
            )
        )
    }

    private func documentApplyingDuplicateTitleRemoval(to document: ReaderTextDocument) -> ReaderTextDocument {
        let result = Self.document(
            document,
            removingDuplicateChapterTitle: removesDuplicateChapterTitle,
            remover: duplicateTitleRemover
        )
        duplicateChapterTitleRemoved = result.removed
        return result.document
    }

    private func documentApplyingContentResegmentation(to document: ReaderTextDocument) -> ReaderTextDocument {
        let result = Self.document(
            document,
            reSegmenting: reSegmentsContent,
            segmenter: contentResegmenter
        )
        contentResegmented = result.changed
        return result.document
    }

    private func documentApplyingChineseConversion(to document: ReaderTextDocument) -> ReaderTextDocument {
        Self.document(
            document,
            converting: displaySettings.chineseConversionMode,
            converter: chineseTextConverter
        )
    }

    private static func document(
        _ document: ReaderTextDocument,
        removingDuplicateChapterTitle enabled: Bool,
        remover: ReaderDuplicateChapterTitleRemover
    ) -> (document: ReaderTextDocument, removed: Bool) {
        guard enabled else {
            return (document, false)
        }
        let removal = remover.removeDuplicateTitle(
            from: document.content.text,
            chapterTitle: document.chapterTitle,
            bookTitle: document.bookTitle
        )
        guard removal.removed else {
            return (document, false)
        }
        var content = document.content
        content.text = removal.text
        return (
            ReaderTextDocument(
                bookTitle: document.bookTitle,
                chapterTitle: document.chapterTitle,
                content: content
            ),
            true
        )
    }

    private static func document(
        _ document: ReaderTextDocument,
        reSegmenting enabled: Bool,
        segmenter: ReaderContentResegmenter
    ) -> (document: ReaderTextDocument, changed: Bool) {
        guard enabled else {
            return (document, false)
        }
        let result = segmenter.reSegment(document.content.text, chapterTitle: document.chapterTitle)
        guard result.changed else {
            return (document, false)
        }
        var content = document.content
        content.text = result.text
        return (
            ReaderTextDocument(
                bookTitle: document.bookTitle,
                chapterTitle: document.chapterTitle,
                content: content
            ),
            true
        )
    }

    private static func document(
        _ document: ReaderTextDocument,
        converting mode: ReaderChineseConversionMode,
        converter: ChineseTextConverter
    ) -> ReaderTextDocument {
        let textConversionMode: TextConversionMode
        switch mode {
        case .none:
            textConversionMode = .none
        case .simplified:
            textConversionMode = .simplified
        case .traditional:
            textConversionMode = .traditional
        }
        guard textConversionMode != .none else {
            return document
        }
        var content = document.content
        content.text = converter.convert(content.text, mode: textConversionMode)
        return ReaderTextDocument(
            bookTitle: document.bookTitle,
            chapterTitle: document.chapterTitle.map { converter.convert($0, mode: textConversionMode) },
            content: content
        )
    }

    private func documentApplyingPurify(to document: ReaderTextDocument) -> ReaderTextDocument {
        guard isPurifyEnabled else {
            effectivePurifyRules = []
            return document
        }
        let application = PurifyEngine().applyWithEffectiveRules(
            purifyRules,
            to: document.content.text,
            options: PurifyOptions(scope: "content")
        )
        effectivePurifyRules = application.effectiveRules
        guard application.output != document.content.text else {
            return document
        }
        var content = document.content
        content.text = application.output
        return ReaderTextDocument(
            bookTitle: document.bookTitle,
            chapterTitle: document.chapterTitle,
            content: content
        )
    }

    private func pageIndex(containingCharacterOffset offset: Int, in pages: [ReaderPage]) -> Int {
        guard let firstPage = pages.first else {
            return 0
        }
        if offset <= firstPage.startCharacterOffset {
            return firstPage.index
        }
        guard let page = pages.first(where: { page in
            offset >= page.startCharacterOffset && offset <= page.endCharacterOffset
        }) else {
            return pages.last?.index ?? 0
        }
        return page.index
    }

    private func matches(for query: String) -> [ReaderSearchMatch] {
        var matches: [ReaderSearchMatch] = []
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
        for page in result.pages {
            var lineOffset = 0
            for line in page.lines {
                var searchStart = line.text.startIndex
                while searchStart < line.text.endIndex,
                      let range = line.text.range(of: query, options: options, range: searchStart..<line.text.endIndex) {
                    let localOffset = line.text.distance(from: line.text.startIndex, to: range.lowerBound)
                    let length = line.text.distance(from: range.lowerBound, to: range.upperBound)
                    let characterOffset = page.startCharacterOffset + lineOffset + localOffset
                    matches.append(ReaderSearchMatch(
                        id: "\(page.index):\(line.lineIndex):\(characterOffset)",
                        query: query,
                        pageIndex: page.index,
                        lineIndex: line.lineIndex,
                        characterOffset: characterOffset,
                        length: length,
                        preview: line.text
                    ))
                    searchStart = range.upperBound
                }
                lineOffset += line.text.count + 1
            }
        }
        return matches
    }
}
