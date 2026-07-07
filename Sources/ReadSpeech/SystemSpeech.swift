import Foundation

public struct SystemSpeechConfig: Codable, Equatable, Sendable {
    public var voiceIdentifier: String?
    public var languageCode: String?
    public var rate: Double
    public var pitch: Double
    public var volume: Double

    public init(
        voiceIdentifier: String? = nil,
        languageCode: String? = nil,
        rate: Double = 1,
        pitch: Double = 1,
        volume: Double = 1
    ) {
        self.voiceIdentifier = voiceIdentifier
        self.languageCode = languageCode
        self.rate = rate
        self.pitch = pitch
        self.volume = volume
    }

    public func utterance(
        id: String,
        title: String? = nil,
        text: String,
        voiceIdentifier: String? = nil,
        rate: Double? = nil,
        pitch: Double? = nil,
        volume: Double? = nil
    ) -> SpeechUtterance {
        SpeechUtterance(
            id: id,
            title: title,
            text: text,
            voice: voiceIdentifier ?? self.voiceIdentifier ?? languageCode,
            speed: clamped(rate ?? self.rate, min: 0.1, max: 3),
            pitch: clamped(pitch ?? self.pitch, min: 0.5, max: 2),
            volume: clamped(volume ?? self.volume, min: 0, max: 1)
        )
    }

    private func clamped(_ value: Double, min: Double, max: Double) -> Double {
        Swift.min(Swift.max(value, min), max)
    }
}

public enum SpeechSleepTimerMode: String, Codable, Equatable, Sendable {
    case disabled
    case afterSeconds
    case afterUtterances
    case atEndOfCurrentUtterance
}

public enum SpeechPlaybackAdvanceAction: Codable, Equatable, Sendable {
    case advance(toIndex: Int)
    case stop
    case finishQueue
}

public struct SpeechSleepTimerPolicy: Codable, Equatable, Sendable {
    public var mode: SpeechSleepTimerMode
    public var seconds: TimeInterval?
    public var utteranceCount: Int?

    public init(
        mode: SpeechSleepTimerMode = .disabled,
        seconds: TimeInterval? = nil,
        utteranceCount: Int? = nil
    ) {
        self.mode = mode
        self.seconds = seconds
        self.utteranceCount = utteranceCount
    }

    public static var disabled: SpeechSleepTimerPolicy {
        SpeechSleepTimerPolicy()
    }

    public static var currentUtterance: SpeechSleepTimerPolicy {
        SpeechSleepTimerPolicy(mode: .atEndOfCurrentUtterance)
    }

    public static func afterSeconds(_ seconds: TimeInterval) -> SpeechSleepTimerPolicy {
        SpeechSleepTimerPolicy(mode: .afterSeconds, seconds: max(0, seconds))
    }

    public static func afterUtterances(_ count: Int) -> SpeechSleepTimerPolicy {
        SpeechSleepTimerPolicy(mode: .afterUtterances, utteranceCount: max(0, count))
    }

    public func shouldStopAfterCurrentUtterance(
        currentIndex: Int,
        elapsedSeconds: TimeInterval
    ) -> Bool {
        switch mode {
        case .disabled:
            return false
        case .atEndOfCurrentUtterance:
            return true
        case .afterSeconds:
            return elapsedSeconds >= (seconds ?? 0)
        case .afterUtterances:
            return currentIndex + 1 >= (utteranceCount ?? 0)
        }
    }
}

public extension SpeechPlaybackQueue {
    func advanceActionAfterCurrentUtterance(
        elapsedSeconds: TimeInterval = 0,
        sleepTimer: SpeechSleepTimerPolicy = .disabled
    ) -> SpeechPlaybackAdvanceAction {
        guard let currentIndex else {
            return utterances.isEmpty ? .finishQueue : .advance(toIndex: 0)
        }
        if sleepTimer.shouldStopAfterCurrentUtterance(
            currentIndex: currentIndex,
            elapsedSeconds: elapsedSeconds
        ) {
            return .stop
        }
        let nextIndex = currentIndex + 1
        return utterances.indices.contains(nextIndex) ? .advance(toIndex: nextIndex) : .finishQueue
    }

    @discardableResult
    mutating func completeCurrentUtterance(
        elapsedSeconds: TimeInterval = 0,
        sleepTimer: SpeechSleepTimerPolicy = .disabled
    ) -> SpeechPlaybackAdvanceAction {
        let action = advanceActionAfterCurrentUtterance(
            elapsedSeconds: elapsedSeconds,
            sleepTimer: sleepTimer
        )
        switch action {
        case .advance(let nextIndex):
            start(index: nextIndex)
        case .stop:
            stop()
        case .finishQueue:
            start(index: utterances.count)
        }
        return action
    }
}
