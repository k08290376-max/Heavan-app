import SwiftUI

// MARK: - Page d'un artiste : onglets Titres / Albums

enum ArtistTab { case tracks, albums }

enum ArtistAlbumOrder: String, CaseIterable, Identifiable {
    case release, name
    var id: String { rawValue }
    var label: String { self == .release ? "Date de sortie" : "Nom" }
}

struct ArtistDetailView: View {
    let group: SongGroup

    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var ui: UIState
    @Environment(\.dismiss) private var dismiss

    @State private var tab: ArtistTab = .tracks
    @AppStorage("artistAlbumOrder") private var orderRaw = ArtistAlbumOrder.release.rawValue
    @State private var searching = false
    @State private var query = ""
    @State private var editing = false
    @State private var addToPlaylist = false
    @FocusState private var searchFocused: Bool

    private var order: ArtistAlbumOrder { ArtistAlbumOrder(rawValue: orderRaw) ?? .release }

    /// Titres à jour (si on modifie les tags, la page se met à jour).
    private var live: [Song] {
        let found = library.songs(ids: group.songs.map(\.id))
        return found.isEmpty ? group.songs : found
    }

    private var filteredSongs: [Song] {
        let q = query.trimmingCharacters(in: .whitespaces).sortKey
        guard !q.isEmpty else { return live }
        return live.filter { $0.title.sortKey.contains(q) || $0.album.sortKey.contains(q) }
    }

    /// Albums de l'artiste (avec uniquement ses titres), triés : récents d'abord, ou par nom.
    private func albums(from songs: [Song]) -> [SongGroup] {
        let all = Library.albumGroups(from: songs)
        func byName(_ a: SongGroup, _ b: SongGroup) -> Bool {
            Collate.compare(a.name.sortKey, b.name.sortKey) == .orderedAscending
        }
        switch order {
        case .name:
            return all.sorted(by: byName)
        case .release:
            let known = all.filter { $0.year != nil }.sorted { a, b in
                let ya = a.year ?? 0, yb = b.year ?? 0
                return ya == yb ? byName(a, b) : ya > yb
            }
            return known + all.filter { $0.year == nil }.sorted(by: byName)
        }
    }

    private func tracks(of album: SongGroup) -> [Song] {
        album.songs.sorted { a, b in
            let x = a.trackNumber > 0 ? a.trackNumber : Int.max
            let y = b.trackNumber > 0 ? b.trackNumber : Int.max
            if x != y { return x < y }
            return Collate.compare(a.title.sortKey, b.title.sortKey) == .orderedAscending
        }
    }

    /// Tous les titres dans l'ordre affiché (album après album) : c'est la file de lecture.
    private func flatSongs(_ albums: [SongGroup]) -> [Song] { albums.flatMap { tracks(of: $0) } }

    /// La page complète de l'album (avec tous ses titres, pas seulement ceux de cet artiste).
    private func fullAlbum(_ a: SongGroup) -> SongGroup {
        library.albums.first(where: { $0.id == a.id }) ?? a
    }

