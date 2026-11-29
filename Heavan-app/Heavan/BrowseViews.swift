import SwiftUI
import UniformTypeIdentifiers

// MARK: - Destinations communes

private struct RouteDestinations: ViewModifier {
    func body(content: Content) -> some View {
        content.navigationDestination(for: Route.self) { route in
            switch route {
            case .artist(let g): GroupDetailView(group: g, kind: .artist)
            case .album(let g): GroupDetailView(group: g, kind: .album)
            case .genre(let g): GroupDetailView(group: g, kind: .genre)
            case .playlist(let id): PlaylistDetailView(playlistID: id)
            }
        }
    }
}

extension View {
    func heavanDestinations() -> some View { modifier(RouteDestinations()) }
}

enum GroupKind {
    case artist, album, genre
}

// MARK: - Liste (artistes / genres)

struct GroupListView: View {
    let kind: GroupKind
    @EnvironmentObject var library: Library
    @State private var search = ""
    @AppStorage("artistsAscending") private var artistsAsc = true
    @AppStorage("genresAscending") private var genresAsc = true

    private var ascending: Bool { kind == .artist ? artistsAsc : genresAsc }

    private func toggleOrder() {
        if kind == .artist { artistsAsc.toggle() } else { genresAsc.toggle() }
    }

    private var groups: [SongGroup] {
        let base = kind == .artist ? library.artists : library.genres   // déjà triés A → Z
        let all = ascending ? base : Array(base.reversed())
        let q = search.sortKey
        return q.isEmpty ? all : all.filter { $0.name.sortKey.contains(q) }
    }

    private var sections: [(String, [SongGroup])] {
        var out: [(String, [SongGroup])] = []
        for g in groups {
            let l = SongSorter.letter(g.name.sortKey)
            if out.last?.0 == l { out[out.count - 1].1.append(g) } else { out.append((l, [g])) }
        }
        return out
    }

    var body: some View {
        NavigationStack {
            Group {
                if groups.isEmpty && search.isEmpty {
                    EmptyState(icon: kind == .artist ? "music.mic" : "guitars",
                               title: kind == .artist ? "Aucun artiste" : "Aucun genre",
                               message: "Ajoute des titres pour les voir apparaître ici.")
                } else {
                    ScrollViewReader { proxy in
                        ZStack(alignment: .trailing) {
                            List {
                                ForEach(sections, id: \.0) { letter, items in
                                    Section {
                                        ForEach(items) { g in
                                            NavigationLink(value: kind == .artist ? Route.artist(g) : Route.genre(g)) {
                                                HStack(spacing: 12) {
                                                    ArtworkView(song: g.songs.first, size: 46, corner: 23)
                                                    VStack(alignment: .leading, spacing: 2) {
                                                        Text(g.name).font(.system(size: 16)).lineLimit(1)
                                                        Text("\(g.songs.count) titre\(g.songs.count > 1 ? "s" : "")")
                                                            .font(.system(size: 13)).foregroundStyle(.secondary)
                                                    }
                                                }
                                            }
                                            .listRowSeparator(.hidden)
                                        }
                                    } header: {
                                        Text(letter)
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(Theme.accent)
                                            .id(letter)
                                    }
                                }
                            }
                            .listStyle(.plain)
                            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Rechercher")

                            if sections.count > 1 {
                                IndexBar(letters: sections.map(\.0)) { proxy.scrollTo($0, anchor: .top) }
                                    .padding(.trailing, 2)
                            }
                        }
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { toggleOrder() } label: {
                        HStack(spacing: 4) {
                            Image(systemName: ascending ? "arrow.up" : "arrow.down")
                            Text(ascending ? "A → Z" : "Z → A")
                        }
                        .font(.system(size: 14, weight: .medium))
                    }
                }
            }
            .heavanDestinations()
        }
    }
}

// MARK: - Albums (grille)

enum AlbumSort: String, CaseIterable, Identifiable {
    case name, artist, year
    var id: String { rawValue }
    var label: String {
        switch self {
        case .name: return "Nom"
        case .artist: return "Artiste"
        case .year: return "Date de sortie"
        }
    }
    func directionLabel(_ asc: Bool) -> String {
        switch self {
        case .year: return asc ? "Plus ancien d'abord" : "Plus récent d'abord"
        default: return asc ? "A → Z" : "Z → A"
        }
    }
}

struct AlbumsGridView: View {
    @EnvironmentObject var library: Library
    @State private var search = ""
    @AppStorage("albumSort") private var sortRaw = AlbumSort.name.rawValue
    @AppStorage("albumAscending") private var ascending = true

