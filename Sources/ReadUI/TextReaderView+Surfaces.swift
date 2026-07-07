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

extension TextReaderView {
    @ViewBuilder
    var readerKeyboardShortcutLayer: some View {
        Group {
            hardwareKeyboardButton(key: "ArrowLeft", shortcut: KeyboardShortcut(.leftArrow, modifiers: []))
            hardwareKeyboardButton(key: "ArrowRight", shortcut: KeyboardShortcut(.rightArrow, modifiers: []))
            hardwareKeyboardButton(key: "Space", shortcut: KeyboardShortcut(.space, modifiers: []))
            hardwareKeyboardButton(key: "PageUp", shortcut: KeyboardShortcut(.pageUp, modifiers: []))
            hardwareKeyboardButton(key: "PageDown", shortcut: KeyboardShortcut(.pageDown, modifiers: []))
            hardwareKeyboardButton(key: "Escape", shortcut: KeyboardShortcut(.escape, modifiers: []))
            hardwareKeyboardButton(key: "Return", shortcut: KeyboardShortcut(.return, modifiers: []))
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
    }

    func hardwareKeyboardButton(key: String, shortcut: KeyboardShortcut) -> some View {
        Button {
            handleHardwareKeyboard(key: key)
        } label: {
            EmptyView()
        }
        .keyboardShortcut(shortcut)
    }

    var readerMouseWheelLayer: some View {
        ReaderMouseWheelCaptureLayer { deltaY in
            handleMouseWheel(deltaY: deltaY)
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    func content(size: CGSize, safeAreaInsets: EdgeInsets) -> some View {
        let background = readerBackgroundColor
        let pageBackgroundCacheKey = readerPageBackgroundCacheKey
        if viewModel.mode == .verticalScroll {
            ZStack(alignment: .top) {
                verticalScrollSurface(
                    background: background,
                    size: size,
                    availableContentHeight: availableReaderContentHeight(for: size, safeAreaInsets: safeAreaInsets),
                    safeAreaInsets: safeAreaInsets
                )
                .opacity(isVerticalAutoPagingActive ? 0 : 1)
                .allowsHitTesting(!isVerticalAutoPagingActive)

                if isVerticalAutoPagingActive {
                    verticalAutoPageSurface(
                        currentPage: viewModel.currentPage,
                        nextPage: adjacentPage(for: .nextPage),
                        background: background,
                        size: size,
                        availableContentHeight: availableReaderContentHeight(for: size, safeAreaInsets: safeAreaInsets),
                        safeAreaInsets: safeAreaInsets
                    )
                }
            }
            .background {
                readerResolvedPageBackgroundLayer
            }
        } else {
            let isDoublePage = isDoublePageEnabled(for: size)
            ZStack {
                readerResolvedPageBackgroundLayer

                if let preview = activeDragPreview,
                   let adjacentPage = adjacentPage(for: preview.action) {
                    simulationDragPages(
                        currentPage: viewModel.currentPage,
                        adjacentPage: adjacentPage,
                        preview: preview,
                        background: background,
                        availableContentHeight: availableReaderContentHeight(for: size, safeAreaInsets: safeAreaInsets),
                        safeAreaInsets: safeAreaInsets
                    )
                    .id("simulation-drag:\(viewModel.documentRevision):\(viewModel.currentPage.id):\(adjacentPage.id):\(preview.action.rawValue):\(pageBackgroundCacheKey)")
                } else {
                    Group {
                        if isDoublePage {
                            pagedDoublePageSurface(
                                currentPage: viewModel.currentPage,
                                nextPage: nextPageForDoublePage,
                                background: background,
                                availableContentHeight: availableReaderContentHeight(for: size, safeAreaInsets: safeAreaInsets),
                                safeAreaInsets: safeAreaInsets
                            )
                        } else {
                            pagedPageSurface(
                                viewModel.currentPage,
                                background: background,
                                availableContentHeight: availableReaderContentHeight(for: size, safeAreaInsets: safeAreaInsets),
                                safeAreaInsets: safeAreaInsets
                            )
                        }
                    }
                        .id("\(viewModel.documentRevision):\(viewModel.currentPage.id):\(nextPageForDoublePage.map { String($0.id) } ?? "single"):\(pageBackgroundCacheKey)")
                        .modifier(ReaderPageDragPreviewModifier(
                            preview: activeDragPreview,
                            pageBackBackground: readerPageCurlBackground
                        ))
                        .transition(transition(for: viewModel.lastNavigationAction))
                        .animation(animation(for: viewModel.turnStyle), value: "\(viewModel.documentRevision):\(viewModel.currentPage.id)")
                }

                if activeDragPreview == nil,
                   autoPageVisualStyle(isDoublePage: isDoublePage) == .nextPageReveal,
                   let previewPage = adjacentPage(for: .nextPage) {
                    autoPageRevealSurface(
                        page: previewPage,
                        background: background,
                        availableContentHeight: availableReaderContentHeight(for: size, safeAreaInsets: safeAreaInsets),
                        safeAreaInsets: safeAreaInsets
                    )
                }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
        }
    }

    func isDoublePageEnabled(for size: CGSize) -> Bool {
        doublePageLayoutPolicy.isDoublePage(
            settings: currentInteractionSettings(),
            viewportWidth: Double(size.width),
            viewportHeight: Double(size.height),
            isTablet: isReaderTabletViewport(size)
        )
    }

    var isCurrentViewportDoublePage: Bool {
        isDoublePageEnabled(for: readerViewportSize)
    }

    func isReaderTabletViewport(_ size: CGSize) -> Bool {
        #if canImport(UIKit)
        if UIDevice.current.userInterfaceIdiom == .pad {
            return true
        }
        #endif
        return min(size.width, size.height) >= 768
    }

    func pagedPageSurface(
        _ page: ReaderPage,
        background: Color,
        availableContentHeight: Double? = nil,
        safeAreaInsets: EdgeInsets = EdgeInsets()
    ) -> some View {
        pagedPageForegroundSurface(
            page,
            availableContentHeight: availableContentHeight,
            safeAreaInsets: safeAreaInsets
        )
        .background {
            readerResolvedPageBackgroundLayer
        }
    }

    func pagedPageForegroundSurface(
        _ page: ReaderPage,
        availableContentHeight: Double? = nil,
        safeAreaInsets: EdgeInsets = EdgeInsets()
    ) -> some View {
        pageText(page, availableContentHeight: availableContentHeight)
            .padding(readerContentInsets(safeAreaInsets: safeAreaInsets))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    func verticalScrollSurface(
        background: Color,
        size: CGSize,
        availableContentHeight: Double,
        safeAreaInsets: EdgeInsets
    ) -> some View {
        ScrollViewReader { scrollProxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(viewModel.result.pages) { page in
                        verticalScrollPageSurface(
                            page,
                            background: background,
                            viewportHeight: size.height,
                            availableContentHeight: availableContentHeight,
                            safeAreaInsets: safeAreaInsets
                        )
                        .id(verticalScrollPageID(page.index))
                        .background {
                            GeometryReader { geometryProxy in
                                Color.clear.preference(
                                    key: ReaderVerticalScrollPageOffsetPreferenceKey.self,
                                    value: [
                                        ReaderVerticalScrollPageOffset(
                                            pageIndex: page.index,
                                            minY: Double(
                                                geometryProxy.frame(
                                                    in: .named(ReaderVerticalScrollPageOffsetPreferenceKey.coordinateSpaceName)
                                                ).minY
                                            )
                                        )
                                    ]
                                )
                            }
                        }
                    }
                }
            }
            .coordinateSpace(name: ReaderVerticalScrollPageOffsetPreferenceKey.coordinateSpaceName)
            .onPreferenceChange(ReaderVerticalScrollPageOffsetPreferenceKey.self) { offsets in
                updateVerticalScrollPageIndex(offsets)
            }
            .onAppear {
                scrollToCurrentVerticalPage(scrollProxy, animated: false)
            }
            .onChange(of: viewModel.pagingState.pageIndex) { _ in
                guard !skipsNextVerticalScrollToPage else {
                    skipsNextVerticalScrollToPage = false
                    return
                }
                scrollToCurrentVerticalPage(scrollProxy, animated: true)
            }
            .onChange(of: viewModel.documentRevision) { _ in
                scrollToCurrentVerticalPage(scrollProxy, animated: false)
            }
        }
    }

    func verticalScrollPageSurface(
        _ page: ReaderPage,
        background: Color,
        viewportHeight: CGFloat,
        availableContentHeight: Double,
        safeAreaInsets: EdgeInsets
    ) -> some View {
        pageText(page, availableContentHeight: availableContentHeight)
            .padding(readerContentInsets(safeAreaInsets: safeAreaInsets))
            .frame(maxWidth: .infinity, minHeight: viewportHeight, alignment: .topLeading)
            .background {
                readerResolvedPageBackgroundLayer
            }
    }

    func updateVerticalScrollPageIndex(_ offsets: [ReaderVerticalScrollPageOffset]) {
        guard viewModel.mode == .verticalScroll,
              !isVerticalAutoPagingActive,
              let pageIndex = ReaderVerticalScrollPositionResolver().visiblePageIndex(
                offsets: offsets,
                currentPageIndex: viewModel.pagingState.pageIndex
              ),
              pageIndex != viewModel.pagingState.pageIndex else {
            return
        }
        skipsNextVerticalScrollToPage = true
        viewModel.setPageIndex(pageIndex)
    }

    func scrollToCurrentVerticalPage(_ scrollProxy: ScrollViewProxy, animated: Bool) {
        let id = verticalScrollPageID(viewModel.pagingState.pageIndex)
        if animated, let animation = navigationAnimation(for: viewModel.lastNavigationAction) {
            withAnimation(animation) {
                scrollProxy.scrollTo(id, anchor: .top)
            }
        } else {
            scrollProxy.scrollTo(id, anchor: .top)
        }
    }

    func verticalScrollPageID(_ pageIndex: Int) -> String {
        "reader-vertical-page:\(pageIndex)"
    }

    func pagedDoublePageSurface(
        currentPage: ReaderPage,
        nextPage: ReaderPage?,
        background: Color,
        availableContentHeight: Double,
        safeAreaInsets: EdgeInsets
    ) -> some View {
        HStack(spacing: 0) {
            pagedPageSurface(
                currentPage,
                background: background,
                availableContentHeight: availableContentHeight,
                safeAreaInsets: safeAreaInsets
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Rectangle()
                .fill(ReaderColor.color(viewModel.displaySettings.textColorHex).opacity(0.12))
                .frame(width: 1)

            if let nextPage {
                pagedPageSurface(
                    nextPage,
                    background: background,
                    availableContentHeight: availableContentHeight,
                    safeAreaInsets: safeAreaInsets
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                readerResolvedPageBackgroundLayer
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background {
            readerResolvedPageBackgroundLayer
        }
    }

    func autoPageRevealSurface(
        page: ReaderPage,
        background: Color,
        availableContentHeight: Double,
        safeAreaInsets: EdgeInsets
    ) -> some View {
        pagedPageSurface(
            page,
            background: background,
            availableContentHeight: availableContentHeight,
            safeAreaInsets: safeAreaInsets
        )
        .clipShape(ReaderAutoPageRevealShape(progress: CGFloat(autoPageProgress)))
        .overlay {
            ReaderAutoPageRevealLine(progress: CGFloat(autoPageProgress), color: .accentColor)
        }
        .allowsHitTesting(false)
    }

    var isVerticalAutoPagingActive: Bool {
        autoPageEnabled
            && viewModel.mode == .verticalScroll
            && activePanel == nil
            && !viewModel.pagingState.isControlsVisible
    }

    func verticalAutoPageSurface(
        currentPage: ReaderPage,
        nextPage: ReaderPage?,
        background: Color,
        size: CGSize,
        availableContentHeight: Double,
        safeAreaInsets: EdgeInsets
    ) -> some View {
        let pageHeight = CGFloat(verticalAutoPageDistance(for: size))
        return VStack(spacing: 0) {
            verticalAutoPageFrame(
                page: currentPage,
                background: background,
                width: size.width,
                height: pageHeight,
                availableContentHeight: availableContentHeight,
                safeAreaInsets: safeAreaInsets
            )
            verticalAutoPageFrame(
                page: nextPage,
                background: background,
                width: size.width,
                height: pageHeight,
                availableContentHeight: availableContentHeight,
                safeAreaInsets: safeAreaInsets
            )
        }
        .offset(y: -CGFloat(min(verticalAutoPageOffset, Double(pageHeight))))
        .animation(.linear(duration: 0.45), value: verticalAutoPageOffset)
        .frame(width: size.width, height: size.height, alignment: .top)
        .clipped()
        .background {
            readerResolvedPageBackgroundLayer
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    func verticalAutoPageFrame(
        page: ReaderPage?,
        background: Color,
        width: CGFloat,
        height: CGFloat,
        availableContentHeight: Double,
        safeAreaInsets: EdgeInsets
    ) -> some View {
        if let page {
            pagedPageSurface(
                page,
                background: background,
                availableContentHeight: availableContentHeight,
                safeAreaInsets: safeAreaInsets
            )
            .frame(width: width, height: height, alignment: .topLeading)
        } else {
            readerResolvedPageBackgroundLayer
                .frame(width: width, height: height)
        }
    }

    func verticalAutoPageDistance(for size: CGSize) -> Double {
        max(Double(size.height), 1)
    }

    @ViewBuilder
    func simulationDragPages(
        currentPage: ReaderPage,
        adjacentPage: ReaderPage,
        preview: ReaderPageDragPreview,
        background: Color,
        availableContentHeight: Double,
        safeAreaInsets: EdgeInsets
    ) -> some View {
        let edge = simulationCurlPolicy.curlEdge(for: preview.action).horizontalEdge
        let progress = CGFloat(preview.progress)
        let verticalAnchor = CGFloat(preview.verticalAnchor)
        let touchXRatio = preview.touchXRatio.map { CGFloat($0) }
        let touchYRatio = preview.touchYRatio.map { CGFloat($0) }
        ZStack {
            readerResolvedPageBackgroundLayer

            if preview.action == .nextPage {
                pagedPageSurface(
                    adjacentPage,
                    background: background,
                    availableContentHeight: availableContentHeight,
                    safeAreaInsets: safeAreaInsets
                )
                    .overlay {
                        ReaderPageCurlUnderlayShadow(
                            edge: edge,
                            progress: progress,
                            verticalAnchor: verticalAnchor,
                            touchXRatio: touchXRatio,
                            touchYRatio: touchYRatio
                        )
                    }
                pagedPageSurface(
                    currentPage,
                    background: background,
                    availableContentHeight: availableContentHeight,
                    safeAreaInsets: safeAreaInsets
                )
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
                            pageBackBackground: readerPageCurlBackground,
                            pageBackContent: AnyView(pagedPageForegroundSurface(
                                currentPage,
                                availableContentHeight: availableContentHeight,
                                safeAreaInsets: safeAreaInsets
                            )),
                            touchXRatio: touchXRatio,
                            touchYRatio: touchYRatio
                        )
                    }
            } else {
                pagedPageSurface(
                    currentPage,
                    background: background,
                    availableContentHeight: availableContentHeight,
                    safeAreaInsets: safeAreaInsets
                )
                    .overlay {
                        ReaderPageCurlUnderlayShadow(
                            edge: edge,
                            progress: progress,
                            verticalAnchor: verticalAnchor,
                            touchXRatio: touchXRatio,
                            touchYRatio: touchYRatio
                        )
                    }
                pagedPageSurface(
                    adjacentPage,
                    background: background,
                    availableContentHeight: availableContentHeight,
                    safeAreaInsets: safeAreaInsets
                )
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
                            pageBackBackground: readerPageCurlBackground,
                            pageBackContent: AnyView(pagedPageForegroundSurface(
                                adjacentPage,
                                availableContentHeight: availableContentHeight,
                                safeAreaInsets: safeAreaInsets
                            )),
                            touchXRatio: touchXRatio,
                            touchYRatio: touchYRatio
                        )
                    }
            }
        }
    }

    func adjacentPage(for action: ReaderNavigationAction) -> ReaderPage? {
        switch action {
        case .previousPage:
            return pageAdjacencyResolver.previousPage(
                before: viewModel.pagingState.pageIndex,
                in: viewModel.result.pages,
                boundaryPage: previousBoundaryPreviewPage ?? chapterBoundaryPreviewPage(for: action)
            )
        case .nextPage:
            return pageAdjacencyResolver.nextPage(
                after: viewModel.pagingState.pageIndex,
                in: viewModel.result.pages,
                boundaryPage: nextBoundaryPreviewPage ?? chapterBoundaryPreviewPage(for: action)
            )
        case .toggleControls, .none:
            return nil
        }
    }

    func chapterBoundaryPreviewPage(for action: ReaderNavigationAction) -> ReaderPage? {
        guard let chapter = adjacentBoundaryChapter(for: action) else {
            return nil
        }
        let title: String
        switch action {
        case .previousPage:
            title = "上一章：\(chapter.title)"
        case .nextPage:
            title = "下一章：\(chapter.title)"
        case .toggleControls, .none:
            return nil
        }
        return ReaderPage(
            index: action == .previousPage ? 0 : viewModel.pagingState.pageCount,
            chapterTitle: chapter.title,
            lines: [
                ReaderTextLine(pageIndex: 0, lineIndex: 0, text: title, isParagraphStart: true, isParagraphEnd: true)
            ],
            progress: action == .previousPage ? 0 : 1
        )
    }

    var nextPageInCurrentChapter: ReaderPage? {
        let index = viewModel.pagingState.pageIndex + 1
        return viewModel.result.pages.indices.contains(index) ? viewModel.result.pages[index] : nil
    }

    var nextPageForDoublePage: ReaderPage? {
        adjacentPage(for: .nextPage)
    }

    func readerContentInsets(safeAreaInsets: EdgeInsets = EdgeInsets()) -> EdgeInsets {
        let displaySettings = viewModel.displaySettings
        let cutoutInsets = displayCutoutPaddingPolicy.additionalInsets(
            safeAreaInsets: ReaderSafeAreaInsets(
                top: Double(safeAreaInsets.top),
                leading: Double(safeAreaInsets.leading),
                bottom: Double(safeAreaInsets.bottom),
                trailing: Double(safeAreaInsets.trailing)
            ),
            settings: currentInteractionSettings()
        )
        return EdgeInsets(
            top: displaySettings.pagePaddingTop + cutoutInsets.top + headerTipReservedHeight,
            leading: displaySettings.pagePaddingLeading + cutoutInsets.leading,
            bottom: displaySettings.pagePaddingBottom + cutoutInsets.bottom + footerTipReservedHeight,
            trailing: displaySettings.pagePaddingTrailing + cutoutInsets.trailing
        )
    }

    func availableReaderContentHeight(for size: CGSize, safeAreaInsets: EdgeInsets = EdgeInsets()) -> Double {
        let insets = readerContentInsets(safeAreaInsets: safeAreaInsets)
        return max(0, Double(size.height) - insets.top - insets.bottom)
    }

    var activeDragPreview: ReaderPageDragPreview? {
        viewModel.mode == .paged && viewModel.turnStyle == .simulation && !isCurrentViewportDoublePage ? dragPreview : nil
    }

    func handleReaderDragChanged(_ value: DragGesture.Value, size: CGSize) {
        if !readerDragIsActive {
            readerDragIsActive = true
            readerDragStartedWithTextSelection = viewModel.selectedTextSelection != nil
            if readerDragStartedWithTextSelection {
                clearReaderTextSelectionForPageTouch()
            }
        }
        guard !isReaderTapSuppressedByImage else {
            clearReaderDragState()
            return
        }
        guard viewModel.mode == .paged,
              viewModel.turnStyle == .simulation,
              !isDoublePageEnabled(for: size),
              !isChapterNavigationBusy else {
            clearReaderDragState()
            return
        }
        previousDragTranslationX = lastDragTranslationX
        lastDragTranslationX = value.translation.width
        dragPreview = currentDragTurnResolver.preview(
            deltaX: value.translation.width,
            deltaY: value.translation.height,
            width: size.width,
            canMovePrevious: canNavigate(.previousPage),
            canMoveNext: canNavigate(.nextPage),
            startX: value.startLocation.x,
            startY: value.startLocation.y,
            height: size.height
        )
    }

    func handleReaderDragEnded(_ value: DragGesture.Value, size: CGSize) {
        let startedWithTextSelection = readerDragStartedWithTextSelection
        defer {
            readerDragIsActive = false
            readerDragStartedWithTextSelection = false
        }
        refreshScreenIdleTimer()
        guard !isReaderTapSuppressedByImage else {
            imageTapSuppressionDeadline = nil
            clearReaderDragState()
            return
        }
        let preview = dragPreview
        if preview != nil {
            let action = currentDragTurnResolver.completedAction(
                for: preview,
                previousDeltaX: previousDragTranslationX,
                currentDeltaX: value.translation.width
            )
            withAnimation(navigationAnimation(for: action)) {
                clearReaderDragState()
            }
            if action != .none {
                withAnimation(navigationAnimation(for: action)) {
                    _ = navigate(action)
                }
            }
            return
        }

        clearReaderDragState()
        let swipeSlop = touchThresholdPolicy.swipeSlop(settings: currentInteractionSettings())
        if textSelectionDismissalPolicy.shouldConsumePageTap(
            startedWithSelection: startedWithTextSelection,
            deltaX: Double(value.translation.width),
            deltaY: Double(value.translation.height),
            swipeSlop: swipeSlop
        ) {
            return
        }
        if abs(value.translation.width) >= swipeSlop || abs(value.translation.height) >= swipeSlop {
            let action = ReaderInteractionMapper().actionForSwipe(
                deltaX: value.translation.width,
                deltaY: value.translation.height,
                mode: viewModel.mode,
                minimumDistance: swipeSlop
            )
            withAnimation(navigationAnimation(for: action)) {
                _ = navigate(action)
            }
        } else {
            let action = tapAction(for: value.location, size: size)
            withAnimation(navigationAnimation(for: action.navigationAction)) {
                self.handleTapAction(action)
            }
        }
    }

    func clearReaderDragState() {
        dragPreview = nil
        previousDragTranslationX = nil
        lastDragTranslationX = nil
    }

    func clearReaderTextSelectionForPageTouch() {
        viewModel.clearTextSelection()
        pendingLineSelectionHit = nil
        if activePanel == .textSelection {
            activePanel = nil
        }
    }

    var currentDragTurnResolver: ReaderPageDragTurnResolver {
        ReaderPageDragTurnResolver(
            minimumDistance: touchThresholdPolicy.dragSlop(settings: currentInteractionSettings()),
            completionFraction: dragTurnResolver.completionFraction
        )
    }

    func tapAction(for location: CGPoint, size: CGSize) -> ReaderTapAction {
        ReaderInteractionMapper(
            configuration: ReaderTapZoneConfiguration(
                edgeInset: touchThresholdPolicy.clickEdgeInset(settings: currentInteractionSettings())
            )
        ).tapAction(
            for: ReaderTapPoint(
                x: location.x,
                y: location.y,
                width: size.width,
                height: size.height
            ),
            mode: viewModel.mode,
            tapActions: tapActions
        )
    }

    func handleHardwareKeyboard(key: String, isRepeat: Bool = false) {
        let action = inputNavigationPolicy.keyboardAction(
            forKey: key,
            isRepeat: isRepeat,
            settings: currentInteractionSettings(),
            controlsVisible: viewModel.pagingState.isControlsVisible,
            hasVisibleReaderMenu: viewModel.pagingState.isControlsVisible
                || activePanel != nil
                || viewModel.selectedTextSelection != nil,
            hasPendingReaderCloseAction: searchRestoreCoordinator.canRestore
                || readAloudController.status == .playing
                || autoPageEnabled
        )
        guard action != .none else {
            return
        }
        if hardwareCloseKeyPolicy.shouldUseReaderCloseAction(key: key, action: action) {
            handleHardwareCloseKey()
            return
        }
        handleHardwareNavigationAction(action, kind: .key)
    }

    func handleHardwareCloseKey() {
        if viewModel.selectedTextSelection != nil || activePanel == .textSelection {
            clearReaderTextSelectionForPageTouch()
            return
        }
        if activePanel != nil {
            closeActivePanel()
            return
        }
        handleReaderCloseAction()
    }

    func handleMouseWheel(deltaY: Double) {
        guard mouseWheelPagePolicy.shouldTurnPage(mode: viewModel.mode) else {
            return
        }
        let action = inputNavigationPolicy.mouseWheelAction(
            deltaY: deltaY,
            settings: currentInteractionSettings(),
            controlsVisible: viewModel.pagingState.isControlsVisible
        )
        guard action != .none else {
            return
        }
        handleHardwareNavigationAction(action, kind: .mouseWheel)
    }

    func handleHardwareNavigationAction(_ action: ReaderNavigationAction, kind: ReaderHardwareInputKind) {
        guard hardwareSelectionCancellationPolicy.allowsAction(
            action,
            hasActivePanel: activePanel != nil,
            activePanelIsTextSelection: activePanel == .textSelection
        ) else {
            return
        }
        let now = Date()
        guard acceptsHardwarePageAction(action, kind: kind, at: now) else {
            return
        }
        if hardwareSelectionCancellationPolicy.shouldClearSelectionBeforeAction(action) {
            clearReaderTextSelectionForPageTouch()
        }
        withAnimation(navigationAnimation(for: action)) {
            _ = navigate(action)
        }
    }

    func acceptsHardwarePageAction(
        _ action: ReaderNavigationAction,
        kind: ReaderHardwareInputKind,
        at now: Date
    ) -> Bool {
        let lastAcceptedAt: Date?
        switch action {
        case .previousPage:
            lastAcceptedAt = lastHardwarePreviousPageDate
        case .nextPage:
            lastAcceptedAt = lastHardwareNextPageDate
        default:
            return true
        }
        guard hardwareInputDebouncePolicy.accepts(
            action: action,
            kind: kind,
            settings: currentInteractionSettings(),
            lastAcceptedAt: lastAcceptedAt,
            now: now
        ) else {
            return false
        }
        switch action {
        case .previousPage:
            lastHardwarePreviousPageDate = now
        case .nextPage:
            lastHardwareNextPageDate = now
        default:
            break
        }
        return true
    }

    @discardableResult
    func navigate(_ action: ReaderNavigationAction) -> Bool {
        refreshScreenIdleTimer()
        guard !viewModel.apply(action, step: navigationStep(for: action)) else {
            if action == .previousPage || action == .nextPage {
                scheduleNextAutoPage()
            }
            return true
        }
        guard canNavigateChapterBoundary(action), let onBoundaryNavigation else {
            return false
        }
        onBoundaryNavigation(action)
        scheduleNextAutoPage()
        return true
    }

    func canNavigate(_ action: ReaderNavigationAction) -> Bool {
        if viewModel.canApply(action, step: navigationStep(for: action)) {
            return true
        }
        return canNavigateChapterBoundary(action)
    }

    func navigationStep(for action: ReaderNavigationAction) -> Int {
        guard (action == .previousPage || action == .nextPage), isCurrentViewportDoublePage else {
            return 1
        }
        return 2
    }

    func handleTapAction(_ action: ReaderTapAction) {
        switch action {
        case .none:
            return
        case .menu:
            presentReaderActionMenu()
        case .nextPage:
            _ = navigate(.nextPage)
        case .previousPage:
            _ = navigate(.previousPage)
        case .nextChapter:
            navigateChapterBoundary(.nextPage)
        case .previousChapter:
            navigateChapterBoundary(.previousPage)
        case .readAloudPreviousParagraph:
            navigateReadAloudParagraphIfActive(offset: -1)
        case .readAloudNextParagraph:
            navigateReadAloudParagraphIfActive(offset: 1)
        case .addBookmark:
            openBookmarkEditor(draft: onAddBookmark?())
        case .editContent:
            openContentEditor()
        case .toggleReplace:
            toggleReplaceEnabledFromTap()
        case .chapterList:
            activePanel = .chapters
        case .search:
            activePanel = .search
        case .syncProgress:
            if let onSyncProgress {
                onSyncProgress()
            }
        case .toggleReadAloud:
            toggleReadAloudFromTapAction()
        }
    }

    func presentReaderActionMenu() {
        switch ReaderActionMenuRouter.destination(
            isReadAloudActive: readAloudController.status == .playing || readAloudController.status == .paused,
            isAutoPageEnabled: autoPageEnabled,
            isControlsVisible: viewModel.pagingState.isControlsVisible
        ) {
        case .toggleControls:
            _ = navigate(.toggleControls)
        case .readAloudPanel:
            activePanel = .readAloud
        case .autoPagePanel:
            activePanel = .autoPage
        }
    }

    func navigateChapterBoundary(_ action: ReaderNavigationAction) {
        guard canNavigateChapterBoundary(action), let onBoundaryNavigation else {
            return
        }
        onBoundaryNavigation(action)
        scheduleNextAutoPage()
    }

    func canNavigateChapterBoundary(_ action: ReaderNavigationAction) -> Bool {
        guard (action == .previousPage || action == .nextPage),
              onBoundaryNavigation != nil,
              !isChapterNavigationBusy else {
            return false
        }
        return knownChapterBoundaryAvailability(for: action) ?? true
    }

    func knownChapterBoundaryAvailability(for action: ReaderNavigationAction) -> Bool? {
        if boundaryPreviewPage(for: action) != nil {
            return true
        }
        guard !readerBoundaryChapters.isEmpty else {
            return nil
        }
        let navigator = ReaderChapterBoundaryNavigator()
        guard navigator.currentChapter(
            chapters: readerBoundaryChapters,
            current: currentChapter,
            fallbackTitle: readerBoundaryFallbackTitle,
            fallbackURL: currentChapter?.url,
            fallbackOrder: currentChapter?.order ?? currentReaderChapterIndex
        ) != nil else {
            return nil
        }
        return navigator.adjacentChapter(
            chapters: readerBoundaryChapters,
            current: currentChapter,
            action: action,
            fallbackTitle: readerBoundaryFallbackTitle,
            fallbackURL: currentChapter?.url,
            fallbackOrder: currentChapter?.order ?? currentReaderChapterIndex
        ) != nil
    }

    func boundaryPreviewPage(for action: ReaderNavigationAction) -> ReaderPage? {
        switch action {
        case .previousPage:
            return previousBoundaryPreviewPage
        case .nextPage:
            return nextBoundaryPreviewPage
        case .toggleControls, .none:
            return nil
        }
    }

    func adjacentBoundaryChapter(for action: ReaderNavigationAction) -> SourceChapter? {
        ReaderChapterBoundaryNavigator().adjacentChapter(
            chapters: readerBoundaryChapters,
            current: currentChapter,
            action: action,
            fallbackTitle: readerBoundaryFallbackTitle,
            fallbackURL: currentChapter?.url,
            fallbackOrder: currentChapter?.order ?? currentReaderChapterIndex
        )
    }

    var readerBoundaryFallbackTitle: String? {
        currentChapter?.title ?? viewModel.result.chapterTitle ?? viewModel.currentPage.chapterTitle
    }

    var readerBoundaryChapters: [ShelfBookChapter] {
        chapters.map { chapter in
            ShelfBookChapter(
                id: "reader-boundary:\(chapter.order):\(chapter.url ?? chapter.title)",
                bookID: "reader-boundary",
                sourceID: nil,
                chapterURL: chapter.url,
                chapterTitle: chapter.title,
                order: chapter.order,
                isVolume: chapter.isVolume,
                isVIP: chapter.isVIP,
                isPay: chapter.isPay,
                tag: chapter.tag,
                wordCount: chapter.wordCount,
                variable: chapter.variable,
                imageURL: chapter.imageURL,
                cachedAt: ""
            )
        }
    }

    func pageText(_ page: ReaderPage, availableContentHeight: Double? = nil) -> some View {
        VStack(alignment: .leading, spacing: readerLineStackSpacing(for: page, availableContentHeight: availableContentHeight)) {
            if viewModel.displaySettings.showsTitle, let chapterTitle = page.chapterTitle, page.index == 0 {
                Text(chapterTitle)
                    .font(readerFont(size: readerTitleFontSize, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: readerTitleLineHeight, alignment: titleFrameAlignment)
                    .padding(.top, viewModel.displaySettings.titleTopSpacing)
                    .padding(.bottom, viewModel.displaySettings.titleBottomSpacing)
            }
            ForEach(page.lines) { line in
                readerLineText(line)
                    .frame(minHeight: estimatedReaderLineHeight, alignment: .topLeading)
                    .padding(.top, paragraphTopPadding(for: line))
                    .padding(.leading, paragraphLeadingPadding(for: line))
                    .background(searchHighlightBackground(for: line))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .simultaneousGesture(lineSelectionLocationGesture(for: line))
                    .onLongPressGesture {
                        selectTextFromLongPress(on: line)
                    }
                    .overlay(alignment: .topLeading) {
                        selectionHandleOverlay(for: line)
                    }
                    .modifier(ReaderLineLinkTapModifier(isEnabled: !line.links.isEmpty) {
                        openFirstReaderLineLink(line)
                    })
                    .zIndex(viewModel.isSelectedTextLine(line) ? 1 : 0)
            }

            let images = readerDisplayedImages(for: page)
            if !images.isEmpty {
                readerImages(images)
            }
        }
        .modifier(ReaderRenderOptimizationModifier(isEnabled: currentInteractionSettings().optimizeRender))
    }

    func lineSelectionLocationGesture(for line: ReaderTextLine) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                guard isTextSelectionAvailable else {
                    return
                }
                pendingLineSelectionHit = ReaderLineSelectionHit(
                    lineID: line.id,
                    x: Double(value.location.x)
                )
            }
    }

    func selectTextFromLongPress(on line: ReaderTextLine) {
        guard isTextSelectionAvailable else {
            return
        }
        if let hit = pendingLineSelectionHit,
           hit.lineID == line.id,
           let range = ReaderLineSelectionHitResolver().selectionRange(
            in: line.text,
            x: hit.x - paragraphLeadingPadding(for: line),
            width: estimatedSelectionWidth(for: line),
            granularity: .word
           ),
           viewModel.selectText(in: line, localOffset: range.localOffset, length: range.length) != nil {
            activePanel = .textSelection
            return
        }
        if viewModel.selectLine(line) != nil {
            activePanel = .textSelection
        }
    }

    @ViewBuilder
    func selectionHandleOverlay(for line: ReaderTextLine) -> some View {
        let startOffset = viewModel.selectionHandleLocalOffset(for: line, handle: .start)
        let endOffset = viewModel.selectionHandleLocalOffset(for: line, handle: .end)
        if startOffset != nil || endOffset != nil {
            ZStack(alignment: .topLeading) {
                if let startOffset {
                    selectionHandleView(for: line, handle: .start, localOffset: startOffset)
                }
                if let endOffset {
                    selectionHandleView(for: line, handle: .end, localOffset: endOffset)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .allowsHitTesting(isTextSelectionAvailable)
        }
    }

    func selectionHandleView(
        for line: ReaderTextLine,
        handle: ReaderTextSelectionHandle,
        localOffset: Int
    ) -> some View {
        let x = selectionHandleX(for: line, localOffset: localOffset)
        let y = selectionHandleY(for: line, handle: handle)
        return Circle()
            .fill(readerAccentColor)
            .frame(width: 12, height: 12)
            .overlay(
                RoundedRectangle(cornerRadius: 1)
                    .fill(readerAccentColor)
                    .frame(width: 2, height: 14)
                    .offset(y: handle == .start ? 10 : -10)
            )
            .contentShape(Rectangle().inset(by: -14))
            .position(x: x, y: y)
            .gesture(selectionHandleDragGesture(for: line, handle: handle, initialLocalOffset: localOffset))
    }

    func selectionHandleDragGesture(
        for line: ReaderTextLine,
        handle: ReaderTextSelectionHandle,
        initialLocalOffset: Int
    ) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                guard isTextSelectionAvailable else {
                    return
                }
                let initialX = selectionHandleX(for: line, localOffset: initialLocalOffset)
                let target = selectionDragTarget(
                    for: line,
                    initialX: initialX,
                    translationX: Double(value.translation.width),
                    translationY: Double(value.translation.height)
                )
                let targetLine = target.flatMap { readerLine(pageIndex: $0.pageIndex, lineIndex: $0.lineIndex) } ?? line
                let newOffset = target?.localOffset
                    ?? selectionLocalOffset(for: line, x: initialX + Double(value.translation.width))
                if viewModel.moveTextSelectionHandle(handle, to: targetLine, localOffset: newOffset) != nil {
                    activePanel = .textSelection
                }
            }
    }

    func selectionDragTarget(
        for line: ReaderTextLine,
        initialX: Double,
        translationX: Double,
        translationY: Double
    ) -> ReaderSelectionDragTarget? {
        guard let page = viewModel.result.pages.first(where: { $0.index == line.pageIndex }) else {
            return nil
        }
        let adjacentPages = selectionAdjacentPages(for: page)
        let layoutPages = [adjacentPages.previous, page, adjacentPages.next].compactMap { $0 }
        return ReaderSelectionDragHitResolver().target(
            in: page,
            currentLine: line,
            initialX: initialX,
            translationX: translationX,
            translationY: translationY,
            lineHeight: estimatedReaderLineHeight,
            lineSpacing: selectionLineSpacing(for: page),
            layouts: layoutPages.flatMap(selectionDragLineLayouts(for:)),
            previousPage: adjacentPages.previous,
            nextPage: adjacentPages.next
        )
    }

    func selectionAdjacentPages(for page: ReaderPage) -> (previous: ReaderPage?, next: ReaderPage?) {
        guard let pageArrayIndex = viewModel.result.pages.firstIndex(where: { $0.index == page.index }) else {
            return (nil, nil)
        }
        let previous = pageArrayIndex > 0 ? viewModel.result.pages[pageArrayIndex - 1] : nil
        let nextIndex = pageArrayIndex + 1
        let next = viewModel.result.pages.indices.contains(nextIndex) ? viewModel.result.pages[nextIndex] : nil
        return (previous, next)
    }

    func selectionLineSpacing(for page: ReaderPage) -> Double {
        let availableHeight: Double?
        if readerViewportSize == .zero {
            availableHeight = nil
        } else {
            availableHeight = availableReaderContentHeight(for: readerViewportSize)
        }
        return readerLineStackSpacing(for: page, availableContentHeight: availableHeight)
    }

    func selectionDragLineLayouts(for page: ReaderPage) -> [ReaderSelectionDragLineLayout] {
        page.lines.map { line in
            ReaderSelectionDragLineLayout(
                pageIndex: line.pageIndex,
                lineIndex: line.lineIndex,
                leadingPadding: paragraphLeadingPadding(for: line),
                topPadding: paragraphTopPadding(for: line),
                textWidth: estimatedSelectionWidth(for: line)
            )
        }
    }

    func readerLine(pageIndex: Int, lineIndex: Int) -> ReaderTextLine? {
        viewModel.result.pages
            .first { $0.index == pageIndex }?
            .lines
            .first { $0.lineIndex == lineIndex }
    }

    func selectionHandleX(for line: ReaderTextLine, localOffset: Int) -> Double {
        let textWidth = estimatedSelectionWidth(for: line)
        let characterCount = max(line.text.count, 1)
        let clampedOffset = min(max(localOffset, 0), characterCount)
        return paragraphLeadingPadding(for: line)
            + textWidth * Double(clampedOffset) / Double(characterCount)
    }

    func selectionHandleY(for line: ReaderTextLine, handle: ReaderTextSelectionHandle) -> Double {
        let baseline = paragraphTopPadding(for: line) + estimatedReaderLineHeight
        return handle == .start ? max(baseline - 2, 8) : baseline + 10
    }

    func selectionLocalOffset(for line: ReaderTextLine, x: Double) -> Int {
        let characterCount = line.text.count
        guard characterCount > 0 else {
            return 0
        }
        let textX = x - paragraphLeadingPadding(for: line)
        let ratio = min(max(textX / estimatedSelectionWidth(for: line), 0), 1)
        return min(max(Int((ratio * Double(characterCount)).rounded()), 0), characterCount)
    }

    func estimatedSelectionWidth(for line: ReaderTextLine) -> Double {
        ReaderLineSelectionHitResolver().estimatedTextWidth(
            text: line.text,
            fontSize: viewModel.displaySettings.fontSize,
            letterSpacing: viewModel.displaySettings.letterSpacing
        )
    }

    func readerLineStackSpacing(for page: ReaderPage, availableContentHeight: Double?) -> Double {
        lineLayoutPolicy.lineSpacing(
            baseLineSpacing: viewModel.displaySettings.lineSpacing,
            bottomJustifyExtraSpacing: bottomJustifyExtraSpacing(
                for: page,
                availableContentHeight: availableContentHeight
            )
        )
    }

    func bottomJustifyExtraSpacing(for page: ReaderPage, availableContentHeight: Double?) -> Double {
        guard let availableContentHeight else {
            return 0
        }
        let imageURLs = readerDisplayedImages(for: page).map(\.urlString)
        return bottomJustifyPolicy.extraLineSpacing(
            enabled: viewModel.displaySettings.textBottomJustify,
            lineCount: page.lines.count,
            hasImages: !imageURLs.isEmpty,
            contentHeight: estimatedPageTextHeight(page),
            visibleHeight: availableContentHeight,
            lineHeight: estimatedReaderLineHeight
        )
    }

    func estimatedPageTextHeight(_ page: ReaderPage) -> Double {
        let baseSpacing = lineLayoutPolicy.lineSpacing(baseLineSpacing: viewModel.displaySettings.lineSpacing)
        let lineHeights = lineLayoutPolicy.estimatedTextHeight(
            lineCount: page.lines.count,
            textLineHeight: estimatedReaderLineHeight,
            lineSpacing: baseSpacing,
            paragraphTopSpacings: page.lines.map(paragraphTopPadding(for:))
        )
        let titleHeight: Double
        if viewModel.displaySettings.showsTitle, page.chapterTitle != nil, page.index == 0 {
            titleHeight = readerTitleLineHeight
                + viewModel.displaySettings.titleTopSpacing
                + viewModel.displaySettings.titleBottomSpacing
                + (page.lines.isEmpty ? 0 : baseSpacing)
        } else {
            titleHeight = 0
        }
        return titleHeight + lineHeights
    }

    var estimatedReaderLineHeight: Double {
        lineLayoutPolicy.textLineHeight(fontSize: viewModel.displaySettings.fontSize)
    }

    var readerTitleFontSize: Double {
        viewModel.displaySettings.fontSize + viewModel.displaySettings.titleSize
    }

    var readerTitleLineHeight: Double {
        lineLayoutPolicy.textLineHeight(fontSize: readerTitleFontSize)
    }

    @ViewBuilder
    func readerLineText(_ line: ReaderTextLine) -> some View {
        let baseColor = readerLineForegroundColor(for: line)
        let highlights = viewModel.searchHighlights(for: line)
        let selectionHighlights = viewModel.selectionHighlights(for: line)
        let links = line.links
        if shouldJustifyLine(line) {
            ReaderJustifiedLineView(
                text: line.text,
                font: readerFont(size: viewModel.displaySettings.fontSize, weight: textFontWeight),
                fontSize: viewModel.displaySettings.fontSize,
                letterSpacing: viewModel.displaySettings.letterSpacing,
                lineHeight: estimatedReaderLineHeight,
                baseColor: baseColor,
                accentColor: readerAccentColor,
                underlineColor: ReaderColor.color(viewModel.displaySettings.textColorHex).opacity(0.78),
                underlineMode: viewModel.displaySettings.underlineMode,
                highlights: highlights,
                selectionHighlights: selectionHighlights,
                links: links
            )
        } else {
            highlightedLineText(
                line,
                baseColor: baseColor,
                highlights: highlights,
                selectionHighlights: selectionHighlights,
                links: links
            )
                .font(readerFont(size: viewModel.displaySettings.fontSize, weight: textFontWeight))
                .tracking(viewModel.displaySettings.fontSize * viewModel.displaySettings.letterSpacing)
                .modifier(readerUnderlineModifier())
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    func highlightedLineText(
        _ line: ReaderTextLine,
        baseColor: Color,
        highlights: [ReaderLineSearchHighlight],
        selectionHighlights: [ReaderLineSearchHighlight],
        links: [ReaderLineTextLink]
    ) -> Text {
        let text = line.text.isEmpty ? " " : line.text
        var attributedText = AttributedString(text)
        attributedText.foregroundColor = baseColor

        for highlight in highlights {
            guard let range = attributedRange(
                in: attributedText,
                localOffset: highlight.localOffset,
                length: highlight.length
            ) else {
                continue
            }
            attributedText[range].foregroundColor = readerAccentColor
        }

        for selectionHighlight in selectionHighlights {
            guard let range = attributedRange(
                in: attributedText,
                localOffset: selectionHighlight.localOffset,
                length: selectionHighlight.length
            ) else {
                continue
            }
            attributedText[range].backgroundColor = Color.accentColor.opacity(0.26)
        }

        for link in links {
            guard let range = attributedRange(
                in: attributedText,
                localOffset: link.localOffset,
                length: link.length
            ) else {
                continue
            }
            attributedText[range].foregroundColor = readerAccentColor
            attributedText[range].underlineStyle = .single
        }
        return Text(attributedText)
    }

    func attributedRange(
        in text: AttributedString,
        localOffset: Int,
        length: Int
    ) -> Range<AttributedString.Index>? {
        let characterCount = text.characters.count
        let startOffset = min(max(localOffset, 0), characterCount)
        let endOffset = min(max(startOffset + max(length, 0), startOffset), characterCount)
        guard endOffset > startOffset else {
            return nil
        }
        let start = text.characters.index(text.startIndex, offsetBy: startOffset)
        let end = text.characters.index(text.startIndex, offsetBy: endOffset)
        return start..<end
    }

    func substring(_ text: String, from start: Int, to end: Int) -> String {
        let lowerBound = text.index(text.startIndex, offsetBy: min(max(start, 0), text.count))
        let upperBound = text.index(text.startIndex, offsetBy: min(max(end, start), text.count))
        return String(text[lowerBound..<upperBound])
    }

    func readerLineForegroundColor(for line: ReaderTextLine) -> Color {
        if readAloudController.currentUtteranceID == viewModel.readAloudUtteranceID(for: line) {
            return readerAccentColor
        }
        return ReaderColor.color(viewModel.displaySettings.textColorHex)
    }

    func isSearchHighlightedCharacter(
        _ index: Int,
        highlights: [ReaderLineSearchHighlight]
    ) -> Bool {
        highlights.contains { highlight in
            index >= highlight.localOffset && index < highlight.localOffset + highlight.length
        }
    }

    func isLinkedCharacter(
        _ index: Int,
        links: [ReaderLineTextLink]
    ) -> Bool {
        links.contains { link in
            index >= link.localOffset && index < link.localOffset + link.length
        }
    }

    func readerUnderlineModifier() -> ReaderLineUnderlineModifier {
        ReaderLineUnderlineModifier(
            mode: viewModel.displaySettings.underlineMode,
            color: ReaderColor.color(viewModel.displaySettings.textColorHex).opacity(0.78)
        )
    }

    func shouldJustifyLine(_ line: ReaderTextLine) -> Bool {
        viewModel.displaySettings.textFullJustify
            && !line.isParagraphEnd
            && line.text.trimmingCharacters(in: .whitespacesAndNewlines).count > 1
    }

    func readerDisplayedImages(for page: ReaderPage) -> [ReaderDisplayedImage] {
        let urls = viewModel.result.imageURLs
        guard !urls.isEmpty else {
            return []
        }
        if viewModel.result.contentKind == .image {
            guard urls.indices.contains(page.index) else {
                return []
            }
            return [
                ReaderDisplayedImage(
                    index: page.index,
                    urlString: urls[page.index],
                    clickURLString: readerImageClickURLString(at: page.index)
                )
            ]
        }
        guard page.index == viewModel.result.pages.last?.index else {
            return []
        }
        return urls.enumerated().map { item in
            ReaderDisplayedImage(
                index: item.offset,
                urlString: item.element,
                clickURLString: readerImageClickURLString(at: item.offset)
            )
        }
    }

    func readerImageClickURLString(at index: Int) -> String? {
        guard viewModel.result.imageClickURLs.indices.contains(index) else {
            return nil
        }
        let trimmed = viewModel.result.imageClickURLs[index].trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    func readerImages(_ images: [ReaderDisplayedImage]) -> some View {
        VStack(spacing: imageStyle == .text ? 6 : 12) {
            ForEach(images) { image in
                readerImage(image)
            }
        }
        .padding(.top, 8)
    }

    @ViewBuilder
    func readerImage(_ image: ReaderDisplayedImage) -> some View {
        let clickURL = readerOpenImageClickURL(for: image)
        let legacyImageURL = readerOpenImageURL(from: image.urlString)
        let action = imageClickPolicy.singleTapAction(
            mode: imageClickMode,
            hasClickURL: clickURL != nil,
            canOpenLegacyImageURL: legacyImageURL != nil
        )
        if action == .passThrough {
            readerImageContent(urlString: image.urlString, index: image.index)
        } else {
            readerImageContent(urlString: image.urlString, index: image.index)
                .contentShape(Rectangle())
                .highPriorityGesture(
                    TapGesture().onEnded {
                        suppressReaderTapForImage()
                        handleReaderImageTap(image)
                    }
                )
                .contextMenu {
                    readerImageContextMenu(image)
                }
        }
    }

    @ViewBuilder
    func readerImageContent(urlString: String, index: Int) -> some View {
        if imageStyle == .text {
            HStack(spacing: 8) {
                Image(systemName: "photo")
                Text(urlString)
                    .lineLimit(2)
                    .textSelection(.enabled)
            }
            .font(.caption)
            .foregroundStyle(ReaderColor.color(viewModel.displaySettings.textColorHex).opacity(0.82))
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if let url = readerDisplayImageURL(from: urlString) {
            AsyncImage(url: url) { phase in
                switch phase {
                case .empty:
                    readerImagePlaceholder(urlString: urlString, systemImage: "photo")
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: readerImageMaxWidth, maxHeight: imageStyle == .single ? .infinity : 420)
                        .frame(maxWidth: .infinity, alignment: .center)
                case .failure:
                    readerImagePlaceholder(urlString: urlString, systemImage: "exclamationmark.triangle")
                @unknown default:
                    readerImagePlaceholder(urlString: urlString, systemImage: "photo")
                }
            }
            .frame(maxWidth: .infinity, minHeight: imageStyle == .single ? 260 : 160)
        } else {
            readerImagePlaceholder(urlString: urlString, systemImage: "exclamationmark.triangle")
        }
    }

    func readerDisplayImageURL(from urlString: String) -> URL? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        return ReaderChapterLink.webURL(from: trimmed, bases: [currentBookURL])
            ?? URL(string: ReaderChapterLink.cleanedWebURLString(trimmed))
    }

    func readerOpenImageURL(from urlString: String) -> URL? {
        ReaderChapterLink.webURL(from: urlString, bases: [currentBookURL])
    }

    func readerOpenImageClickURL(for image: ReaderDisplayedImage) -> URL? {
        guard let clickURLString = image.clickURLString else {
            return nil
        }
        return readerOpenImageURL(from: clickURLString)
    }

    func readerOpenImageURL(for image: ReaderDisplayedImage) -> URL? {
        if let url = readerOpenImageClickURL(for: image) {
            return url
        }
        return readerOpenImageURL(from: image.urlString)
    }

    func readerOpenImageActionURL(for image: ReaderDisplayedImage) -> URL? {
        if let clickURL = readerOpenImageClickURL(for: image) {
            return clickURL
        }
        guard imageClickMode == .compatibleLegacy else {
            return nil
        }
        return readerOpenImageURL(from: image.urlString)
    }

    func readerOpenTextLinkURL(from urlString: String) -> URL? {
        ReaderChapterLink.webURL(from: urlString, bases: [currentChapter?.url, currentBookURL])
    }

    func openFirstReaderLineLink(_ line: ReaderTextLine) {
        guard
            let link = line.links.sorted(by: { $0.localOffset < $1.localOffset }).first,
            let url = readerOpenTextLinkURL(from: link.url)
        else {
            return
        }
        refreshScreenIdleTimer()
        openURL(url)
    }

    @ViewBuilder
    func readerImageContextMenu(_ image: ReaderDisplayedImage) -> some View {
        Button {
            imagePreview = ReaderImagePreview(
                urlString: image.urlString,
                url: readerDisplayImageURL(from: image.urlString)
            )
        } label: {
            Label("预览图片", systemImage: "photo")
        }
        if let url = readerOpenImageURL(for: image) {
            Button {
                openURL(url)
            } label: {
                Label(image.clickURLString == nil ? "打开图片链接" : "打开图片目标", systemImage: "safari")
            }
        }
        if let clickURLString = image.clickURLString {
            Button {
                ReaderClipboard.copy(clickURLString)
            } label: {
                Label("复制图片目标", systemImage: "link")
            }
        }
        Button {
            ReaderClipboard.copy(image.urlString)
        } label: {
            Label("复制图片链接", systemImage: "doc.on.doc")
        }
    }

    func handleReaderImageTap(_ image: ReaderDisplayedImage) {
        if viewModel.selectedTextSelection != nil {
            clearReaderTextSelectionForPageTouch()
            lastImageTap = nil
            return
        }
        switch imageClickPolicy.singleTapAction(
            mode: imageClickMode,
            hasClickURL: readerOpenImageClickURL(for: image) != nil,
            canOpenLegacyImageURL: readerOpenImageURL(from: image.urlString) != nil
        ) {
        case .preview:
            imagePreview = ReaderImagePreview(
                urlString: image.urlString,
                url: readerDisplayImageURL(from: image.urlString)
            )
            lastImageTap = nil
        case .openURL:
            if let url = readerOpenImageActionURL(for: image) {
                openURL(url)
            }
            lastImageTap = nil
        case .consumeOnly:
            handleReaderImageDoubleTapCandidate(image)
        case .passThrough:
            break
        }
    }

    func handleReaderImageDoubleTapCandidate(_ image: ReaderDisplayedImage) {
        let now = Date()
        if let lastImageTap,
           lastImageTap.imageID == image.id,
           now.timeIntervalSince(lastImageTap.date) <= 0.35,
           imageClickPolicy.doubleTapAction(
               mode: imageClickMode,
               hasClickURL: readerOpenImageClickURL(for: image) != nil
           ) == .openURL {
            if let url = readerOpenImageClickURL(for: image) {
                openURL(url)
            }
            self.lastImageTap = nil
        } else {
            lastImageTap = ReaderImageTap(imageID: image.id, date: now)
        }
    }

    func suppressReaderTapForImage() {
        imageTapSuppressionDeadline = Date().addingTimeInterval(0.2)
    }

    var isReaderTapSuppressedByImage: Bool {
        guard let deadline = imageTapSuppressionDeadline else {
            return false
        }
        return deadline > Date()
    }

    func imagePreviewPanel(_ preview: ReaderImagePreview) -> some View {
        ScrollView([.vertical, .horizontal]) {
            Group {
                if let url = preview.url {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .empty:
                            readerImagePlaceholder(urlString: preview.urlString, systemImage: "photo")
                                .frame(minWidth: 260, minHeight: 260)
                        case .success(let image):
                            image
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity)
                        case .failure:
                            readerImagePlaceholder(urlString: preview.urlString, systemImage: "exclamationmark.triangle")
                                .frame(minWidth: 260, minHeight: 260)
                        @unknown default:
                            readerImagePlaceholder(urlString: preview.urlString, systemImage: "photo")
                                .frame(minWidth: 260, minHeight: 260)
                        }
                    }
                } else {
                    readerImagePlaceholder(urlString: preview.urlString, systemImage: "exclamationmark.triangle")
                        .frame(minWidth: 260, minHeight: 260)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .background(ReaderColor.color(viewModel.displaySettings.backgroundColorHex))
        .toolbar {
            if let url = readerOpenImageURL(from: preview.urlString) {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        openURL(url)
                    } label: {
                        Label("打开", systemImage: "safari")
                    }
                }
            }
        }
    }

    var readerImageMaxWidth: CGFloat? {
        switch imageStyle {
        case .default:
            return 320
        case .full, .text, .single:
            return .infinity
        }
    }

    func readerImagePlaceholder(urlString: String, systemImage: String) -> some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(ReaderColor.color(viewModel.displaySettings.textColorHex).opacity(0.08))
            .overlay {
                VStack(spacing: 8) {
                    Image(systemName: systemImage)
                        .font(.title2)
                    Text(urlString)
                        .font(.caption2)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)
                }
                .foregroundStyle(ReaderColor.color(viewModel.displaySettings.textColorHex).opacity(0.65))
            }
            .frame(maxWidth: readerImageMaxWidth, minHeight: imageStyle == .single ? 260 : 150)
            .frame(maxWidth: .infinity, alignment: .center)
    }

    var textFontWeight: Font.Weight {
        switch viewModel.displaySettings.textWeight {
        case .normal: return .regular
        case .bold: return .bold
        case .thin: return .light
        }
    }

    func readerFont(size: Double, weight: Font.Weight) -> Font {
        guard let fontName = normalizedReaderFontName(viewModel.displaySettings.fontName) else {
            return .system(size: size, weight: weight, design: .default)
        }
        switch fontName.lowercased() {
        case Self.systemSerifFontName, "serif", "serif font", "系统衬线字体":
            return .system(size: size, weight: weight, design: .serif)
        case Self.systemMonospacedFontName, "monospace", "monospaced", "monospaced font", "系统等宽字体":
            return .system(size: size, weight: weight, design: .monospaced)
        case "default font", "system", "sans", "sans-serif", "系统默认字体":
            return .system(size: size, weight: weight, design: .default)
        default:
            if let registeredName = registeredReaderFontName(for: fontName) {
                return .custom(registeredName, size: size).weight(weight)
            }
            return .custom(fontName, size: size).weight(weight)
        }
    }

    func registeredReaderFontName(for fontName: String) -> String? {
        if let name = registeredReaderFontNames[fontName] {
            return name
        }
        guard let asset = readerFontAssets.first(where: { asset in
            asset.id == fontName || asset.displayName == fontName || asset.fileName == fontName
        }) else {
            return nil
        }
        return registeredReaderFontNames[asset.id]
            ?? registeredReaderFontNames[asset.displayName]
            ?? registeredReaderFontNames[asset.fileName]
    }

    func normalizedReaderFontName(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    func registerReaderFontAssets() {
        var names = registeredReaderFontNames
        for asset in readerFontAssets where names[asset.id] == nil {
            guard let registeredName = ReaderPlatformFontRegistrar.register(asset) else {
                continue
            }
            names[asset.id] = registeredName
            names[asset.displayName] = registeredName
            names[asset.fileName] = registeredName
        }
        registeredReaderFontNames = names
    }

    var titleFrameAlignment: Alignment {
        viewModel.displaySettings.titleAlignment == .center ? .center : .leading
    }

    func paragraphLeadingPadding(for line: ReaderTextLine) -> Double {
        guard line.isParagraphStart else {
            return 0
        }
        return Double(viewModel.displaySettings.paragraphIndent) * viewModel.displaySettings.fontSize
    }

    func paragraphTopPadding(for line: ReaderTextLine) -> Double {
        lineLayoutPolicy.paragraphTopSpacing(
            isParagraphStart: line.isParagraphStart,
            lineIndex: line.lineIndex,
            paragraphSpacing: viewModel.displaySettings.paragraphSpacing
        )
    }

    func searchHighlightBackground(for line: ReaderTextLine) -> some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(lineHighlightColor(for: line))
    }

    func lineHighlightColor(for _: ReaderTextLine) -> Color {
        return Color.clear
    }

    var isTextSelectionAvailable: Bool {
        textSelectionAvailabilityPolicy.isSelectionEnabled(
            userEnabled: textSelectionEnabled,
            isAutoPageEnabled: autoPageEnabled
        )
    }

    func handleAutoPageTick(_ now: Date) {
        let interval = max(autoPageInterval, 1)
        let elapsedSinceSchedule = interval - max(nextAutoPageDate.timeIntervalSince(now), 0)
        let elapsedSinceLastTick = now.timeIntervalSince(lastAutoPageTickDate ?? now)
        let decision = autoPageTickPolicy.decision(
            mode: viewModel.mode,
            isAutoPageEnabled: autoPageEnabled,
            controlsVisible: viewModel.pagingState.isControlsVisible,
            hasActivePanel: activePanel != nil,
            isUserInteracting: readerDragIsActive,
            elapsedSinceSchedule: elapsedSinceSchedule,
            elapsedSinceLastTick: elapsedSinceLastTick,
            interval: interval,
            viewportHeight: verticalAutoPageDistance(for: readerViewportSize),
            currentProgress: autoPageProgress
        )
        autoPageProgress = decision.progress

        guard decision.isActive else {
            verticalAutoPageOffset = 0
            return
        }

        if decision.isPaused {
            pauseAutoPageSchedule(elapsedSinceLastTick: elapsedSinceLastTick, at: now)
            return
        }

        lastAutoPageTickDate = now
        if viewModel.mode == .verticalScroll {
            let pageDistance = verticalAutoPageDistance(for: readerViewportSize)
            verticalAutoPageOffset = min(pageDistance, verticalAutoPageOffset + decision.scrollOffset)
            updateAutoPageProgress(now)
            guard decision.shouldAdvancePage || verticalAutoPageOffset >= pageDistance else {
                return
            }
        } else {
            guard decision.shouldAdvancePage else {
                return
            }
        }

        guard navigate(.nextPage) else {
            autoPageEnabled = false
            verticalAutoPageOffset = 0
            autoPageProgress = 0
            refreshScreenIdleTimer(now: now)
            persistInteractionSettings()
            return
        }
        updateAutoPageProgress(now)
    }

    func scheduleNextAutoPage(from date: Date = Date()) {
        nextAutoPageDate = date.addingTimeInterval(autoPageInterval)
        lastAutoPageTickDate = date
        verticalAutoPageOffset = 0
    }

    func pauseAutoPageSchedule(elapsedSinceLastTick: Double, at date: Date) {
        nextAutoPageDate = autoPagePauseSchedulePolicy.nextDateAfterPauseTick(
            currentNextDate: nextAutoPageDate,
            elapsedSinceLastTick: elapsedSinceLastTick
        )
        lastAutoPageTickDate = date
    }

    func toggleAutoPage() {
        setAutoPageEnabled(!autoPageEnabled)
    }

    func setAutoPageEnabled(_ enabled: Bool) {
        guard autoPageEnabled != enabled else {
            return
        }
        if enabled {
            stopReadAloud()
        }
        autoPageEnabled = enabled
        scheduleNextAutoPage()
        updateAutoPageProgress(Date())
        refreshScreenIdleTimer()
        persistInteractionSettings()
    }

    func stopAutoPage() {
        guard autoPageEnabled else {
            return
        }
        setAutoPageEnabled(false)
    }

    func handleReaderLifecyclePhaseChange(_ phase: ScenePhase) {
        let readerPhase = readerLifecyclePhase(from: phase)
        guard lifecyclePolicy.shouldStopAutoPage(
            phase: readerPhase,
            isAutoPageEnabled: autoPageEnabled
        ) else {
            return
        }
        stopAutoPage()
    }

    func readerLifecyclePhase(from phase: ScenePhase) -> ReaderLifecyclePhase {
        switch phase {
        case .active:
            return .active
        case .inactive:
            return .inactive
        case .background:
            return .background
        @unknown default:
            return .inactive
        }
    }

    func updateAutoPageInterval(_ value: Double) {
        let now = Date()
        let progress = currentAutoPageProgress(at: now)
        autoPageInterval = autoPageIntervalUpdatePolicy.clampedInterval(value)
        if autoPageEnabled {
            nextAutoPageDate = autoPageIntervalUpdatePolicy.nextDateAfterIntervalChange(
                progress: progress,
                newInterval: autoPageInterval,
                now: now
            )
            lastAutoPageTickDate = now
            autoPageProgress = progress
        } else {
            scheduleNextAutoPage(from: now)
            updateAutoPageProgress(now)
        }
        persistInteractionSettings()
    }

    func currentAutoPageProgress(at now: Date) -> Double {
        guard autoPageEnabled else {
            return 0
        }
        if viewModel.mode == .verticalScroll {
            return min(max(verticalAutoPageOffset / verticalAutoPageDistance(for: readerViewportSize), 0), 1)
        }
        guard activePanel == nil, !viewModel.pagingState.isControlsVisible else {
            return min(max(autoPageProgress, 0), 1)
        }
        let interval = max(autoPageInterval, 1)
        let elapsed = interval - max(nextAutoPageDate.timeIntervalSince(now), 0)
        return min(max(elapsed / interval, 0), 1)
    }

    var shouldShowAutoPageProgress: Bool {
        autoPageVisualStyle(isDoublePage: isCurrentViewportDoublePage) == .progressOverlay
    }

    func autoPageVisualStyle(isDoublePage: Bool) -> ReaderAutoPageVisualStyle {
        autoPageVisualPolicy.style(
            mode: viewModel.mode,
            isDoublePage: isDoublePage,
            usesEInkTheme: viewModel.displaySettings.usesEInkTheme,
            isAutoPageEnabled: autoPageEnabled,
            controlsVisible: viewModel.pagingState.isControlsVisible,
            hasActivePanel: activePanel != nil,
            progress: autoPageProgress
        )
    }

    func updateAutoPageProgress(_ now: Date) {
        guard autoPageEnabled,
              activePanel == nil,
              !viewModel.pagingState.isControlsVisible else {
            autoPageProgress = 0
            return
        }
        if viewModel.mode == .verticalScroll {
            autoPageProgress = min(max(verticalAutoPageOffset / verticalAutoPageDistance(for: readerViewportSize), 0), 1)
            return
        }
        let interval = max(autoPageInterval, 1)
        let elapsed = interval - max(nextAutoPageDate.timeIntervalSince(now), 0)
        autoPageProgress = min(max(elapsed / interval, 0), 1)
    }

    func persistInteractionSettings(tipSettings tipSettingsOverride: ReaderTipSettings? = nil) {
        var settings = storedInteractionSettings()
        if let tipSettingsOverride {
            settings.tipSettings = tipSettingsOverride
        }
        onInteractionSettingsChange?(settings)
    }

    func applyScreenBrightnessPreference() {
        if brightnessFollowsSystem || !showBrightnessView {
            ReaderScreenBrightness.followSystem()
        } else {
            ReaderScreenBrightness.set(brightness)
        }
    }

    var shouldHideReaderSystemChrome: Bool {
        activePanel == nil && !viewModel.pagingState.isControlsVisible
    }

    func refreshScreenIdleTimer(now: Date = Date()) {
        let decision = screenIdlePolicy.decision(
            isAutoPageEnabled: autoPageEnabled,
            readAloudWakeLock: readAloudWakeLock,
            isReadAloudPlaying: readAloudController.status == .playing,
            keepLightSeconds: keepLightSeconds,
            now: now
        )
        keepLightDeadline = decision.deadline
        if decision.disablesIdleTimer {
            ReaderScreenIdleTimer.setDisabled(true)
        } else {
            ReaderScreenIdleTimer.restore()
        }
    }

    func updateScreenIdleTimer(_ now: Date) {
        guard !shouldKeepScreenAwakeWithoutDeadline(now: now) else {
            return
        }
        guard let keepLightDeadline, now >= keepLightDeadline else {
            return
        }
        self.keepLightDeadline = nil
        ReaderScreenIdleTimer.restore()
    }

    func shouldKeepScreenAwakeWithoutDeadline(now: Date) -> Bool {
        let decision = screenIdlePolicy.decision(
            isAutoPageEnabled: autoPageEnabled,
            readAloudWakeLock: readAloudWakeLock,
            isReadAloudPlaying: readAloudController.status == .playing,
            keepLightSeconds: keepLightSeconds,
            now: now
        )
        return decision.disablesIdleTimer && decision.deadline == nil
    }

}
