import Foundation
import ReadCompatibility
import ReadData
import ReadPurify
import ReadShareImport
import ReadSourceEngine
import ReadSpeech
import ReadUI
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

@MainActor
public final class ReadAppRootViewModel: ObservableObject {
    @Published public var selectedSection: ReadAppSection
    @Published public private(set) var snapshot: ReadAppSnapshot
    @Published public private(set) var errorMessage: String?
    @Published public private(set) var requiresComplianceAcceptance: Bool
    @Published public private(set) var lastExternalImportHandoff: ReadAppExternalImportHandoff?
    @Published public private(set) var lastExternalBookHandoff: ReadAppExternalBookHandoff?

    public let store: ReadAppStore
    public let importCenterViewModel: CompatibilityImportCenterViewModel
    public let sharedImportStore: ShareImportPayloadStore?
    public let adaptiveLayoutPolicy: ReadAdaptiveLayoutPolicy
    public let accessibilityCatalog: ReadAccessibilityCatalog

    public init(
        store: ReadAppStore,
        selectedSection: ReadAppSection = .bookshelf,
        sharedImportStore: ShareImportPayloadStore? = ReadAppRootViewModel.defaultSharedImportStore(),
        adaptiveLayoutPolicy: ReadAdaptiveLayoutPolicy = ReadAdaptiveLayoutPolicy(),
        accessibilityCatalog: ReadAccessibilityCatalog = ReadAccessibilityCatalog()
    ) {
        self.store = store
        self.selectedSection = selectedSection
        self.snapshot = ReadAppSnapshot()
        self.requiresComplianceAcceptance = true
        self.importCenterViewModel = CompatibilityImportCenterViewModel(repository: store.repository)
        self.sharedImportStore = sharedImportStore
        self.adaptiveLayoutPolicy = adaptiveLayoutPolicy
        self.accessibilityCatalog = accessibilityCatalog
    }

    public var launchReport: ReadAppLaunchReport {
        ReadAppLaunchReport(
            selectedSection: selectedSection,
            snapshot: snapshot,
            enabledSections: requiresComplianceAcceptance ? [.compliance] : ReadAppSection.allCases,
            blockedReasons: requiresComplianceAcceptance ? ["compliance notice not accepted"] : [],
            requiresComplianceAcceptance: requiresComplianceAcceptance
        )
    }

