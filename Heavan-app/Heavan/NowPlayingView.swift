import SwiftUI
import AVKit
import MediaPlayer

// MARK: - Couleur moyenne de la pochette

extension UIImage {
    var averageColor: UIColor? {
        guard let cg = cgImage else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        px.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                                      bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return UIColor(red: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255,
                       blue: CGFloat(px[2]) / 255, alpha: 1)
    }
}

// MARK: - AirPlay et volume système

struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.tintColor = UIColor.white.withAlphaComponent(0.75)
        v.activeTintColor = .white
        v.backgroundColor = .clear
        return v
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

struct SystemVolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let v = MPVolumeView(frame: .zero)
        v.showsRouteButton = false
        v.tintColor = .white
        return v
    }
    func updateUIView(_ uiView: MPVolumeView, context: Context) {}
}

// MARK: - Barre de progression (seule partie redessinée à chaque tick)

struct ProgressSection: View {
    @ObservedObject var clock: PlaybackClock
    let duration: Double
    var onSeek: (Double) -> Void

    @State private var dragging = false
    @State private var dragValue: Double = 0

    private var shown: Double { dragging ? dragValue : clock.time }

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let total = max(duration, 1)
                let ratio = min(max(shown / total, 0), 1)
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.25))
                    Capsule().fill(.white.opacity(0.9))
                        .frame(width: max(geo.size.width * ratio, 0))
                }
                .frame(height: dragging ? 10 : 6)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            dragging = true
                            dragValue = min(max(v.location.x / max(geo.size.width, 1), 0), 1) * total
                        }
                        .onEnded { _ in
                            onSeek(dragValue)
                            dragging = false
                        }
                )
                .animation(.easeOut(duration: 0.15), value: dragging)
            }
            .frame(height: 22)

            HStack {
                Text(Fmt.time(shown))
                Spacer()
                Text("-" + Fmt.time(max(duration - shown, 0)))
            }
            .font(.system(size: 13).monospacedDigit())
            .foregroundStyle(.white.opacity(0.6))
        }
    }
}

// MARK: - Lecteur

struct NowPlayingView: View {
    @EnvironmentObject var player: Player
    @EnvironmentObject var library: Library
    @EnvironmentObject var ui: UIState
    @Environment(\.horizontalSizeClass) private var sizeClass

    @State private var showQueue = false
    @State private var showLyrics = false
    @State private var editing = false
    @State private var addToPlaylist = false
    @State private var confirmDelete = false
    @State private var tint: UIColor?

    private var artSize: CGFloat { sizeClass == .regular ? 420 : 310 }

    private var top: Color {
        if let t = tint {
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            t.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
            if s < 0.08 { return Color(white: 0.34) }
            return Color(hue: Double(h), saturation: Double(min(s, 0.75)), brightness: 0.46)
        }
        return Color(white: 0.30)
    }

    private var bottom: Color {
        if let t = tint {
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            t.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
            if s < 0.08 { return Color(white: 0.10) }
            return Color(hue: Double(h), saturation: Double(min(s, 0.7)), brightness: 0.13)
        }
        return Color(white: 0.09)
    }

