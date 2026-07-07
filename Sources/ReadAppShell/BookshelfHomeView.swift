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

struct BookshelfHomeView: View {
    @StateObject private var viewModel: BookshelfManagementViewModel
    @State private var showsError = false
    @State private var openingBookID: String?
    @State private var readerDestination: HomeBookReaderDestination?
    @State private var openErrorMessage: String?
    @State private var searchQuery = ""
    @State private var selectedSearchSourceGroup: String?
    @State private var searchRoute: HomeBookSearchRoute?
    @State private var switchingBookID: String?
    @State private var updatingBookID: String?
    @State private var batchUpdatingBookIDs = Set<String>()
    @State private var sourceSwitchSheet: HomeBookSourceSwitchSheet?
    @State private var switchErrorMessage: String?
    @State private var updateErrorMessage: String?
    @State private var actionErrorMessage: String?
    @State private var isShowingTrace = false
    @State private var isShowingLinkAddSheet = false
    @State private var linkAddText = ""
    @State private var isAddingLinkBook = false
    @State private var bookshelfLayoutMode = HomeBookshelfLayoutMode.list
    @State private var bookVariableEditor: HomeBookVariableEditor?
    @State private var sourceVariableEditor: HomeSourceVariableEditor?
    @State private var webLoginSheet: HomeWebLoginSheet?
    private let repository: CompatibilityRepository
    private let snapshot: ReadAppSnapshot
    @ObservedObject private var traceStore: ReadSourceTraceStore

    init(repository: CompatibilityRepository, snapshot: ReadAppSnapshot, traceStore: ReadSourceTraceStore) {
        _viewModel = StateObject(wrappedValue: BookshelfManagementViewModel(repository: repository))
        self.repository = repository
        self.snapshot = snapshot
        self.traceStore = traceStore
    }

