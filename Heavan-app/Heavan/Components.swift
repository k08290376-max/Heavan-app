import SwiftUI

// MARK: - Style "verre" (boutons et barres translucides)

extension View {
    func glassCapsule() -> some View {
        background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5))
    }

    func glassCircle() -> some View {
        background(.ultraThinMaterial, in: Circle())
            .overlay(Circle().strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5))
    }

    func glassRounded(_ radius: CGFloat) -> some View {
        background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5))
    }
}

// MARK: - Marge de fin de liste (le dernier titre doit pouvoir remonter au-dessus de la barre du bas)

struct ListBottomSpace: View {
    @EnvironmentObject var ui: UIState
    var body: some View {
        Color.clear
            .frame(height: ui.chromeHeight + 16)
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            .allowsHitTesting(false)
    }
}

/// Même chose pour les ScrollView.
struct ChromeSpacer: View {
    @EnvironmentObject var ui: UIState
    var body: some View { Color.clear.frame(height: ui.chromeHeight + 16) }
}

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
        .task(id: "\(song?.id ?? "")#\(song.map { Artwork.revision(for: $0.id) } ?? 0)") {
            guard let song else { image = nil; return }
            if size <= 200 {
                if let hit = Artwork.cachedThumbnail(for: song, side: size) { image = hit; return }
                image = nil
                image = await Artwork.thumbnail(for: song, side: size)
            } else {
                image = nil
                image = await Artwork.image(for: song)
            }
        }
    }
}

// MARK: - Ligne de titre

struct SongRow: View {
    let song: Song
    var songs: [Song]
    var showArtwork = true
    var showTrackNumber = false
    var showArtist = true
    var showDuration = false
    var displayNumber: Int? = nil

    @EnvironmentObject var player: Player
    @EnvironmentObject var library: Library
    @EnvironmentObject var ui: UIState
    @State private var addToPlaylist = false
    @State private var editingTags = false
    @State private var confirmDelete = false

    private var isCurrent: Bool { player.current?.id == song.id }

    var body: some View {
        HStack(spacing: 4) {
            Button {
                if ui.selecting {
                    ui.toggle(song.id)
                } else if let i = songs.firstIndex(where: { $0.id == song.id }) {
                    player.play(songs, startAt: i)
                }
            } label: {
                HStack(spacing: 12) {
                    if ui.selecting {
                        Image(systemName: ui.isSelected(song.id) ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 22))
                            .foregroundStyle(ui.isSelected(song.id) ? Theme.accent : Color.secondary)
                    }
                    leading
                    VStack(alignment: .leading, spacing: 2) {
                        Text(song.title)
                            .font(.system(size: 17, weight: isCurrent ? .semibold : .regular))
                            .foregroundStyle(isCurrent ? Theme.accent : Color.primary)
                            .lineLimit(1)
                        if showArtist {
                            Text(song.artist.isEmpty ? "Artiste inconnu" : song.artist)
                                .font(.system(size: 14))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 8)
                    if showDuration {
                        Text(Fmt.time(song.duration))
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !ui.selecting {
                Menu {
                    actions
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 40, height: 40)
                        .contentShape(Rectangle())
                }
            }
        }
        .contextMenu { if !ui.selecting { actions } }
        // Glisser vers la gauche : playlist / lire ensuite
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if !ui.selecting {
                Button { addToPlaylist = true } label: {
                    Label("Playlist", systemImage: "music.note.list")
                }
                .tint(Theme.accent)
                Button {
                    player.playNext(song)
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                } label: {
                    Label("Lire ensuite", systemImage: "text.insert")
                }
                .tint(.orange)
            }
        }
        // Glisser vers la droite : supprimer
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            if !ui.selecting {
                Button(role: .destructive) { confirmDelete = true } label: {
                    Label("Supprimer", systemImage: "trash")
                }
            }
        }
        .confirmationDialog("Supprimer « \(song.title) » ?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Supprimer de la bibliothèque", role: .destructive) {
                player.remove(songID: song.id)
                library.delete(song)
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Le fichier MP3 sera supprimé de Heavan.")
        }
        .sheet(isPresented: $addToPlaylist) {
            PlaylistPicker(songIDs: [song.id])
                .presentationDetents([.medium])
        }
        .sheet(isPresented: $editingTags) {
            TagEditorView(songs: [song])
        }
    }

