//
//  ConsoleSoundEngine.swift
//  Moonlight
//
//  Subtle, low-latency synthesized PCM console UI sound effects for Backbone Moonlight.
//

import AVFoundation
import Foundation

enum ConsoleSoundEffect: CaseIterable {
    case navigate
    case tab
    case confirm
    case cancel
    case action
}

final class ConsoleSoundEngine {
    static let shared = ConsoleSoundEngine()

    private let soundEnabledKey = "console.uiSoundEnabled"
    private let poolSize = 4

    var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: soundEnabledKey)
            if !isEnabled {
                stopAll()
            }
        }
    }

    private let audioQueue = DispatchQueue(label: "kr.sldev.moonlight.console-sound", qos: .userInteractive)
    private let stateLock = NSLock()
    private var isStreamingSuspended = false
    private var pools: [ConsoleSoundEffect: [AVAudioPlayer]] = [:]
    private var poolIndices: [ConsoleSoundEffect: Int] = [:]
    private var poolsBuilt = false
    private var audioSessionConfigured = false

    private init() {
        if UserDefaults.standard.object(forKey: soundEnabledKey) == nil {
            self.isEnabled = true
        } else {
            self.isEnabled = UserDefaults.standard.bool(forKey: soundEnabledKey)
        }
        audioQueue.async { [weak self] in
            self?.buildSoundPoolsIfNeeded()
        }
    }

    func setStreamingMode(_ active: Bool) {
        stateLock.lock()
        isStreamingSuspended = active
        stateLock.unlock()

        audioQueue.async { [weak self] in
            guard let self = self else { return }
            if active {
                for players in self.pools.values {
                    for player in players where player.isPlaying {
                        player.stop()
                    }
                }
            } else {
                self.audioSessionConfigured = false
            }
        }
    }

    func play(_ effect: ConsoleSoundEffect) {
        guard isEnabled else { return }
        stateLock.lock()
        let suspended = isStreamingSuspended
        stateLock.unlock()
        guard !suspended else { return }

        audioQueue.async { [weak self] in
            guard let self = self else { return }
            self.stateLock.lock()
            let stillSuspended = self.isStreamingSuspended
            self.stateLock.unlock()
            guard !stillSuspended else { return }

            self.buildSoundPoolsIfNeeded()
            self.configureAudioSessionIfNeeded()

            guard let players = self.pools[effect], !players.isEmpty else { return }
            let idx = self.poolIndices[effect] ?? 0
            let player = players[idx]
            self.poolIndices[effect] = (idx + 1) % players.count

            if player.isPlaying {
                player.currentTime = 0
            }
            player.play()
        }
    }

    func stopAll() {
        audioQueue.async { [weak self] in
            guard let self = self else { return }
            for players in self.pools.values {
                for player in players where player.isPlaying {
                    player.stop()
                }
            }
            self.audioSessionConfigured = false
        }
    }

    private func configureAudioSessionIfNeeded() {
        guard !audioSessionConfigured else { return }
        let session = AVAudioSession.sharedInstance()
        if session.category == .playback || session.category == .playAndRecord {
            return
        }
        try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)
        audioSessionConfigured = true
    }

    private func buildSoundPoolsIfNeeded() {
        guard !poolsBuilt else { return }
        poolsBuilt = true
        for effect in ConsoleSoundEffect.allCases {
            let wavData = synthesizeWAV(for: effect)
            var players: [AVAudioPlayer] = []
            for _ in 0..<poolSize {
                if let player = try? AVAudioPlayer(data: wavData) {
                    player.volume = volume(for: effect)
                    player.prepareToPlay()
                    players.append(player)
                }
            }
            pools[effect] = players
            poolIndices[effect] = 0
        }
    }

    private func volume(for effect: ConsoleSoundEffect) -> Float {
        switch effect {
        case .navigate: return 0.24
        case .tab: return 0.26
        case .confirm: return 0.30
        case .cancel: return 0.26
        case .action: return 0.25
        }
    }

    // MARK: - Soft Acoustic PCM Synthesis (44.1kHz 16-bit Mono WAV)

    private func synthesizeWAV(for effect: ConsoleSoundEffect) -> Data {
        let sampleRate: Double = 44100.0
        let duration: Double
        switch effect {
        case .navigate: duration = 0.026
        case .tab: duration = 0.032
        case .confirm: duration = 0.125
        case .cancel: duration = 0.058
        case .action: duration = 0.048
        }

        let frameCount = Int(sampleRate * duration)
        var samples = [Int16](repeating: 0, count: frameCount)
        var phase1: Double = 0
        var phase2: Double = 0

        for i in 0..<frameCount {
            let t = Double(i) / sampleRate
            let u = Double(i) / Double(max(1, frameCount - 1))

            // Smooth attack to prevent any speaker click, paired with exponential decay
            let attack = min(1.0, t / 0.0028)
            let sampleValue: Double

            switch effect {
            case .navigate:
                let freq = 720.0 + (440.0 - 720.0) * pow(u, 0.7)
                phase1 += 2.0 * .pi * freq / sampleRate
                let env = attack * exp(-u * 6.5) * (1.0 - pow(u, 4.0))
                sampleValue = sin(phase1) * env * 0.85

            case .tab:
                let freq = 880.0 + (1180.0 - 880.0) * pow(u, 0.65)
                phase1 += 2.0 * .pi * freq / sampleRate
                phase2 += 2.0 * .pi * (freq * 1.5) / sampleRate
                let env = attack * exp(-u * 5.8) * (1.0 - pow(u, 4.0))
                sampleValue = (sin(phase1) * 0.75 + sin(phase2) * 0.25) * env

            case .confirm:
                let env1 = attack * exp(-u * 4.5) * (1.0 - pow(u, 6.0))
                let note2Start = 0.032
                let env2 = t >= note2Start ? min(1.0, (t - note2Start) / 0.003) * exp(-(t - note2Start) * 32.0) * (1.0 - pow(u, 6.0)) : 0.0
                phase1 += 2.0 * .pi * 220.0 / sampleRate
                phase2 += 2.0 * .pi * 523.25 / sampleRate
                let overtone = sin(2.0 * .pi * 783.99 * max(0, t - note2Start))
                sampleValue = (sin(phase1) * 0.35 * env1) + (sin(phase2) * 0.40 * env1) + (overtone * 0.45 * env2)

            case .cancel:
                let freq = 500.0 + (320.0 - 500.0) * pow(u, 0.75)
                phase1 += 2.0 * .pi * freq / sampleRate
                let env = attack * exp(-u * 4.8) * (1.0 - pow(u, 4.0))
                sampleValue = sin(phase1) * env * 0.85

            case .action:
                let freq = 640.0 + (860.0 - 640.0) * pow(u, 0.6)
                phase1 += 2.0 * .pi * freq / sampleRate
                let env = attack * exp(-u * 5.2) * (1.0 - pow(u, 4.0))
                sampleValue = sin(phase1) * env * 0.85
            }

            let clamped = max(-1.0, min(1.0, sampleValue))
            samples[i] = Int16(clamped * 30000.0)
        }

        return encodeWAV(samples: samples, sampleRate: Int(sampleRate))
    }

    private func encodeWAV(samples: [Int16], sampleRate: Int) -> Data {
        let numChannels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let byteRate = UInt32(sampleRate) * UInt32(numChannels) * UInt32(bitsPerSample / 8)
        let blockAlign = numChannels * (bitsPerSample / 8)
        let dataSize = UInt32(samples.count * MemoryLayout<Int16>.size)
        let chunkSize = 36 + dataSize

        var data = Data(capacity: Int(44 + dataSize))
        data.append(contentsOf: "RIFF".utf8)
        data.appendLE(chunkSize)
        data.append(contentsOf: "WAVE".utf8)
        data.append(contentsOf: "fmt ".utf8)
        data.appendLE(UInt32(16))
        data.appendLE(UInt16(1)) // PCM
        data.appendLE(numChannels)
        data.appendLE(UInt32(sampleRate))
        data.appendLE(byteRate)
        data.appendLE(blockAlign)
        data.appendLE(bitsPerSample)
        data.append(contentsOf: "data".utf8)
        data.appendLE(dataSize)
        samples.withUnsafeBufferPointer { ptr in
            if let base = ptr.baseAddress {
                data.append(UnsafeBufferPointer(start: UnsafeRawPointer(base).assumingMemoryBound(to: UInt8.self), count: Int(dataSize)))
            }
        }
        return data
    }
}

private extension Data {
    mutating func appendLE<T: FixedWidthInteger>(_ value: T) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
}
