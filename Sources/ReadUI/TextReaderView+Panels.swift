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
    var filteredChapterList: [SourceChapter] {
        ReaderTOCSearchFilter().chapters(chapters, query: chapterListSearchText)
    }

    var chapterListPanel: some View {
        VStack(spacing: 0) {
            ReadManagementSearchBar("搜索目录", text: $chapterListSearchText)
            List {
                if chapters.isEmpty {
                    Text("暂无目录")
                        .foregroundStyle(.secondary)
                } else if filteredChapterList.isEmpty {
                    Text("未找到匹配章节")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(filteredChapterList.enumerated()), id: \.offset) { _, chapter in
                        chapterListRow(chapter)
                    }
                }
            }
        }
    }

    func chapterListRow(_ chapter: SourceChapter) -> some View {
        let metadata = ReaderChapterListRowMetadataResolver().metadata(for: chapter)
        return Button {
            selectChapterFromList(chapter)
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(chapter.title)
                            .foregroundStyle(.primary)
                        if metadata.isLocked {
                            Image(systemName: "lock.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .accessibilityLabel("未购买")
                        }
                    }
                    chapterListMetadataRow(metadata)
                    if let url = chapter.url {
                        Text(url)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                if isCurrentChapter(chapter) {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                }
            }
        }
        .disabled(chapter.isVolume)
        .listRowBackground(metadata.isVolume ? Color.secondary.opacity(0.10) : Color.clear)
    }

    func selectChapterFromList(_ chapter: SourceChapter) {
        activePanel = nil
        guard !isCurrentChapter(chapter) else {
            return
        }
        saveReaderJumpStartPositionIfNeeded()
        onSelectChapter?(chapter)
        scheduleNextAutoPage()
    }

    @ViewBuilder
    func chapterListMetadataRow(_ metadata: ReaderChapterListRowMetadata) -> some View {
        let items = [metadata.tag, metadata.wordCount].compactMap { $0 }
        if !items.isEmpty {
            HStack(spacing: 8) {
                ForEach(items, id: \.self) { item in
                    Text(item)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }

    var offlineCachePanel: some View {
        List {
            if chapters.isEmpty {
                Text("暂无目录")
                    .foregroundStyle(.secondary)
            } else {
                Section("缓存范围") {
                    Stepper(value: Binding(
                        get: { normalizedChapterCacheStartNumber },
                        set: { value in
                            chapterCacheStartNumber = clampedChapterNumber(value)
                            if chapterCacheEndNumber < chapterCacheStartNumber {
                                chapterCacheEndNumber = chapterCacheStartNumber
                            }
                        }
                    ), in: 1...chapters.count) {
                        HStack {
                            Text("起始")
                            Spacer()
                            Text("\(normalizedChapterCacheStartNumber)")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }

                    Stepper(value: Binding(
                        get: { normalizedChapterCacheEndNumber },
                        set: { value in
                            chapterCacheEndNumber = clampedChapterNumber(value)
                            if chapterCacheStartNumber > chapterCacheEndNumber {
                                chapterCacheStartNumber = chapterCacheEndNumber
                            }
                        }
                    ), in: 1...chapters.count) {
                        HStack {
                            Text("结束")
                            Spacer()
                            Text("\(normalizedChapterCacheEndNumber)")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack {
                        Text("合计")
                        Spacer()
                        Text("\(offlineCacheSelectionCount) 章")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    Button {
                        enqueueOfflineCacheRange()
                    } label: {
                        if isChapterCacheEnqueueing {
                            HStack {
                                ProgressView()
                                    .controlSize(.small)
                                Text("加入队列")
                            }
                        } else {
                            Label("加入队列", systemImage: "tray.and.arrow.down")
                        }
                    }
                    .disabled(isChapterCacheEnqueueing || onCacheChapterRange == nil || offlineCacheSelectionCount <= 0)
                }
            }
        }
        .onAppear {
            prepareOfflineCachePanel()
        }
    }

    var bookInfoPanel: some View {
        Form {
            if let info = bookInfo {
                if let coverURL = info.openCoverURL {
                    Section {
                        AsyncImage(url: coverURL) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .scaledToFit()
                            case .failure:
                                Image(systemName: "book.closed")
                                    .font(.system(size: 44))
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, minHeight: 120)
                            case .empty:
                                ProgressView()
                                    .frame(maxWidth: .infinity, minHeight: 120)
                            @unknown default:
                                EmptyView()
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: 180)
                    }
                }

                Section("书籍") {
                    bookInfoFieldRow("书名", info.title)
                    bookInfoFieldRow("作者", info.author)
                    bookInfoFieldRow("书源", info.sourceDisplayName)
                    bookInfoFieldRow("分类", info.kind)
                    bookInfoFieldRow("字数", info.wordCount)
                    bookInfoFieldRow("最新章节", info.latestChapterTitle)
                    bookInfoFieldRow("当前章节", info.currentChapterTitle)
                    bookInfoFieldRow("状态", info.statusText)
                    if !info.labels.isEmpty {
                        bookInfoFieldRow("标签", info.labels.joined(separator: " / "))
                    }
                    bookInfoFieldRow("更新时间", info.updatedAt)
                    bookInfoFieldRow("最近阅读", info.lastReadAt)
                }

                if let intro = info.intro {
                    Section("简介") {
                        Text(intro)
                            .font(.body)
                            .textSelection(.enabled)
                    }
                }

                Section("链接") {
                    let hasLinks = info.bookURL != nil
                        || info.tocURL != nil
                        || info.currentChapterURL != nil
                        || info.coverURL != nil
                    if hasLinks {
                        bookInfoLinkBlock("书籍链接", value: info.bookURL, url: info.openBookURL, copyEvent: .clickCopyBookUrl)
                        bookInfoLinkBlock("目录链接", value: info.tocURL, url: info.openTOCURL, copyEvent: .clickCopyTocUrl)
                        bookInfoLinkBlock("当前章节链接", value: info.currentChapterURL, url: info.openCurrentChapterURL)
                        bookInfoLinkBlock("封面链接", value: info.coverURL, url: info.openCoverURL)
                    } else {
                        Text("没有可用链接。")
                            .foregroundStyle(.secondary)
                    }
                }

                Section("操作") {
                    Button {
                        copyBookInfoValue(info.title, event: .clickBookName)
                    } label: {
                        Label("复制书名", systemImage: "doc.on.doc")
                    }
                    Button {
                        copyBookInfoValue(info.title, event: .longClickBookName)
                    } label: {
                        Label("长按书名", systemImage: "text.cursor")
                    }
                    if let author = info.author {
                        Button {
                            copyBookInfoValue(author, event: .clickAuthor)
                        } label: {
                            Label("复制作者", systemImage: "person.text.rectangle")
                        }
                        Button {
                            copyBookInfoValue(author, event: .longClickAuthor)
                        } label: {
                            Label("长按作者", systemImage: "person.crop.rectangle")
                        }
                    }
                    if !info.labels.isEmpty {
                        Menu {
                            ForEach(info.labels.indices, id: \.self) { index in
                                let label = info.labels[index]
                                Button {
                                    copyBookInfoValue(label, event: .clickBookLabel)
                                } label: {
                                    Label(label, systemImage: "tag")
                                }
                                Button {
                                    copyBookInfoValue(label, event: .longClickBookLabel)
                                } label: {
                                    Label("长按：\(label)", systemImage: "tag.circle")
                                }
                            }
                        } label: {
                            Label("标签", systemImage: "tag")
                        }
                    }
                    if let shareText = info.shareText {
                        Button {
                            copyBookInfoValue(shareText, event: .clickShareBook)
                        } label: {
                            Label("复制分享文本", systemImage: "square.and.arrow.up")
                        }
                    }
                }
            } else {
                Section {
                    Text("当前阅读没有可用书籍信息。")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    var sourceActionsPanel: some View {
        Form {
            if let info = sourceActionInfo {
                Section("书源") {
                    bookInfoFieldRow("名称", info.sourceName)
                    bookInfoFieldRow("标识", info.sourceID)
                    bookInfoFieldRow("状态", info.statusText)
                }

                Section("操作") {
                    if let onRestoreBookSource {
                        Button {
                            activePanel = nil
                            onRestoreBookSource()
                        } label: {
                            if isRestoringBookSource {
                                Label("还源", systemImage: "hourglass")
                            } else {
                                Label("还源", systemImage: "arrow.uturn.backward")
                            }
                        }
                        .disabled(isRestoringBookSource || isChangingBookSource || isChangingChapterSource || isRefreshingReaderContent)
                    }

                    if info.canLogin {
                        Button {
                            activePanel = nil
                            onSourceLogin?()
                        } label: {
                            Label("书源登录", systemImage: "person.crop.circle.badge.key")
                        }
                        .disabled(onSourceLogin == nil)
                    }

                    if info.shouldShowChapterPay {
                        Button {
                            activePanel = nil
                            onPayCurrentChapter?()
                        } label: {
                            Label("购买当前章节", systemImage: "creditcard")
                        }
                        .disabled(onPayCurrentChapter == nil)
                    }

                    Button {
                        activePanel = nil
                        onEditSource?()
                    } label: {
                        Label("编辑书源", systemImage: "pencil")
                    }
                    .disabled(!info.canEditSource || onEditSource == nil)

                    Button(role: .destructive) {
                        activePanel = nil
                        onDisableSource?()
                    } label: {
                        Label("禁用书源", systemImage: "slash.circle")
                    }
                    .disabled(!info.canDisableSource || onDisableSource == nil)
                }
            } else {
                Section {
                    Text("当前阅读没有可用书源操作。")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    func bookInfoFieldRow(_ title: String, _ value: String?) -> some View {
        if let value {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(title)
                Spacer(minLength: 16)
                Text(value)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
                    .textSelection(.enabled)
            }
        }
    }

    @ViewBuilder
    func bookInfoLinkBlock(_ title: String, value: String?, url: URL?, copyEvent: SourceCallbackEvent? = nil) -> some View {
        if let value {
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(value)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                HStack {
                    if let url {
                        Button {
                            openURL(url)
                            activePanel = nil
                        } label: {
                            Label("打开", systemImage: "safari")
                        }
                    }
                    Button {
                        copyBookInfoValue(value, event: copyEvent)
                    } label: {
                        Label("复制", systemImage: "doc.on.doc")
                    }
                }
                .font(.footnote)
            }
            .padding(.vertical, 3)
        }
    }

    var currentChapterLinkPanel: some View {
        Form {
            if let link = currentChapterLink {
                Section("当前章节") {
                    Text(link.title)
                    Text(link.displayURL)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }

                if link.openURL != nil {
                    Section("打开方式") {
                        Toggle(isOn: Binding(
                            get: { readUrlInBrowser },
                            set: { enabled in
                                setReadUrlInBrowser(enabled)
                            }
                        )) {
                            Label("默认用浏览器打开", systemImage: "globe")
                        }
                    }
                }

                Section {
                    if let url = link.openURL {
                        Button {
                            activePanel = .currentChapterWeb
                        } label: {
                            Label("应用内打开章节链接", systemImage: "safari")
                        }
                        Button {
                            openURL(url)
                            activePanel = nil
                        } label: {
                            Label("用浏览器打开章节链接", systemImage: "globe")
                        }
                    }
                    Button {
                        ReaderClipboard.copy(link.displayURL)
                    } label: {
                        Label("复制章节链接", systemImage: "doc.on.doc")
                    }
                }
            } else {
                Section {
                    Text("当前章节没有可用链接。")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    var currentChapterWebPanel: some View {
        if let link = currentChapterLink, let url = link.openURL {
            ReaderChapterWebPanel(link: link, url: url) {
                openURL(url)
            }
        } else {
            Form {
                Section {
                    Text("当前章节没有可打开的网页链接。")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    var localTextCharsetPanel: some View {
        Form {
            Section("编码") {
                ForEach(Self.localTextCharsetOptions, id: \.self) { charset in
                    Button {
                        localTextCharsetDraft = charset
                    } label: {
                        HStack {
                            Text(charset)
                            Spacer()
                            if charset == localTextCharsetDraft.trimmingCharacters(in: .whitespacesAndNewlines) {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }

                TextField("charset", text: $localTextCharsetDraft)
                    .disableAutocorrection(true)
            }

            Section {
                Button {
                    setLocalTextCharset()
                } label: {
                    if isRefreshingReaderContent {
                        HStack {
                            ProgressView()
                                .controlSize(.small)
                            Text("应用编码")
                        }
                    } else {
                        Label("应用编码", systemImage: "checkmark.circle")
                    }
                }
                .disabled(onSetLocalTextCharset == nil || isRefreshingReaderContent || localTextCharsetDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .onAppear {
            prepareLocalTextCharsetPanel()
        }
    }

    var simulatedReadingPanel: some View {
        Form {
            Section("模拟追读") {
                Toggle("启用", isOn: $simulatedReadingEnabled)

                DatePicker(
                    "起始日期",
                    selection: $simulatedReadingStartDate,
                    displayedComponents: .date
                )

                Stepper(value: $simulatedReadingStartChapter, in: 0...simulatedReadingStartChapterUpperBound) {
                    HStack {
                        Text("起始章节")
                        Spacer()
                        Text("\(simulatedReadingStartChapter) · 第 \(simulatedReadingStartChapter + 1) 章")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }

                Stepper(value: $simulatedReadingDailyChapters, in: 0...simulatedReadingDailyChapterUpperBound) {
                    HStack {
                        Text("每日章节")
                        Spacer()
                        Text("\(simulatedReadingDailyChapters)")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }

                HStack {
                    Text("当前可读")
                    Spacer()
                    Text("\(simulatedReadingDraft.availableChapterCount(totalChapterCount: simulatedReadingTotalChapterCount))/\(simulatedReadingTotalChapterCount)")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Button {
                    activePanel = nil
                    onSimulatedReadingSettingsChange?(simulatedReadingDraft)
                } label: {
                    Label("保存", systemImage: "checkmark.circle")
                }
            }
        }
        .onAppear {
            prepareSimulatedReadingPanel()
        }
    }

    var filteredBookmarks: [ReaderBookmarkEnvelope] {
        ReaderTOCSearchFilter().bookmarks(bookmarks, query: bookmarkSearchText)
    }

    func exportBookmarks(format: ReaderBookmarkExportFormat) {
        do {
            let data = try ReaderBookmarkExporter().export(
                bookmarks: bookmarks,
                bookTitle: bookInfo?.title ?? viewModel.result.bookTitle ?? "阅读",
                author: bookInfo?.author,
                format: format
            )
            switch format {
            case .json:
                bookmarkJSONExportDocument = ReaderBookmarkExportDocument(data: data)
                isExportingBookmarkJSON = true
            case .markdown:
                bookmarkMarkdownExportDocument = ReaderBookmarkExportDocument(data: data)
                isExportingBookmarkMarkdown = true
            }
        } catch {
            showBookmarkExportError(error.localizedDescription)
        }
    }

    func bookmarkExportFilename(fileExtension: String) -> String {
        let title = bookInfo?.title ?? viewModel.result.bookTitle ?? "阅读"
        let author = bookInfo?.author
        let stem = [title, author]
            .compactMap { value in
                let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed?.isEmpty == false ? trimmed : nil
            }
            .joined(separator: " ")
        return "bookmark-\(sanitizedExportFilenameStem(stem)).\(fileExtension)"
    }

    func sanitizedExportFilenameStem(_ stem: String) -> String {
        let invalidCharacters = CharacterSet(charactersIn: "/\\?%*|\"<>:")
        let cleaned = stem
            .components(separatedBy: invalidCharacters)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "阅读" : cleaned
    }

    func showBookmarkExportError(_ message: String) {
        bookmarkExportErrorMessage = message
        showsBookmarkExportError = true
    }

    var bookmarksPanel: some View {
        VStack(spacing: 0) {
            ReadManagementSearchBar("搜索书签", text: $bookmarkSearchText)
            HStack(spacing: 10) {
                Button {
                    exportBookmarks(format: .json)
                } label: {
                    Label("导出 JSON", systemImage: "doc.badge.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .disabled(bookmarks.isEmpty)

                Button {
                    exportBookmarks(format: .markdown)
                } label: {
                    Label("导出 Markdown", systemImage: "doc.text")
                        .frame(maxWidth: .infinity)
                }
                .disabled(bookmarks.isEmpty)
            }
            .buttonStyle(.bordered)
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
            List {
                if bookmarks.isEmpty {
                    Text("暂无书签")
                        .foregroundStyle(.secondary)
                } else if filteredBookmarks.isEmpty {
                    Text("未找到匹配书签")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(filteredBookmarks, id: \.id) { bookmark in
                        Button {
                            activePanel = nil
                            onSelectBookmark?(bookmark)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(bookmark.chapterName ?? "第 \(bookmark.chapterIndex + 1) 章")
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                if let text = bookmark.bookText?.trimmingCharacters(in: .whitespacesAndNewlines),
                                   !text.isEmpty {
                                    Text(text)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                                if let note = bookmark.content?.trimmingCharacters(in: .whitespacesAndNewlines),
                                   !note.isEmpty {
                                    Text(note)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                                HStack(spacing: 8) {
                                    Text("位置 \(bookmark.chapterPosition)")
                                    if let createdAt = bookmark.createdAt {
                                        Text(createdAt)
                                            .lineLimit(1)
                                    }
                                }
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            }
                        }
                        .disabled(onSelectBookmark == nil)
                        .swipeActions(edge: .trailing) {
                            Button {
                                editingBookmarkDraft = ReaderBookmarkEditorDraft(bookmark: bookmark)
                                showsBookmarkEditor = true
                            } label: {
                                Label("编辑", systemImage: "pencil")
                            }
                            .disabled(onSaveBookmark == nil)

                            Button(role: .destructive) {
                                onDeleteBookmark?(bookmark)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                            .disabled(onDeleteBookmark == nil)
                        }
                    }
                }
            }
        }
    }

    var dictionaryPanel: some View {
        Form {
            Section("选中文本") {
                Text(dictionaryLookupState?.word ?? viewModel.selectedTextSelection?.text ?? "")
                    .lineLimit(3)
                if dictionaryLookupState?.isLoading == true {
                    HStack {
                        ProgressView()
                        Text("正在查询词典")
                            .foregroundStyle(.secondary)
                    }
                }
                Button {
                    let word = dictionaryLookupState?.word ?? viewModel.selectedTextSelection?.text ?? ""
                    onLookupDictionary?(word)
                } label: {
                    Label("重新查询", systemImage: "arrow.clockwise")
                }
                .disabled(onLookupDictionary == nil || (dictionaryLookupState?.word ?? viewModel.selectedTextSelection?.text ?? "").isEmpty)
            }

            Section("结果") {
                if dictionaryLookupState == nil {
                    Text("选择正文后可查询已启用词典。")
                        .foregroundStyle(.secondary)
                } else if dictionaryLookupState?.isLoading == true,
                          dictionaryLookupState?.results.isEmpty == true {
                    Text("等待词典返回结果。")
                        .foregroundStyle(.secondary)
                } else if dictionaryLookupState?.results.isEmpty == true {
                    Text("没有词典结果。")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(dictionaryLookupState?.results ?? [], id: \.ruleID) { result in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(result.ruleName ?? result.ruleID)
                                .font(.headline)
                            ForEach(Array(result.values.enumerated()), id: \.offset) { _, value in
                                Text(value)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
            }

            if dictionaryLookupState?.failures.isEmpty == false {
                Section("未完成") {
                    ForEach(dictionaryLookupState?.failures ?? []) { failure in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(failure.ruleName ?? failure.id)
                                .foregroundStyle(.primary)
                            Text(failure.message)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    var replacePanel: some View {
        Form {
            Section("状态") {
                Toggle("启用净化替换", isOn: Binding(
                    get: { isReplaceEnabled },
                    set: { enabled in
                        viewModel.updatePurifyRules(currentReaderReplaceRules, enabled: enabled)
                        onReplaceEnabledChange?(enabled)
                    }
                ))
                .disabled(onReplaceEnabledChange == nil)

                LabeledContent("规则") {
                    Text("\(enabledContentReplaceRules.count)/\(contentReplaceRules.count) 已启用")
                        .foregroundStyle(.secondary)
                }
                LabeledContent("本章生效") {
                    Text("\(viewModel.effectivePurifyRules.count)")
                        .foregroundStyle(.secondary)
                }
            }

            Section("当前章节生效") {
                if !isReplaceEnabled {
                    Text("净化替换已关闭。")
                        .foregroundStyle(.secondary)
                } else if effectiveReplaceRules.isEmpty {
                    Text("当前章节没有命中的正文规则。")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(effectiveReplaceRules) { state in
                        effectiveReplaceRuleRow(state)
                    }
                }
            }

            Section("正文规则") {
                if contentReplaceRules.isEmpty {
                    Text("暂无正文净化规则。")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(contentReplaceRules) { state in
                        Toggle(isOn: Binding(
                            get: { state.isEnabled },
                            set: { enabled in
                                onReplaceRuleEnabledChange?(state.id, enabled)
                            }
                        )) {
                            replaceRuleSummaryRow(state)
                        }
                        .disabled(onReplaceRuleEnabledChange == nil)
                    }
                }
            }
        }
    }

    var contentReplaceRules: [ReaderReplaceRuleState] {
        replaceRules.filter(\.isContentRule)
    }

    var enabledContentReplaceRules: [ReaderReplaceRuleState] {
        contentReplaceRules.filter(\.isEnabled)
    }

    var effectiveReplaceRules: [ReaderReplaceRuleState] {
        ReaderEffectiveReplaceRuleResolver.effectiveContentRules(
            states: replaceRules,
            effectiveRules: viewModel.effectivePurifyRules
        )
    }

    func effectiveReplaceRuleRow(_ state: ReaderReplaceRuleState) -> some View {
        HStack(alignment: .top, spacing: 12) {
            replaceRuleSummaryRow(state)
            Spacer(minLength: 8)
            Button {
                disableEffectiveReplaceRule(state)
            } label: {
                Label("禁用", systemImage: "xmark.circle")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.borderless)
            .disabled(!ReaderEffectiveReplaceRuleResolver.canDisable(
                state,
                handlerAvailable: onReplaceRuleEnabledChange != nil
            ))
        }
    }

    func disableEffectiveReplaceRule(_ state: ReaderReplaceRuleState) {
        guard ReaderEffectiveReplaceRuleResolver.canDisable(
            state,
            handlerAvailable: onReplaceRuleEnabledChange != nil
        ) else {
            return
        }
        onReplaceRuleEnabledChange?(state.id, false)
    }

    func replaceRuleSummaryRow(_ state: ReaderReplaceRuleState) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(state.name)
                .foregroundStyle(.primary)
                .lineLimit(1)
            Text(state.pattern)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
    }

    var contentEditPanel: some View {
        Form {
            Section("当前章节") {
                TextField("章节标题", text: $editedChapterTitle)
                    .disableAutocorrection(true)

                TextEditor(text: $editedContentText)
                    .font(.body)
                    .frame(minHeight: 360)
                    .disableAutocorrection(true)
            }

            Section("操作") {
                Button {
                    saveEditedChapterTitle()
                } label: {
                    Label("保存标题", systemImage: "textformat")
                }
                .disabled(!canSaveEditedChapterTitle)

                Button {
                    commitContentEdit()
                    activePanel = nil
                } label: {
                    Label("保存并重排", systemImage: "square.and.arrow.down")
                }
                .disabled(onSaveEditedContent == nil)

                Button {
                    editedContentText = viewModel.sourceContentText
                } label: {
                    Label("恢复为当前原文", systemImage: "arrow.counterclockwise")
                }

                if let onRefreshCurrentChapter {
                    Button {
                        skipsNextContentEditAutosave = true
                        activePanel = nil
                        onRefreshCurrentChapter()
                    } label: {
                        if isRefreshingReaderContent {
                            Label("重新获取本章正文", systemImage: "hourglass")
                        } else {
                            Label("重新获取本章正文", systemImage: "arrow.clockwise")
                        }
                    }
                    .disabled(isRefreshingReaderContent || isChapterNavigationBusy)
                }

                Button {
                    ReaderClipboard.copy(ReaderContentEditClipboardFormatter.text(
                        chapterTitle: editedChapterTitle,
                        content: editedContentText
                    ))
                } label: {
                    Label("复制全文", systemImage: "doc.on.doc")
                }
                .disabled(
                    ReaderContentEditClipboardFormatter.text(
                        chapterTitle: editedChapterTitle,
                        content: editedContentText
                    ).isEmpty
                )
            }
        }
    }

    var quickReplaceRulePanel: some View {
        Form {
            Section("规则") {
                TextField("名称", text: $quickReplaceRuleName)
                TextField("匹配内容", text: $quickReplaceRulePattern, axis: .vertical)
                    .disableAutocorrection(true)
                TextField("替换内容", text: $quickReplaceRuleReplacement, axis: .vertical)
                    .disableAutocorrection(true)
                Toggle("正则", isOn: $quickReplaceRuleIsRegex)
                Toggle("启用", isOn: $quickReplaceRuleIsEnabled)
            }

            Section("预览") {
                Text(quickReplaceRulePreview)
                    .lineLimit(6)
                    .foregroundStyle(.secondary)
            }

            Section("操作") {
                Button {
                    onCreateReplaceRule?(makeQuickReplaceRule())
                    activePanel = .replaces
                } label: {
                    Label("保存规则", systemImage: "square.and.arrow.down")
                }
                .disabled(
                    onCreateReplaceRule == nil
                        || quickReplaceRulePattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                )
            }
        }
    }

    var quickReplaceRulePreview: String {
        let sample = viewModel.currentPage.text
        guard !quickReplaceRulePattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return sample
        }
        return PurifyEngine().apply([makeQuickReplaceRule(includeID: false)], to: sample, scope: "content")
    }

    var stylePanel: some View {
        Form {
            Section("主题") {
                HStack(spacing: 8) {
                    themeButton(
                        title: "日间",
                        variant: viewModel.displaySettings.dayTheme ?? ReaderDisplaySettings.defaultDayTheme
                    )
                    themeButton(
                        title: "夜间",
                        variant: viewModel.displaySettings.nightTheme ?? ReaderDisplaySettings.defaultNightTheme
                    )
                    themeButton(title: "护眼", text: "#273525", background: "#DDE8CF", accent: "#E53935")
                    themeButton(title: "纯白", text: "#222222", background: "#FFFFFF", accent: "#E53935")
                    themeButton(
                        title: "墨水屏",
                        variant: viewModel.displaySettings.eInkTheme ?? ReaderDisplaySettings.defaultEInkTheme
                    )
                }
                ColorPicker("正文色", selection: displayColorBinding(\.textColorHex), supportsOpacity: false)
                ColorPicker("背景色", selection: displayColorBinding(\.backgroundColorHex), supportsOpacity: false)
                ColorPicker("强调色", selection: displayColorBinding(\.textAccentColorHex), supportsOpacity: false)
                TextField("背景图 URL 或本地路径", text: Binding(
                    get: { viewModel.displaySettings.backgroundImage ?? "" },
                    set: { value in
                        updateDisplaySettings { settings in
                            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                            settings.backgroundImage = trimmed.isEmpty ? nil : trimmed
                            settings.backgroundType = trimmed.isEmpty ? .color : .image
                            if trimmed.isEmpty {
                                settings.backgroundBlur = 0
                            }
                        }
                    }
                ))
                .disableAutocorrection(true)
                if viewModel.displaySettings.backgroundImage != nil {
                    Button {
                        updateDisplaySettings { settings in
                            settings.backgroundImage = nil
                            settings.backgroundType = .color
                            settings.backgroundBlur = 0
                        }
                    } label: {
                        Label("清除背景图", systemImage: "xmark.circle")
                    }
                }
                displaySlider(
                    title: "背景透明度",
                    value: viewModel.displaySettings.backgroundAlpha * 100,
                    range: 0...100,
                    step: 1,
                    valueText: { "\(Int($0.rounded()))%" }
                ) { next, value in
                    next.backgroundAlpha = value / 100
                }
                displaySlider(
                    title: "背景图虚化",
                    value: viewModel.displaySettings.backgroundBlur,
                    range: 0...25,
                    step: 1,
                    valueText: { "\(Int($0.rounded()))" }
                ) { next, value in
                    next.backgroundBlur = value
                }
                Toggle("共享排版", isOn: Binding(
                    get: { viewModel.displaySettings.shareLayout },
                    set: { value in
                        updateDisplaySettings { settings in
                            settings.shareLayout = value
                        }
                    }
                ))
            }

            if !readerAppearancePresets.isEmpty {
                Section("导入样式") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(Array(readerAppearancePresets.enumerated()), id: \.offset) { _, appearance in
                                readerAppearancePresetButton(appearance)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }

            Section("文字") {
                Picker("字体", selection: Binding(
                    get: { viewModel.displaySettings.fontName ?? "" },
                    set: { value in
                        updateDisplaySettings { settings in
                            settings.fontName = value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : value
                        }
                    }
                )) {
                    Text("系统默认字体").tag("")
                    Text("系统衬线字体").tag(Self.systemSerifFontName)
                    Text("系统等宽字体").tag(Self.systemMonospacedFontName)
                    ForEach(readerFontAssets) { asset in
                        Text(asset.displayName).tag(asset.id)
                    }
                }
                displaySlider(
                    title: "字号",
                    value: viewModel.displaySettings.fontSize,
                    range: 12...36,
                    step: 1
                ) { next, value in
                    next.fontSize = value
                }
                displaySlider(
                    title: "行距",
                    value: viewModel.displaySettings.lineSpacing,
                    range: 0...18,
                    step: 1
                ) { next, value in
                    next.lineSpacing = value
                }
                displaySlider(
                    title: "字间距",
                    value: viewModel.displaySettings.letterSpacing,
                    range: -0.5...0.5,
                    step: 0.05,
                    valueText: { String(format: "%.2f", $0) }
                ) { next, value in
                    next.letterSpacing = value
                }
                Picker("字重", selection: Binding(
                    get: { viewModel.displaySettings.textWeight },
                    set: { value in
                        updateDisplaySettings { $0.textWeight = value }
                    }
                )) {
                    ForEach(ReaderTextWeightStyle.allCases, id: \.self) { weight in
                        Text(textWeightTitle(weight)).tag(weight)
                    }
                }
                Picker("文字下划线", selection: Binding(
                    get: { viewModel.displaySettings.underlineMode },
                    set: { value in
                        updateDisplaySettings { $0.underlineMode = value }
                    }
                )) {
                    ForEach(ReaderUnderlineMode.allCases, id: \.self) { mode in
                        Label(underlineModeTitle(mode), systemImage: underlineModeIcon(mode)).tag(mode)
                    }
                }
                Picker("简繁转换", selection: Binding(
                    get: { viewModel.displaySettings.chineseConversionMode },
                    set: { value in
                        updateDisplaySettings { $0.chineseConversionMode = value }
                    }
                )) {
                    ForEach(ReaderChineseConversionMode.allCases, id: \.self) { mode in
                        Label(chineseConversionTitle(mode), systemImage: chineseConversionIcon(mode)).tag(mode)
                    }
                }
            }

            Section("段落") {
                displaySlider(
                    title: "段距",
                    value: viewModel.displaySettings.paragraphSpacing,
                    range: 0...24,
                    step: 1
                ) { next, value in
                    next.paragraphSpacing = value
                }
                displaySlider(
                    title: "段首缩进",
                    value: Double(viewModel.displaySettings.paragraphIndent),
                    range: 0...4,
                    step: 1
                ) { next, value in
                    next.paragraphIndent = Int(value.rounded())
                }
                displaySlider(
                    title: "边距",
                    value: viewModel.displaySettings.pagePadding,
                    range: 0...100,
                    step: 1
                ) { next, value in
                    next.pagePadding = value
                    next.pagePaddingTop = value
                    next.pagePaddingBottom = value
                    next.pagePaddingLeading = value
                    next.pagePaddingTrailing = value
                }
                displaySlider(
                    title: "上边距",
                    value: viewModel.displaySettings.pagePaddingTop,
                    range: 0...100,
                    step: 1
                ) { next, value in
                    next.pagePaddingTop = value
                }
                displaySlider(
                    title: "下边距",
                    value: viewModel.displaySettings.pagePaddingBottom,
                    range: 0...100,
                    step: 1
                ) { next, value in
                    next.pagePaddingBottom = value
                }
                displaySlider(
                    title: "左边距",
                    value: viewModel.displaySettings.pagePaddingLeading,
                    range: 0...100,
                    step: 1
                ) { next, value in
                    next.pagePaddingLeading = value
                }
                displaySlider(
                    title: "右边距",
                    value: viewModel.displaySettings.pagePaddingTrailing,
                    range: 0...100,
                    step: 1
                ) { next, value in
                    next.pagePaddingTrailing = value
                }
            }

            Section("分页") {
                displaySlider(
                    title: "每行字数",
                    value: Double(viewModel.displaySettings.charactersPerLine),
                    range: 10...60,
                    step: 1
                ) { next, value in
                    next.charactersPerLine = Int(value.rounded())
                }
                displaySlider(
                    title: "每页行数",
                    value: Double(viewModel.displaySettings.linesPerPage),
                    range: 6...40,
                    step: 1
                ) { next, value in
                    next.linesPerPage = Int(value.rounded())
                }
                Toggle("显示章节标题", isOn: Binding(
                    get: { viewModel.displaySettings.showsTitle },
                    set: { value in
                        updateDisplaySettings { $0.showsTitle = value }
                    }
                ))
                Picker("标题位置", selection: Binding(
                    get: { viewModel.displaySettings.titleAlignment },
                    set: { value in
                        updateDisplaySettings {
                            $0.titleAlignment = value
                            $0.showsTitle = true
                        }
                    }
                )) {
                    ForEach(ReaderTitleAlignmentStyle.allCases, id: \.self) { alignment in
                        Text(titleAlignmentTitle(alignment)).tag(alignment)
                    }
                }
                .disabled(!viewModel.displaySettings.showsTitle)
                displaySlider(
                    title: "标题字号增量",
                    value: viewModel.displaySettings.titleSize,
                    range: 0...20,
                    step: 1
                ) { next, value in
                    next.titleSize = value
                }
                .disabled(!viewModel.displaySettings.showsTitle)
                displaySlider(
                    title: "标题上间距",
                    value: viewModel.displaySettings.titleTopSpacing,
                    range: 0...100,
                    step: 1
                ) { next, value in
                    next.titleTopSpacing = value
                }
                .disabled(!viewModel.displaySettings.showsTitle)
                displaySlider(
                    title: "标题下间距",
                    value: viewModel.displaySettings.titleBottomSpacing,
                    range: 0...100,
                    step: 1
                ) { next, value in
                    next.titleBottomSpacing = value
                }
                .disabled(!viewModel.displaySettings.showsTitle)
            }

            Section("页眉页脚") {
                Menu {
                    ForEach(ReaderTipHeaderMode.allCases, id: \.self) { mode in
                        Button {
                            updateTipSettings { $0.headerMode = mode }
                        } label: {
                            Label(headerModeTitle(mode), systemImage: tipSettings.headerMode == mode ? "checkmark.circle.fill" : "circle")
                        }
                    }
                } label: {
                    HStack {
                        Text("页眉")
                        Spacer()
                        Text(headerModeTitle(tipSettings.headerMode))
                            .foregroundStyle(.secondary)
                    }
                }

                Menu {
                    ForEach(ReaderTipFooterMode.allCases, id: \.self) { mode in
                        Button {
                            updateTipSettings { $0.footerMode = mode }
                        } label: {
                            Label(footerModeTitle(mode), systemImage: tipSettings.footerMode == mode ? "checkmark.circle.fill" : "circle")
                        }
                    }
                } label: {
                    HStack {
                        Text("页脚")
                        Spacer()
                        Text(footerModeTitle(tipSettings.footerMode))
                            .foregroundStyle(.secondary)
                    }
                }

                ForEach(ReaderTipPosition.allCases, id: \.self) { position in
                    Menu {
                        ForEach(ReaderTipItem.allCases, id: \.self) { item in
                            Button {
                                updateTipItem(item, for: position)
                            } label: {
                                Label(tipItemTitle(item), systemImage: tipItemIcon(item))
                            }
                        }
                    } label: {
                        HStack {
                            Text(tipPositionTitle(position))
                            Spacer()
                            Label(tipItemTitle(tipSettings[position]), systemImage: tipItemIcon(tipSettings[position]))
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Toggle("页眉分隔线", isOn: Binding(
                    get: { tipSettings.showHeaderLine },
                    set: { value in
                        updateTipSettings { $0.showHeaderLine = value }
                    }
                ))

                Toggle("页脚分隔线", isOn: Binding(
                    get: { tipSettings.showFooterLine },
                    set: { value in
                        updateTipSettings { $0.showFooterLine = value }
                    }
                ))

                Menu {
                    Button {
                        updateTipSettings { $0.tipColor = 0 }
                    } label: {
                        Label("跟随正文", systemImage: tipSettings.tipColor == 0 ? "checkmark.circle.fill" : "circle")
                    }
                } label: {
                    HStack {
                        Text("提示文字颜色")
                        Spacer()
                        Text(tipColorTitle(tipSettings.tipColor))
                            .foregroundStyle(.secondary)
                    }
                }

                ColorPicker("自定义提示文字颜色", selection: tipTextColorBinding(), supportsOpacity: false)

                Menu {
                    Button {
                        updateTipSettings { $0.tipDividerColor = -1 }
                    } label: {
                        Label("默认分隔线", systemImage: tipSettings.tipDividerColor == -1 ? "checkmark.circle.fill" : "circle")
                    }
                    Button {
                        updateTipSettings { $0.tipDividerColor = 0 }
                    } label: {
                        Label("跟随正文", systemImage: tipSettings.tipDividerColor == 0 ? "checkmark.circle.fill" : "circle")
                    }
                } label: {
                    HStack {
                        Text("分隔线颜色")
                        Spacer()
                        Text(tipDividerColorTitle(tipSettings.tipDividerColor))
                            .foregroundStyle(.secondary)
                    }
                }

                ColorPicker("自定义分隔线颜色", selection: tipDividerColorBinding(), supportsOpacity: false)

                tipSlider(
                    title: "页眉上边距",
                    value: tipSettings.headerPaddingTop
                ) { settings, value in
                    settings.headerPaddingTop = value
                }
                tipSlider(
                    title: "页眉下边距",
                    value: tipSettings.headerPaddingBottom
                ) { settings, value in
                    settings.headerPaddingBottom = value
                }
                tipSlider(
                    title: "页眉左边距",
                    value: tipSettings.headerPaddingLeading
                ) { settings, value in
                    settings.headerPaddingLeading = value
                }
                tipSlider(
                    title: "页眉右边距",
                    value: tipSettings.headerPaddingTrailing
                ) { settings, value in
                    settings.headerPaddingTrailing = value
                }
                tipSlider(
                    title: "页脚上边距",
                    value: tipSettings.footerPaddingTop
                ) { settings, value in
                    settings.footerPaddingTop = value
                }
                tipSlider(
                    title: "页脚下边距",
                    value: tipSettings.footerPaddingBottom
                ) { settings, value in
                    settings.footerPaddingBottom = value
                }
                tipSlider(
                    title: "页脚左边距",
                    value: tipSettings.footerPaddingLeading
                ) { settings, value in
                    settings.footerPaddingLeading = value
                }
                tipSlider(
                    title: "页脚右边距",
                    value: tipSettings.footerPaddingTrailing
                ) { settings, value in
                    settings.footerPaddingTrailing = value
                }

                Button {
                    updateTipSettings { $0 = .androidDefault }
                } label: {
                    Label("恢复安卓默认", systemImage: "arrow.counterclockwise")
                }
            }
        }
    }

    var pageTurnPanel: some View {
        List {
            Section("本书翻页动画") {
                ForEach(ReaderBookPageAnimation.allCases, id: \.self) { animation in
                    Button {
                        updateBookPageAnimation(animation)
                    } label: {
                        Label(
                            pageAnimationTitle(animation),
                            systemImage: bookPageAnimation == animation ? "checkmark.circle.fill" : pageAnimationIcon(animation)
                        )
                    }
                }
            }

            Section("默认翻页动画") {
                ForEach(Self.defaultPageAnimationOptions, id: \.self) { animation in
                    Button {
                        updateDefaultPageAnimation(animation)
                    } label: {
                        Label(
                            pageAnimationTitle(animation),
                            systemImage: defaultPageAnimation == animation ? "checkmark.circle.fill" : pageAnimationIcon(animation)
                        )
                    }
                }
            }

            Section("双页") {
                Picker("平板/横屏双页", selection: Binding(
                    get: { doublePageMode },
                    set: { updateDoublePageMode($0) }
                )) {
                    ForEach(ReaderDoublePageMode.allCases, id: \.self) { mode in
                        Text(doublePageModeTitle(mode)).tag(mode)
                    }
                }
            }

            Section("滚动模式") {
                Toggle("滚动翻页无动画", isOn: Binding(
                    get: { noAnimScrollPage },
                    set: { value in
                        noAnimScrollPage = value
                        persistInteractionSettings()
                    }
                ))
            }

            Section("进度条") {
                ForEach(ReaderProgressBarBehavior.allCases, id: \.self) { behavior in
                    Button {
                        progressBarBehavior = behavior
                        pendingChapterProgressIndex = nil
                        persistInteractionSettings()
                    } label: {
                        Label(
                            progressBarBehaviorTitle(behavior),
                            systemImage: progressBarBehavior == behavior ? "checkmark.circle.fill" : progressBarBehaviorIcon(behavior)
                        )
                    }
                }
            }

            Section("自动翻页") {
                Toggle("启用自动翻页", isOn: Binding(
                    get: { autoPageEnabled },
                    set: { enabled in
                        setAutoPageEnabled(enabled)
                    }
                ))
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("间隔")
                        Spacer()
                        Text("\(Int(autoPageInterval.rounded())) 秒")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: Binding(
                        get: { autoPageInterval },
                        set: { value in
                            updateAutoPageInterval(value)
                        }
                    ), in: 1...30, step: 1)
                }
            }

            Section("按键和滚轮") {
                Toggle("鼠标滚轮翻页", isOn: Binding(
                    get: { mouseWheelPageEnabled },
                    set: { value in
                        mouseWheelPageEnabled = value
                        persistInteractionSettings()
                    }
                ))
                Toggle("音量键翻页", isOn: Binding(
                    get: { volumeKeyPageEnabled },
                    set: { value in
                        volumeKeyPageEnabled = value
                        persistInteractionSettings()
                    }
                ))
                Toggle("朗读中允许音量键翻页", isOn: Binding(
                    get: { volumeKeyPageDuringReadAloud },
                    set: { value in
                        volumeKeyPageDuringReadAloud = value
                        persistInteractionSettings()
                    }
                ))
                .disabled(!volumeKeyPageEnabled)
                Toggle("长按按键连续翻页", isOn: Binding(
                    get: { keyPageOnLongPress },
                    set: { value in
                        keyPageOnLongPress = value
                        persistInteractionSettings()
                    }
                ))
                TextField("上一页键：ArrowLeft,PageUp", text: Binding(
                    get: { customPreviousPageKeys },
                    set: { value in
                        customPreviousPageKeys = value
                        persistInteractionSettings()
                    }
                ))
                .readerShortcutKeyInputStyle()
                TextField("下一页键：ArrowRight,PageDown,Space", text: Binding(
                    get: { customNextPageKeys },
                    set: { value in
                        customNextPageKeys = value
                        persistInteractionSettings()
                    }
                ))
                .readerShortcutKeyInputStyle()
                Toggle("禁用返回键", isOn: Binding(
                    get: { disableReturnKey },
                    set: { value in
                        disableReturnKey = value
                        persistInteractionSettings()
                    }
                ))
            }

            Section("触控") {
                Stepper(value: Binding(
                    get: { pageTouchSlop },
                    set: { value in
                        pageTouchSlop = value
                        persistInteractionSettings()
                    }
                ), in: 0...9_999, step: 1) {
                    LabeledContent("滑动距离") {
                        Text(pageTouchSlop == 0 ? "默认" : "\(pageTouchSlop)")
                            .foregroundStyle(.secondary)
                    }
                }

                Stepper(value: Binding(
                    get: { pageTouchClick },
                    set: { value in
                        pageTouchClick = value
                        persistInteractionSettings()
                    }
                ), in: 0...399, step: 1) {
                    LabeledContent("边缘点击内缩") {
                        Text("\(pageTouchClick)")
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("点击区域") {
                ForEach(ReaderTapZone.allCases, id: \.self) { zone in
                    Menu {
                        ForEach(ReaderTapAction.allCases, id: \.self) { action in
                            Button {
                                self.updateTapAction(action, for: zone)
                            } label: {
                                Label(self.tapActionTitle(action), systemImage: self.tapActionIcon(action))
                            }
                        }
                    } label: {
                        HStack {
                            Text(self.tapZoneTitle(zone))
                            Spacer()
                            Label(self.tapActionTitle(tapActions[zone]), systemImage: self.tapActionIcon(tapActions[zone]))
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Button {
                    tapActions = .androidDefault
                    persistInteractionSettings()
                } label: {
                    Label("恢复默认", systemImage: "arrow.counterclockwise")
                }
            }
        }
    }

    var morePanel: some View {
        Form {
            if bookInfo != nil {
                Section("书籍") {
                    Button {
                        activePanel = .bookInfo
                    } label: {
                        Label("书籍信息", systemImage: "book")
                    }
                }
            }

            Section("亮度") {
                Toggle("显示亮度调节", isOn: Binding(
                    get: { showBrightnessView },
                    set: { value in
                        showBrightnessView = value
                        if !value {
                            brightnessFollowsSystem = true
                        }
                        applyScreenBrightnessPreference()
                        persistInteractionSettings()
                    }
                ))
                if showBrightnessView {
                    Toggle("跟随系统亮度", isOn: Binding(
                        get: { brightnessFollowsSystem },
                        set: { followsSystem in
                            brightnessFollowsSystem = followsSystem
                            applyScreenBrightnessPreference()
                            persistInteractionSettings()
                        }
                    ))
                    Slider(value: Binding(
                        get: { brightness },
                        set: { value in
                            brightness = value
                            if !brightnessFollowsSystem {
                                ReaderScreenBrightness.set(value)
                            }
                            persistInteractionSettings()
                        }
                    ), in: 0.004...1)
                    .disabled(brightnessFollowsSystem)
                    Toggle("亮度条靠右", isOn: Binding(
                        get: { brightnessViewOnTrailing },
                        set: { value in
                            brightnessViewOnTrailing = value
                            persistInteractionSettings()
                        }
                    ))
                }
            }

            Section("沉浸阅读") {
                Picker("屏幕方向", selection: Binding(
                    get: { screenOrientation },
                    set: { value in
                        screenOrientation = value
                        persistInteractionSettings()
                    }
                )) {
                    ForEach(ReaderScreenOrientation.allCases, id: \.self) { orientation in
                        Text(self.screenOrientationTitle(orientation)).tag(orientation)
                    }
                }
                Toggle("隐藏状态栏", isOn: Binding(
                    get: { hideStatusBar },
                    set: { value in
                        hideStatusBar = value
                        persistInteractionSettings()
                    }
                ))
                Toggle("隐藏底部系统栏", isOn: Binding(
                    get: { hideNavigationBar },
                    set: { value in
                        hideNavigationBar = value
                        persistInteractionSettings()
                    }
                ))
                Toggle("扩展到刘海", isOn: Binding(
                    get: { readBodyToDisplayCutout },
                    set: { value in
                        readBodyToDisplayCutout = value
                        persistInteractionSettings()
                    }
                ))
                Toggle("避让异形屏区域", isOn: Binding(
                    get: { paddingDisplayCutouts },
                    set: { value in
                        paddingDisplayCutouts = value
                        persistInteractionSettings()
                    }
                ))
                Toggle("菜单跟随页面样式", isOn: Binding(
                    get: { readBarStyleFollowPage },
                    set: { value in
                        readBarStyleFollowPage = value
                        persistInteractionSettings()
                    }
                ))
                Toggle("显示顶部附加信息", isOn: Binding(
                    get: { showReadTitleAddition },
                    set: { value in
                        showReadTitleAddition = value
                        persistInteractionSettings()
                    }
                ))
                Picker("保持亮屏", selection: Binding(
                    get: { keepLightSeconds },
                    set: { value in
                        keepLightSeconds = value
                        refreshScreenIdleTimer()
                        persistInteractionSettings()
                    }
                )) {
                    ForEach(Self.keepLightOptions, id: \.self) { seconds in
                        Text(keepLightTitle(seconds)).tag(seconds)
                    }
                }
            }

            if sourceActionInfo != nil
                || showsCustomButton
                || onChangeBookSource != nil
                || onRestoreBookSource != nil
                || onAutoSourceSwitchEnabledChange != nil {
                Section("书源") {
                    if let onAutoSourceSwitchEnabledChange {
                        Toggle("阅读失败自动换源", isOn: Binding(
                            get: { autoSourceSwitchEnabled },
                            set: { onAutoSourceSwitchEnabledChange($0) }
                        ))
                    }

                    if sourceActionInfo != nil {
                        Button {
                            activePanel = .sourceActions
                        } label: {
                            Label("书源操作", systemImage: "books.vertical")
                        }
                    }

                    if let onChangeBookSource {
                        Button {
                            activePanel = nil
                            onChangeBookSource()
                        } label: {
                            if isChangingBookSource {
                                Label("整本换源", systemImage: "hourglass")
                            } else {
                                Label("整本换源", systemImage: "arrow.triangle.2.circlepath")
                            }
                        }
                        .disabled(isChangingBookSource || isChangingChapterSource || isRefreshingReaderContent)
                    }

                    if let onRestoreBookSource {
                        Button {
                            activePanel = nil
                            onRestoreBookSource()
                        } label: {
                            if isRestoringBookSource {
                                Label("还源", systemImage: "hourglass")
                            } else {
                                Label("还源", systemImage: "arrow.uturn.backward")
                            }
                        }
                        .disabled(isRestoringBookSource || isChangingBookSource || isChangingChapterSource || isRefreshingReaderContent)
                    }

                    if let onCustomButton {
                        Button {
                            activePanel = nil
                            onCustomButton()
                        } label: {
                            Label("自定义按钮", systemImage: "wand.and.stars")
                        }
                        if let onLongCustomButton {
                            Button {
                                activePanel = nil
                                onLongCustomButton()
                            } label: {
                                Label("长按自定义按钮", systemImage: "hand.tap")
                            }
                        }
                    }
                }
            }

            if onChangeChapterSource != nil
                || onRefreshCurrentChapter != nil
                || onRefreshRemainingChapters != nil
                || onRefreshAllChapters != nil
                || onUpdateChapterList != nil
                || onRebuildTextTocRule != nil
                || onSetLocalTextCharset != nil
                || onCacheChapterRange != nil
                || currentChapterLink != nil {
                Section("章节") {
                    if currentChapterLink != nil {
                        Button {
                            activePanel = .currentChapterLink
                        } label: {
                            Label("章节链接", systemImage: "link")
                        }
                    }

                    if let onChangeChapterSource {
                        Button {
                            activePanel = nil
                            onChangeChapterSource()
                        } label: {
                            if isChangingChapterSource {
                                Label("单章换源", systemImage: "hourglass")
                            } else {
                                Label("单章换源", systemImage: "arrow.triangle.2.circlepath")
                            }
                        }
                        .disabled(isChangingChapterSource || isRefreshingReaderContent)
                    }

                    if let onRefreshCurrentChapter {
                        Button {
                            activePanel = nil
                            onRefreshCurrentChapter()
                        } label: {
                            if isRefreshingReaderContent {
                                Label("刷新本章", systemImage: "hourglass")
                            } else {
                                Label("刷新本章", systemImage: "arrow.clockwise")
                            }
                        }
                        .disabled(isRefreshingReaderContent || isChapterNavigationBusy)
                    }

                    if let onRefreshRemainingChapters {
                        Button {
                            activePanel = nil
                            onRefreshRemainingChapters()
                        } label: {
                            if isRefreshingReaderContent {
                                Label("刷新后续章节", systemImage: "hourglass")
                            } else {
                                Label("刷新后续章节", systemImage: "arrow.clockwise.circle")
                            }
                        }
                        .disabled(isRefreshingReaderContent || isChapterNavigationBusy)
                    }

                    if let onRefreshAllChapters {
                        Button {
                            activePanel = nil
                            onRefreshAllChapters()
                        } label: {
                            if isRefreshingReaderContent {
                                Label("刷新全部章节", systemImage: "hourglass")
                            } else {
                                Label("刷新全部章节", systemImage: "arrow.triangle.2.circlepath.circle")
                            }
                        }
                        .disabled(isRefreshingReaderContent || isChapterNavigationBusy)
                    }

                    if let onUpdateChapterList {
                        Button {
                            activePanel = nil
                            onUpdateChapterList()
                        } label: {
                            if isRefreshingReaderContent {
                                Label("更新目录", systemImage: "hourglass")
                            } else {
                                Label("更新目录", systemImage: "list.bullet.rectangle")
                            }
                        }
                        .disabled(isRefreshingReaderContent || isChapterNavigationBusy)
                    }

                    if let onRebuildTextTocRule {
                        Button {
                            activePanel = nil
                            onRebuildTextTocRule()
                        } label: {
                            if isRefreshingReaderContent {
                                Label("TXT目录规则", systemImage: "hourglass")
                            } else {
                                Label("TXT目录规则", systemImage: "text.badge.checkmark")
                            }
                        }
                        .disabled(isRefreshingReaderContent || isChapterNavigationBusy)
                    }

                    if onSetLocalTextCharset != nil {
                        Button {
                            prepareLocalTextCharsetPanel()
                            activePanel = .localTextCharset
                        } label: {
                            if isRefreshingReaderContent {
                                Label("设置编码", systemImage: "hourglass")
                            } else {
                                Label("设置编码", systemImage: "textformat")
                            }
                        }
                        .disabled(isRefreshingReaderContent || isChapterNavigationBusy)
                    }

                    if onCacheChapterRange != nil {
                        Button {
                            prepareOfflineCachePanel()
                            activePanel = .offlineCache
                        } label: {
                            if isChapterCacheEnqueueing {
                                Label("离线缓存", systemImage: "hourglass")
                            } else {
                                Label("离线缓存", systemImage: "tray.and.arrow.down")
                            }
                        }
                        .disabled(isChapterCacheEnqueueing || chapters.isEmpty || isChapterNavigationBusy)
                    }
                }
            }

            Section("朗读") {
                Button {
                    activePanel = nil
                    toggleReadAloud()
                } label: {
                    Label(readAloudPrimaryTitle, systemImage: readAloudIcon)
                }

                Button {
                    activePanel = .readAloud
                } label: {
                    Label("朗读设置", systemImage: "slider.horizontal.3")
                }
            }

            if onAddBookmark != nil
                || onSaveEditedContent != nil
                || onSimulatedReadingSettingsChange != nil
                || onShowReaderLog != nil {
                Section("阅读") {
                    if let onAddBookmark {
                        Button {
                            activePanel = nil
                            openBookmarkEditor(draft: onAddBookmark())
                        } label: {
                            Label("添加书签", systemImage: "bookmark")
                        }
                        Button {
                            activePanel = .bookmarks
                        } label: {
                            Label("查看书签", systemImage: "bookmark.square")
                        }
                    }
                    Button {
                        let content = viewModel.reverseContentLines()
                        onSaveEditedContent?(content)
                        activePanel = nil
                    } label: {
                        Label("反转本章正文", systemImage: "arrow.up.arrow.down")
                    }
                    .disabled(onSaveEditedContent == nil)

                    if onSimulatedReadingSettingsChange != nil {
                        Button {
                            prepareSimulatedReadingPanel()
                            activePanel = .simulatedReading
                        } label: {
                            Label(
                                "模拟追读",
                                systemImage: simulatedReadingSettings.isEnabled ? "calendar.badge.clock" : "calendar"
                            )
                        }
                    }

                    if let onShowReaderLog {
                        Button {
                            activePanel = nil
                            onShowReaderLog()
                        } label: {
                            Label("查看日志", systemImage: "waveform.path.ecg")
                        }
                    }

                }
            }

            Section("帮助") {
                Button {
                    activePanel = .help
                } label: {
                    Label("帮助", systemImage: "questionmark.circle")
                }
            }

            if onRestoreProgress != nil || onCoverProgress != nil || onSyncProgress != nil {
                Section("进度") {
                    if let onRestoreProgress {
                        Button {
                            activePanel = nil
                            onRestoreProgress()
                        } label: {
                            Label("获取进度", systemImage: "arrow.down.circle")
                        }
                    }

                    if let onCoverProgress {
                        Button {
                            activePanel = nil
                            onCoverProgress()
                        } label: {
                            Label("覆盖进度", systemImage: "arrow.up.circle")
                        }
                    } else if let onSyncProgress {
                        Button {
                            activePanel = nil
                            onSyncProgress()
                        } label: {
                            Label("同步进度", systemImage: "arrow.triangle.2.circlepath")
                        }
                    }
                }
            }

            Section("正文显示") {
                Picker("图片样式", selection: Binding(
                    get: { imageStyle },
                    set: { updateImageStyle($0) }
                )) {
                    ForEach(ReaderImageStyle.allCases, id: \.self) { style in
                        Text(imageStyleTitle(style)).tag(style)
                    }
                }
                .pickerStyle(.segmented)

                Picker("点击图片方式", selection: Binding(
                    get: { imageClickMode },
                    set: { updateImageClickMode($0) }
                )) {
                    ForEach(ReaderImageClickMode.allCases, id: \.self) { mode in
                        Text(imageClickModeTitle(mode)).tag(mode)
                    }
                }

                Toggle("移除重复标题", isOn: Binding(
                    get: { viewModel.removesDuplicateChapterTitle },
                    set: { value in
                        viewModel.updateDuplicateChapterTitleRemoval(enabled: value)
                    }
                ))
                Toggle("允许选中文字", isOn: Binding(
                    get: { textSelectionEnabled },
                    set: { value in
                        updateTextSelectionEnabled(value)
                    }
                ))
                Toggle("展开选文菜单", isOn: Binding(
                    get: { expandTextMenu },
                    set: { value in
                        expandTextMenu = value
                        if !value {
                            textSelectionMenuShowsMore = false
                        }
                        persistInteractionSettings()
                    }
                ))
                .disabled(!textSelectionEnabled)
                Picker("选文朗读", selection: Binding(
                    get: { contentSelectSpeakMode },
                    set: { updateContentSelectSpeakMode($0) }
                )) {
                    ForEach(ReaderContentSelectSpeakMode.allCases, id: \.self) { mode in
                        Text(contentSelectSpeakModeTitle(mode)).tag(mode)
                    }
                }
                .disabled(!textSelectionEnabled)
                Toggle("重新分段", isOn: Binding(
                    get: { viewModel.reSegmentsContent },
                    set: { value in
                        viewModel.updateContentResegmentation(enabled: value)
                        onContentResegmentChange?(value)
                    }
                ))
                Toggle("启用绘制优化", isOn: Binding(
                    get: { optimizeRender },
                    set: { value in
                        optimizeRender = value
                        persistInteractionSettings()
                    }
                ))
                Toggle("适配特殊样式", isOn: Binding(
                    get: { viewModel.displaySettings.adaptsSpecialStyle },
                    set: { value in
                        updateDisplaySettings { $0.adaptsSpecialStyle = value }
                    }
                ))
                Toggle("正文两端对齐", isOn: Binding(
                    get: { viewModel.displaySettings.textFullJustify },
                    set: { value in
                        updateDisplaySettings { $0.textFullJustify = value }
                    }
                ))
                Toggle("正文底部对齐", isOn: Binding(
                    get: { viewModel.displaySettings.textBottomJustify },
                    set: { value in
                        updateDisplaySettings { $0.textBottomJustify = value }
                    }
                ))
                Toggle("中文排版", isOn: Binding(
                    get: { viewModel.displaySettings.useZhLayout },
                    set: { value in
                        updateDisplaySettings { $0.useZhLayout = value }
                    }
                ))
                Toggle("去除 ruby 注音", isOn: Binding(
                    get: { viewModel.displaySettings.removesRubyAnnotations },
                    set: { value in
                        updateDisplaySettings { $0.removesRubyAnnotations = value }
                    }
                ))
                Toggle("去除 H 标题标签", isOn: Binding(
                    get: { viewModel.displaySettings.removesHeadingTags },
                    set: { value in
                        updateDisplaySettings { $0.removesHeadingTags = value }
                    }
                ))
            }

            Section("净化替换") {
                Button {
                    activePanel = .replaces
                } label: {
                    Label("净化替换", systemImage: "wand.and.stars")
                }

                Button {
                    openQuickReplaceRule(pattern: viewModel.currentPage.text)
                } label: {
                    Label("用当前页创建规则", systemImage: "plus.square.on.square")
                }
                .disabled(onCreateReplaceRule == nil)
            }

            if onSaveEditedContent != nil {
                Section("正文") {
                    Button {
                        openContentEditor()
                    } label: {
                        Label("编辑正文", systemImage: "square.and.pencil")
                    }
                }
            }
        }
    }

    var readerHelpPanel: some View {
        let document = ReaderReadMenuHelp.document
        return List {
            ForEach(document.sections) { section in
                Section(section.title) {
                    ForEach(section.items) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.title)
                                .foregroundStyle(.primary)
                            Text(item.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
    }

    func displaySlider(
        title: String,
        value: Double,
        range: ClosedRange<Double>,
        step: Double,
        valueText: @escaping (Double) -> String = { "\(Int($0.rounded()))" },
        update: @escaping (inout ReaderDisplaySettings, Double) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                Spacer()
                Text(valueText(value))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Slider(value: Binding(
                get: { value },
                set: { newValue in
                    updateDisplaySettings { settings in
                        update(&settings, newValue)
                    }
                }
            ), in: range, step: step)
        }
    }

    func tipSlider(
        title: String,
        value: Double,
        range: ClosedRange<Double> = 0...100,
        step: Double = 1,
        valueText: @escaping (Double) -> String = { "\(Int($0.rounded()))" },
        update: @escaping (inout ReaderTipSettings, Double) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                Spacer()
                Text(valueText(value))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Slider(value: Binding(
                get: { value },
                set: { newValue in
                    updateTipSettings { settings in
                        update(&settings, newValue)
                    }
                }
            ), in: range, step: step)
        }
    }

    func displayColorBinding(_ keyPath: WritableKeyPath<ReaderDisplaySettings, String>) -> Binding<Color> {
        Binding(
            get: {
                ReaderColor.color(viewModel.displaySettings[keyPath: keyPath])
            },
            set: { color in
                guard let hex = ReaderColor.hexString(from: color) else {
                    return
                }
                updateDisplaySettings { $0[keyPath: keyPath] = hex }
            }
        )
    }

    var readerBackgroundColor: Color {
        guard readerBackgroundImageSource == nil else {
            return .clear
        }
        return readerBackgroundBaseColor
    }

    var readerPageCurlBackground: ReaderPageCurlBackground {
        let resolved = readerResolvedPageBackground
        return ReaderPageCurlBackground(
            baseColor: readerBackgroundBaseColor,
            baseColorHex: readerBackgroundBaseColorHex,
            isDark: readerBackgroundBaseColorIsDark,
            imageSource: resolved.imageSource,
            imageRemoteURL: resolved.imageSource.flatMap { readerBackgroundRemoteURL(from: $0) },
            imageOpacity: resolved.imageOpacity,
            imageBlur: resolved.imageBlur,
            cacheKey: readerPageBackgroundCacheKey
        )
    }

    var readerPageBackgroundCacheKey: String {
        ReaderBackgroundMeanColorSampler.pageBackingCacheKey(for: readerResolvedPageBackground)
    }

    @ViewBuilder
    var readerResolvedBackgroundLayer: some View {
        readerResolvedPageBackgroundLayer
            .ignoresSafeArea()
    }

    @ViewBuilder
    var readerResolvedPageBackgroundLayer: some View {
        ReaderPageCurlBackgroundLayer(background: readerPageCurlBackground)
    }

    var readerBackgroundImageSource: String? {
        readerResolvedPageBackground.imageSource
    }

    func readerBackgroundRemoteURL(from source: String) -> URL? {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = ReaderChapterLink.webURL(from: trimmed, bases: [currentBookURL])
            ?? URL(string: ReaderChapterLink.cleanedWebURLString(trimmed))
        guard let url,
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        return url
    }

    var readerBackgroundBaseColor: Color {
        ReaderColor.opaqueColor(
            readerBackgroundBaseColorHex,
            fallback: readerBackgroundFallbackColor
        )
    }

    var readerBackgroundBaseColorHex: String {
        ReaderBackgroundMeanColorSampler.pageBackingColorHex(for: readerResolvedPageBackground)
    }

    var readerBackgroundBaseColorIsDark: Bool {
        ReaderBackgroundMeanColorSampler.pageBackingIsDark(for: readerResolvedPageBackground)
    }

    var readerBackgroundFallbackColor: Color {
        let colorFallback = readerBackgroundBaseColorIsDark
            ? Color.black
            : Color(red: 0.95, green: 0.93, blue: 0.87)
        return ReaderColor.color(
            readerBackgroundFallbackColorHex,
            fallback: colorFallback
        )
    }

    var readerBackgroundFallbackColorHex: String {
        ReaderPageBackgroundResolver.fallbackBackgroundColorHex(for: viewModel.displaySettings)
    }

    var readerResolvedPageBackground: ReaderResolvedPageBackground {
        ReaderPageBackgroundResolver.resolve(settings: viewModel.displaySettings)
    }

    func tipTextColorBinding() -> Binding<Color> {
        Binding(
            get: {
                tipSettings.tipColor == 0
                    ? ReaderColor.color(viewModel.displaySettings.textColorHex)
                    : ReaderColor.androidColor(tipSettings.tipColor)
            },
            set: { color in
                guard let androidColor = ReaderColor.androidColorInt(from: color) else {
                    return
                }
                updateTipSettings { $0.tipColor = androidColor }
            }
        )
    }

    func tipDividerColorBinding() -> Binding<Color> {
        Binding(
            get: {
                switch tipSettings.tipDividerColor {
                case -1:
                    return ReaderColor.androidColor(0x66666666)
                case 0:
                    return ReaderColor.color(viewModel.displaySettings.textColorHex)
                default:
                    return ReaderColor.androidColor(tipSettings.tipDividerColor)
                }
            },
            set: { color in
                guard let androidColor = ReaderColor.androidColorInt(from: color) else {
                    return
                }
                updateTipSettings { $0.tipDividerColor = androidColor }
            }
        )
    }

    func tipColorTitle(_ value: Int) -> String {
        value == 0 ? "跟随正文" : ReaderColor.androidHexString(value)
    }

    func tipDividerColorTitle(_ value: Int) -> String {
        switch value {
        case -1:
            return "默认分隔线"
        case 0:
            return "跟随正文"
        default:
            return ReaderColor.androidHexString(value)
        }
    }

    func themeButton(title: String, text: String, background: String, accent: String? = nil) -> some View {
        themeButton(
            title: title,
            variant: ReaderDisplayThemeVariant(
                textColorHex: text,
                textAccentColorHex: accent ?? viewModel.displaySettings.textAccentColorHex,
                backgroundColorHex: background
            )
        )
    }

    func themeButton(title: String, variant: ReaderDisplayThemeVariant) -> some View {
        Button {
            updateDisplaySettings { settings in
                settings = settings.applyingThemeVariant(variant)
            }
        } label: {
            VStack(spacing: 6) {
                Circle()
                    .fill(ReaderColor.color(variant.backgroundColorHex))
                    .overlay(Circle().stroke(ReaderColor.color(variant.textColorHex), lineWidth: 2))
                    .frame(width: 34, height: 34)
                Text(title)
                    .font(.caption2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    func readerAppearancePresetButton(_ appearance: ReaderAppearanceEnvelope) -> some View {
        let settings = readerAppearancePresetSettings(appearance)
        let isSelected = settings == viewModel.displaySettings
        let backgroundSource = readerAppearancePreviewBackgroundSource(settings)
        return Button {
            applyReaderAppearancePreset(appearance)
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(ReaderColor.color(settings.backgroundColorHex))
                    if let backgroundSource {
                        ReaderBackgroundImageLayer(
                            source: backgroundSource,
                            remoteURL: readerBackgroundRemoteURL(from: backgroundSource),
                            blurRadius: settings.backgroundBlur
                        )
                        .opacity(settings.backgroundAlpha)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    VStack(spacing: 4) {
                        Text("Aa")
                            .font(.system(size: 16, weight: settings.textWeight == .bold ? .bold : .regular))
                            .foregroundStyle(ReaderColor.color(settings.textColorHex))
                        RoundedRectangle(cornerRadius: 1)
                            .fill(ReaderColor.color(settings.textAccentColorHex))
                            .frame(width: 30, height: 3)
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(
                            isSelected
                                ? ReaderColor.color(settings.textAccentColorHex)
                                : ReaderColor.color(settings.textColorHex).opacity(0.55),
                            lineWidth: isSelected ? 2 : 1
                        )
                )
                .frame(width: 72, height: 52)
                Text(readerAppearancePresetTitle(appearance))
                    .font(.caption2)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(width: 78, height: 28, alignment: .top)
                Text(readerAppearanceKindTitle(appearance.kind))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 84)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(readerAppearanceKindTitle(appearance.kind)) \(readerAppearancePresetTitle(appearance))")
    }

    func readerAppearancePreviewBackgroundSource(_ settings: ReaderDisplaySettings) -> String? {
        guard settings.backgroundType != .color else {
            return nil
        }
        let trimmed = settings.backgroundImage?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    func applyReaderAppearancePreset(_ appearance: ReaderAppearanceEnvelope) {
        let next = readerAppearancePresetSettings(appearance)
        viewModel.updateDisplaySettings(next)
        applyStoredPageTurn(usesEInkTheme: next.usesEInkTheme)
        onDisplaySettingsChange?(next)
    }

    func readerAppearancePresetSettings(_ appearance: ReaderAppearanceEnvelope) -> ReaderDisplaySettings {
        appearance.displaySettings(
            merging: viewModel.displaySettings,
            preservingSharedLayout: true
        )
    }

    func readerAppearancePresetTitle(_ appearance: ReaderAppearanceEnvelope) -> String {
        let title = appearance.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !title.isEmpty {
            return title
        }
        switch appearance.kind {
        case .theme:
            return "未命名主题"
        case .layout:
            return "未命名配置"
        case .font:
            return "未命名字体"
        }
    }

    func readerAppearanceKindTitle(_ kind: ReaderAppearanceKind) -> String {
        switch kind {
        case .theme:
            return "主题"
        case .layout:
            return "阅读配置"
        case .font:
            return "字体"
        }
    }

    func updateDisplaySettings(_ update: (inout ReaderDisplaySettings) -> Void) {
        let wasUsingEInkTheme = viewModel.displaySettings.usesEInkTheme
        var next = viewModel.displaySettings
        update(&next)
        viewModel.updateDisplaySettings(next)
        if next.usesEInkTheme != wasUsingEInkTheme {
            applyStoredPageTurn(usesEInkTheme: next.usesEInkTheme)
        }
        onDisplaySettingsChange?(next)
    }

    func toggleNightTheme() {
        let next = viewModel.displaySettings.togglingNightTheme()
        viewModel.updateDisplaySettings(next)
        applyStoredPageTurn(usesEInkTheme: next.usesEInkTheme)
        onDisplaySettingsChange?(next)
    }

    func toggleEInkTheme() {
        let next = viewModel.displaySettings.togglingEInkTheme()
        viewModel.updateDisplaySettings(next)
        applyStoredPageTurn(usesEInkTheme: next.usesEInkTheme)
        onDisplaySettingsChange?(next)
    }

    func applyReplaceRulesToReader() {
        viewModel.updatePurifyRules(currentReaderReplaceRules, enabled: isReplaceEnabled)
    }

    func toggleReplaceEnabledFromTap() {
        let enabled = !isReplaceEnabled
        viewModel.updatePurifyRules(currentReaderReplaceRules, enabled: enabled)
        onReplaceEnabledChange?(enabled)
    }

    var currentReaderReplaceRules: [ReplaceRule] {
        let bookName = bookInfo?.title
        let origin = bookInfo?.sourceID ?? sourceActionInfo?.sourceID
        return replaceRules.map(\.rule).filter {
            $0.applies(to: "content", bookName: bookName, origin: origin)
        }
    }

    func openContentEditor() {
        editedChapterTitle = currentEditableChapterTitle
        editedContentText = viewModel.sourceContentText
        activePanel = .contentEdit
    }

    var currentEditableChapterTitle: String {
        (currentChapter?.title ?? viewModel.result.chapterTitle ?? viewModel.currentPage.chapterTitle ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var canSaveEditedChapterTitle: Bool {
        guard onSaveEditedChapterTitle != nil else {
            return false
        }
        let normalized = editedChapterTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return !normalized.isEmpty && normalized != currentEditableChapterTitle
    }

    func saveEditedChapterTitleIfNeeded() {
        guard canSaveEditedChapterTitle else {
            return
        }
        saveEditedChapterTitle()
    }

    func saveEditedChapterTitle() {
        let normalized = editedChapterTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else {
            return
        }
        viewModel.renameChapterTitle(normalized)
        onSaveEditedChapterTitle?(normalized)
        editedChapterTitle = normalized
    }

    var contentEditClosePlan: ReaderContentEditClosePlan {
        contentEditClosePolicy.plan(
            draftTitle: editedChapterTitle,
            currentTitle: currentEditableChapterTitle,
            draftContent: editedContentText,
            currentContent: viewModel.sourceContentText,
            canSaveTitle: onSaveEditedChapterTitle != nil,
            canSaveContent: onSaveEditedContent != nil,
            isResetting: skipsNextContentEditAutosave
        )
    }

    func commitContentEdit() {
        let plan = contentEditClosePlan
        if plan.savesTitle {
            saveEditedChapterTitle()
        }
        if plan.savesContent {
            let content = viewModel.replaceContentText(editedContentText)
            onSaveEditedContent?(content)
        }
    }

    func autosaveContentEditIfNeeded() {
        let plan = contentEditClosePlan
        let skipsAutosave = skipsNextContentEditAutosave
        if skipsAutosave {
            skipsNextContentEditAutosave = false
        }
        guard plan.savesAnything else {
            return
        }
        commitContentEdit()
    }

    func openQuickReplaceRule(pattern: String) {
        let normalizedPattern = normalizedReplacePattern(pattern)
        quickReplaceRulePattern = normalizedPattern
        quickReplaceRuleReplacement = ""
        quickReplaceRuleName = defaultReplaceRuleName(pattern: normalizedPattern)
        quickReplaceRuleIsRegex = false
        quickReplaceRuleIsEnabled = true
        activePanel = .quickReplaceRule
    }

    func normalizedReplacePattern(_ text: String) -> String {
        ReaderSelectedTextNormalizer.normalized(text)
    }

    func defaultReplaceRuleName(pattern: String) -> String {
        let singleLine = pattern
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !singleLine.isEmpty else {
            return "阅读页净化"
        }
        return "阅读页净化：" + String(singleLine.prefix(18))
    }

    func makeQuickReplaceRule(includeID: Bool = true) -> ReplaceRule {
        var raw: [String: JSONValue] = [
            "name": .string(quickReplaceRuleName),
            "replaceSummary": .string(quickReplaceRuleName),
            "replaceRule": .string(quickReplaceRulePattern),
            "replacement": .string(quickReplaceRuleReplacement),
            "scopeContent": .bool(true),
            "scopeTitle": .bool(false),
            "enabled": .bool(quickReplaceRuleIsEnabled),
            "isEnabled": .bool(quickReplaceRuleIsEnabled),
            "isRegex": .bool(quickReplaceRuleIsRegex),
            "order": .number(0)
        ]
        if let scope = ReaderQuickReplaceRuleScopeResolver.androidScopeString(
            bookTitle: bookInfo?.title,
            sourceID: bookInfo?.sourceID ?? sourceActionInfo?.sourceID
        ) {
            raw["scope"] = .string(scope)
        }
        if includeID {
            raw["id"] = .string("reader-replace:\(UUID().uuidString)")
        }
        return ReplaceRule(raw: raw)
    }

    func isCurrentChapter(_ chapter: SourceChapter) -> Bool {
        if let left = chapter.url?.trimmingCharacters(in: .whitespacesAndNewlines),
           let right = currentChapter?.url?.trimmingCharacters(in: .whitespacesAndNewlines),
           !left.isEmpty,
           !right.isEmpty {
            return left == right
        }
        if let currentChapter,
           chapter.order >= 0,
           currentChapter.order >= 0 {
            return chapter.order == currentChapter.order
        }
        return chapter.title.trimmingCharacters(in: .whitespacesAndNewlines) == currentChapter?.title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

}
