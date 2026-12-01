import Foundation
import AVFoundation
import MediaPlayer
import SwiftUI

enum RepeatMode: Int {
    case off, all, one
}

/// Temps de lecture : séparé du Player pour que seul ce qui l'affiche
/// (barre de progression, paroles) soit redessiné pendant la lecture.
@MainActor
final class PlaybackClock: ObservableObject {
    @Published var time: Double = 0
}

@MainActor
final class Player: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published var current: Song?
    @Published var isPlaying = false
    let clock = PlaybackClock()
    var currentTime: Double {
        get { clock.time }
        set { clock.time = newValue }
    }
    @Published var duration: Double = 0
    @Published var queue: [Song] = []
    @Published var index: Int = 0
    @Published var shuffle = false
    @Published var repeatMode: RepeatMode = .off
    @Published var artwork: UIImage?
    private(set) var sleepRemaining: Int? = nil   // secondes (non publié : change chaque seconde)
    @Published var sleepActive = false

    private var player: AVAudioPlayer?
    private var timer: Timer?
    private var sleepTimer: Timer?
    private var original: [Song] = []

    override init() {
        super.init()
        configureSession()
        configureRemote()
    }

    // MARK: - Session audio

    private func configureSession() {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .default, options: [])
        try? s.setActive(true)

        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification,
                                               object: nil, queue: .main) { [weak self] note in
            guard let info = note.userInfo,
                  let raw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            Task { @MainActor in
                guard let self else { return }
                if type == .began {
                    self.player?.pause()
                    self.isPlaying = false
                    self.updateNowPlaying()
                } else if let o = info[AVAudioSessionInterruptionOptionKey] as? UInt,
                          AVAudioSession.InterruptionOptions(rawValue: o).contains(.shouldResume) {
                    self.resume()
                }
            }
        }
    }

    // MARK: - Commandes écran verrouillé / écouteurs

    private func configureRemote() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in Task { @MainActor in self?.resume() }; return .success }
        c.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.pause() }; return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.toggle() }; return .success }
        c.nextTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.next() }; return .success }
        c.previousTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.previous() }; return .success }
        c.changePlaybackPositionCommand.addTarget { [weak self] event in
            if let e = event as? MPChangePlaybackPositionCommandEvent {
                Task { @MainActor in self?.seek(to: e.positionTime) }
            }
            return .success
        }
    }

    // MARK: - Lecture

    /// Lance `songs[startIndex]` avec `songs` comme file d'attente.
    func play(_ songs: [Song], startAt startIndex: Int = 0, shuffled: Bool = false) {
        guard !songs.isEmpty, songs.indices.contains(startIndex) else { return }
        original = songs
        shuffle = shuffled
        if shuffled {
            let first = songs[startIndex]
            var rest = songs
            rest.remove(at: startIndex)
            rest.shuffle()
            queue = [first] + rest
            index = 0
        } else {
            queue = songs
            index = startIndex
        }
        load(queue[index], autoplay: true)
    }

    func playShuffled(_ songs: [Song]) {
        guard !songs.isEmpty else { return }
        play(songs, startAt: Int.random(in: 0..<songs.count), shuffled: true)
    }

    private func load(_ song: Song, autoplay: Bool) {
        timer?.invalidate()
        do {
            let p = try AVAudioPlayer(contentsOf: song.url)
            p.delegate = self
            p.enableRate = true
            p.prepareToPlay()
            player = p
            current = song
            duration = p.duration
            currentTime = 0
            artwork = nil
            Task { [weak self] in
                let img = await Artwork.image(for: song)
                guard let self, self.current?.id == song.id else { return }
                self.artwork = img
                self.updateNowPlaying()
            }
            if autoplay { p.play(); isPlaying = true } else { isPlaying = false }
            startTimer()
            updateNowPlaying()
        } catch {
            // Fichier illisible : on passe au suivant s'il y en a un
            if queue.count > 1, index + 1 < queue.count {
                index += 1
                load(queue[index], autoplay: autoplay)
            } else {
                isPlaying = false
            }
        }
    }

    func toggle() { isPlaying ? pause() : resume() }

    func resume() {
        guard let p = player else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        p.play()
        isPlaying = true
        startTimer()
        updateNowPlaying()
    }

    func pause() {
        player?.pause()
        isPlaying = false
        updateNowPlaying()
    }

    func next() {
        guard !queue.isEmpty else { return }
        if index + 1 < queue.count {
            index += 1
            load(queue[index], autoplay: true)
        } else if repeatMode == .all {
            index = 0
            load(queue[0], autoplay: true)
        } else {
            // Fin de la file : on s'arrête sur le dernier titre
            pause()
            seek(to: 0)
        }
    }

    func previous() {
        guard !queue.isEmpty else { return }
        if currentTime > 3 || index == 0 {
            seek(to: 0)
        } else {
            index -= 1
            load(queue[index], autoplay: true)
        }
    }

    func seek(to time: Double) {
        guard let p = player else { return }
        p.currentTime = max(0, min(time, p.duration))
        currentTime = p.currentTime
        updateNowPlaying()
    }

    func toggleShuffle() {
        shuffle.toggle()
        guard let cur = current else { return }
        if shuffle {
            var rest = original.filter { $0.id != cur.id }
            rest.shuffle()
            queue = [cur] + rest
            index = 0
        } else {
            queue = original
            index = original.firstIndex(where: { $0.id == cur.id }) ?? 0
        }
    }

    func cycleRepeat() {
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
    }

    // MARK: - File d'attente

    func playNext(_ song: Song) {
        guard !queue.isEmpty else { play([song]); return }
        queue.insert(song, at: min(index + 1, queue.count))
    }

    func addToQueue(_ song: Song) {
        guard !queue.isEmpty else { play([song]); return }
        queue.append(song)
    }

    func jump(to i: Int) {
        guard queue.indices.contains(i) else { return }
        index = i
        load(queue[i], autoplay: true)
    }

    /// Recharge la pochette du titre en cours (après un changement de pochette).
    func refreshArtwork(songID: String) {
        guard let song = current, song.id == songID else { return }
        Task { [weak self] in
            let img = await Artwork.image(for: song)
            guard let self, self.current?.id == songID else { return }
            self.artwork = img
            self.updateNowPlaying()
        }
    }

    /// Retire un titre de la file (ex. fichier supprimé).
    func remove(songID: String) {
        original.removeAll { $0.id == songID }
        guard let i = queue.firstIndex(where: { $0.id == songID }) else { return }
        let wasCurrent = current?.id == songID
        queue.remove(at: i)
        if queue.isEmpty { clear(); return }
        if i < index {
            index -= 1
        } else if wasCurrent {
            index = min(i, queue.count - 1)
            load(queue[index], autoplay: isPlaying)
        }
    }

    /// Arrête tout et vide la file.
    func clear() {
        timer?.invalidate()
        player?.stop()
        player = nil
        current = nil
        isPlaying = false
        queue = []
        original = []
        index = 0
        currentTime = 0
        duration = 0
        artwork = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    // MARK: - Minuteur de sommeil

    func setSleep(minutes: Int?) {
        sleepTimer?.invalidate()
        sleepTimer = nil
        guard let m = minutes else { sleepRemaining = nil; sleepActive = false; return }
        sleepRemaining = m * 60
        sleepActive = true
        sleepTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let r = self.sleepRemaining else { return }
                if r <= 1 {
                    self.pause()
                    self.sleepRemaining = nil
                    self.sleepActive = false
                    self.sleepTimer?.invalidate()
                } else {
                    self.sleepRemaining = r - 1
                }
            }
        }
    }

    // MARK: - Timer de progression

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let p = self.player else { return }
                self.currentTime = p.currentTime
            }
        }
    }

    // MARK: - Fin de titre

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            if self.repeatMode == .one {
                self.seek(to: 0)
                self.player?.play()
                self.isPlaying = true
            } else {
                self.next()
            }
        }
    }

    // MARK: - Écran verrouillé

    private func updateNowPlaying() {
        guard let s = current else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: s.title,
            MPMediaItemPropertyArtist: s.artist,
            MPMediaItemPropertyAlbumTitle: s.album,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if let img = artwork {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
