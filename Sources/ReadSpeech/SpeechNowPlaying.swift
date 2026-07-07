import Foundation

public enum SpeechRemoteCommand: String, Codable, CaseIterable, Equatable, Sendable {
    case play
    case pause
    case stop
    case previous
    case next
    case seekBackward
    case seekForward
}

public struct SpeechNowPlayingMetadata: Codable, Equatable, Sendable {
    public var title: String
    public var chapterTitle: String?
    public var utteranceID: String
    public var queueIndex: Int
    public var queueCount: Int
    public var elapsedCharacterOffset: Int
    public var totalCharacterCount: Int
    public var progress: Double
    public var playbackRate: Double
    public var voice: String?

    public init(
        title: String,
        chapterTitle: String? = nil,
        utteranceID: String,
        queueIndex: Int,
        queueCount: Int,
        elapsedCharacterOffset: Int,
        totalCharacterCount: Int,
        progress: Double,
        playbackRate: Double,
        voice: String? = nil
    ) {
        self.title = title
        self.chapterTitle = chapterTitle
        self.utteranceID = utteranceID
        self.queueIndex = queueIndex
        self.queueCount = queueCount
        self.elapsedCharacterOffset = elapsedCharacterOffset
        self.totalCharacterCount = totalCharacterCount
        self.progress = progress
        self.playbackRate = playbackRate
        self.voice = voice
    }
}

public struct SpeechRemoteCommandPlan: Codable, Equatable, Sendable {
    public var enabledCommands: [SpeechRemoteCommand]
    public var disabledCommands: [SpeechRemoteCommand]

    public init(enabledCommands: [SpeechRemoteCommand], disabledCommands: [SpeechRemoteCommand]) {
        self.enabledCommands = enabledCommands
        self.disabledCommands = disabledCommands
    }

    public func isEnabled(_ command: SpeechRemoteCommand) -> Bool {
        enabledCommands.contains(command)
    }
}

public struct SpeechNowPlayingPlan: Codable, Equatable, Sendable {
    public var metadata: SpeechNowPlayingMetadata?
    public var remoteCommands: SpeechRemoteCommandPlan
    public var shouldActivateBackgroundAudio: Bool

    public init(
        metadata: SpeechNowPlayingMetadata?,
        remoteCommands: SpeechRemoteCommandPlan,
        shouldActivateBackgroundAudio: Bool
    ) {
        self.metadata = metadata
        self.remoteCommands = remoteCommands
        self.shouldActivateBackgroundAudio = shouldActivateBackgroundAudio
    }
}

public extension SpeechPlaybackQueue {
    func nowPlayingPlan(
        bookTitle: String? = nil,
        fallbackTitle: String = "Read Aloud",
        supportsSeeking: Bool = true,
        allowsRemoteStartWhenIdle: Bool = true
    ) -> SpeechNowPlayingPlan {
        guard let currentIndex, let utterance = currentUtterance else {
            let enabledCommands: [SpeechRemoteCommand] = !utterances.isEmpty && allowsRemoteStartWhenIdle ? [.play] : []
            return SpeechNowPlayingPlan(
                metadata: nil,
                remoteCommands: SpeechRemoteCommandPlan(
                    enabledCommands: enabledCommands,
                    disabledCommands: disabledCommands(except: enabledCommands)
                ),
                shouldActivateBackgroundAudio: false
            )
        }

        let textLength = utterance.text.count
        let rate = status == .playing ? utterance.speed : 0
        let enabledCommands = enabledRemoteCommands(
            currentIndex: currentIndex,
            textLength: textLength,
            supportsSeeking: supportsSeeking,
            allowsRemoteStartWhenIdle: allowsRemoteStartWhenIdle
        )

        return SpeechNowPlayingPlan(
            metadata: SpeechNowPlayingMetadata(
                title: bookTitle ?? utterance.title ?? fallbackTitle,
                chapterTitle: utterance.title,
                utteranceID: utterance.id,
                queueIndex: currentIndex,
                queueCount: utterances.count,
                elapsedCharacterOffset: characterOffset,
                totalCharacterCount: textLength,
                progress: progress,
                playbackRate: rate,
                voice: utterance.voice
            ),
            remoteCommands: SpeechRemoteCommandPlan(
                enabledCommands: enabledCommands,
                disabledCommands: disabledCommands(except: enabledCommands)
            ),
            shouldActivateBackgroundAudio: backgroundPolicy.allowsBackgroundPlayback
                && currentUtterance != nil
                && (status == .playing || status == .paused)
        )
    }

    private func enabledRemoteCommands(
        currentIndex: Int,
        textLength: Int,
        supportsSeeking: Bool,
        allowsRemoteStartWhenIdle: Bool
    ) -> [SpeechRemoteCommand] {
        var commands = [SpeechRemoteCommand]()
        switch status {
        case .playing:
            commands.append(.pause)
            commands.append(.stop)
        case .paused:
            commands.append(.play)
            commands.append(.stop)
        case .idle:
            if allowsRemoteStartWhenIdle {
                commands.append(.play)
            }
        case .finished:
            break
        }

        if currentIndex > 0 {
            commands.append(.previous)
        }
        if utterances.indices.contains(currentIndex + 1) {
            commands.append(.next)
        }
        if supportsSeeking, textLength > 0, status == .playing || status == .paused {
            commands.append(.seekBackward)
            commands.append(.seekForward)
        }
        return commands
    }

    private func disabledCommands(except enabled: [SpeechRemoteCommand]) -> [SpeechRemoteCommand] {
        SpeechRemoteCommand.allCases.filter { !enabled.contains($0) }
    }
}
