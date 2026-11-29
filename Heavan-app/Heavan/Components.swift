import SwiftUI

// MARK: - Pochette

struct ArtworkView: View {
    let song: Song?
    var size: CGFloat = 48
    var corner: CGFloat = 8
    @State private var image: UIImage?

    private var radius: CGFloat {
        switch Appearance.artStyle {
        case .rounded: return corner
        case .square: return 2
        case .circle: return size / 2
        }
    }

    var body: some View {
        ZStack {
            Theme.artBackground
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.38, weight: .light))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .task(id: song?.id) {
            image = nil
            if let song { image = await Artwork.image(for: song) }
        }
    }
}

// MARK: - Ligne de titre

struct SongRow: View {
    let song: Song
    var songs: [Song]
    var showArtwork = true
    var showTrackNumber = false

    @EnvironmentObject var player: Player
    @EnvironmentObject var library: Library
    @State private var addToPlaylist = false
    @State private var editingTags = false

    var isCurrent: Bool { player.current?.id == song.id }

    var body: some View {
        Button {
            if let i = songs.firstIndex(where: { $0.id == song.id }) {
                player.play(songs, startAt: i)
            }
        } label: {
            HStack(spacing: 12) {
                if showTrackNumber {
                    Text(song.trackNumber > 0 ? "\(song.trackNumber)" : "–")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                        .frame(width: 26)
                } else if showArtwork && Appearance.showCovers {
                    ArtworkView(song: song, size: 46)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title)
                        .font(.system(size: 16, weight: isCurrent ? .semibold : .regular))
                        .foregroundStyle(isCurrent ? Theme.accent : Color.primary)
                        .lineLimit(1)
                    Text(song.artist.isEmpty ? "Artiste inconnu" : song.artist)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if library.isFavorite(song.id) {
                    Image(systemName: "heart.fill").font(.system(size: 12)).foregroundStyle(Theme.accent)
                }
                Text(Fmt.time(song.duration))
                    .font(.system(size: 13).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button { player.playNext(song) } label: { Label("Lire ensuite", systemImage: "text.insert") }
            Button { player.addToQueue(song) } label: { Label("Ajouter à la file", systemImage: "text.append") }
            Button { library.toggleFavorite(song.id) } label: {
                Label(library.isFavorite(song.id) ? "Retirer des favoris" : "Ajouter aux favoris",
                      systemImage: library.isFavorite(song.id) ? "heart.slash" : "heart")
            }
            Button { addToPlaylist = true } label: { Label("Ajouter à une playlist", systemImage: "music.note.list") }
            Button { editingTags = true } label: { Label("Modifier les infos", systemImage: "pencil") }
        }
        .sheet(isPresented: $editingTags) {
            TagEditorView(songs: [song])
        }
        .sheet(isPresented: $addToPlaylist) {
            PlaylistPicker(songID: song.id)
                .presentationDetents([.medium])
        }
    }
}

// MARK: - Choix de playlist

struct PlaylistPicker: View {
    let songID: String
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) var dismiss
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField("Nouvelle playlist", text: $newName)
                        Button("Créer") {
                            library.createPlaylist(name: newName, songIDs: [songID])
                            dismiss()
                        }
                        .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                Section("Mes playlists") {
                    ForEach(library.playlists) { p in
                        Button {
                            library.add(songID: songID, to: p.id)
                            dismiss()
                        } label: {
                            HStack {
                                Text(p.name).foregroundStyle(.primary)
                                Spacer()
                                if p.songIDs.contains(songID) {
                                    Image(systemName: "checkmark").foregroundStyle(Theme.accent)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Ajouter à…")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
        }
    }
}

// MARK: - Barre d'actions (lecture / aléatoire)

struct PlayShuffleBar: View {
    let songs: [Song]
    @EnvironmentObject var player: Player

    var body: some View {
        HStack(spacing: 12) {
            Button { player.play(songs) } label: {
                Label("Lecture", systemImage: "play.fill")
                    .font(.system(size: 15, weight: .medium))
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background(Theme.accent.opacity(0.12), in: Capsule())
            }
            Button { player.playShuffled(songs) } label: {
                Label("Aléatoire", systemImage: "shuffle")
                    .font(.system(size: 15, weight: .medium))
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background(Theme.accent.opacity(0.12), in: Capsule())
            }
        }
        .foregroundStyle(Theme.accent)
        .disabled(songs.isEmpty)
    }
}

// MARK: - Mini lecteur

struct MiniPlayer: View {
    var onTap: () -> Void
    @EnvironmentObject var player: Player

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                Rectangle().fill(Theme.accent)
                    .frame(width: player.duration > 0 ? geo.size.width * player.currentTime / player.duration : 0)
            }
            .frame(height: 2)

            HStack(spacing: 12) {
                ArtworkView(song: player.current, size: 42, corner: 6)
                VStack(alignment: .leading, spacing: 2) {
                    Text(player.current?.title ?? "").font(.system(size: 15, weight: .medium)).lineLimit(1)
                    Text(player.current?.artist ?? "").font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Button { player.toggle() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 20))
                }
                Button { player.next() } label: {
                    Image(systemName: "forward.fill").font(.system(size: 18))
                }
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .contentShape(Rectangle())
            .onTapGesture(perform: onTap)
        }
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

// MARK: - En-tête vide

struct EmptyState: View {
    let icon: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 40, weight: .light)).foregroundStyle(.secondary)
            Text(title).font(.system(size: 18, weight: .medium))
            Text(message).font(.system(size: 14)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