    @ViewBuilder private var leading: some View {
        if showTrackNumber {
            Group {
                if isCurrent {
                    Image(systemName: "waveform").foregroundStyle(Theme.accent)
                } else {
                    Text(displayNumber.map { String($0) } ?? (song.trackNumber > 0 ? "\(song.trackNumber)" : "–"))
                        .foregroundStyle(.secondary)
                }
            }
            .font(.system(size: 15))
            .frame(width: 28)
        } else if showArtwork && Appearance.showCovers {
            ArtworkView(song: song, size: 48)
        }
    }

    @ViewBuilder private var actions: some View {
        Button { ui.startSelecting(all: songs.map(\.id), first: song.id) } label: {
            Label("Sélectionner", systemImage: "checkmark.circle")
        }
        Button { player.playNext(song) } label: { Label("Lire ensuite", systemImage: "text.insert") }
        Button { player.addToQueue(song) } label: { Label("Ajouter à la file", systemImage: "text.append") }
        Button { library.toggleFavorite(song.id) } label: {
            Label(library.isFavorite(song.id) ? "Retirer des favoris" : "Ajouter aux favoris",
                  systemImage: library.isFavorite(song.id) ? "heart.slash" : "heart")
        }
        Button { addToPlaylist = true } label: { Label("Ajouter à une playlist", systemImage: "music.note.list") }
        Button { editingTags = true } label: { Label("Modifier les infos", systemImage: "pencil") }
    }
}

// MARK: - Choix de playlist (un ou plusieurs titres)

