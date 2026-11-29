import SwiftUI

struct NowPlayingView: View {
    @EnvironmentObject var player: Player
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) var dismiss

    @State private var dragging = false
    @State private var dragValue: Double = 0
    @State private var showQueue = false
    @State private var showLyrics = false
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var artSize: CGFloat { sizeClass == .regular ? 420 : 300 }

    var body: some View {
        VStack(spacing: 0) {
            topBar

            Spacer(minLength: 12)

            ArtworkView(song: player.current, size: artSize, corner: 20)
                .shadow(color: .black.opacity(0.12), radius: 20, y: 10)
                .scaleEffect(player.isPlaying ? 1 : 0.92)
                .animation(.spring(response: 0.4, dampingFraction: 0.75), value: player.isPlaying)
                .frame(maxWidth: .infinity)

            Spacer(minLength: 20)

            titleBlock
            progress
            controls
            bottomRow

            Spacer(minLength: 12)
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(Color(UIColor.systemBackground).ignoresSafeArea())
        .sheet(isPresented: $showQueue) { QueueView().presentationDetents([.medium, .large]) }
        .sheet(isPresented: $showLyrics) { LyricsView().presentationDetents([.large]) }
    }

    // MARK: Haut

    private var topBar: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "chevron.down").font(.system(size: 18, weight: .medium))
                    .frame(width: 40, height: 40)
            }
            Spacer()
            Text("Lecture en cours").font(.system(size: 14)).foregroundStyle(.secondary)
            Spacer()
            Menu {
                Section("Minuteur de sommeil") {
                    ForEach([15, 30, 45, 60], id: \.self) { m in
                        Button("\(m) min") { player.setSleep(minutes: m) }
                    }
                    if player.sleepRemaining != nil {
                        Button("Désactiver", role: .destructive) { player.setSleep(minutes: nil) }
                    }
                }
            } label: {
                Image(systemName: player.sleepRemaining == nil ? "moon" : "moon.fill")
                    .font(.system(size: 18))
                    .frame(width: 40, height: 40)
            }
        }
        .foregroundStyle(.primary)
        .padding(.top, 8)
    }

    // MARK: Titre

    private var titleBlock: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text(player.current?.title ?? "")
                    .font(.system(size: 22, weight: .semibold)).lineLimit(2)
                Text(player.current?.artist.isEmpty == false ? player.current!.artist : "Artiste inconnu")
                    .font(.system(size: 16)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if let s = player.current {
                Button { library.toggleFavorite(s.id) } label: {
                    Image(systemName: library.isFavorite(s.id) ? "heart.fill" : "heart")
                        .font(.system(size: 22))
                        .foregroundStyle(library.isFavorite(s.id) ? Theme.accent : Color.primary)
                }
            }
        }
        .padding(.bottom, 16)
    }

    // MARK: Progression

    private var progress: some View {
        VStack(spacing: 4) {
            Slider(value: Binding(
                get: { dragging ? dragValue : player.currentTime },
                set: { dragValue = $0 }
            ), in: 0...max(player.duration, 1)) { editing in
                dragging = editing
                if !editing { player.seek(to: dragValue) }
            }
            HStack {
                Text(Fmt.time(dragging ? dragValue : player.currentTime))
                Spacer()
                Text("-" + Fmt.time(max(player.duration - (dragging ? dragValue : player.currentTime), 0)))
            }
            .font(.system(size: 12).monospacedDigit())
            .foregroundStyle(.secondary)
        }
        .padding(.bottom, 12)
    }

    // MARK: Commandes

    private var controls: some View {
        HStack(spacing: 0) {
            Button { player.toggleShuffle() } label: {
                Image(systemName: "shuffle").font(.system(size: 20))
                    .foregroundStyle(player.shuffle ? Theme.accent : Color.secondary)
            }
            .frame(maxWidth: .infinity)

            Button { player.previous() } label: {
                Image(systemName: "backward.fill").font(.system(size: 28))
            }
            .frame(maxWidth: .infinity)

            Button { player.toggle() } label: {
                Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 68, weight: .light))
            }
            .frame(maxWidth: .infinity)

            Button { player.next() } label: {
                Image(systemName: "forward.fill").font(.system(size: 28))
            }
            .frame(maxWidth: .infinity)

            Button { player.cycleRepeat() } label: {
                Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                    .font(.system(size: 20))
                    .foregroundStyle(player.repeatMode == .off ? Color.secondary : Theme.accent)
            }
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(.primary)
        .padding(.bottom, 16)
    }

    private var bottomRow: some View {
        HStack {
            if let r = player.sleepRemaining {
                Label(Fmt.time(Double(r)), systemImage: "moon.fill")
                    .font(.system(size: 13).monospacedDigit()).foregroundStyle(.secondary)
            }
            Spacer()
            Button { showLyrics = true } label: {
                Image(systemName: "text.quote").font(.system(size: 20))
            }
            .foregroundStyle(.primary)
            .padding(.trailing, 22)
            Button { showQueue = true } label: {
                Image(systemName: "list.bullet").font(.system(size: 20))
            }
            .foregroundStyle(.primary)
        }
    }
}

// MARK: - File d'attente

struct QueueView: View {
    @EnvironmentObject var player: Player
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(player.queue.enumerated()), id: \.offset) { i, s in
                    Button { player.jump(to: i) } label: {
                        HStack(spacing: 12) {
                            ArtworkView(song: s, size: 40, corner: 6)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.title).font(.system(size: 15, weight: i == player.index ? .semibold : .regular))
                                    .foregroundStyle(i == player.index ? Theme.accent : Color.primary).lineLimit(1)
                                Text(s.artist).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle("File d'attente")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
        }
    }
}
