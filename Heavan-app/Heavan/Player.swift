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
    // Ordre aléatoire caché : la file affichée ne change jamais (pas de spoil), seul cet ordre sert à choisir le titre suivant
    private var order: [Int] = []   // indices dans `queue`, dans l'ordre où ils seront joués
    private var pos = 0             // position actuelle dans `order`

    // Suivi d'écoute (statistiques)
    private var sessionIndex: Int?
    private var listened: Double = 0
    private var lastTickAt: Date?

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
    /// En mode aléatoire, la file garde son ordre d'origine : l'ordre de lecture reste secret.
    func play(_ songs: [Song], startAt startIndex: Int = 0, shuffled: Bool = false) {
        guard !songs.isEmpty, songs.indices.contains(startIndex) else { return }
        queue = songs
        index = startIndex
        shuffle = shuffled
        if shuffled { buildOrder(startingAt: startIndex) } else { order = []; pos = 0 }
        load(queue[index], autoplay: true)
    }

    /// Mélange caché : le titre de départ en premier, puis les autres au hasard.
    private func buildOrder(startingAt start: Int) {
        var rest = Array(queue.indices).filter { $0 != start }
        rest.shuffle()
        order = [start] + rest
        pos = 0
    }

    /// Passe au titre suivant sans revenir au début. `false` s'il n'y en a plus.
    private func stepForward() -> Bool {
        if shuffle {
            guard pos + 1 < order.count else { return false }
            pos += 1
            index = order[pos]
            return true
        }
        guard index + 1 < queue.count else { return false }
        index += 1
        return true
    }

    func playShuffled(_ songs: [Song]) {
        guard !songs.isEmpty else { return }
        play(songs, startAt: Int.random(in: 0..<songs.count), shuffled: true)
    }

    private func load(_ song: Song, autoplay: Bool) {
        timer?.invalidate()
        resetSession()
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
            if stepForward() {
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
        if stepForward() {
            load(queue[index], autoplay: true)
        } else if repeatMode == .all {
            if shuffle {
                // Nouveau tour : on remélange, sans rejouer tout de suite le même titre
                var all = Array(queue.indices)
                all.shuffle()
                if all.count > 1, all[0] == index { all.swapAt(0, 1) }
                order = all
                pos = 0
                index = all[0]
            } else {
                index = 0
            }
            load(queue[index], autoplay: true)
        } else {
            // Fin de la file : on s'arrête sur le dernier titre
            pause()
            seek(to: 0)
        }
    }

    func previous() {
        guard !queue.isEmpty else { return }
        if currentTime > 3 {
            seek(to: 0)
        } else if shuffle {
            if pos > 0 {
                pos -= 1
                index = order[pos]
                load(queue[index], autoplay: true)
            } else {
                seek(to: 0)
            }
        } else if index == 0 {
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

    /// Active/désactive l'aléatoire SANS toucher à la file affichée.
    func toggleShuffle() {
        shuffle.toggle()
        if shuffle, !queue.isEmpty, queue.indices.contains(index) {
            buildOrder(startingAt: index)
        } else {
            order = []
            pos = 0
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
        let at = min(index + 1, queue.count)
        queue.insert(song, at: at)
        if shuffle {
            order = order.map { $0 >= at ? $0 + 1 : $0 }
            order.insert(at, at: min(pos + 1, order.count))
        }
    }

    func addToQueue(_ song: Song) {
        guard !queue.isEmpty else { play([song]); return }
        queue.append(song)
        if shuffle {
            // Glissé au hasard parmi les titres restants
            let from = min(pos + 1, order.count)
            order.insert(queue.count - 1, at: Int.random(in: from...order.count))
        }
    }

    func jump(to i: Int) {
        guard queue.indices.contains(i) else { return }
        index = i
        if shuffle, let k = order.firstIndex(of: i) { pos = k }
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

    /// Retire de la file toutes les occurrences d'un titre (ex. fichier supprimé).
    func remove(songID: String) {
        while let i = queue.firstIndex(where: { $0.id == songID }) {
            remove(at: i)
        }
    }

    /// Retire le titre à la position `i` de la file.
    func remove(at i: Int) {
        guard queue.indices.contains(i) else { return }
        let wasCurrent = (i == index)
        queue.remove(at: i)
        if queue.isEmpty { clear(); return }

        if shuffle {
            if let k = order.firstIndex(of: i) {
                order.remove(at: k)
                if k < pos { pos -= 1 }
            }
            order = order.map { $0 > i ? $0 - 1 : $0 }
            pos = min(max(pos, 0), max(order.count - 1, 0))
            index = order.isEmpty ? min(i, queue.count - 1) : order[pos]
        } else if wasCurrent {
            index = min(i, queue.count - 1)
        } else if i < index {
            index -= 1
        }
        if wasCurrent { load(queue[index], autoplay: isPlaying) }
    }

    /// Déplace des titres dans la file (glisser-déposer). Le titre en cours continue sans coupure.
    func moveInQueue(from source: IndexSet, to destination: Int) {
        guard queue.indices.contains(index), !source.isEmpty else { return }
        var perm = Array(queue.indices)          // perm[nouvellePosition] = ancienIndice
        perm.move(fromOffsets: source, toOffset: destination)
        var newOf = [Int](repeating: 0, count: queue.count)
        for (n, o) in perm.enumerated() { newOf[o] = n }
        queue = perm.map { queue[$0] }
        index = newOf[index]
        order = order.map { newOf[$0] }
    }

    /// Place le titre `i` juste après celui qui joue.
    func moveToPlayNext(_ i: Int) {
        guard queue.indices.contains(i), queue.indices.contains(index), i != index else { return }
        let oldIndex = index
        moveInQueue(from: IndexSet(integer: i), to: oldIndex + 1)
        let newI = i > oldIndex ? oldIndex + 1 : oldIndex
        if shuffle, queue.indices.contains(newI) {
            if let k = order.firstIndex(of: newI) {
                order.remove(at: k)
                if k < pos { pos -= 1 }
            }
            order.insert(newI, at: min(pos + 1, order.count))
        }
    }

    /// Arrête tout et vide la file.
    func clear() {
        resetSession()
        timer?.invalidate()
        player?.stop()
        player = nil
        current = nil
        isPlaying = false
        queue = []
        order = []
        pos = 0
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
                self.trackTick()
            }
        }
    }

    // MARK: - Statistiques d'écoute

    private func resetSession() {
        sessionIndex = nil
        listened = 0
        lastTickAt = nil
    }

    /// Appelé toutes les 0,5 s : cumule le temps réellement écouté.
    /// Une écoute est « comptée » après 30 s (ou la moitié d'un titre très court), comme sur Spotify.
    private func trackTick() {
        let now = Date()
        let last = lastTickAt
        lastTickAt = now
        guard isPlaying, let song = current, let last else { return }
        listened += min(now.timeIntervalSince(last), 1.0)
        let counted = listened >= min(30, max(duration * 0.5, 5))
        if let i = sessionIndex {
            StatsStore.shared.update(i, seconds: listened, counted: counted)
        } else if listened >= 5 {
            sessionIndex = StatsStore.shared.begin(song, start: now.addingTimeInterval(-listened),
                                                   seconds: listened, counted: counted)
        }
    }

    // MARK: - Fin de titre

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            if self.repeatMode == .one {
                self.resetSession()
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
