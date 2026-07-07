import Combine
import Foundation
import ReadData
import ReadSourceEngine
import SwiftUI

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

public struct ComicReaderScrollConfiguration: Codable, Equatable, Sendable {
    public var minimumZoomScale: Double
    public var maximumZoomScale: Double
    public var doubleTapZoomScale: Double

    public init(
        minimumZoomScale: Double = 1,
        maximumZoomScale: Double = 5,
        doubleTapZoomScale: Double = 2
    ) {
        let minimum = max(minimumZoomScale, 1)
        let maximum = min(max(maximumZoomScale, minimum), 5)
        self.minimumZoomScale = minimum
        self.maximumZoomScale = maximum
        self.doubleTapZoomScale = min(max(doubleTapZoomScale, minimum), maximum)
    }

    public func clampedZoomScale(_ value: Double) -> Double {
        min(max(value, minimumZoomScale), maximumZoomScale)
    }

    public func doubleTapTargetZoomScale(currentZoomScale: Double) -> Double {
        clampedZoomScale(currentZoomScale) > minimumZoomScale ? minimumZoomScale : doubleTapZoomScale
    }
}

@MainActor
public final class ComicReaderViewModel: ObservableObject {
    @Published public private(set) var document: ComicReaderDocument
    @Published public private(set) var state: ComicReaderState
    @Published public private(set) var prefetchPlan: ComicImagePrefetchPlan
    @Published public private(set) var cachedURLs: Set<String>
    @Published public private(set) var cachedImagesByURL: [String: CachedImageAsset]
    @Published public private(set) var scrollConfiguration: ComicReaderScrollConfiguration
    @Published public private(set) var areControlsVisible: Bool

    private let reader: ComicReader

    public init(
        document: ComicReaderDocument,
        startIndex: Int = 0,
        cachedURLs: Set<String> = [],
        cachedImages: [CachedImageAsset] = [],
        scrollConfiguration: ComicReaderScrollConfiguration = ComicReaderScrollConfiguration(),
        reader: ComicReader = ComicReader()
    ) {
        self.document = document
        self.reader = reader
        self.scrollConfiguration = scrollConfiguration
        let imageMap = Dictionary(uniqueKeysWithValues: cachedImages.map { ($0.url, $0) })
        let mergedCachedURLs = cachedURLs.union(imageMap.keys)
        self.cachedImagesByURL = imageMap
        self.cachedURLs = mergedCachedURLs
        let initialState = reader.state(for: document, startIndex: startIndex)
        self.state = initialState
        self.prefetchPlan = reader.prefetchPlan(
            for: document,
            currentIndex: initialState.currentIndex,
            cachedURLs: mergedCachedURLs
        )
        self.areControlsVisible = false
    }

    public var currentPage: ComicReaderPage? {
        guard document.pages.indices.contains(state.currentIndex) else {
            return nil
        }
        return document.pages[state.currentIndex]
    }

    public var pageIndicator: String {
        "\(state.currentIndex + 1)/\(state.pageCount)"
    }

    public var currentCacheStatus: ComicPageCacheStatus? {
        guard let currentPage else {
            return nil
        }
        return prefetchPlan.cacheStates.first { $0.url == currentPage.url }?.status
    }

    public var currentImageAsset: CachedImageAsset? {
        guard let currentPage else {
            return nil
        }
        return cachedImagesByURL[currentPage.url]
    }

    public func updateCachedURLs(_ urls: Set<String>) {
        cachedURLs = urls.union(cachedImagesByURL.keys)
        refreshPrefetchPlan()
    }

    public func updateCachedImages(_ images: [CachedImageAsset]) {
        cachedImagesByURL = Dictionary(uniqueKeysWithValues: images.map { ($0.url, $0) })
        cachedURLs.formUnion(cachedImagesByURL.keys)
        refreshPrefetchPlan()
    }

    public func moveNext() {
        state.moveNext()
        refreshPrefetchPlan()
    }

    public func movePrevious() {
        state.movePrevious()
        refreshPrefetchPlan()
    }

    public func setZoomScale(_ value: Double) {
        state.setZoomScale(scrollConfiguration.clampedZoomScale(value))
    }

    public func handleDoubleTapZoom() {
        setZoomScale(scrollConfiguration.doubleTapTargetZoomScale(currentZoomScale: state.zoomScale))
    }

