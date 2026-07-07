import Combine
import Foundation
import ReadSourceEngine
import ReadSpeech
#if canImport(AVFoundation)
import AVFoundation
#endif

public enum ReaderReadAloudScope: String, Codable, CaseIterable, Equatable, Sendable {
    case currentPage
    case chapterFromCurrentPage

    public static func defaultScope(readAloudByPage: Bool) -> ReaderReadAloudScope {
        readAloudByPage ? .currentPage : .chapterFromCurrentPage
    }
}

public enum ReaderReadAloudContinuation: Sendable {
    public static func shouldContinueAfterQueueFinished(
        scope: ReaderReadAloudScope?,
        lastUtteranceID: String?,
        canMoveNextChapter: Bool
    ) -> Bool {
        scope == .chapterFromCurrentPage
            && canMoveNextChapter
            && (lastUtteranceID?.hasPrefix("reader-line:") ?? false)
    }

    public static func shouldResumeAfterChapterNavigation(
        status: SpeechPlaybackStatus,
        scope: ReaderReadAloudScope?
    ) -> Bool {
        scope == .chapterFromCurrentPage && (status == .playing || status == .paused)
    }
}

public enum ReaderReadAloudRemoteNavigationTarget: String, Codable, Equatable, Sendable {
    case paragraph
    case chapter
}

public struct ReaderReadAloudRemoteCommandPolicy: Sendable {
    public init() {}

    public func canStartReadAloud(
        command: SpeechRemoteCommand,
        status: SpeechPlaybackStatus,
        readAloudByMediaButton: Bool
    ) -> Bool {
        command == .play
            && (status == .idle || status == .finished)
            && readAloudByMediaButton
    }

    public func navigationTarget(
        for command: SpeechRemoteCommand,
        mediaButtonPerNext: Bool
    ) -> ReaderReadAloudRemoteNavigationTarget? {
        switch command {
        case .previous, .next:
            return mediaButtonPerNext ? .chapter : .paragraph
        case .play, .pause, .stop, .seekBackward, .seekForward:
            return nil
        }
    }
}

public enum ReaderReadAloudTapToggleDecision: String, Codable, Equatable, Sendable {
    case none
    case pause
    case resume
}

public struct ReaderReadAloudTapTogglePolicy: Sendable {
    public init() {}

    public func decision(for status: SpeechPlaybackStatus) -> ReaderReadAloudTapToggleDecision {
        switch status {
        case .playing:
            return .pause
        case .paused:
            return .resume
        case .idle, .finished:
            return .none
        }
    }
}

public struct ReaderReadAloudParagraphNavigationPolicy: Sendable {
    public init() {}

    public func canNavigate(status: SpeechPlaybackStatus) -> Bool {
        status == .playing || status == .paused
    }
}

public enum ReaderReadAloudStopTrigger: String, Codable, Equatable, Sendable {
    case panel
    case background
}

public struct ReaderReadAloudStopDismissalPolicy: Sendable {
    public init() {}

    public func shouldDismissPanel(trigger: ReaderReadAloudStopTrigger) -> Bool {
        trigger == .panel
    }
}

public struct ReaderReadAloudConfigurationReloadPolicy: Sendable {
    public init() {}

    public func shouldReload(status: SpeechPlaybackStatus) -> Bool {
        status == .playing || status == .paused
    }

    public func startsPaused(afterReloading status: SpeechPlaybackStatus) -> Bool {
        status == .paused
    }
}

public enum ReaderReadAloudInterruptionEvent: Equatable, Sendable {
    case audioFocusGain
    case audioFocusLoss
    case audioFocusEnded
    case audioFocusTransientLoss
    case audioFocusTransientCanDuck
    case phoneRinging
    case phoneIdle
    case phoneOffhook
}

public enum ReaderReadAloudInterruptionDecision: String, Codable, Equatable, Sendable {
    case none
    case pause
    case resume
}