    var body: some View {
        content
            .foregroundStyle(.white)
            .environment(\.colorScheme, .dark)
            .background(
                LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
                    .animation(.easeInOut(duration: 0.5), value: player.current?.id)
            )
            .onAppear { tint = player.artwork?.averageColor }
            .onChange(of: player.artwork) { img in tint = img?.averageColor }
            .sheet(isPresented: $showQueue) { QueueView().presentationDetents([.medium, .large]) }
            .sheet(isPresented: $showLyrics) { LyricsView().presentationDetents([.large]) }
            .sheet(isPresented: $editing) {
                if let s = player.current { TagEditorView(songs: [library.song(id: s.id) ?? s]) }
            }
            .sheet(isPresented: $addToPlaylist) {
                if let s = player.current { PlaylistPicker(songIDs: [s.id]).presentationDetents([.medium]) }
            }
            .confirmationDialog("Supprimer ce titre ?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Supprimer de la bibliothèque", role: .destructive) { deleteCurrent() }
                Button("Annuler", role: .cancel) {}
            } message: {
                Text("Le fichier MP3 sera supprimé de ton iPhone. Cette action est définitive.")
            }
    }

    private var content: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 28)

            ArtworkView(song: player.current, size: artSize, corner: 18)
                .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
                .scaleEffect(player.isPlaying ? 1 : 0.9)
                .animation(.spring(response: 0.45, dampingFraction: 0.75), value: player.isPlaying)
                .frame(maxWidth: .infinity)

            Spacer(minLength: 24)

            titleBlock
            progress
            controls
            volume
            bottomRow

            Spacer(minLength: 10)
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
    }

    // MARK: Titre + cœur + ⋯

    private var titleBlock: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(player.current?.title ?? "")
                    .font(.system(size: 22, weight: .bold)).lineLimit(2)
                Text((player.current?.artist.isEmpty ?? true) ? "Artiste inconnu" : player.current!.artist)
                    .font(.system(size: 19)).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
            }
            Spacer(minLength: 8)
            if let s = player.current {
                Button { library.toggleFavorite(s.id) } label: {
                    Image(systemName: library.isFavorite(s.id) ? "heart.fill" : "heart")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 42, height: 42)
                        .background(Circle().fill(.white.opacity(0.18)))
                }
                .buttonStyle(.plain)
                moreMenu(for: s)
            }
        }
        .padding(.bottom, 18)
    }

    private func moreMenu(for s: Song) -> some View {
        Menu {
            Button(role: .destructive) { confirmDelete = true } label: {
                Label("Supprimer de la bibliothèque", systemImage: "trash")
            }
            ShareLink(item: s.url) { Label("Partager…", systemImage: "square.and.arrow.up") }
            Button { editing = true } label: { Label("Modifier les infos", systemImage: "pencil") }
            Button { goToArtist(s) } label: { Label("Aller à l'artiste", systemImage: "music.mic") }
            Button { goToAlbum(s) } label: { Label("Aller à l'album", systemImage: "square.stack") }
            Button { library.toggleFavorite(s.id) } label: {
                Label(library.isFavorite(s.id) ? "Retirer des favoris" : "Ajouter aux favoris",
                      systemImage: library.isFavorite(s.id) ? "heart.slash" : "heart")
            }
            Button { addToPlaylist = true } label: { Label("Ajouter à une playlist…", systemImage: "music.note.list") }
            Button { player.addToQueue(s) } label: { Label("Ajouter à la file", systemImage: "text.append") }
            Button { player.playNext(s) } label: { Label("Lire ensuite", systemImage: "text.insert") }
            Menu {
                Picker("Égaliseur", selection: $player.eqPreset) {
                    ForEach(EQPreset.allCases) { p in
                        Label(p.label, systemImage: p.icon).tag(p)
                    }
                }
                .pickerStyle(.inline)
            } label: {
                Label("Égaliseur", systemImage: "slider.vertical.3")
            }
            Menu {
                ForEach([15, 30, 45, 60], id: \.self) { m in
                    Button("\(m) min") { player.setSleep(minutes: m) }
                }
                if player.sleepActive {
                    Button("Désactiver", role: .destructive) { player.setSleep(minutes: nil) }
                }
            } label: { Label("Minuteur de sommeil", systemImage: "moon") }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 42, height: 42)
                .background(Circle().fill(.white.opacity(0.18)))
        }
    }

    // MARK: Actions

    private func goToArtist(_ s: Song) {
        let key = (s.artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Artiste inconnu" : s.artist
            .trimmingCharacters(in: .whitespacesAndNewlines)).sortKey
        guard let g = library.artists.first(where: { $0.id == "artist:" + key }) else { return }
        open(.artist(g))
    }

    private func goToAlbum(_ s: Song) {
        guard let g = library.albums.first(where: { grp in grp.songs.contains(where: { $0.id == s.id }) }) else { return }
        open(.album(g))
    }

    private func open(_ route: Route) {
        ui.showNowPlaying = false
        ui.tab = .library
        ui.libraryPath = NavigationPath([route])
    }

    private func deleteCurrent() {
        guard let s = player.current else { return }
        player.remove(songID: s.id)
        library.delete(s)
        if player.current == nil { ui.showNowPlaying = false }
    }

    // MARK: Progression

    private var progress: some View {
        ProgressSection(clock: player.clock, duration: player.duration) { player.seek(to: $0) }
            .padding(.bottom, 10)
    }

    // MARK: Commandes

    private var controls: some View {
        HStack(spacing: 0) {
            Button { player.previous() } label: {
                Image(systemName: "backward.fill").font(.system(size: 34))
            }
            .frame(maxWidth: .infinity)

            Button { player.toggle() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 52))
                    .frame(width: 70)
            }
            .frame(maxWidth: .infinity)

            Button { player.next() } label: {
                Image(systemName: "forward.fill").font(.system(size: 34))
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .padding(.vertical, 12)
    }

    private var volume: some View {
        HStack(spacing: 12) {
            Image(systemName: "speaker.fill").font(.system(size: 13)).foregroundStyle(.white.opacity(0.6))
            SystemVolumeSlider().frame(height: 34)
            Image(systemName: "speaker.wave.3.fill").font(.system(size: 13)).foregroundStyle(.white.opacity(0.6))
        }
        .padding(.bottom, 14)
    }

    private var bottomRow: some View {
        HStack(spacing: 0) {
            Button { player.toggleShuffle() } label: {
                Image(systemName: "shuffle").font(.system(size: 20))
                    .foregroundStyle(player.shuffle ? Theme.accent : Color.white.opacity(0.75))
            }
            .frame(maxWidth: .infinity)

            Button { player.cycleRepeat() } label: {
                Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                    .font(.system(size: 20))
                    .foregroundStyle(player.repeatMode == .off ? Color.white.opacity(0.75) : Theme.accent)
            }
            .frame(maxWidth: .infinity)

            Button { showLyrics = true } label: {
                Image(systemName: "text.quote").font(.system(size: 20)).foregroundStyle(.white.opacity(0.75))
            }
            .frame(maxWidth: .infinity)

            AirPlayButton()
                .frame(width: 30, height: 30)
                .frame(maxWidth: .infinity)

            Button { showQueue = true } label: {
                Image(systemName: "list.bullet").font(.system(size: 20)).foregroundStyle(.white.opacity(0.75))
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - File d'attente

struct QueueView: View {
    @EnvironmentObject var player: Player
    @Environment(\.dismiss) var dismiss
    @State private var editMode: EditMode = .inactive
    @State private var confirmClear = false

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    ForEach(Array(player.queue.enumerated()), id: \.offset) { i, s in
                        Button {
                            if editMode == .inactive { player.jump(to: i) }
                        } label: {
                            HStack(spacing: 12) {
                                ArtworkView(song: s, size: 40, corner: 6)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(s.title).font(.system(size: 15, weight: i == player.index ? .semibold : .regular))
                                        .foregroundStyle(i == player.index ? Theme.accent : Color.primary).lineLimit(1)
                                    Text(s.artist).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer(minLength: 8)
                                if i == player.index {
                                    Image(systemName: "waveform").foregroundStyle(Theme.accent)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .id(i)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) { player.remove(at: i) } label: {
                                Label("Retirer", systemImage: "trash")
                            }
                        }
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                            if i != player.index {
                                Button { player.moveToPlayNext(i) } label: {
                                    Label("Lire ensuite", systemImage: "text.insert")
                                }
                                .tint(.orange)
                            }
                        }
                    }
                    .onDelete { offsets in
                        // Du bas vers le haut pour ne pas décaler les positions
                        for i in offsets.sorted(by: >) { player.remove(at: i) }
                    }
                    .onMove { source, destination in
                        player.moveInQueue(from: source, to: destination)
                    }

                    Color.clear.frame(height: 30)
                        .listRowSeparator(.hidden)
                        .moveDisabled(true)
                        .deleteDisabled(true)
                }
                .listStyle(.plain)
                .environment(\.editMode, $editMode)
                .onAppear {
                    // On ouvre directement sur le titre qui joue
                    let target = player.index
                    proxy.scrollTo(target, anchor: .center)
                    Task {
                        try? await Task.sleep(nanoseconds: 200_000_000)
                        proxy.scrollTo(target, anchor: .center)
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        HStack(spacing: 14) {
                            if editMode == .inactive {
                                Button {
                                    withAnimation { proxy.scrollTo(player.index, anchor: .center) }
                                } label: { Image(systemName: "scope") }
                            }
                            Button(editMode == .active ? "OK" : "Modifier") {
                                withAnimation { editMode = (editMode == .active ? .inactive : .active) }
                            }
                        }
                    }
                }
            }
            .navigationTitle("File d'attente")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
                ToolbarItem(placement: .bottomBar) {
                    if editMode == .active, !player.queue.isEmpty {
                        Button("Vider la file", role: .destructive) { confirmClear = true }
                    }
                }
            }
            .confirmationDialog("Vider toute la file d'attente ?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Vider et arrêter la lecture", role: .destructive) {
                    player.clear()
                    dismiss()
                }
                Button("Annuler", role: .cancel) {}
            }
        }
    }
}