    public func toggleControls() {
        areControlsVisible.toggle()
    }

    public func handleTap(x: Double, width: Double) {
        guard width > 0 else {
            return
        }
        let third = width / 3
        if x < third {
            document.direction == .rightToLeft ? moveNext() : movePrevious()
        } else if x > third * 2 {
            document.direction == .rightToLeft ? movePrevious() : moveNext()
        } else {
            toggleControls()
        }
    }

    public func handleSwipe(deltaX: Double, deltaY: Double) {
        if document.direction == .vertical {
            guard abs(deltaY) > abs(deltaX), abs(deltaY) >= 30 else {
                return
            }
            deltaY < 0 ? moveNext() : movePrevious()
            return
        }

        guard abs(deltaX) >= 30 else {
            return
        }
        if document.direction == .rightToLeft {
            deltaX > 0 ? moveNext() : movePrevious()
        } else {
            deltaX < 0 ? moveNext() : movePrevious()
        }
    }

    private func refreshPrefetchPlan() {
        prefetchPlan = reader.prefetchPlan(
            for: document,
            currentIndex: state.currentIndex,
            cachedURLs: cachedURLs
        )
    }
}

public struct ComicReaderView: View {
    @ObservedObject private var viewModel: ComicReaderViewModel

    public init(viewModel: ComicReaderViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                pageSurface
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onEnded { value in
                        if abs(value.translation.width) > 12 || abs(value.translation.height) > 12 {
                            viewModel.handleSwipe(
                                deltaX: value.translation.width,
                                deltaY: value.translation.height
                            )
                        } else {
                            viewModel.handleTap(x: value.location.x, width: proxy.size.width)
                        }
                    })

                if viewModel.areControlsVisible {
                    toolbar
                }
            }
        }
        .navigationTitle(viewModel.document.chapterTitle ?? "")
    }

    private var pageSurface: some View {
        VStack(spacing: 12) {
            zoomablePageContent
        }
        .padding(16)
    }

    @ViewBuilder
    private var zoomablePageContent: some View {
        let content = ComicCachedImageView(
            asset: viewModel.currentImageAsset,
            isCached: viewModel.currentCacheStatus == .cached,
            fallbackText: viewModel.currentPage?.url ?? ""
        )

        #if canImport(UIKit)
        ComicZoomScrollView(
            zoomScale: Binding(
                get: { viewModel.state.zoomScale },
                set: { viewModel.setZoomScale($0) }
            ),
            configuration: viewModel.scrollConfiguration
        ) {
            content
        }
        .onTapGesture(count: 2) {
            viewModel.handleDoubleTapZoom()
        }
        #else
        content
            .scaleEffect(viewModel.state.zoomScale)
            .animation(.easeInOut(duration: 0.12), value: viewModel.state.zoomScale)
            .onTapGesture(count: 2) {
                viewModel.handleDoubleTapZoom()
            }
        #endif
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Button {
                viewModel.movePrevious()
            } label: {
                Label("上一页", systemImage: "chevron.left")
                    .labelStyle(.iconOnly)
            }
            .disabled(viewModel.state.currentIndex == 0)

            Text(viewModel.pageIndicator)
                .font(.caption)
                .monospacedDigit()
                .frame(minWidth: 54)

            Button {
                viewModel.setZoomScale(viewModel.state.zoomScale - 0.25)
            } label: {
                Label("缩小", systemImage: "minus.magnifyingglass")
                    .labelStyle(.iconOnly)
            }
            .disabled(viewModel.state.zoomScale <= 1)

            Button {
                viewModel.setZoomScale(viewModel.state.zoomScale + 0.25)
            } label: {
                Label("放大", systemImage: "plus.magnifyingglass")
                    .labelStyle(.iconOnly)
            }
            .disabled(viewModel.state.zoomScale >= 5)

            Button {
                viewModel.moveNext()
            } label: {
                Label("下一页", systemImage: "chevron.right")
                    .labelStyle(.iconOnly)
            }
            .disabled(viewModel.state.currentIndex >= viewModel.state.pageCount - 1)
        }
        .padding(8)
        .background(.thinMaterial)
    }
}