    private var sort: AlbumSort { AlbumSort(rawValue: sortRaw) ?? .name }

    private var albums: [SongGroup] {
        let q = search.sortKey
        let list = q.isEmpty ? library.albums : library.albums.filter {
            $0.name.sortKey.contains(q) || $0.artistName.sortKey.contains(q)
        }

        func byName(_ a: SongGroup, _ b: SongGroup) -> Bool {
            Collate.compare(a.name.sortKey, b.name.sortKey) == .orderedAscending
        }

        switch sort {
        case .name:
            return list.sorted { ascending ? byName($0, $1) : byName($1, $0) }
        case .artist:
            return list.sorted { a, b in
                let r = Collate.compare(a.artistName.sortKey, b.artistName.sortKey)
                if r == .orderedSame { return byName(a, b) }
                return ascending ? r == .orderedAscending : r == .orderedDescending
            }
        case .year:
            // Les albums sans année restent toujours à la fin
            let known = list.filter { $0.year != nil }.sorted { a, b in
                let ya = a.year ?? 0, yb = b.year ?? 0
                if ya == yb { return byName(a, b) }
                return ascending ? ya < yb : ya > yb
            }
            let unknown = list.filter { $0.year == nil }.sorted(by: byName)
            return known + unknown
        }
    }

    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 230), spacing: 14)]

    var body: some View {
        NavigationStack {
            Group {
                if albums.isEmpty && search.isEmpty {
                    EmptyState(icon: "square.stack", title: "Aucun album", message: "Ajoute des titres pour les voir apparaître ici.")
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 18) {
                            ForEach(albums) { a in
                                NavigationLink(value: Route.album(a)) {
                                    VStack(alignment: .leading, spacing: 6) {
                                        GeometryReader { geo in
                                            ArtworkView(song: a.songs.first, size: geo.size.width, corner: 12)
                                        }
                                        .aspectRatio(1, contentMode: .fit)
                                        Text(a.name).font(.system(size: 14, weight: .medium)).lineLimit(1)
                                        Text((a.artistName.isEmpty ? "Artiste inconnu" : a.artistName)
                                             + (a.year.map { " · \($0)" } ?? ""))
                                            .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    .foregroundStyle(.primary)
                                }
                            }
                        }
                        .padding(16)
                    }
                    .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Rechercher")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Menu {
                        Picker("Trier par", selection: $sortRaw) {
                            ForEach(AlbumSort.allCases) { s in Text(s.label).tag(s.rawValue) }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(sort.label)
                            Image(systemName: "chevron.down").font(.system(size: 10))
                        }
                        .font(.system(size: 14, weight: .medium))
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { ascending.toggle() } label: {
                        HStack(spacing: 4) {
                            Image(systemName: ascending ? "arrow.up" : "arrow.down")
                            Text(sort.directionLabel(ascending))
                        }
                        .font(.system(size: 14, weight: .medium))
                    }
                }
            }
            .onChange(of: sortRaw) { newValue in
                // Date de sortie : les plus récents d'abord. Sinon A → Z.
                ascending = (newValue != AlbumSort.year.rawValue)
            }
            .heavanDestinations()
        }
    }
}

// MARK: - Détail (artiste / album / genre)

struct GroupDetailView: View {
    let group: SongGroup
    let kind: GroupKind

    private var songs: [Song] {
        // Album : par numéro de piste. Sinon : par titre.
        kind == .album ? SongSorter.sorted(group.songs, by: .album) : SongSorter.sorted(group.songs, by: .title)
    }

    var body: some View {
        List {
            VStack(spacing: 14) {
                if kind == .album {
                    ArtworkView(song: group.songs.first, size: 180, corner: 14)
                    VStack(spacing: 2) {
                        Text(group.name).font(.system(size: 20, weight: .semibold)).multilineTextAlignment(.center)
                        Text(group.artistName).font(.system(size: 14)).foregroundStyle(.secondary)
                    }
                }
                PlayShuffleBar(songs: songs)
            }
            .frame(maxWidth: .infinity)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))