public struct ReaderReadAloudInterruptionState: Codable, Equatable, Sendable {
    public var shouldResumeOnAudioFocusGain: Bool
    public var shouldResumeOnCallIdle: Bool

    public init(
        shouldResumeOnAudioFocusGain: Bool = false,
        shouldResumeOnCallIdle: Bool = false
    ) {
        self.shouldResumeOnAudioFocusGain = shouldResumeOnAudioFocusGain
        self.shouldResumeOnCallIdle = shouldResumeOnCallIdle
    }
}

public struct ReaderReadAloudInterruptionPolicy: Sendable {
    public init() {}

    public func observesPhoneCalls(
        ignoreAudioFocus: Bool,
        pauseReadAloudWhilePhoneCalls: Bool
    ) -> Bool {
        ignoreAudioFocus && pauseReadAloudWhilePhoneCalls
    }

    public func decision(
        for event: ReaderReadAloudInterruptionEvent,
        status: SpeechPlaybackStatus,
        ignoreAudioFocus: Bool,
        pauseReadAloudWhilePhoneCalls: Bool,
        state: inout ReaderReadAloudInterruptionState
    ) -> ReaderReadAloudInterruptionDecision {
        switch event {
        case .audioFocusGain:
            guard !ignoreAudioFocus else {
                return .none
            }
            guard state.shouldResumeOnAudioFocusGain else {
                return .none
            }
            state.shouldResumeOnAudioFocusGain = false
            return .resume
        case .audioFocusLoss:
            guard !ignoreAudioFocus else {
                return .none
            }
            state.shouldResumeOnAudioFocusGain = false
            return status == .playing ? .pause : .none
        case .audioFocusEnded:
            guard !ignoreAudioFocus else {
                return .none
            }
            state.shouldResumeOnAudioFocusGain = false
            return .none
        case .audioFocusTransientLoss:
            guard !ignoreAudioFocus else {
                return .none
            }
            guard status == .playing else {
                return .none
            }
            state.shouldResumeOnAudioFocusGain = true
            return .pause
        case .audioFocusTransientCanDuck:
            return .none
        case .phoneRinging:
            guard observesPhoneCalls(
                ignoreAudioFocus: ignoreAudioFocus,
                pauseReadAloudWhilePhoneCalls: pauseReadAloudWhilePhoneCalls
            ), status == .playing else {
                return .none
            }
            state.shouldResumeOnCallIdle = true
            return .pause
        case .phoneIdle:
            guard observesPhoneCalls(
                ignoreAudioFocus: ignoreAudioFocus,
                pauseReadAloudWhilePhoneCalls: pauseReadAloudWhilePhoneCalls
            ), state.shouldResumeOnCallIdle else {
                return .none
            }
            state.shouldResumeOnCallIdle = false
            return .resume
        case .phoneOffhook:
            return .none
        }
    }
}

public enum ReaderReadAloudTimerPreset: Sendable {
    public static let androidOptions: [Int] = [0, 5, 10, 15, 30, 60, 90, 180]

    public static func title(for minutes: Int) -> String {
        minutes == 0 ? "关闭定时" : "\(minutes) 分钟"
    }
}

public enum ReaderReadAloudRatePolicy: Sendable {
    public static let systemRate = 1.0

    public static func effectiveRate(customRate: Double, followsSystem: Bool) -> Double {
        followsSystem ? systemRate : min(max(customRate, 0.5), 2)
    }
}

public struct ReaderReadAloudTtsAudioPlanner: Sendable {
    public init() {}

