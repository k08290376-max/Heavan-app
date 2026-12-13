import Foundation
import AVFoundation

// MARK: - Préréglages d'égaliseur

enum EQPreset: String, CaseIterable, Identifiable {
    case off, voice, bass, warm, punch

    var id: String { rawValue }

    var label: String {
        switch self {
        case .off: return "Désactivé"
        case .voice: return "Voix claires"
        case .bass: return "Bass boost"
        case .warm: return "Chaleureux"
        case .punch: return "Dynamique"
        }
    }

    var detail: String {
        switch self {
        case .off: return "Le son d'origine, sans aucun réglage"
        case .voice: return "Moins de graves, voix et paroles bien nettes"
        case .bass: return "Des basses puissantes pour sentir le rythme"
        case .warm: return "Son doux et rond, aigus adoucis (parfait au casque)"
        case .punch: return "Graves et aigus renforcés, ça pulse"
        }
    }

    var icon: String {
        switch self {
        case .off: return "slider.horizontal.3"
        case .voice: return "mic"
        case .bass: return "speaker.wave.3"
        case .warm: return "flame"
        case .punch: return "bolt"
        }
    }

    /// Gains en dB pour 5 bandes : 80 Hz, 250 Hz, 1 kHz, 4 kHz, 10 kHz
    var gains: [Float] {
        switch self {
        case .off: return [0, 0, 0, 0, 0]
        case .voice: return [-4, -2, 1, 4, 2]
        case .bass: return [8, 5, 1, 0, 0]
        case .warm: return [3, 2, 0, -2, -4]
        case .punch: return [6, 1, -2, 2, 5]
        }
    }

    /// Baisse du volume global pour éviter que le son sature quand on booste
    var preamp: Float {
        switch self {
        case .off: return 0
        case .voice: return -3
        case .bass: return -6
        case .warm: return -2
        case .punch: return -5
        }
    }

    static let storageKey = "eqPreset"
    static var saved: EQPreset {
        EQPreset(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .off
    }
}

// MARK: - Moteur audio (lecture + égaliseur)

enum AudioCoreError: Error { case empty }

/// Remplace AVAudioPlayer : lit un fichier via AVAudioEngine pour pouvoir passer par l'égaliseur.
@MainActor
final class AudioCore {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let eq = AVAudioUnitEQ(numberOfBands: 5)

    private var file: AVAudioFile?
    private var generation = 0
    private var offset: Double = 0          // position (s) au moment où on a programmé la lecture
    private var pausedAt: Double? = 0       // nil = en lecture
    private var sampleRate: Double = 44100
    private var lastTime: Double = 0
    private(set) var duration: Double = 0

    var hasFile: Bool { file != nil }
    /// Appelé quand le titre arrive à sa fin
    var onFinish: (() -> Void)?

    init() {
        engine.attach(node)
        engine.attach(eq)
        let freqs: [Float] = [80, 250, 1000, 4000, 10000]
        for (i, band) in eq.bands.enumerated() {
            band.filterType = i == 0 ? .lowShelf : (i == 4 ? .highShelf : .parametric)
            band.frequency = freqs[i]
            band.bandwidth = 1.0
            band.gain = 0
            band.bypass = false
        }
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange,
                                               object: engine, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.recover() }
        }
    }

    // MARK: Égaliseur

    func apply(_ preset: EQPreset) {
        for (i, band) in eq.bands.enumerated() where i < preset.gains.count {
            band.gain = preset.gains[i]
        }
        eq.globalGain = preset.preamp
        eq.bypass = (preset == .off)
    }

    // MARK: Fichier

    func open(_ url: URL) throws {
        stopNode()
        let f = try AVAudioFile(forReading: url)
        guard f.length > 0, f.processingFormat.sampleRate > 0 else { throw AudioCoreError.empty }
        file = f
        sampleRate = f.processingFormat.sampleRate
        duration = Double(f.length) / sampleRate
        let fmt = f.processingFormat

        engine.stop()
        engine.disconnectNodeOutput(node)
        engine.disconnectNodeOutput(eq)
        engine.connect(node, to: eq, format: fmt)
        engine.connect(eq, to: engine.mainMixerNode, format: fmt)
        engine.prepare()
        try engine.start()

        pausedAt = 0
        lastTime = 0
        schedule(from: 0)
    }

    /// Programme la lecture à partir de `seconds` (sans la démarrer).
    private func schedule(from seconds: Double) {
        guard let f = file else { return }
        generation += 1
        let gen = generation
        node.stop()
        var start = AVAudioFramePosition(max(0, min(seconds, duration)) * sampleRate)
        if start >= f.length { start = max(0, f.length - 1) }
        let remaining = f.length - start
        offset = Double(start) / sampleRate
        guard remaining > 0 else { return }
        node.scheduleSegment(f, startingFrame: start, frameCount: AVAudioFrameCount(remaining),
                             at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.generation == gen else { return }
                self.onFinish?()
            }
        }
    }

    // MARK: Commandes

    func play() {
        guard file != nil else { return }
        if !engine.isRunning {
            let t = pausedAt ?? lastTime
            try? engine.start()
            schedule(from: t)
        }
        pausedAt = nil
        node.play()
    }

    func pause() {
        guard file != nil, pausedAt == nil else { return }
        pausedAt = currentTime
        node.pause()
    }

    func seek(to time: Double) {
        guard file != nil else { return }
        let wasPlaying = (pausedAt == nil)
        schedule(from: time)
        lastTime = offset
        if wasPlaying {
            node.play()
        } else {
            pausedAt = offset
        }
    }

    func stop() {
        stopNode()
        engine.stop()
        file = nil
        duration = 0
        pausedAt = 0
        offset = 0
        lastTime = 0
    }

    private func stopNode() {
        generation += 1
        node.stop()
    }

    var currentTime: Double {
        if let p = pausedAt { return p }
        if let nt = node.lastRenderTime, let pt = node.playerTime(forNodeTime: nt), pt.sampleRate > 0 {
            let t = min(duration, max(0, offset + Double(pt.sampleTime) / pt.sampleRate))
            lastTime = t
            return t
        }
        return offset
    }

    /// Le moteur s'est arrêté (casque débranché, appel…) : on le relance là où on en était.
    private func recover() {
        guard file != nil else { return }
        let shouldPlay = (pausedAt == nil)
        let t = shouldPlay ? lastTime : (pausedAt ?? lastTime)
        try? engine.start()
        schedule(from: t)
        if shouldPlay { node.play() } else { pausedAt = offset }
    }
}