            ForEach(songs) { s in
                SongRow(song: s, songs: songs, showArtwork: kind != .album, showTrackNumber: kind == .album)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .navigationTitle(kind == .album ? "" : group.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Playlists

struct PlaylistsView: View {
    @EnvironmentObject var library: Library
    @State private var creating = false
    @State private var newName = ""
    @State private var exporting = false
    @State private var importing = false
    @State private var exportDoc = BackupDocument(data: Data())
    @State private var importMessage = ""
    @State private var showImportMessage = false

    var body: some View {
        NavigationStack {
            List {
                Button { creating = true } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "plus")
                            .font(.system(size: 18, weight: .medium))
                            .frame(width: 46, height: 46)
                            .background(Theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .foregroundStyle(Theme.accent)
                        Text("Nouvelle playlist").font(.system(size: 16)).foregroundStyle(.primary)
                    }
                }
                .listRowSeparator(.hidden)

                NavigationLink(value: Route.playlist(Self.favoritesID)) {
                    row(icon: "heart.fill", name: "Favoris", count: library.favoriteSongs.count)
                }
                .listRowSeparator(.hidden)

                ForEach(library.playlists) { p in
                    NavigationLink(value: Route.playlist(p.id)) {
                        row(icon: "music.note.list", name: p.name, count: library.songs(ids: p.songIDs).count)
                    }
                    .listRowSeparator(.hidden)
                }
                .onDelete { offsets in
                    for i in offsets { library.deletePlaylist(library.playlists[i].id) }
                }

                Section("Sauvegarde") {
                    Button {
                        exportDoc = BackupDocument(data: library.backupData())
                        exporting = true
                    } label: {
                        Label("Exporter mes playlists et favoris", systemImage: "square.and.arrow.up")
                    }
                    Button { importing = true } label: {
                        Label("Importer une sauvegarde", systemImage: "square.and.arrow.down")
                    }
                }
                .listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .toolbar(.hidden, for: .navigationBar)
            .heavanDestinations()
            .alert("Nouvelle playlist", isPresented: $creating) {
                TextField("Nom", text: $newName)
                Button("Créer") { library.createPlaylist(name: newName); newName = "" }
                Button("Annuler", role: .cancel) { newName = "" }
            }
        }
        .fileExporter(isPresented: $exporting, document: exportDoc, contentType: .json,
                      defaultFilename: "Heavan-playlists") { _ in }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            guard case .success(let url) = result else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url) {
                importMessage = library.importBackup(data)
            } else {
                importMessage = "Impossible de lire ce fichier."
            }
            showImportMessage = true
        }
        .alert("Import terminé", isPresented: $showImportMessage) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importMessage)
        }
    }

    static let favoritesID = UUID(uuidString: "00000000-0000-0000-0000-00000000F4F4")!

    private func row(icon: String, name: String, count: Int) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .frame(width: 46, height: 46)
                .background(Theme.artBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.system(size: 16)).lineLimit(1)
                Text("\(count) titre\(count > 1 ? "s" : "")").font(.system(size: 13)).foregroundStyle(.secondary)
            }
        }
    }
}

struct PlaylistDetailView: View {
    let playlistID: UUID
    @EnvironmentObject var library: Library
    @State private var renaming = false
    @State private var name = ""

    private var isFavorites: Bool { playlistID == PlaylistsView.favoritesID }
    private var playlist: Playlist? { library.playlists.first { $0.id == playlistID } }

    private var songs: [Song] {
        isFavorites ? SongSorter.sorted(library.favoriteSongs, by: .title)
                    : library.songs(ids: playlist?.songIDs ?? [])
    }

    var body: some View {
        List {
            PlayShuffleBar(songs: songs)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))

            if songs.isEmpty {
                Text(isFavorites ? "Appuie longuement sur un titre pour l'ajouter aux favoris."
                                 : "Appuie longuement sur un titre pour l'ajouter à cette playlist.")
                    .font(.system(size: 14)).foregroundStyle(.secondary)
                    .listRowSeparator(.hidden)
            }

            ForEach(songs) { s in
                SongRow(song: s, songs: songs)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    .listRowSeparator(.hidden)
            }
            .onDelete { offsets in
                guard !isFavorites else {
                    for i in offsets { library.toggleFavorite(songs[i].id) }
                    return
                }
                for i in offsets { library.remove(songID: songs[i].id, from: playlistID) }
            }
            .onMove { from, to in
                if !isFavorites { library.moveSongs(in: playlistID, from: from, to: to) }
            }
        }
        .listStyle(.plain)
        .navigationTitle(isFavorites ? "Favoris" : (playlist?.name ?? ""))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !isFavorites {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { name = playlist?.name ?? ""; renaming = true } label: { Image(systemName: "pencil") }
                }
                ToolbarItem(placement: .navigationBarTrailing) { EditButton() }
            }
        }
        .alert("Renommer", isPresented: $renaming) {
            TextField("Nom", text: $name)
            Button("OK") { library.renamePlaylist(playlistID, to: name) }
            Button("Annuler", role: .cancel) {}
        }
    }
}
