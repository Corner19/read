import Foundation

public enum SpeechPlaybackStatus: String, Codable, Equatable, Sendable {
    case idle
    case playing
    case paused
    case finished
}

public struct SpeechBackgroundAudioPolicy: Codable, Equatable, Sendable {
    public var allowsBackgroundPlayback: Bool
    public var pausesOnInterruption: Bool

    public init(
        allowsBackgroundPlayback: Bool = true,
        pausesOnInterruption: Bool = true
    ) {
        self.allowsBackgroundPlayback = allowsBackgroundPlayback
        self.pausesOnInterruption = pausesOnInterruption
    }
}

public struct SpeechUtterance: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String?
    public var text: String
    public var voice: String?
    public var speed: Double
    public var pitch: Double
    public var volume: Double

    public init(
        id: String,
        title: String? = nil,
        text: String,
        voice: String? = nil,
        speed: Double = 1,
        pitch: Double = 1,
        volume: Double = 1
    ) {
        self.id = id
        self.title = title
        self.text = text
        self.voice = voice
        self.speed = speed
        self.pitch = pitch
        self.volume = volume
    }
}

public struct SpeechPlaybackQueue: Codable, Equatable, Sendable {
    public private(set) var utterances: [SpeechUtterance]
    public private(set) var currentIndex: Int?
    public private(set) var status: SpeechPlaybackStatus
    public private(set) var characterOffset: Int
    public var backgroundPolicy: SpeechBackgroundAudioPolicy

    public init(
        utterances: [SpeechUtterance] = [],
        backgroundPolicy: SpeechBackgroundAudioPolicy = SpeechBackgroundAudioPolicy()
    ) {
        self.utterances = utterances
        self.currentIndex = utterances.isEmpty ? nil : 0
        self.status = .idle
        self.characterOffset = 0
        self.backgroundPolicy = backgroundPolicy
    }

    public var currentUtterance: SpeechUtterance? {
        guard let currentIndex, utterances.indices.contains(currentIndex) else {
            return nil
        }
        return utterances[currentIndex]
    }

    public var progress: Double {
        guard let text = currentUtterance?.text, !text.isEmpty else {
            return 0
        }
        return min(1, max(0, Double(characterOffset) / Double(text.count)))
    }

    public mutating func enqueue(_ utterance: SpeechUtterance) {
        utterances.append(utterance)
        if currentIndex == nil {
            currentIndex = 0
            status = .idle
        }
    }

    public mutating func start(index: Int = 0) {
        guard utterances.indices.contains(index) else {
            status = .finished
            currentIndex = nil
            characterOffset = 0
            return
        }
        currentIndex = index
        characterOffset = 0
        status = .playing
    }

    public mutating func pause() {
        guard status == .playing else {
            return
        }
        status = .paused
    }

    public mutating func resume() {
        guard status == .paused, currentUtterance != nil else {
            return
        }
        status = .playing
    }

    public mutating func stop() {
        status = .idle
        characterOffset = 0
    }

    public mutating func updateProgress(characterOffset: Int) {
        let maxOffset = currentUtterance?.text.count ?? 0
        self.characterOffset = min(max(characterOffset, 0), maxOffset)
    }

    public mutating func next() {
        guard let currentIndex else {
            start()
            return
        }
        start(index: currentIndex + 1)
    }

    public mutating func previous() {
        guard let currentIndex else {
            start()
            return
        }
        start(index: max(0, currentIndex - 1))
    }
}