    public func load(seedDemoData: Bool = false) {
        do {
            requiresComplianceAcceptance = try !store.repository.hasAcceptedComplianceNotice()
            importCenterViewModel.setImportNoticeAccepted(!requiresComplianceAcceptance)
            if seedDemoData, !requiresComplianceAcceptance {
                try store.seedDemoDataIfNeeded()
            } else if !requiresComplianceAcceptance {
                try store.cleanupLegacyDemoDataIfNeeded()
            }
            snapshot = try store.snapshot()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func acceptComplianceNotice(
        _ notice: ComplianceNotice = ComplianceNotice(),
        seedDemoData: Bool = false
    ) {
        do {
            _ = try store.repository.acceptComplianceNotice(notice)
            requiresComplianceAcceptance = false
            importCenterViewModel.setImportNoticeAccepted(true)
            load(seedDemoData: seedDemoData)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    public func handleOpenURL(
        _ url: URL,
        remoteFetcher: CompatibilityImportRemoteFetcher? = nil
    ) -> ReadAppExternalImportHandoff {
        if BookshelfLinkResolver().isAddBookURL(url) {
            let bookHandoff = handleAddBookURL(url)
            return ReadAppExternalImportHandoff(
                url: url.absoluteString,
                selectedSection: bookHandoff.selectedSection,
                book: bookHandoff.book,
                books: bookHandoff.books,
                trace: bookHandoff.trace,
                errorMessage: bookHandoff.errorMessage
            )
        }

        selectedSection = .backup

        guard !requiresComplianceAcceptance else {
            let message = CompatibilityImportCenterError.complianceConfirmationRequired.localizedDescription
            let handoff = ReadAppExternalImportHandoff(
                url: url.absoluteString,
                selectedSection: selectedSection,
                errorMessage: message
            )
            errorMessage = message
            lastExternalImportHandoff = handoff
            return handoff
        }

        if let bookHandoff = handleSharedBookTextAddURL(url) {
            let handoff = ReadAppExternalImportHandoff(
                url: url.absoluteString,
                selectedSection: bookHandoff.selectedSection,
                book: bookHandoff.book,
                books: bookHandoff.books,
                trace: bookHandoff.trace,
                errorMessage: bookHandoff.errorMessage
            )
            lastExternalImportHandoff = handoff
            return handoff
        }

        do {
            importCenterViewModel.setImportNoticeAccepted(true)
            let preview = try importCenterViewModel.prepareURLSchemeImport(
                url,
                remoteFetcher: remoteFetcher,
                sharedPayloadLoader: sharedImportStore?.load(id:)
            )
            let handoff = ReadAppExternalImportHandoff(
                url: url.absoluteString,
                selectedSection: selectedSection,
                ingress: importCenterViewModel.lastIngress,
                preview: preview
            )
            if let sharedImportID = importCenterViewModel.lastIngress?.sharedImportID {
                try? sharedImportStore?.remove(id: sharedImportID)
            }
            errorMessage = nil
            lastExternalImportHandoff = handoff
            return handoff
        } catch {
            let handoff = ReadAppExternalImportHandoff(
                url: url.absoluteString,
                selectedSection: selectedSection,
                errorMessage: error.localizedDescription
            )
            errorMessage = error.localizedDescription
            lastExternalImportHandoff = handoff
            return handoff
        }
    }

    private func handleSharedBookTextAddURL(_ url: URL) -> ReadAppExternalBookHandoff? {
        guard let sharedImportID = sharedImportID(from: url),
              let payload = try? sharedImportStore?.load(id: sharedImportID),
              payload.metadata.suggestedKind == .unknown,
              let text = String(data: payload.data, encoding: .utf8)
        else {
            return nil
        }

        selectedSection = .bookshelf
        var resolver = BookshelfSourceLinkResolver(
            repository: store.repository,
            transport: URLSessionSourceTransport()
        )

        do {
            let results = try resolver.addBooksResults(fromSharedText: text, requiresMatchingSource: true)
            let books = results.map(\.book)
            guard !books.isEmpty else {
                return nil
            }
            snapshot = try store.snapshot()
            try? sharedImportStore?.remove(id: sharedImportID)
            let handoff = ReadAppExternalBookHandoff(
                url: url.absoluteString,
                selectedSection: selectedSection,
                book: books.first,
                books: books,
                trace: SourceTrace(events: results.flatMap(\.trace.events))
            )
            errorMessage = nil
            lastExternalBookHandoff = handoff
            return handoff
        } catch {
            var trace = resolver.pipeline.trace
            if !trace.events.contains(where: { $0.state == -1 }) {
                trace.recordDebug(
                    sourceID: "shared-text-add-book",
                    message: "└加入书架失败:\(error.localizedDescription)",
                    state: -1
                )
            }
            let handoff = ReadAppExternalBookHandoff(
                url: url.absoluteString,
                selectedSection: selectedSection,
                trace: trace,
                errorMessage: error.localizedDescription
            )
            errorMessage = error.localizedDescription
            lastExternalBookHandoff = handoff
            return handoff
        }
    }

    private func sharedImportID(from url: URL) -> String? {
        guard url.scheme?.lowercased() == ShareImportConfiguration.urlScheme,
              url.host?.lowercased() == ShareImportConfiguration.urlHost else {
            return nil
        }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return items.first { ["sharedimportid", "sharedid"].contains($0.name.lowercased()) }?.value?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nonEmpty
    }

    @discardableResult
    public func handleAddBookURL(_ url: URL) -> ReadAppExternalBookHandoff {
        selectedSection = .bookshelf

        guard !requiresComplianceAcceptance else {
            let message = CompatibilityImportCenterError.complianceConfirmationRequired.localizedDescription
            let handoff = ReadAppExternalBookHandoff(
                url: url.absoluteString,
                selectedSection: selectedSection,
                errorMessage: message
            )
            errorMessage = message
            lastExternalBookHandoff = handoff
            return handoff
        }

        var resolver = BookshelfSourceLinkResolver(
            repository: store.repository,
            transport: URLSessionSourceTransport()
        )

        do {
            let result = try resolver.addBookResult(from: url, requiresMatchingSource: true)
            let book = result.book
            snapshot = try store.snapshot()
            let handoff = ReadAppExternalBookHandoff(
                url: url.absoluteString,
                selectedSection: selectedSection,
                book: book,
                trace: result.trace
            )
            errorMessage = nil
            lastExternalBookHandoff = handoff
            return handoff
        } catch {
            let handoff = ReadAppExternalBookHandoff(
                url: url.absoluteString,
                selectedSection: selectedSection,
                trace: resolver.pipeline.trace,
                errorMessage: error.localizedDescription
            )
            errorMessage = error.localizedDescription
            lastExternalBookHandoff = handoff
            return handoff
        }
    }

    public static func defaultSharedImportStore() -> ShareImportPayloadStore? {
        try? ShareImportPayloadStore.appGroup()
    }
}

public struct ReadAppRootView: View {
    @StateObject private var viewModel: ReadAppRootViewModel
    @StateObject private var traceStore = ReadSourceTraceStore()
    @State private var selectedTab = ReadAppTab.bookshelf
    @State private var mePath = [MeDashboardRoute]()
    @State private var sourceSearchRoute: HomeBookSearchRoute?
    private let seedDemoDataOnLaunch: Bool

    public init(viewModel: ReadAppRootViewModel, seedDemoDataOnLaunch: Bool = false) {
        _viewModel = StateObject(wrappedValue: viewModel)
        self.seedDemoDataOnLaunch = seedDemoDataOnLaunch
    }

    public var body: some View {
        Group {
            if viewModel.requiresComplianceAcceptance {
                ComplianceGateView(errorMessage: viewModel.errorMessage) {
                    viewModel.acceptComplianceNotice(seedDemoData: seedDemoDataOnLaunch)
                }
            } else {
                appTabs
            }
        }
        .onAppear {
            syncTab(with: viewModel.selectedSection)
        }
        .onReceive(viewModel.$selectedSection) { section in
            syncTab(with: section)
        }
        .task {
            viewModel.load(seedDemoData: seedDemoDataOnLaunch)
            syncTraceLoggingPreference()
        }
        .onOpenURL { url in
            _ = viewModel.handleOpenURL(url)
            appendExternalBookTrace(for: url)
        }
    }

    private var appTabs: some View {
        TabView(selection: selectedTabBinding) {
            NavigationStack {
                BookshelfHomeView(
                    repository: viewModel.store.repository,
                    snapshot: viewModel.snapshot,
                    traceStore: traceStore
                )
            }
            .tabItem {
                Label(ReadAppTab.bookshelf.title, systemImage: ReadAppTab.bookshelf.systemImage)
            }
            .tag(ReadAppTab.bookshelf)

            NavigationStack(path: $mePath) {
                MeDashboard(snapshot: viewModel.snapshot) { section in
                    openMeRoute(section)
                }
                .navigationDestination(for: MeDashboardRoute.self) { route in
                    destination(for: route)
                }
                .navigationDestination(isPresented: sourceSearchPresented) {
                    if let sourceSearchRoute {
                        HomeBookSearchResultsView(
                            repository: viewModel.store.repository,
                            initialQuery: sourceSearchRoute.query,
                            sourceScope: sourceSearchRoute.sourceScope,
                            traceStore: traceStore
                        )
                    }
                }
            }
            .tabItem {
                Label(ReadAppTab.me.title, systemImage: ReadAppTab.me.systemImage)
            }
            .tag(ReadAppTab.me)
        }
    }

    private var selectedTabBinding: Binding<ReadAppTab> {
        Binding {
            selectedTab
        } set: { tab in
            selectedTab = tab
            if tab == .bookshelf {
                mePath = []
                viewModel.selectedSection = .bookshelf
            }
        }
    }

    private var sourceSearchPresented: Binding<Bool> {
        Binding {
            sourceSearchRoute != nil
        } set: { isPresented in
            if !isPresented {
                sourceSearchRoute = nil
            }
        }
    }

    private func openMeRoute(_ route: MeDashboardRoute) {
        selectedTab = .me
        mePath = [route]
        if case let .section(section) = route {
            viewModel.selectedSection = section
        }
    }

    private func syncTab(with section: ReadAppSection) {
        let tab = ReadAppTab.tab(for: section)
        selectedTab = tab
        if tab == .bookshelf {
            mePath = []
        } else if mePath.last != .section(section) {
            mePath = [.section(section)]
        }
    }

    private func openSourceSearchResults(_ request: BookSourceSearchRequest) {
        sourceSearchRoute = HomeBookSearchRoute(
            query: "",
            sourceScope: HomeBookSearchSourceScope(
                sourceID: request.sourceID,
                sourceName: request.sourceName
            )
        )
    }

    private func appendExternalBookTrace(for url: URL) {
        guard let handoff = viewModel.lastExternalBookHandoff,
              handoff.url == url.absoluteString,
              !handoff.trace.events.isEmpty else {
            return
        }
        let title = handoff.errorMessage == nil
            ? handoff.book?.title ?? handoff.books.first?.title ?? "外部链接"
            : "外部加入书架失败"
        traceStore.append(handoff.trace, title: "≡ 外部加入书架：\(title)")
    }

    @ViewBuilder
    private func destination(for route: MeDashboardRoute) -> some View {
        switch route {
        case .bookshelfManagement:
            BookshelfManagementView(
                viewModel: BookshelfManagementViewModel(repository: viewModel.store.repository),
                onSourceTrace: { trace, title in
                    traceStore.append(trace, title: title)
                }
            )
        case .section(let section):
            destination(for: section)
        }
    }

    @ViewBuilder
    private func destination(for section: ReadAppSection) -> some View {
        switch section {
        case .bookshelf:
            BookshelfManagementView(
                viewModel: BookshelfManagementViewModel(repository: viewModel.store.repository),
                onSourceTrace: { trace, title in
                    traceStore.append(trace, title: title)
                }
            )
        case .reader:
            ReaderDashboard(repository: viewModel.store.repository, traceStore: traceStore)
        case .sources:
            BookSourceManagementView(
                viewModel: BookSourceManagementViewModel(repository: viewModel.store.repository),
                onSearchSource: openSourceSearchResults,
                onSourceTrace: { trace, title in
                    traceStore.append(trace, title: title)
                }
            )
        case .subscriptions:
            SubscriptionManagementView(
                viewModel: SubscriptionManagementViewModel(repository: viewModel.store.repository)
            )
        case .tts:
            TtsEngineManagementView(viewModel: TtsEngineManagementViewModel(repository: viewModel.store.repository))
        case .purify:
            ReplaceRuleManagementView(viewModel: ReplaceRuleManagementViewModel(repository: viewModel.store.repository))
        case .backup:
            BackupDashboard(snapshot: viewModel.snapshot, importViewModel: viewModel.importCenterViewModel)
        case .settings:
            SettingsDashboard(repository: viewModel.store.repository) { enabled in
                traceStore.isEnabled = enabled
            }
        case .diagnostics:
            SourceTraceDashboard(traceStore: traceStore)
        case .compliance:
            ComplianceDashboard()
        }
    }

    private func syncTraceLoggingPreference() {
        traceStore.isEnabled = (try? viewModel.store.repository.traceLoggingEnabled()) ?? true
    }
}