    public func activeEngine(in engines: [TtsEngineConfig]) -> TtsEngineConfig? {
        engines.first { engine in
            engine.isEnabled && !engine.urlTemplate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    public func plan(
        engines: [TtsEngineConfig],
        utterances: [SpeechUtterance],
        streamReadAloudAudio: Bool,
        preloadOnlyUtterances: [SpeechUtterance] = []
    ) -> TtsAudioPlaybackPlan? {
        guard let engine = activeEngine(in: engines) else {
            return nil
        }
        let readableUtterances = utterances.filter {
            !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard !readableUtterances.isEmpty else {
            return nil
        }
        return TtsAudioPlaybackPlanner().plan(
            config: engine,
            utterances: readableUtterances,
            streamReadAloudAudio: streamReadAloudAudio,
            preloadOnlyUtterances: preloadOnlyUtterances.filter {
                !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
        )
    }
}

public struct ReaderReadAloudPreloadSegment: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String?
    public var text: String

    public init(id: String, title: String?, text: String) {
        self.id = id
        self.title = title
        self.text = text
    }
}

@MainActor
public final class ReaderReadAloudController: NSObject, ObservableObject {
    @Published public private(set) var queue: SpeechPlaybackQueue
    @Published public private(set) var lastErrorMessage: String?
    @Published public private(set) var currentTtsAudioPlaybackPlan: TtsAudioPlaybackPlan?
    @Published public var config: SystemSpeechConfig
    @Published public private(set) var sleepTimerMinutes: Int

    private var startedAt: Date?
    private let ttsAudioResolver: TtsAudioPlaybackMediaResolver
    #if canImport(AVFoundation)
    private let synthesizer: AVSpeechSynthesizer
    private var audioPlayer: AVPlayer?
    private var audioCompletionObserver: NSObjectProtocol?
    private var audioFailureObserver: NSObjectProtocol?
    private var ttsPlaybackTask: Task<Void, Never>?
    private var ttsPrefetchTask: Task<Void, Never>?
    #endif

    public init(
        config: SystemSpeechConfig = SystemSpeechConfig(languageCode: "zh-CN", rate: 1),
        queue: SpeechPlaybackQueue = SpeechPlaybackQueue(),
        sleepTimerMinutes: Int = 0,
        ttsAudioResolver: TtsAudioPlaybackMediaResolver = TtsAudioPlaybackMediaResolver()
    ) {
        self.config = config
        self.queue = queue
        self.sleepTimerMinutes = Self.clampedSleepTimerMinutes(sleepTimerMinutes)
        self.ttsAudioResolver = ttsAudioResolver
        #if canImport(AVFoundation)
        self.synthesizer = AVSpeechSynthesizer()
        #endif
        super.init()
        #if canImport(AVFoundation)
        self.synthesizer.delegate = self
        #endif
    }

    public var isAvailable: Bool {
        #if canImport(AVFoundation)
        true
        #else
        false
        #endif
    }

    public var status: SpeechPlaybackStatus {
        queue.status
    }

    public var currentUtteranceID: String? {
        queue.currentUtterance?.id
    }

    public var statusTitle: String {
        switch queue.status {
        case .idle:
            return "未开始"
        case .playing:
            return "朗读中"
        case .paused:
            return "已暂停"
        case .finished:
            return "已结束"
        }
    }

    public func play(
        _ utterances: [SpeechUtterance],
        startIndex: Int = 0,
        ttsAudioPlaybackPlan: TtsAudioPlaybackPlan? = nil,
        startsPaused: Bool = false
    ) {
        let readableUtterances = utterances.filter {
            !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard !readableUtterances.isEmpty else {
            currentTtsAudioPlaybackPlan = nil
            lastErrorMessage = "当前页面没有可朗读文本。"
            return
        }

        stopSpeaking()
        queue = SpeechPlaybackQueue(utterances: readableUtterances)
        queue.start(index: startIndex)
        if startsPaused {
            queue.pause()
            startedAt = nil
        } else {
            startedAt = Date()
        }
        currentTtsAudioPlaybackPlan = ttsAudioPlaybackPlan
        lastErrorMessage = nil
        if !startsPaused {
            speakCurrentUtterance()
        }
    }

    public func pause() {
        guard queue.status == .playing else {
            return
        }
        queue.pause()
        #if canImport(AVFoundation)
        if audioPlayer != nil {
            audioPlayer?.pause()
        } else {
            synthesizer.pauseSpeaking(at: .immediate)
        }
        #endif
    }

    public func resume() {
        guard queue.status == .paused else {
            return
        }
        queue.resume()
        #if canImport(AVFoundation)
        if let audioPlayer {
            audioPlayer.play()
        } else if synthesizer.isPaused {
            synthesizer.continueSpeaking()
        } else {
            speakCurrentUtterance()
        }
        #else
        speakCurrentUtterance()
        #endif
    }

    public func stop() {
        stopSpeaking()
        queue.stop()
        currentTtsAudioPlaybackPlan = nil
        startedAt = nil
    }

    public func previous() {
        guard queue.currentUtterance != nil else {
            return
        }
        stopSpeaking()
        queue.previous()
        startedAt = startedAt ?? Date()
        speakCurrentUtterance()
    }

    public func next() {
        guard queue.currentUtterance != nil else {
            return
        }
        stopSpeaking()
        queue.next()
        startedAt = startedAt ?? Date()
        speakCurrentUtterance()
    }

    public func setRate(_ rate: Double) {
        let clampedRate = min(max(rate, 0.5), 2)
        config.rate = clampedRate
        let wasPlaying = queue.status == .playing
        let wasPaused = queue.status == .paused
        let currentIndex = queue.currentIndex
        let utterances = queue.utterances.map { utterance in
            SpeechUtterance(
                id: utterance.id,
                title: utterance.title,
                text: utterance.text,
                voice: utterance.voice,
                speed: clampedRate,
                pitch: utterance.pitch,
                volume: utterance.volume
            )
        }
        guard !utterances.isEmpty else {
            return
        }

        stopSpeaking()
        currentTtsAudioPlaybackPlan = nil
        queue = SpeechPlaybackQueue(utterances: utterances)
        if (wasPlaying || wasPaused), let currentIndex {
            queue.start(index: currentIndex)
        }
        if wasPaused {
            queue.pause()
        } else if wasPlaying {
            speakCurrentUtterance()
        }
    }

    public func setSleepTimerMinutes(_ minutes: Int) {
        sleepTimerMinutes = Self.clampedSleepTimerMinutes(minutes)
    }

    private func stopSpeaking() {
        #if canImport(AVFoundation)
        ttsPlaybackTask?.cancel()
        ttsPlaybackTask = nil
        ttsPrefetchTask?.cancel()
        ttsPrefetchTask = nil
        audioPlayer?.pause()
        audioPlayer = nil
        removeAudioObservers()
        synthesizer.stopSpeaking(at: .immediate)
        #endif
    }

    #if canImport(AVFoundation)
    private func removeAudioObservers() {
        if let audioCompletionObserver {
            NotificationCenter.default.removeObserver(audioCompletionObserver)
            self.audioCompletionObserver = nil
        }
        if let audioFailureObserver {
            NotificationCenter.default.removeObserver(audioFailureObserver)
            self.audioFailureObserver = nil
        }
    }
    #endif

    private func speakCurrentUtterance() {
        guard queue.status == .playing, let utterance = queue.currentUtterance else {
            return
        }

        if let item = currentTtsAudioPlaybackItem(for: utterance) {
            speakCurrentTtsAudio(item)
            return
        }

        #if canImport(AVFoundation)
        let speech = AVSpeechUtterance(string: utterance.text)
        if let voice = utterance.voice, let exactVoice = AVSpeechSynthesisVoice(identifier: voice) {
            speech.voice = exactVoice
        } else if let language = utterance.voice ?? config.languageCode {
            speech.voice = AVSpeechSynthesisVoice(language: language)
        }
        speech.rate = Self.avSpeechRate(for: utterance.speed)
        speech.pitchMultiplier = Float(min(max(utterance.pitch, 0.5), 2))
        speech.volume = Float(min(max(utterance.volume, 0), 1))
        synthesizer.speak(speech)
        #else
        lastErrorMessage = "当前平台不支持系统朗读。"
        queue.stop()
        #endif
    }

    private func currentTtsAudioPlaybackItem(for utterance: SpeechUtterance) -> TtsAudioPlaybackItem? {
        currentTtsAudioPlaybackPlan?.items.first { $0.utteranceID == utterance.id }
    }

    private func speakCurrentTtsAudio(_ item: TtsAudioPlaybackItem) {
        guard let plan = currentTtsAudioPlaybackPlan else {
            return
        }

        #if canImport(AVFoundation)
        ttsPlaybackTask?.cancel()
        removeAudioObservers()
        audioPlayer?.pause()
        audioPlayer = nil
        let mode = plan.mode
        let resolver = ttsAudioResolver
        ttsPlaybackTask = Task { [weak self] in
            guard let self else {
                return
            }
            do {
                let source = try await resolver.resolve(item: item, mode: mode)
                await MainActor.run {
                    self.playResolvedTtsAudio(source)
                }
            } catch {
                await MainActor.run {
                    self.handleTtsAudioPlaybackError(error, item: item)
                }
            }
        }
        #else
        lastErrorMessage = "当前平台不支持 HTTP TTS 播放。"
        queue.stop()
        #endif
    }

    #if canImport(AVFoundation)
    private func playResolvedTtsAudio(_ source: TtsAudioPlaybackMediaSource) {
        guard queue.status == .playing,
              queue.currentUtterance?.id == source.item.utteranceID else {
            return
        }
        let playerItem = AVPlayerItem(url: source.url)
        audioCompletionObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: playerItem,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.completeCurrentUtterance()
            }
        }
        audioFailureObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: playerItem,
            queue: .main
        ) { [weak self] notification in
            let errorMessage = (notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?
                .localizedDescription ?? "HTTP TTS 播放失败"
            Task { @MainActor in
                self?.handleTtsAudioPlaybackError(
                    TtsAudioPlaybackFetchError.transport(errorMessage),
                    item: source.item
                )
            }
        }
        let player = AVPlayer(playerItem: playerItem)
        audioPlayer = player
        player.play()
        scheduleTtsAudioPrefetch(after: source.item)
    }

    private func scheduleTtsAudioPrefetch(after item: TtsAudioPlaybackItem) {
        ttsPrefetchTask?.cancel()
        guard let plan = currentTtsAudioPlaybackPlan,
              plan.preloadsNextChapterAudio,
              let currentIndex = plan.items.firstIndex(where: { $0.utteranceID == item.utteranceID }) else {
            ttsPrefetchTask = nil
            return
        }
        let nextItems = Array(plan.items.dropFirst(currentIndex + 1).prefix(10))
        let preloadOnlyItems = Array(plan.preloadOnlyItems.prefix(10))
        let prefetchItems = nextItems + preloadOnlyItems
        guard !prefetchItems.isEmpty else {
            ttsPrefetchTask = nil
            return
        }
        let resolver = ttsAudioResolver
        let mode = plan.mode
        ttsPrefetchTask = Task {
            _ = await resolver.prefetch(items: prefetchItems, mode: mode, limit: prefetchItems.count)
        }
    }
    #endif

    private func handleTtsAudioPlaybackError(_ error: Error, item: TtsAudioPlaybackItem) {
        if currentTtsAudioPlaybackPlan?.deletesCurrentCacheFileOnPlaybackError == true {
            ttsAudioResolver.removeCachedMedia(for: item)
        }
        lastErrorMessage = "HTTP TTS 播放失败：\(error.localizedDescription)"
        queue.stop()
    }

    private func completeCurrentUtterance() {
        guard queue.status == .playing else {
            return
        }
        let elapsedSeconds = startedAt.map { Date().timeIntervalSince($0) } ?? 0
        let action = queue.completeCurrentUtterance(
            elapsedSeconds: elapsedSeconds,
            sleepTimer: sleepTimerPolicy
        )
        switch action {
        case .advance:
            speakCurrentUtterance()
        case .stop:
            stop()
        case .finishQueue:
            startedAt = nil
        }
    }

    private var sleepTimerPolicy: SpeechSleepTimerPolicy {
        guard sleepTimerMinutes > 0 else {
            return .disabled
        }
        return .afterSeconds(TimeInterval(sleepTimerMinutes * 60))
    }

    private static func clampedSleepTimerMinutes(_ minutes: Int) -> Int {
        min(max(minutes, 0), 180)
    }

    #if canImport(AVFoundation)
    private static func avSpeechRate(for speed: Double) -> Float {
        let scaled = AVSpeechUtteranceDefaultSpeechRate * Float(min(max(speed, 0.5), 2))
        return min(max(scaled, AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
    }
    #endif
}

#if canImport(AVFoundation)
extension ReaderReadAloudController: AVSpeechSynthesizerDelegate {
    nonisolated public func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didFinish utterance: AVSpeechUtterance
    ) {
        Task { @MainActor in
            self.completeCurrentUtterance()
        }
    }
}
#endif

public extension TextReaderViewModel {
    func readAloudUtterances(
        scope: ReaderReadAloudScope,
        config: SystemSpeechConfig = SystemSpeechConfig(languageCode: "zh-CN", rate: 1)
    ) -> [SpeechUtterance] {
        let pages: ArraySlice<ReaderPage>
        switch scope {
        case .currentPage:
            pages = [currentPage][...]
        case .chapterFromCurrentPage:
            pages = result.pages.dropFirst(pagingState.pageIndex)
        }

        return pages.flatMap { page in
            page.lines.compactMap { line in
                let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else {
                    return nil
                }
                return config.utterance(
                    id: readAloudUtteranceID(for: line),
                    title: page.chapterTitle ?? result.chapterTitle,
                    text: text
                )
            }
        }
    }

    func readAloudUtterances(
        from selection: ReaderTextSelection,
        config: SystemSpeechConfig = SystemSpeechConfig(languageCode: "zh-CN", rate: 1)
    ) -> [SpeechUtterance] {
        result.pages
            .flatMap { page in
                page.lines.compactMap { line in
                    guard page.index > selection.pageIndex || line.lineIndex >= selection.lineIndex else {
                        return nil
                    }
                    let rawText: String
                    if page.index == selection.pageIndex, line.lineIndex == selection.lineIndex {
                        rawText = String(line.text.dropFirst(min(max(selection.localOffset, 0), line.text.count)))
                    } else {
                        rawText = line.text
                    }
                    let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else {
                        return nil
                    }
                    return config.utterance(
                        id: readAloudUtteranceID(for: line),
                        title: page.chapterTitle ?? result.chapterTitle,
                        text: text
                    )
                }
            }
    }

    func readAloudUtteranceID(for line: ReaderTextLine) -> String {
        "reader-line:\(line.pageIndex):\(line.lineIndex)"
    }

    func pageIndex(forReadAloudUtteranceID id: String?) -> Int? {
        guard let id else {
            return nil
        }
        let parts = id.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts[0] == "reader-line",
              let pageIndex = Int(parts[1]),
              let lineIndex = Int(parts[2]),
              result.pages.indices.contains(pageIndex),
              result.pages[pageIndex].lines.contains(where: { $0.lineIndex == lineIndex }) else {
            return nil
        }
        return pageIndex
    }

    @discardableResult
    func followReadAloudUtteranceID(_ id: String?) -> Bool {
        guard let pageIndex = pageIndex(forReadAloudUtteranceID: id) else {
            return false
        }
        guard pagingState.pageIndex != pageIndex else {
            return true
        }
        setPageIndex(pageIndex)
        return true
    }
}