    var body: some View {
        let shownAlbums = albums(from: filteredSongs)
        let flat = flatSongs(shownAlbums)

        VStack(spacing: 0) {
            topBar
            if searching { searchField }
            tabs
            Group {
                if tab == .tracks {
                    tracksList(shownAlbums, flat)
                } else {
                    albumsGrid(shownAlbums)
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $editing) { TagEditorView(songs: live) }
        .sheet(isPresented: $addToPlaylist) {
            PlaylistPicker(songIDs: live.map(\.id)).presentationDetents([.medium])
        }
        .onDisappear { ui.endSelecting() }
    }

    // MARK: Barre du haut

    private var topBar: some View {
        HStack(spacing: 14) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 20, weight: .medium))
                    .frame(width: 40, height: 44)
                    .contentShape(Rectangle())
            }
            Text(group.name)
                .font(.system(size: 28, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 4)
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    searching.toggle()
                    if searching { searchFocused = true } else { query = ""; searchFocused = false }
                }
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 20))
                    .frame(width: 38, height: 44)
                    .contentShape(Rectangle())
            }
            Menu {
                Button { playNextAll() } label: { Label("Lire ensuite", systemImage: "text.insert") }
                Button { queueAll() } label: { Label("Ajouter à la file", systemImage: "text.append") }
                Button { addToPlaylist = true } label: { Label("Ajouter à une playlist", systemImage: "music.note.list") }
                Button { ui.startSelecting(all: flatSongs(albums(from: live)).map(\.id)) } label: {
                    Label("Sélectionner", systemImage: "checkmark.circle")
                }
                Button { editing = true } label: { Label("Modifier les infos (et la pochette)", systemImage: "pencil") }
            } label: {
                Image(systemName: "ellipsis")
                    .rotationEffect(.degrees(90))
                    .font(.system(size: 20, weight: .semibold))
                    .frame(width: 38, height: 44)
                    .contentShape(Rectangle())
            }
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 12)
        .padding(.top, 4)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Rechercher chez \(group.name)", text: $query)
                .focused($searchFocused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .glassRounded(14)
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
    }

    // MARK: Onglets

    private var tabs: some View {
        let songCount = filteredSongs.count
        let albumCount = Library.albumGroups(from: filteredSongs).count
        return HStack(spacing: 0) {
            tabButton("Titres (\(songCount))", .tracks)
            tabButton("Albums (\(albumCount))", .albums)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func tabButton(_ title: String, _ t: ArtistTab) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { tab = t }
            ui.endSelecting()
        } label: {
            Text(title)
                .font(.system(size: 17, weight: tab == t ? .semibold : .regular))
                .foregroundStyle(tab == t ? Color.primary : Color.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background {
                    if tab == t { Capsule().fill(Color.primary.opacity(0.1)) }
                }
        }
        .buttonStyle(.plain)
    }

    // MARK: Onglet Titres

    private func tracksList(_ albums: [SongGroup], _ flat: [Song]) -> some View {
        List {
            HStack(spacing: 12) {
                Spacer()
                roundButton("shuffle") { player.playShuffled(flat) }
                roundButton("play.fill") { player.play(flat) }
            }
            .disabled(flat.isEmpty)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))

            ForEach(albums) { album in
                Button {
                    ui.libraryPath.append(Route.album(fullAlbum(album)))
                } label: {
                    HStack(spacing: 14) {
                        ArtworkView(song: album.songs.first, size: 84, corner: 14)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(album.name)
                                .font(.system(size: 19, weight: .semibold))
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Text(album.year.map { String($0) } ?? "Année inconnue")
                                .font(.system(size: 15))
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 18, leading: 16, bottom: 8, trailing: 16))

                let list = tracks(of: album)
                ForEach(Array(list.enumerated()), id: \.element.id) { i, song in
                    SongRow(song: song, songs: flat,
                            showArtwork: false,
                            showTrackNumber: true,
                            showArtist: false,
                            showDuration: true,
                            displayNumber: i + 1)
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 8))
                }
            }

            if albums.isEmpty {
                Text("Aucun résultat")
                    .font(.system(size: 15)).foregroundStyle(.secondary)
                    .listRowSeparator(.hidden)
            }
            ListBottomSpace()
        }
        .listStyle(.plain)
    }

    private func roundButton(_ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 52, height: 52)
                .background(Circle().fill(Color.primary.opacity(0.1)))
        }
        .buttonStyle(.plain)
    }

    // MARK: Onglet Albums

    private let columns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

    private func albumsGrid(_ albums: [SongGroup]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Menu {
                    Picker("Trier par", selection: $orderRaw) {
                        ForEach(ArtistAlbumOrder.allCases) { o in Text(o.label).tag(o.rawValue) }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(order.label)
                        Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold))
                    }
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(Capsule().fill(Color.primary.opacity(0.1)))
                }

                LazyVGrid(columns: columns, spacing: 20) {
                    ForEach(albums) { a in
                        NavigationLink(value: Route.album(fullAlbum(a))) {
                            VStack(alignment: .leading, spacing: 6) {
                                GeometryReader { geo in
                                    ArtworkView(song: a.songs.first, size: geo.size.width, corner: 20)
                                }
                                .aspectRatio(1, contentMode: .fit)
                                Text(a.name)
                                    .font(.system(size: 17, weight: .medium))
                                    .lineLimit(1)
                                Text(a.year.map { String($0) } ?? "Inconnu")
                                    .font(.system(size: 15))
                                    .foregroundStyle(.secondary)
                            }
                            .foregroundStyle(.primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                ChromeSpacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
        }
    }

    // MARK: Actions

    private func playNextAll() {
        let list = flatSongs(albums(from: live))
        if player.queue.isEmpty { player.play(list); return }
        for s in list.reversed() { player.playNext(s) }
    }

    private func queueAll() {
        let list = flatSongs(albums(from: live))
        if player.queue.isEmpty { player.play(list); return }
        for s in list { player.addToQueue(s) }
    }
}