#if canImport(UIKit)
public struct ComicZoomScrollView<Content: View>: UIViewRepresentable {
    @Binding private var zoomScale: Double
    private var configuration: ComicReaderScrollConfiguration
    private var content: Content

    public init(
        zoomScale: Binding<Double>,
        configuration: ComicReaderScrollConfiguration = ComicReaderScrollConfiguration(),
        @ViewBuilder content: () -> Content
    ) {
        self._zoomScale = zoomScale
        self.configuration = configuration
        self.content = content()
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    public func makeUIView(context: Context) -> UIScrollView {
        let scrollView = UIScrollView()
        scrollView.delegate = context.coordinator
        scrollView.minimumZoomScale = CGFloat(configuration.minimumZoomScale)
        scrollView.maximumZoomScale = CGFloat(configuration.maximumZoomScale)
        scrollView.bouncesZoom = true
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.backgroundColor = .clear

        let hostedView = context.coordinator.hostingController.view!
        hostedView.translatesAutoresizingMaskIntoConstraints = false
        hostedView.backgroundColor = .clear
        scrollView.addSubview(hostedView)

        NSLayoutConstraint.activate([
            hostedView.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            hostedView.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            hostedView.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            hostedView.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            hostedView.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            hostedView.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor)
        ])

        let doubleTap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleDoubleTap(_:))
        )
        doubleTap.numberOfTapsRequired = 2
        scrollView.addGestureRecognizer(doubleTap)
        return scrollView
    }

    public func updateUIView(_ scrollView: UIScrollView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.hostingController.rootView = content
        scrollView.minimumZoomScale = CGFloat(configuration.minimumZoomScale)
        scrollView.maximumZoomScale = CGFloat(configuration.maximumZoomScale)
        let target = CGFloat(configuration.clampedZoomScale(zoomScale))
        if abs(scrollView.zoomScale - target) > 0.001 {
            scrollView.setZoomScale(target, animated: false)
        }
    }

    public final class Coordinator: NSObject, UIScrollViewDelegate {
        fileprivate var parent: ComicZoomScrollView
        fileprivate let hostingController: UIHostingController<Content>

        fileprivate init(parent: ComicZoomScrollView) {
            self.parent = parent
            self.hostingController = UIHostingController(rootView: parent.content)
            self.hostingController.view.backgroundColor = .clear
        }

        public func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            hostingController.view
        }

        public func scrollViewDidZoom(_ scrollView: UIScrollView) {
            parent.zoomScale = Double(scrollView.zoomScale)
        }

        @objc fileprivate func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
            guard let scrollView = recognizer.view as? UIScrollView else {
                return
            }
            let target = parent.configuration.doubleTapTargetZoomScale(
                currentZoomScale: Double(scrollView.zoomScale)
            )
            scrollView.setZoomScale(CGFloat(target), animated: true)
            parent.zoomScale = target
        }
    }
}
#endif

public struct ComicCachedImageView: View {
    private let asset: CachedImageAsset?
    private let isCached: Bool
    private let fallbackText: String

    public init(asset: CachedImageAsset?, isCached: Bool, fallbackText: String) {
        self.asset = asset
        self.isCached = isCached
        self.fallbackText = fallbackText
    }

    public var body: some View {
        Group {
            if let image = renderedImage {
                image
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                placeholder
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .accessibilityLabel(accessibilityLabel)
    }

    private var placeholder: some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(Color.secondary.opacity(0.16))
            .overlay {
                VStack(spacing: 8) {
                    Image(systemName: isCached ? "photo.fill" : "photo")
                        .font(.largeTitle)
                    Text(fallbackText)
                        .font(.caption2)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                }
                .foregroundStyle(.secondary)
            }
    }

    private var renderedImage: Image? {
        guard let asset else {
            return nil
        }

        #if canImport(UIKit)
        guard let image = UIImage(data: asset.data) else {
            return nil
        }
        return Image(uiImage: image)
        #elseif canImport(AppKit)
        guard let image = NSImage(data: asset.data) else {
            return nil
        }
        return Image(nsImage: image)
        #else
        return nil
        #endif
    }

    private var accessibilityLabel: Text {
        if renderedImage != nil {
            return Text("漫画页面图片")
        }
        if isCached {
            return Text("已缓存漫画页面占位")
        }
        return Text("待加载漫画页面占位")
    }
}