    var body: some View {
        ReadManagementScaffold {
            sourceSearchHeader
        } content: {
            bookshelfContent
        }
        .navigationTitle("书架")
        .task {
            viewModel.loadReportingErrors()
        }
        .onAppear {
            viewModel.loadReportingErrors()
        }
        .onChange(of: snapshot) { _ in
            viewModel.loadReportingErrors()
        }
        .onChange(of: viewModel.errorMessage) { _ in
            showsError = currentErrorMessage != nil
        }
        .onChange(of: openErrorMessage) { _ in
            showsError = currentErrorMessage != nil
        }
        .onChange(of: switchErrorMessage) { _ in
            showsError = currentErrorMessage != nil
        }
        .onChange(of: updateErrorMessage) { _ in
            showsError = currentErrorMessage != nil
        }
        .onChange(of: actionErrorMessage) { _ in
            showsError = currentErrorMessage != nil
        }
        .navigationDestination(isPresented: searchResultsPresented) {
            if let searchRoute {
                HomeBookSearchResultsView(
                    repository: repository,
                    initialQuery: searchRoute.query,
                    sourceScope: searchRoute.sourceScope,
                    traceStore: traceStore
                )
            }
        }
        .sheet(isPresented: sourceSwitchPresented) {
            if let sourceSwitchSheet {
                NavigationStack {
                    SourceSwitchConfirmationView(
                        viewModel: sourceSwitchSheet.viewModel,
                        onSourceTrace: { trace, title in
                            traceStore.append(trace, title: title)
                        }
                    )
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("关闭") {
                                    self.sourceSwitchSheet = nil
                                    viewModel.loadReportingErrors()
                                }
                            }
                        }
                }
            }
        }
        .homeReaderPresentation(item: $readerDestination) { destination in
            HomeTextReaderContainer(
                destination: destination,
                repository: repository,
                traceStore: traceStore
            )
        }
        .sheet(item: $bookVariableEditor) { editor in
            NavigationStack {
                HomeBookVariableEditorView(
                    title: editor.title,
                    variable: editor.variable,
                    onCancel: {
                        bookVariableEditor = nil
                    },
                    onSave: { variable in
                        saveBookVariable(editor: editor, variable: variable)
                    }
                )
            }
        }
        .sheet(item: $sourceVariableEditor) { editor in
            NavigationStack {
                HomeBookVariableEditorView(
                    title: editor.title,
                    variable: editor.variable,
                    onCancel: {
                        sourceVariableEditor = nil
                    },
                    onSave: { variable in
                        saveSourceVariable(editor: editor, variable: variable)
                    }
                )
            }
        }
        .sheet(item: $webLoginSheet) { sheet in
            NavigationStack {
                #if canImport(WebKit)
                HomeWebLoginContainer(
                    sheet: sheet,
                    repository: repository,
                    traceStore: traceStore,
                    onClose: {
                        webLoginSheet = nil
                    }
                )
                #else
                ReadEmptyState(
                    title: "当前平台不支持网页登录",
                    message: "请在支持 WebKit 的 iOS 或 macOS 环境中使用书源登录。",
                    systemImage: "network.slash"
                )
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("关闭") {
                            webLoginSheet = nil
                        }
                    }
                }
                #endif
            }
        }
        .sheet(isPresented: $isShowingTrace) {
            NavigationStack {
                SourceTraceViewer(rows: traceStore.rows, snapshots: traceStore.snapshots)
                    .toolbar {
                        ToolbarItem(placement: .primaryAction) {
                            Button {
                                traceStore.clear()
                            } label: {
                                Label("清空", systemImage: "trash")
                            }
                            .disabled(traceStore.isEmpty)
                        }
                        ToolbarItem(placement: .cancellationAction) {
                            Button("关闭") {
                                isShowingTrace = false
                            }
                        }
                    }
            }
        }
        .sheet(isPresented: $isShowingLinkAddSheet) {
            NavigationStack {
                Form {
                    Section("链接") {
                        TextEditor(text: $linkAddText)
                            .frame(minHeight: 140)
                            .font(.body.monospaced())
                        Button {
                            pasteLinkAddText()
                        } label: {
                            Label("粘贴", systemImage: "doc.on.clipboard")
                        }
                    }
                }
                .navigationTitle("链接加入书架")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") {
                            isShowingLinkAddSheet = false
                        }
                        .disabled(isAddingLinkBook)
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            addBooksFromLinkText()
                        } label: {
                            if isAddingLinkBook {
                                ProgressView()
                            } else {
                                Label("加入", systemImage: "plus")
                            }
                        }
                        .disabled(
                            isAddingLinkBook
                                || linkAddText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        )
                    }
                }
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    isShowingLinkAddSheet = true
                } label: {
                    Label("链接", systemImage: "link.badge.plus")
                }

                Button {
                    isShowingTrace = true
                } label: {
                    Label("轨迹", systemImage: "waveform.path.ecg")
                }
                .disabled(traceStore.isEmpty)
            }
        }
        .alert("错误", isPresented: $showsError) {
            Button("确定") {
                viewModel.errorMessage = nil
                openErrorMessage = nil
                switchErrorMessage = nil
                updateErrorMessage = nil
                actionErrorMessage = nil
            }
        } message: {
            Text(currentErrorMessage ?? "")
        }
    }

    private var searchResultsPresented: Binding<Bool> {
        Binding {
            searchRoute != nil
        } set: { isPresented in
            if !isPresented {
                searchRoute = nil
            }
        }
    }

    private var sourceSwitchPresented: Binding<Bool> {
        Binding {
            sourceSwitchSheet != nil
        } set: { isPresented in
            if !isPresented {
                sourceSwitchSheet = nil
                viewModel.loadReportingErrors()
            }
        }
    }

    private var sourceSearchHeader: some View {
        VStack(spacing: 0) {
            HomeSearchHeaderChrome {
                HStack(spacing: 8) {
                    HomeSearchField(
                        text: $searchQuery,
                        placeholder: homeSearchPlaceholder,
                        canSubmit: !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                        submitSystemImage: "arrow.up.right",
                        onSubmit: openSearchResults,
                        onClear: { searchQuery = "" }
                    )
                    if !searchSourceGroups.isEmpty {
                        searchScopeMenu
                    }
                }
            }

            if !viewModel.books.isEmpty {
                HomeBookshelfControlBar {
                    bookshelfControls
                }
            }
        }
    }

    private var currentErrorMessage: String? {
        viewModel.errorMessage ?? openErrorMessage ?? switchErrorMessage ?? updateErrorMessage ?? actionErrorMessage
    }

    private var homeSearchPlaceholder: String {
        guard let selectedSearchSourceGroup else {
            return "搜索书名或作者"
        }
        return "在 \(selectedSearchSourceGroup) 中搜索"
    }

    private var searchScopeMenu: some View {
        Menu {
            Button {
                selectedSearchSourceGroup = nil
            } label: {
                Label("全部书源", systemImage: selectedSearchSourceGroup == nil ? "checkmark" : "books.vertical")
            }
            ForEach(searchSourceGroups, id: \.self) { group in
                Button {
                    selectedSearchSourceGroup = group
                } label: {
                    Label(group, systemImage: selectedSearchSourceGroup == group ? "checkmark" : "folder")
                }
            }
        } label: {
            Image(systemName: selectedSearchSourceGroup == nil ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                .font(.system(size: 17, weight: .semibold))
                .frame(width: 40, height: 40)
                .background(
                    Circle()
                        .fill(Color.secondary.opacity(0.08))
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("搜索范围")
        .help("搜索范围")
    }

    private var searchSourceGroups: [String] {
        Array(Set(viewModel.sourceOptions.flatMap { option in
            HomeBookSearchSourceScope.groupNames(in: option.group ?? "")
        })).sorted { left, right in
            left.localizedCaseInsensitiveCompare(right) == .orderedAscending
        }
    }

    private var bookshelfContent: some View {
        Group {
            if viewModel.books.isEmpty {
                ReadEmptyState(
                    title: "书架为空",
                    message: "搜索或导入备份后，书籍会出现在这里。",
                    systemImage: "books.vertical"
                )
            } else if viewModel.filteredBooks.isEmpty {
                ReadEmptyState(
                    title: "当前分组暂无书籍",
                    message: "切换分组或清空筛选后再查看。",
                    systemImage: "tray"
                )
            } else {
                switch bookshelfLayoutMode {
                case .list:
                    bookshelfList
                case .grid:
                    bookshelfGrid
                }
            }
        }
        .animation(.easeInOut(duration: 0.18), value: bookshelfLayoutMode)
        .animation(.easeInOut(duration: 0.18), value: viewModel.filteredBooks)
    }

    private var bookshelfList: some View {
        List {
            ForEach(viewModel.filteredBooks) { book in
                bookRow(book)
                    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 14))
                    .listRowSeparatorTint(Color.secondary.opacity(0.14))
                    .listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private var bookshelfGrid: some View {
        ScrollView {
            LazyVGrid(
                columns: [
                    GridItem(.adaptive(minimum: 112, maximum: 156), spacing: 12, alignment: .top)
                ],
                spacing: 14
            ) {
                ForEach(viewModel.filteredBooks) { book in
                    bookGridItem(book)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
    }

    private var bookshelfControls: some View {
        HStack(spacing: 8) {
            Menu {
                Button {
                    viewModel.selectGroup(nil)
                } label: {
                    Label("全部书籍", systemImage: viewModel.selectedGroupID == nil ? "checkmark" : "books.vertical")
                }
                ForEach(viewModel.groups) { group in
                    Button {
                        viewModel.selectGroup(group.id)
                    } label: {
                        Label(group.name, systemImage: viewModel.selectedGroupID == group.id ? "checkmark" : "folder")
                    }
                }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "folder")
                        .font(.system(size: 13, weight: .semibold))
                    Text(selectedBookshelfGroupTitle)
                        .lineLimit(1)
                    Text("\(viewModel.filteredBooks.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
                .padding(.horizontal, 10)
                .frame(height: 32)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.secondary.opacity(0.08))
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("书架分组")

            Menu {
                sortButton(.custom, title: "自定义", systemImage: "line.3.horizontal")
                sortButton(.title, title: "标题", systemImage: "textformat")
                sortButton(.updatedAt, title: "更新", systemImage: "clock.arrow.circlepath")
                sortButton(.lastReadAt, title: "阅读", systemImage: "book")
            } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.secondary.opacity(0.08))
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("书架排序")

            Button {
                updateVisibleBooks()
            } label: {
                if !batchUpdatingBookIDs.isEmpty {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 32, height: 32)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.secondary.opacity(0.08))
                        )
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 32, height: 32)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.secondary.opacity(0.08))
                        )
                }
            }
            .buttonStyle(.plain)
            .disabled(isAnyBookBusy || visibleUpdatableRows.isEmpty)
            .accessibilityLabel("更新当前列表")

            Picker("布局", selection: $bookshelfLayoutMode) {
                ForEach(HomeBookshelfLayoutMode.allCases) { mode in
                    Image(systemName: mode.systemImage)
                        .tag(mode)
                        .accessibilityLabel(mode.accessibilityLabel)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 92)
        }
    }

    private var selectedBookshelfGroupTitle: String {
        guard let selectedGroupID = viewModel.selectedGroupID else {
            return "全部书籍"
        }
        return viewModel.groups.first { $0.id == selectedGroupID }?.name ?? "当前分组"
    }

    private func bookRow(_ book: ShelfBookRowState) -> some View {
        Button {
            openBook(book)
        } label: {
            HStack(spacing: 12) {
                HomeBookCoverThumbnail(
                    coverURL: book.coverURL,
                    title: book.title,
                    isPinned: book.isPinned
                )
                VStack(alignment: .leading, spacing: 5) {
                    Text(book.title)
                        .font(.body)
                        .lineLimit(1)
                    if let primary = book.homePrimaryMetadata {
                        Text(primary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    if let secondary = book.homeSecondaryMetadata {
                        Text(secondary)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if isBookBusy(book.id) {
                    ProgressView()
                } else {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
        .disabled(isAnyBookBusy)
        .contextMenu {
            bookInfoActionMenu(for: book)
        }
        .swipeActions(edge: .leading) {
            Button {
                updateBook(book)
            } label: {
                Label("更新", systemImage: "arrow.clockwise")
            }
            .disabled(isAnyBookBusy || book.canUpdate == false)
        }
        .padding(.vertical, 7)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button {
                prepareSourceSwitch(for: book)
            } label: {
                Label("换源", systemImage: "arrow.triangle.2.circlepath")
            }
            .disabled(isAnyBookBusy)

            Button {
                rollbackSourceSwitch(for: book)
            } label: {
                Label("还源", systemImage: "arrow.uturn.backward")
            }
            .disabled(isAnyBookBusy)

            Button(role: .destructive) {
                deleteBook(book)
            } label: {
                Label("删除", systemImage: "trash")
            }
            .disabled(isAnyBookBusy)
        }
    }

    @ViewBuilder
    private func sortButton(_ mode: BookshelfSortMode, title: String, systemImage: String) -> some View {
        Button {
            viewModel.changeSortMode(mode)
        } label: {
            Label(title, systemImage: viewModel.sortMode == mode ? "checkmark" : systemImage)
        }
    }

    private func bookGridItem(_ book: ShelfBookRowState) -> some View {
        Button {
            openBook(book)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .topTrailing) {
                    HomeBookCoverThumbnail(
                        coverURL: book.coverURL,
                        title: book.title,
                        isPinned: book.isPinned,
                        width: 76,
                        height: 106
                    )
                    if book.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color.accentColor)
                            .padding(5)
                            .background(.thinMaterial, in: Circle())
                            .padding(4)
                    }
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(book.title)
                        .font(.caption.weight(.semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if let primary = book.homePrimaryMetadata {
                        Text(primary)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    if let secondary = book.homeSecondaryMetadata {
                        Text(secondary)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 190, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.secondary.opacity(0.055))
            )
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color.secondary.opacity(0.10), lineWidth: 1)
            }
            .overlay(alignment: .topTrailing) {
                if isBookBusy(book.id) {
                    ProgressView()
                        .controlSize(.small)
                        .padding(8)
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(isAnyBookBusy)
        .contextMenu {
            bookInfoActionMenu(for: book)

            Divider()

            Button {
                updateBook(book)
            } label: {
                Label("更新", systemImage: "arrow.clockwise")
            }
            .disabled(isAnyBookBusy || book.canUpdate == false)

            Button {
                prepareSourceSwitch(for: book)
            } label: {
                Label("换源", systemImage: "arrow.triangle.2.circlepath")
            }
            .disabled(isAnyBookBusy)

            Button {
                rollbackSourceSwitch(for: book)
            } label: {
                Label("还源", systemImage: "arrow.uturn.backward")
            }
            .disabled(isAnyBookBusy)

            Button(role: .destructive) {
                deleteBook(book)
            } label: {
                Label("删除", systemImage: "trash")
            }
            .disabled(isAnyBookBusy)
        }
    }

    @ViewBuilder
    private func bookInfoActionMenu(for book: ShelfBookRowState) -> some View {
        Button {
            handleBookInfoAction(event: .clickBookName, book: book, result: book.title) {
                openSearchResults(query: book.title)
            }
        } label: {
            Label("搜索书名", systemImage: "text.magnifyingglass")
        }
        .disabled(isAnyBookBusy)

        Button {
            handleBookInfoAction(event: .longClickBookName, book: book, result: book.title) {
                openSearchResults(query: book.title)
            }
        } label: {
            Label("长按书名", systemImage: "text.cursor")
        }
        .disabled(isAnyBookBusy)

        if let author = book.author.homeTrimmedNilIfEmpty {
            Button {
                handleBookInfoAction(event: .clickAuthor, book: book, result: author) {
                    openSearchResults(query: author)
                }
            } label: {
                Label("搜索作者", systemImage: "person.text.rectangle")
            }
            .disabled(isAnyBookBusy)

            Button {
                handleBookInfoAction(event: .longClickAuthor, book: book, result: author) {
                    openSearchResults(query: author)
                }
            } label: {
                Label("长按作者", systemImage: "person.crop.rectangle")
            }
            .disabled(isAnyBookBusy)
        }

        if let bookURL = book.bookURL.homeTrimmedNilIfEmpty {
            Button {
                handleBookInfoAction(event: .clickCopyBookUrl, book: book, result: bookURL) {
                    Self.copyToPasteboard(bookURL)
                }
            } label: {
                Label("复制书籍链接", systemImage: "link")
            }
            .disabled(isAnyBookBusy)
        }

        let shelfBook = Self.shelfBook(from: book)
        let actionDefaults = BookshelfBookInfoActionDefaults()
        let bookLabels = actionDefaults.labels(for: shelfBook)

        if sourceHasCustomButton(for: book) {
            Button {
                handleBookInfoAction(event: .clickCustomButton, book: book) {}
            } label: {
                Label("书源按钮", systemImage: "wand.and.sparkles")
            }
            .disabled(isAnyBookBusy)
        }

        if sourceOption(for: book)?.hasWebLoginURL == true {
            Button {
                startWebLogin(book)
            } label: {
                Label("书源登录", systemImage: "person.crop.circle.badge.key")
            }
            .disabled(isAnyBookBusy)
        }

        if sourceOption(for: book) != nil {
            Button {
                editSourceVariable(book)
            } label: {
                Label("书源变量", systemImage: "slider.horizontal.below.rectangle")
            }
            .disabled(isAnyBookBusy)
        }

        Button {
            toggleBookPinned(book)
        } label: {
            Label(
                book.isPinned ? "取消置顶" : "置顶",
                systemImage: book.isPinned ? "pin.slash" : "pin"
            )
        }
        .disabled(isAnyBookBusy)

        Button {
            moveBookToTop(book)
        } label: {
            Label("移到顶部", systemImage: "arrow.up.to.line")
        }
        .disabled(isAnyBookBusy)

        if book.sourceID.homeTrimmedNilIfEmpty != nil {
            Button {
                editBookVariable(book)
            } label: {
                Label("书籍变量", systemImage: "slider.horizontal.3")
            }
            .disabled(isAnyBookBusy)

            Button {
                toggleBookCanUpdate(book)
            } label: {
                Label(
                    book.canUpdate == false ? "开启书架更新" : "关闭书架更新",
                    systemImage: book.canUpdate == false ? "arrow.clockwise.circle" : "pause.circle"
                )
            }
            .disabled(isAnyBookBusy)
        }

        if book.isLocalBook {
            Button {
                toggleSplitLongChapter(book)
            } label: {
                Label(
                    book.splitLongChapterEnabled ? "不拆分长章节" : "拆分长章节",
                    systemImage: book.splitLongChapterEnabled ? "textformat.size.smaller" : "textformat.size.larger"
                )
            }
            .disabled(isAnyBookBusy)
        }

        if !bookLabels.isEmpty {
            Menu {
                ForEach(bookLabels.indices, id: \.self) { index in
                    let label = bookLabels[index]
                    Button {
                        handleBookInfoAction(event: .clickBookLabel, book: book, result: label) {}
                    } label: {
                        Label(label, systemImage: "tag")
                    }
                    .disabled(isAnyBookBusy)

                    Button {
                        handleBookInfoAction(event: .longClickBookLabel, book: book, result: label) {}
                    } label: {
                        Label("长按：\(label)", systemImage: "tag.circle")
                    }
                    .disabled(isAnyBookBusy)
                }
            } label: {
                Label("标签", systemImage: "tag")
            }
            .disabled(isAnyBookBusy)
        }

        if let tocURL = actionDefaults.tocURL(for: shelfBook) {
            Button {
                handleBookInfoAction(event: .clickCopyTocUrl, book: book, result: tocURL) {
                    Self.copyToPasteboard(tocURL)
                }
            } label: {
                Label("复制目录链接", systemImage: "list.bullet.rectangle")
            }
            .disabled(isAnyBookBusy)
        }

        if let shareText = actionDefaults.shareText(for: shelfBook) {
            Button {
                handleBookInfoAction(event: .clickShareBook, book: book, result: shareText) {
                    Self.copyToPasteboard(shareText)
                }
            } label: {
                Label("分享文本", systemImage: "square.and.arrow.up")
            }
            .disabled(isAnyBookBusy)
        }

        Button {
            handleBookInfoAction(event: .clickClearCache, book: book) {
                clearCachedChapters(for: book)
            }
        } label: {
            Label("清理章节缓存", systemImage: "trash")
        }
        .disabled(isAnyBookBusy)
    }

    private var isAnyBookBusy: Bool {
        openingBookID != nil || switchingBookID != nil || updatingBookID != nil || !batchUpdatingBookIDs.isEmpty
    }

    private func isBookBusy(_ id: String) -> Bool {
        openingBookID == id || switchingBookID == id || updatingBookID == id || batchUpdatingBookIDs.contains(id)
    }

    private func sourceOption(for book: ShelfBookRowState) -> BookshelfSourceRowState? {
        let sourceID = book.sourceID.homeTrimmedNilIfEmpty
        let sourceName = book.sourceName.homeTrimmedNilIfEmpty
        return viewModel.sourceOptions.first { source in
            if let sourceID,
               source.id == sourceID || source.sourceID == sourceID || source.name == sourceID {
                return true
            }
            if let sourceName,
               source.name == sourceName {
                return true
            }
            return false
        }
    }

    private func sourceHasCustomButton(for book: ShelfBookRowState) -> Bool {
        sourceOption(for: book)?.hasCustomButton ?? false
    }

    private func startWebLogin(_ book: ShelfBookRowState) {
        do {
            guard let request = try viewModel.webLoginRequest(bookID: book.id) else {
                actionErrorMessage = "书源未配置可打开的登录地址。"
                return
            }
            webLoginSheet = HomeWebLoginSheet(
                title: book.sourceName.homeTrimmedNilIfEmpty ?? book.title,
                request: request,
                cookieStore: (try? repository.cookieStore()) ?? SourceCookieStore()
            )
        } catch {
            actionErrorMessage = error.localizedDescription
        }
    }

    private func deleteBook(_ book: ShelfBookRowState) {
        do {
            try viewModel.deleteBooks(ids: [book.id])
            if let trace = viewModel.lastActionTrace, !trace.events.isEmpty {
                traceStore.append(trace, title: "≡ 删除书籍：\(book.title)")
            } else if !viewModel.lastSourceCallbackTrace.events.isEmpty {
                traceStore.append(viewModel.lastSourceCallbackTrace, title: "≡ 删除书籍：\(book.title)")
            }
        } catch {
            viewModel.errorMessage = error.localizedDescription
        }
    }

    private func editBookVariable(_ book: ShelfBookRowState) {
        do {
            bookVariableEditor = HomeBookVariableEditor(
                bookID: book.id,
                title: book.title,
                sourceID: book.sourceID.homeTrimmedNilIfEmpty,
                variable: try viewModel.bookCustomVariable(bookID: book.id)
            )
        } catch {
            actionErrorMessage = error.localizedDescription
        }
    }

    private func editSourceVariable(_ book: ShelfBookRowState) {
        guard let source = sourceOption(for: book) else {
            actionErrorMessage = "书源不存在"
            return
        }
        let alternateSourceID = source.sourceID == source.id ? nil : source.sourceID
        do {
            sourceVariableEditor = HomeSourceVariableEditor(
                sourceID: source.id,
                alternateSourceID: alternateSourceID,
                title: source.name,
                variable: try viewModel.sourceVariable(
                    sourceID: source.id,
                    alternateSourceID: alternateSourceID
                )
            )
        } catch {
            actionErrorMessage = error.localizedDescription
        }
    }

    private func saveBookVariable(editor: HomeBookVariableEditor, variable: String) {
        do {
            try viewModel.saveBookCustomVariable(bookID: editor.bookID, variable: variable)
            var trace = SourceTrace()
            let normalized = variable.trimmingCharacters(in: .whitespacesAndNewlines)
            trace.recordDebug(
                sourceID: editor.sourceID ?? editor.bookID,
                message: normalized.isEmpty ? "清空书籍变量:custom" : "保存书籍变量:custom",
                state: 1000
            )
            traceStore.append(trace, title: "≡ 书籍变量：\(editor.title)")
            bookVariableEditor = nil
        } catch {
            actionErrorMessage = error.localizedDescription
        }
    }

    private func saveSourceVariable(editor: HomeSourceVariableEditor, variable: String) {
        do {
            try viewModel.saveSourceVariable(
                sourceID: editor.sourceID,
                alternateSourceID: editor.alternateSourceID,
                variable: variable
            )
            var trace = SourceTrace()
            let normalized = variable.trimmingCharacters(in: .whitespacesAndNewlines)
            trace.recordDebug(
                sourceID: editor.sourceID,
                message: normalized.isEmpty ? "清空书源变量" : "保存书源变量",
                state: 1000
            )
            traceStore.append(trace, title: "≡ 书源变量：\(editor.title)")
            sourceVariableEditor = nil
        } catch {
            actionErrorMessage = error.localizedDescription
        }
    }

    private func toggleBookPinned(_ book: ShelfBookRowState) {
        do {
            let nextPinned = !book.isPinned
            try viewModel.setPinned(ids: [book.id], pinned: nextPinned)
            var trace = SourceTrace()
            trace.recordDebug(
                sourceID: book.sourceID ?? book.id,
                message: nextPinned ? "置顶书籍" : "取消置顶书籍",
                state: 1000
            )
            traceStore.append(trace, title: nextPinned ? "≡ 置顶：\(book.title)" : "≡ 取消置顶：\(book.title)")
        } catch {
            actionErrorMessage = error.localizedDescription
        }
    }

    private func moveBookToTop(_ book: ShelfBookRowState) {
        do {
            try viewModel.moveBookToTop(id: book.id)
            if let trace = viewModel.lastActionTrace {
                traceStore.append(trace, title: viewModel.lastActionTraceTitle ?? "≡ 移到顶部：\(book.title)")
            }
        } catch {
            actionErrorMessage = error.localizedDescription
        }
    }

    private func toggleBookCanUpdate(_ book: ShelfBookRowState) {
        do {
            let nextCanUpdate = !(book.canUpdate ?? true)
            try viewModel.setBookCanUpdate(bookID: book.id, canUpdate: nextCanUpdate)
            var trace = SourceTrace()
            trace.recordDebug(
                sourceID: book.sourceID ?? book.id,
                message: nextCanUpdate ? "开启书架更新" : "关闭书架更新",
                state: 1000
            )
            traceStore.append(trace, title: "≡ 书架更新：\(book.title)")
        } catch {
            actionErrorMessage = error.localizedDescription
        }
    }

    private func toggleSplitLongChapter(_ book: ShelfBookRowState) {
        do {
            let current = try viewModel.bookSplitLongChapter(bookID: book.id)
            let next = !current
            try viewModel.setBookSplitLongChapter(bookID: book.id, splitLongChapter: next)
            var trace = SourceTrace()
            trace.recordDebug(
                sourceID: book.sourceID ?? book.id,
                message: next ? "拆分长章节" : "不拆分长章节",
                state: 1000
            )
            traceStore.append(trace, title: "≡ 长章节：\(book.title)")
        } catch {
            actionErrorMessage = error.localizedDescription
        }
    }

    private var visibleUpdatableRows: [ShelfBookRowState] {
        viewModel.filteredBooks.filter {
            BookshelfBookUpdateResolver<URLSessionSourceTransport>.canAttemptUpdate(Self.shelfBook(from: $0))
        }
    }

    private func openSearchResults() {
        let keyword = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else {
            return
        }
        searchRoute = HomeBookSearchRoute(query: keyword, sourceScope: selectedSearchSourceScope)
    }

    private func openSearchResults(query: String) {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else {
            return
        }
        searchQuery = keyword
        searchRoute = HomeBookSearchRoute(query: keyword, sourceScope: selectedSearchSourceScope)
    }

    private var selectedSearchSourceScope: HomeBookSearchSourceScope? {
        guard let selectedSearchSourceGroup else {
            return nil
        }
        let scope = HomeBookSearchSourceScope(groups: [selectedSearchSourceGroup])
        return scope.isEmpty ? nil : scope
    }

    private func addBooksFromLinkText() {
        let text = linkAddText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            actionErrorMessage = "请输入要加入书架的链接。"
            return
        }
        isAddingLinkBook = true
        do {
            _ = try viewModel.addBooksFromSharedText(text, groupID: viewModel.selectedGroupID)
            appendBookshelfActionTrace(fallbackTitle: "≡ 加入书架")
            linkAddText = ""
            isShowingLinkAddSheet = false
            actionErrorMessage = nil
        } catch {
            actionErrorMessage = error.localizedDescription
        }
        isAddingLinkBook = false
    }

    private func pasteLinkAddText() {
        guard let text = Self.pasteboardText()?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else {
            return
        }
        linkAddText = text
    }

    private func appendBookshelfActionTrace(fallbackTitle: String) {
        guard let trace = viewModel.lastActionTrace,
              !trace.events.isEmpty else {
            return
        }
        traceStore.append(trace, title: viewModel.lastActionTraceTitle ?? fallbackTitle)
    }

    private func handleBookInfoAction(
        event: SourceCallbackEvent,
        book: ShelfBookRowState,
        result: String? = nil,
        defaultAction: () -> Void
    ) {
        actionErrorMessage = nil
        do {
            var resolver = BookshelfSourceActionCallbackResolver(repository: repository)
            let callbackResult = try resolver.handle(
                event: event,
                book: Self.shelfBook(from: book),
                result: result
            )
            if !callbackResult.trace.events.isEmpty {
                traceStore.append(callbackResult.trace, title: "≡ 书源回调：\(book.title)")
            }
            if callbackResult.shouldRunDefaultAction {
                defaultAction()
            }
        } catch {
            actionErrorMessage = error.localizedDescription
        }
    }

    private func clearCachedChapters(for book: ShelfBookRowState) {
        do {
            let deleted = try repository.deleteCachedChapters(bookID: book.id)
            var trace = SourceTrace()
            trace.recordDebug(
                sourceID: book.sourceID.homeTrimmedNilIfEmpty ?? book.id,
                message: "清理章节缓存:\(deleted)",
                state: 1000
            )
            traceStore.append(trace, title: "≡ 清缓存：\(book.title)")
        } catch {
            actionErrorMessage = error.localizedDescription
        }
    }

    private func openBook(_ book: ShelfBookRowState) {
        guard openingBookID == nil else {
            return
        }
        openingBookID = book.id
        openErrorMessage = nil
        let repository = repository
        Task {
            do {
                let destination = try await Task.detached(priority: .userInitiated) {
                    try Self.readerDestination(for: book, repository: repository)
                }.value
                await MainActor.run {
                    if let trace = destination.trace {
                        traceStore.append(trace, title: "≡ 打开：\(book.title)")
                    }
                    readerDestination = destination
                    viewModel.loadReportingErrors()
                    openingBookID = nil
                }
            } catch {
                await MainActor.run {
                    if let failure = error as? HomeBookOpenFailure {
                        traceStore.append(failure.trace, title: "≡ 打开失败：\(book.title)")
                    }
                    openErrorMessage = error.localizedDescription
                    openingBookID = nil
                }
            }
        }
    }

    private func prepareSourceSwitch(for book: ShelfBookRowState) {
        guard switchingBookID == nil else {
            return
        }
        switchingBookID = book.id
        switchErrorMessage = nil
        let repository = repository
        Task {
            do {
                let preparation = try await Task.detached(priority: .userInitiated) {
                    try Self.sourceSwitchPreparation(for: book, repository: repository)
                }.value
                await MainActor.run {
                    traceStore.append(preparation.trace, title: "≡ 换源：\(book.title)")
                    sourceSwitchSheet = HomeBookSourceSwitchSheet(
                        id: [preparation.book.id, UUID().uuidString].joined(separator: "\u{1F}"),
                        viewModel: SourceSwitchConfirmationViewModel(
                            repository: repository,
                            book: preparation.book,
                            batch: preparation.batch,
                            currentChapter: preparation.currentChapter
                        )
                    )
                    switchingBookID = nil
                }
            } catch {
                await MainActor.run {
                    switchErrorMessage = error.localizedDescription
                    switchingBookID = nil
                }
            }
        }
    }

    private func rollbackSourceSwitch(for book: ShelfBookRowState) {
        guard switchingBookID == nil else {
            return
        }
        switchingBookID = book.id
        switchErrorMessage = nil
        let repository = repository
        Task {
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try BookshelfSourceRestoreResolver(
                        repository: repository
                    ).restoreLatest(book: Self.shelfBook(from: book))
                }.value
                await MainActor.run {
                    traceStore.append(result.trace, title: "≡ 还源：\(book.title)")
                    viewModel.loadReportingErrors()
                    switchingBookID = nil
                }
            } catch let failure as BookshelfSourceRestoreFailure {
                await MainActor.run {
                    if !failure.trace.events.isEmpty {
                        traceStore.append(failure.trace, title: "≡ 还源：\(book.title)")
                    }
                    switchErrorMessage = failure.localizedDescription
                    switchingBookID = nil
                }
            } catch {
                await MainActor.run {
                    switchErrorMessage = error.localizedDescription
                    switchingBookID = nil
                }
            }
        }
    }

    private func updateBook(_ book: ShelfBookRowState) {
        guard !isAnyBookBusy else {
            return
        }
        updatingBookID = book.id
        updateErrorMessage = nil
        let repository = repository
        let shelfBook = Self.shelfBook(from: book)
        Task {
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    var resolver = BookshelfBookUpdateResolver(
                        repository: repository,
                        transport: URLSessionSourceTransport(
                            configuration: URLSessionSourceTransportConfiguration(
                                timeoutIntervalForRequest: 8,
                                timeoutIntervalForResource: 16
                            )
                        )
                    )
                    return try resolver.updateBook(shelfBook)
                }.value
                await MainActor.run {
                    if !result.trace.events.isEmpty {
                        traceStore.append(result.trace, title: "≡ 更新：\(book.title)")
                    }
                    viewModel.loadReportingErrors()
                    updatingBookID = nil
                }
            } catch {
                await MainActor.run {
                    if let failure = error as? BookshelfBookUpdateFailureDetail,
                       !failure.trace.events.isEmpty {
                        traceStore.append(failure.trace, title: "≡ 更新失败：\(book.title)")
                    }
                    updateErrorMessage = error.localizedDescription
                    updatingBookID = nil
                    viewModel.loadReportingErrors()
                }
            }
        }
    }

    private func updateVisibleBooks() {
        let rows = visibleUpdatableRows
        guard !rows.isEmpty, !isAnyBookBusy else {
            return
        }
        let books = rows.map(Self.shelfBook(from:))
        batchUpdatingBookIDs = Set(rows.map(\.id))
        updateErrorMessage = nil
        let repository = repository
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                var resolver = BookshelfBookUpdateResolver(
                    repository: repository,
                    transport: URLSessionSourceTransport(
                        configuration: URLSessionSourceTransportConfiguration(
                            timeoutIntervalForRequest: 8,
                            timeoutIntervalForResource: 16
                        )
                    )
                )
                return resolver.updateBooks(books)
            }.value
            await MainActor.run {
                if !result.trace.events.isEmpty {
                    traceStore.append(result.trace, title: batchUpdateTraceTitle(result))
                }
                if !result.failures.isEmpty {
                    updateErrorMessage = batchUpdateFailureMessage(result)
                }
                viewModel.loadReportingErrors()
                batchUpdatingBookIDs = []
            }
        }
    }

    private func batchUpdateTraceTitle(_ result: BookshelfBookUpdateBatchResult) -> String {
        "≡ 批量更新：\(result.updatedBooks.count) 成功"
    }

    private func batchUpdateFailureMessage(_ result: BookshelfBookUpdateBatchResult) -> String {
        let first = result.failures.first
        let prefix = "批量更新完成，\(result.updatedBooks.count) 本成功，\(result.failures.count) 本失败。"
        guard let first else {
            return prefix
        }
        return "\(prefix)\n\(first.title)：\(first.message)"
    }

    nonisolated private static func readerDestination(
        for book: ShelfBookRowState,
        repository: CompatibilityRepository
    ) throws -> HomeBookReaderDestination {
        var shelfBook = shelfBook(from: book)
        var repairTrace = SourceTrace()
        if let repair = try repairShelfBookURLIfNeeded(shelfBook, repository: repository) {
            shelfBook = repair.book
            repairTrace = repair.trace
        }
        if LocalTextBookResolver.isLocalTextBook(shelfBook),
           let localDestination = try localBookReaderDestination(
            for: shelfBook,
            repository: repository,
            prefixTrace: repairTrace
           ) {
            return localDestination
        }
        if let selection = try CachedReaderChapterSelector().selection(
            for: shelfBook,
            repository: repository,
            progress: latestProgress(for: shelfBook, repository: repository),
            sourceID: shelfBook.sourceID
        ) {
            let cached = selection.cachedChapter
            var trace = SourceTrace()
            let traceSourceID = cached.sourceID?.homeTrimmedNilIfEmpty
                ?? shelfBook.sourceID.homeTrimmedNilIfEmpty
                ?? book.id
            trace.recordParse(sourceID: traceSourceID, message: "cachedChapter")
            let currentChapter = selection.chapter ?? SourceChapter(
                title: cached.chapterTitle?.homeTrimmedNilIfEmpty ?? shelfBook.latestChapterTitle ?? "",
                url: cached.chapterURL,
                order: 0
            )
            return HomeBookReaderDestination(
                id: [book.id, cached.id].joined(separator: "\u{1F}"),
                book: shelfBook,
                document: ReaderTextDocument(
                    bookTitle: shelfBook.title,
                    chapterTitle: cached.chapterTitle,
                    content: cached.content
                ),
                currentChapter: currentChapter,
                trace: SourceTrace(events: repairTrace.events + trace.events)
            )
        }

        guard let sourceID = shelfBook.sourceID.homeTrimmedNilIfEmpty,
              let bookURL = shelfBook.bookURL.homeTrimmedNilIfEmpty else {
            let attempt = try autoSourceSwitchAttempt(
                for: shelfBook,
                repository: repository,
                prefixTrace: repairTrace
            )
            if let destination = attempt.destination {
                return destination
            }
            throw openFailure(
                HomeBookOpenError.missingSourceOrURL,
                trace: attempt.trace,
                sourceID: shelfBook.sourceID.homeTrimmedNilIfEmpty ?? book.id
            )
        }
        guard let source = try bookSource(sourceID: sourceID, repository: repository) else {
            let attempt = try autoSourceSwitchAttempt(
                for: shelfBook,
                repository: repository,
                prefixTrace: repairTrace
            )
            if let destination = attempt.destination {
                return destination
            }
            throw openFailure(
                HomeBookOpenError.sourceNotFound(sourceID),
                trace: attempt.trace,
                sourceID: sourceID
            )
        }
        let storedVariables = BookshelfRuleVariables.variables(
            bookVariable: shelfBook.variable,
            sourceVariable: try repository.bookSourceVariable(sourceID: sourceID)
        )

        var readingResolver = BookshelfReadingLoadResolver(
            pipeline: SourcePipeline(
                transport: URLSessionSourceTransport(
                    configuration: URLSessionSourceTransportConfiguration(
                        timeoutIntervalForRequest: 10,
                        timeoutIntervalForResource: 18
                    )
                )
            )
        )
        let progress = try latestProgress(for: shelfBook, repository: repository)
        let result: SourceReadingLoadResult
        do {
            result = try readingResolver.load(
                source: source,
                bookURL: bookURL,
                tocURL: BookshelfBookInfoActionDefaults().tocURL(for: shelfBook),
                progress: progress,
                storedVariables: storedVariables
            )
            guard result.content?.kind != .empty else {
                throw HomeBookOpenError.noReadableChapter
            }
        } catch {
            let prefixTrace = SourceTrace(events: repairTrace.events + readingResolver.pipeline.trace.events)
            if let destination = try savedChapterDestination(
                for: shelfBook,
                source: source,
                sourceID: sourceID,
                repository: repository,
                storedVariables: storedVariables,
                prefixTrace: prefixTrace
            ) {
                return destination
            }
            let attempt = try autoSourceSwitchAttempt(
                for: shelfBook,
                repository: repository,
                prefixTrace: prefixTrace
            )
            if let destination = attempt.destination {
                return destination
            }
            throw openFailure(error, trace: attempt.trace, sourceID: sourceID)
        }
        guard let content = result.content else {
            let prefixTrace = SourceTrace(events: repairTrace.events + readingResolver.pipeline.trace.events)
            if let destination = try savedChapterDestination(
                for: shelfBook,
                source: source,
                sourceID: sourceID,
                repository: repository,
                storedVariables: storedVariables,
                prefixTrace: prefixTrace
            ) {
                return destination
            }
            let attempt = try autoSourceSwitchAttempt(
                for: shelfBook,
                repository: repository,
                prefixTrace: prefixTrace
            )
            if let destination = attempt.destination {
                return destination
            }
            throw openFailure(HomeBookOpenError.noReadableChapter, trace: attempt.trace, sourceID: sourceID)
        }
        let chapterTitle = result.selectedChapter?.title
            ?? result.bookInfo.latestChapterTitle
            ?? shelfBook.latestChapterTitle
        let chapterURL = result.selectedChapter?.url ?? bookURL
        let cachedAt = ISO8601DateFormatter().string(from: Date())
        _ = try repository.saveShelfBookChapters(
            result.chapters,
            bookID: book.id,
            sourceID: sourceID,
            cachedAt: cachedAt
        )
        let cached = CachedChapter(
            id: [book.id, chapterURL].joined(separator: "\u{1F}"),
            bookID: book.id,
            sourceID: sourceID,
            chapterURL: chapterURL,
            chapterTitle: chapterTitle,
            content: content,
            cachedAt: cachedAt
        )
        try repository.saveCachedChapter(cached)

        return HomeBookReaderDestination(
            id: [book.id, chapterURL].joined(separator: "\u{1F}"),
            book: shelfBook,
            document: ReaderTextDocument(
                bookTitle: result.bookInfo.name ?? shelfBook.title,
                chapterTitle: chapterTitle,
                content: content
            ),
            currentChapter: result.selectedChapter,
            trace: SourceTrace(events: repairTrace.events + readingResolver.pipeline.trace.events)
        )
    }

    nonisolated private static func latestProgress(
        for book: ShelfBook,
        repository: CompatibilityRepository
    ) throws -> ReaderProgressEnvelope? {
        try CachedReaderProgressResolver().latestProgress(for: book, repository: repository)
    }

    nonisolated private static func savedChapterDestination(
        for book: ShelfBook,
        source: BookSourceEnvelope,
        sourceID: String,
        repository: CompatibilityRepository,
        storedVariables: [String: String],
        prefixTrace: SourceTrace
    ) throws -> HomeBookReaderDestination? {
        var resolver = BookshelfSavedChapterContentResolver(
            repository: repository,
            transport: URLSessionSourceTransport(
                configuration: URLSessionSourceTransportConfiguration(
                    timeoutIntervalForRequest: 10,
                    timeoutIntervalForResource: 18
                )
            )
        )
        guard let result = try? resolver.loadCurrentChapterContent(
            book: book,
            source: source,
            sourceID: sourceID,
            storedVariables: storedVariables
        ) else {
            return nil
        }

        let trace = SourceTrace(events: prefixTrace.events + result.trace.events)
        return HomeBookReaderDestination(
            id: result.cachedChapter.id,
            book: book,
            document: ReaderTextDocument(
                bookTitle: book.title,
                chapterTitle: result.chapter.title,
                content: result.content
            ),
            currentChapter: result.chapter,
            trace: trace
        )
    }

    nonisolated private static func localBookReaderDestination(
        for book: ShelfBook,
        repository: CompatibilityRepository,
        prefixTrace: SourceTrace
    ) throws -> HomeBookReaderDestination? {
        let localResolver = LocalTextBookResolver()
        let match: LocalTextBookMatch
        do {
            match = try localResolver.resolve(book: book, repository: repository)
        } catch LocalTextBookResolverError.localBookNotFound {
            return nil
        } catch LocalTextBookResolverError.unsupportedBook {
            return nil
        }

        let readingData = try localResolver.prepareReadingData(
            book: book,
            match: match,
            repository: repository
        )
        let progress = try latestProgress(for: readingData.book, repository: repository)
        let cachedAt = readingData.book.updatedAt ?? ISO8601DateFormatter().string(from: Date())
        let shelfChapters = readingData.chapters.map {
            ShelfBookChapter(
                bookID: readingData.book.id,
                sourceID: readingData.book.sourceID,
                chapter: $0,
                cachedAt: cachedAt
            )
        }
        guard let chapter = ShelfBookChapterResolver().currentChapter(chapters: shelfChapters, progress: progress)
            ?? readingData.chapters.first,
              let document = LocalTextBookResolver.readerDocument(
                bookTitle: readingData.book.title,
                localDocument: match.document,
                chapter: chapter
              ) else {
            return nil
        }

        var trace = SourceTrace(events: prefixTrace.events)
        trace.recordParse(sourceID: readingData.book.sourceID ?? readingData.book.id, message: "localTXT")
        trace.recordDebug(
            sourceID: readingData.book.sourceID ?? readingData.book.id,
            message: "◇本地目录:\(readingData.chapters.count)章"
        )
        return HomeBookReaderDestination(
            id: [readingData.book.id, chapter.url ?? chapter.title].joined(separator: "\u{1F}"),
            book: readingData.book,
            document: document,
            currentChapter: chapter,
            trace: trace
        )
    }

    nonisolated private static func autoSourceSwitchAttempt(
        for book: ShelfBook,
        repository: CompatibilityRepository,
        prefixTrace: SourceTrace
    ) throws -> HomeBookAutoSourceSwitchAttempt {
        var resolver = BookshelfAutoSourceSwitchResolver(
            repository: repository,
            transport: URLSessionSourceTransport(
                configuration: URLSessionSourceTransportConfiguration(
                    timeoutIntervalForRequest: 8,
                    timeoutIntervalForResource: 16
                )
            )
        )
        guard let result = try resolver.switchSourceIfReadable(book: book) else {
            return HomeBookAutoSourceSwitchAttempt(
                destination: nil,
                trace: SourceTrace(events: prefixTrace.events + resolver.pipeline.trace.events)
            )
        }
        let trace = SourceTrace(events: prefixTrace.events + result.trace.events)
        return HomeBookAutoSourceSwitchAttempt(
            destination: HomeBookReaderDestination(
                id: [result.book.id, result.chapter.url ?? result.chapter.title].joined(separator: "\u{1F}"),
                book: result.book,
                document: ReaderTextDocument(
                    bookTitle: result.book.title,
                    chapterTitle: result.chapter.title,
                    content: result.content
                ),
                currentChapter: result.chapter,
                trace: trace
            ),
            trace: trace
        )
    }

    nonisolated private static func openFailure(
        _ error: Error,
        trace: SourceTrace,
        sourceID: String
    ) -> HomeBookOpenFailure {
        var trace = trace
        trace.recordDebug(sourceID: sourceID, message: error.localizedDescription, state: -1)
        return HomeBookOpenFailure(message: error.localizedDescription, trace: trace)
    }

    nonisolated private static func repairShelfBookURLIfNeeded(
        _ book: ShelfBook,
        repository: CompatibilityRepository
    ) throws -> BookshelfBookURLRepairResult? {
        guard BookshelfBookURLRepairResolver<URLSessionSourceTransport>.needsRepair(book.bookURL) else {
            return nil
        }
        var resolver = BookshelfBookURLRepairResolver(
            repository: repository,
            transport: URLSessionSourceTransport(
                configuration: URLSessionSourceTransportConfiguration(
                    timeoutIntervalForRequest: 8,
                    timeoutIntervalForResource: 16
                )
            )
        )
        return try resolver.repairIfNeeded(book)
    }

    nonisolated private static func sourceSwitchPreparation(
        for book: ShelfBookRowState,
        repository: CompatibilityRepository
    ) throws -> HomeBookSourceSwitchPreparation {
        let shelfBook = shelfBook(from: book)
        let currentChapter = try currentChapter(for: book, repository: repository)
        return try homeBookSourceSwitchPreparation(
            for: shelfBook,
            currentChapter: currentChapter,
            repository: repository
        )
    }

    nonisolated private static func shelfBook(from row: ShelfBookRowState) -> ShelfBook {
        ShelfBook(
            id: row.id,
            title: row.title,
            author: row.author,
            sourceID: row.sourceID,
            sourceName: row.sourceName,
            bookURL: row.bookURL,
            groupID: row.groupID,
            kind: row.kind,
            coverURL: row.coverURL,
            intro: row.intro,
            wordCount: row.wordCount,
            customCoverURL: row.customCoverURL,
            customIntro: row.customIntro,
            customTag: row.customTag,
            canUpdate: row.canUpdate,
            readConfig: row.readConfig,
            variable: row.variable,
            rawAndroidJSON: row.rawAndroidJSON,
            isPinned: row.isPinned,
            latestChapterTitle: row.latestChapterTitle,
            updatedAt: row.updatedAt,
            lastReadAt: row.lastReadAt
        )
    }

    private static func copyToPasteboard(_ text: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }

    private static func pasteboardText() -> String? {
        #if canImport(UIKit)
        UIPasteboard.general.string
        #elseif canImport(AppKit)
        NSPasteboard.general.string(forType: .string)
        #else
        nil
        #endif
    }

    nonisolated private static func currentChapter(
        for book: ShelfBookRowState,
        repository: CompatibilityRepository
    ) throws -> SourceChapter? {
        let savedChapters = try repository.shelfBookChapters(bookID: book.id, sourceID: book.sourceID)
        if !savedChapters.isEmpty {
            let progress = ReaderProgressResumeResolver().latestProgress(
                from: try repository.readerProgressRecords(),
                bookTitle: book.title,
                author: book.author
            )
            return ShelfBookChapterResolver().currentChapter(
                chapters: savedChapters,
                progress: progress
            )
        }
        if let cached = try repository.cachedChapters(bookID: book.id).first {
            let title = cached.chapterTitle?.homeTrimmedNilIfEmpty ?? book.latestChapterTitle ?? ""
            guard !title.isEmpty || !cached.chapterURL.isEmpty else {
                return nil
            }
            return SourceChapter(title: title, url: cached.chapterURL, order: 0)
        }
        guard let latest = book.latestChapterTitle?.homeTrimmedNilIfEmpty else {
            return nil
        }
        return SourceChapter(title: latest, order: 0)
    }

    nonisolated private static func bookSource(
        sourceID: String,
        repository: CompatibilityRepository
    ) throws -> BookSourceEnvelope? {
        if let source = try repository.bookSource(id: sourceID) {
            return source
        }
        return try repository.bookSourceRecords().first { record in
            record.source.sourceURL == sourceID || record.source.name == sourceID
        }?.source
    }
}