struct PlaylistPicker: View {
    let songIDs: [String]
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
                            library.createPlaylist(name: newName, songIDs: songIDs)
                            dismiss()
                        }
                        .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                Section("Mes playlists") {
                    ForEach(library.playlists) { p in
                        Button {
                            for id in songIDs { library.add(songID: id, to: p.id) }
                            dismiss()
                        } label: {
                            HStack {
                                Text(p.name).foregroundStyle(.primary)
                                Spacer()
                                if !songIDs.isEmpty && songIDs.allSatisfy({ p.songIDs.contains($0) }) {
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

// MARK: - Boutons Lecture / Aléatoire

struct PlayShuffleBar: View {
    let songs: [Song]
    var compact = false
    @EnvironmentObject var player: Player

    var body: some View {
        HStack(spacing: compact ? 8 : 12) {
            Button { player.play(songs) } label: { pill("Lecture", "play.fill") }
            Button { player.playShuffled(songs) } label: { pill("Aléatoire", "shuffle") }
            if compact { Spacer(minLength: 0) }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.accent)
        .disabled(songs.isEmpty)
    }

    @ViewBuilder private func pill(_ title: String, _ icon: String) -> some View {
        if compact {
            Label(title, systemImage: icon)
                .font(.system(size: 14, weight: .medium))
                .padding(.horizontal, 14)
                .frame(height: 32)
                .background(Color.primary.opacity(0.07), in: Capsule())
        } else {
            Label(title, systemImage: icon)
                .font(.system(size: 18, weight: .semibold))
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(Color(UIColor.secondarySystemBackground),
                            in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }
}

// MARK: - Mini lecteur flottant

struct MiniPlayer: View {
    var onTap: () -> Void
    @EnvironmentObject var player: Player

    private var idle: Bool { player.current == nil }

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(song: player.current, size: 46, corner: 10)
            VStack(alignment: .leading, spacing: 2) {
                if idle {
                    Text("Aucune lecture")
                        .font(.system(size: 19, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
                } else {
                    Text(player.current?.title ?? "")
                        .font(.system(size: 16, weight: .semibold)).lineLimit(1)
                    Text(player.current?.artist ?? "")
                        .font(.system(size: 14)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Button { player.previous() } label: {
                Image(systemName: "backward.fill").font(.system(size: 20))
            }
            Button { player.toggle() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 26)).frame(width: 34)
            }
            Button { player.next() } label: {
                Image(systemName: "forward.fill").font(.system(size: 20))
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .disabled(idle)
        .opacity(idle ? 0.55 : 1)
        .padding(.leading, 10).padding(.trailing, 16).padding(.vertical, 8)
        .glassCapsule()
        .contentShape(Capsule())
        .onTapGesture(perform: onTap)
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

// MARK: - Barre d'actions de la sélection

struct SelectionBar: View {
    @EnvironmentObject var ui: UIState
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player

    @State private var frozen: [Song] = []
    @State private var pickPlaylist = false
    @State private var editing = false
    @State private var confirmDelete = false

    private var chosen: [Song] { library.songs(ids: ui.selectedIDs) }
    private var count: Int { ui.selectedIDs.count }
    private var allSelected: Bool { count > 0 && count == ui.selectableIDs.count }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button("Terminé") { ui.endSelecting() }
                    .fontWeight(.semibold)
                Spacer()
                Text(count == 0 ? "Choisis des titres" : "\(count) sélectionné\(count > 1 ? "s" : "")")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Button(allSelected ? "Aucun" : "Tout") {
                    if allSelected { ui.selectedIDs = [] } else { ui.selectAll() }
                }
            }
            .padding(.horizontal, 4)

            HStack(spacing: 0) {
                action("play.fill", "Lire") {
                    player.play(chosen)
                    ui.endSelecting()
                }
                action("music.note.list", "Playlist") {
                    frozen = chosen
                    pickPlaylist = true
                }
                action("text.append", "File") {
                    for s in chosen { player.addToQueue(s) }
                    ui.endSelecting()
                }
                action(allFavorite ? "heart.slash" : "heart", "Favoris") {
                    for s in chosen where library.isFavorite(s.id) == allFavorite { library.toggleFavorite(s.id) }
                    ui.endSelecting()
                }
                Menu {
                    Button {
                        for s in chosen.reversed() { player.playNext(s) }
                        ui.endSelecting()
                    } label: { Label("Lire ensuite", systemImage: "text.insert") }
                    Button {
                        frozen = chosen
                        editing = true
                    } label: { Label("Modifier les infos", systemImage: "pencil") }
                    Button(role: .destructive) {
                        frozen = chosen
                        confirmDelete = true
                    } label: { Label("Supprimer", systemImage: "trash") }
                } label: {
                    label("ellipsis.circle", "Plus")
                }
                .frame(maxWidth: .infinity)
                .disabled(count == 0)
            }
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .padding(.bottom, 8)
        .glassRounded(26)
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 4)
        .sheet(isPresented: $pickPlaylist, onDismiss: { ui.endSelecting() }) {
            PlaylistPicker(songIDs: frozen.map(\.id)).presentationDetents([.medium])
        }
        .sheet(isPresented: $editing, onDismiss: { ui.endSelecting() }) {
            TagEditorView(songs: frozen)
        }
        .confirmationDialog("Supprimer \(frozen.count) titre\(frozen.count > 1 ? "s" : "") ?",
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Supprimer de la bibliothèque", role: .destructive) {
                for s in frozen { player.remove(songID: s.id) }
                library.delete(frozen)
                ui.endSelecting()
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Les fichiers MP3 seront supprimés de ton iPhone. Cette action est définitive.")
        }
    }

    private var allFavorite: Bool {
        !chosen.isEmpty && chosen.allSatisfy { library.isFavorite($0.id) }
    }

    private func label(_ icon: String, _ title: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 21, weight: .medium))
            Text(title).font(.system(size: 11, weight: .medium))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private func action(_ icon: String, _ title: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) { label(icon, title) }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)
            .disabled(count == 0)
            .opacity(count == 0 ? 0.35 : 1)
    }
}
