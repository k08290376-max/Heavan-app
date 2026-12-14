import SwiftUI
import UniformTypeIdentifiers

// MARK: - Pages de la bibliothèque

enum LibraryPage: Hashable {
    case recent, playlists, artists, albums, genres, stats, songs
}

enum GroupKind {
    case artist, album, genre
}

private struct RouteDestinations: ViewModifier {
    func body(content: Content) -> some View {
        content
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .artist(let g): GroupDetailView(group: g, kind: .artist)
                case .album(let g): GroupDetailView(group: g, kind: .album)
                case .genre(let g): GroupDetailView(group: g, kind: .genre)
                case .playlist(let id): PlaylistDetailView(playlistID: id)
                }
            }
            .navigationDestination(for: LibraryPage.self) { page in
                switch page {
                case .recent:
                    RecentView()
                        .navigationTitle("Récemment ajoutés")
                        .navigationBarTitleDisplayMode(.inline)
                case .playlists: PlaylistsView()
                case .artists: GroupListView(kind: .artist)
                case .albums: AlbumsGridView()
                case .genres: GroupListView(kind: .genre)
                case .stats: StatsView()
                case .songs: SongsView()
                }
            }
    }
}

extension View {
    func heavanDestinations() -> some View { modifier(RouteDestinations()) }
}

// MARK: - Accueil de la bibliothèque

struct LibraryHomeView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var ui: UIState
    @State private var wrap: WrapRequest?
    @State private var importing = false

    /// Le Wrap annuel apparaît en décembre et en janvier (pour l'année qui vient de finir).
    private var wrapYear: Int? {
        let c = Calendar.current
        let m = c.component(.month, from: Date()), y = c.component(.year, from: Date())
        if m == 12 { return y }
        if m == 1 { return y - 1 }
        return nil
    }

    var body: some View {
        NavigationStack(path: $ui.libraryPath) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    if library.songs.isEmpty {
                        emptyBlock
                    } else {
                        if let y = wrapYear {
                            Button { wrap = WrapRequest(period: .year(y)) } label: { wrapBanner(y) }
                                .buttonStyle(.plain)
                                .padding(.horizontal, 16)
                                .padding(.bottom, 8)
                        }
                        rows
                        recents
                    }
                    ChromeSpacer()
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .heavanDestinations()
        }
        .fullScreenCover(item: $wrap) { WrapView(period: $0.period) }
        .fileImporter(isPresented: $importing,
                      allowedContentTypes: [.mp3, .folder],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result {
                Task { await library.importFiles(urls) }
            }
        }
    }

    // MARK: Haut : gros titre + bouton +

    private var header: some View {
        HStack(alignment: .center) {
            Text("Bibliothèque")
                .font(.system(size: 38, weight: .heavy))
            Spacer()
            Button { importing = true } label: {
                Image(systemName: "plus")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 50, height: 50)
                    .glassCircle()
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 14)
    }

    // MARK: Aucun titre

    private var emptyBlock: some View {
        VStack(spacing: 12) {
            if library.isScanning {
                ProgressView(value: library.scanProgress).frame(width: 180)
                Text("Lecture de ta bibliothèque…")
                    .font(.system(size: 15)).foregroundStyle(.secondary)
            } else {
                Image(systemName: "music.note.house")
                    .font(.system(size: 44, weight: .light)).foregroundStyle(.secondary)
                Text("Aucune musique")
                    .font(.system(size: 24, weight: .semibold)).foregroundStyle(.secondary)
                Text("Appuie sur + pour ajouter tes MP3, ou copie-les dans Heavan depuis l'app Fichiers.")
                    .font(.system(size: 14)).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).padding(.horizontal, 40)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 220)
    }

    // MARK: Liste

    private var rows: some View {
        VStack(spacing: 0) {
            line(Route.playlist(PlaylistsView.favoritesID), "heart", "Favoris")
            line(LibraryPage.playlists, "music.note.list", "Playlists")
            line(LibraryPage.artists, "music.mic", "Artistes")
            line(LibraryPage.albums, "square.stack", "Albums")
            line(LibraryPage.genres, "guitars", "Genres")
            line(LibraryPage.songs, "music.note", "Titres")
            line(LibraryPage.recent, "clock", "Récemment ajoutés")
            line(LibraryPage.stats, "chart.bar.xaxis", "Statistiques et Wrap", last: true)
        }
    }

    private func line<V: Hashable>(_ value: V, _ icon: String, _ title: String, last: Bool = false) -> some View {
        VStack(spacing: 0) {
            NavigationLink(value: value) {
                HStack(spacing: 16) {
                    Image(systemName: icon)
                        .font(.system(size: 22))
                        .foregroundStyle(Theme.accent)
                        .frame(width: 34)
                    Text(title).font(.system(size: 24))
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.vertical, 15)
                .padding(.horizontal, 16)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if !last { Divider().padding(.leading, 66) }
        }
    }

    // MARK: Récents (grille de pochettes)

    private var recents: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Récents")
                .font(.system(size: 30, weight: .heavy))
                .padding(.top, 26)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 14, alignment: .top)],
                      alignment: .leading, spacing: 18) {
                ForEach(library.recentAlbums) { g in
                    NavigationLink(value: Route.album(g)) {
                        VStack(alignment: .leading, spacing: 6) {
                            Color.clear
                                .aspectRatio(1, contentMode: .fit)
                                .overlay {
                                    GeometryReader { geo in
                                        ArtworkView(song: g.songs.first, size: geo.size.width, corner: 18)
                                    }
                                }
                            Text(g.name)
                                .font(.system(size: 17, weight: .semibold)).lineLimit(1)
                            Text(g.artistName.isEmpty ? "Artiste inconnu" : g.artistName)
                                .font(.system(size: 16)).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 24)
    }

    private func wrapBanner(_ year: Int) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Ton Wrap \(year) est prêt ✨")
                    .font(.system(size: 19, weight: .heavy, design: .rounded))
                Text("Ton année en musique")
                    .font(.system(size: 14)).opacity(0.85)
            }
            Spacer()
            Image(systemName: "play.circle.fill").font(.system(size: 30))
        }
        .foregroundStyle(.white)
        .padding(18)
        .background(
            LinearGradient(colors: [Color(hex: "7C3AED"), Color(hex: "EC4899"), Color(hex: "F59E0B")],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

// MARK: - Liste (artistes / genres)

struct GroupListView: View {
    let kind: GroupKind
    @EnvironmentObject var library: Library
    @State private var search = ""
    @AppStorage("artistsAscending") private var artistsAsc = true
    @AppStorage("genresAscending") private var genresAsc = true
    @AppStorage("artistsSort") private var artistsSortRaw = "name"
    @AppStorage("genresSort") private var genresSortRaw = "count"

    private var ascending: Bool { kind == .artist ? artistsAsc : genresAsc }

    /// true = classés par nombre de titres, false = ordre alphabétique
    private var byCount: Bool { (kind == .artist ? artistsSortRaw : genresSortRaw) == "count" }

    private var sortBinding: Binding<String> {
        kind == .artist ? $artistsSortRaw : $genresSortRaw
    }

    private var ascendingBinding: Binding<Bool> {
        kind == .artist ? $artistsAsc : $genresAsc
    }

    private var groups: [SongGroup] {
        let base = kind == .artist ? library.artists : library.genres   // déjà triés A → Z
        var all: [SongGroup]
        if byCount {
            // Le plus de titres d'abord (ou l'inverse) ; à égalité : ordre alphabétique
            all = base.sorted { l, r in
                if l.songs.count != r.songs.count {
                    return ascending ? l.songs.count > r.songs.count : l.songs.count < r.songs.count
                }
                return Collate.compare(l.name.sortKey, r.name.sortKey) == .orderedAscending
            }
        } else {
            all = ascending ? base : Array(base.reversed())
        }
        let q = search.sortKey
        return q.isEmpty ? all : all.filter { $0.name.sortKey.contains(q) }
    }

    private var sections: [(String, [SongGroup])] {
        if byCount { return groups.isEmpty ? [] : [("", groups)] }
        var out: [(String, [SongGroup])] = []
        for g in groups {
            let l = SongSorter.letter(g.name.sortKey)
            if let last = out.last, String(last.0.prefix(1)) == l {
                out[out.count - 1].1.append(g)
            } else {
                // Même lettre revenue plus loin : identifiant différent pour éviter les doublons d'affichage
                let id = out.contains(where: { String($0.0.prefix(1)) == l }) ? l + "\u{200B}" + String(out.count) : l
                out.append((id, [g]))
            }
        }
        return out
    }

    var body: some View {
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
                                                if Appearance.showCovers {
                                                    ArtworkView(song: g.songs.first, size: 46, corner: 23)
                                                }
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
                                    if !letter.isEmpty {
                                        Text(String(letter.prefix(1)))
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(Theme.accent)
                                            .id(letter)
                                    }
                                }
                            }
                            ListBottomSpace()
                        }
                        .listStyle(.plain)
                        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Rechercher")

                        if sections.count > 1 && !byCount {
                            IndexBar(letters: sections.map(\.0)) { proxy.scrollTo($0, anchor: .top) }
                                .padding(.trailing, 2)
                        }
                    }
                }
            }
        }
        .navigationTitle(kind == .artist ? "Artistes" : "Genres")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Picker("Trier par", selection: sortBinding) {
                        Text("Ordre alphabétique").tag("name")
                        Text("Nombre de titres").tag("count")
                    }
                    Picker("Ordre", selection: ascendingBinding) {
                        Text(byCount ? "Le plus de titres d'abord" : "A → Z").tag(true)
                        Text(byCount ? "Le moins de titres d'abord" : "Z → A").tag(false)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up.arrow.down")
                        Text(byCount ? "Titres" : (ascending ? "A → Z" : "Z → A"))
                    }
                    .font(.system(size: 14, weight: .medium))
                }
            }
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
        Group {
            if albums.isEmpty && search.isEmpty {
                EmptyState(icon: "square.stack", title: "Aucun album", message: "Ajoute des titres pour les voir apparaître ici.")
            } else {
                ScrollView {
                  VStack(spacing: 0) {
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
                    ChromeSpacer()
                  }
                }
                .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Rechercher")
            }
        }
        .navigationTitle("Albums")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Menu {
                    Picker("Trier par", selection: $sortRaw) {
                        ForEach(AlbumSort.allCases) { s in Text(s.label).tag(s.rawValue) }
                    }
                } label: {
                    Text(sort.label).font(.system(size: 14, weight: .medium))
                }
                Button { ascending.toggle() } label: {
                    Image(systemName: ascending ? "arrow.up" : "arrow.down")
                }
                .accessibilityLabel(ascending ? "Ordre croissant" : "Ordre décroissant")
            }
        }
        .onChange(of: sortRaw) { newValue in
            // Date de sortie : les plus récents d'abord. Sinon A → Z.
            ascending = (newValue != AlbumSort.year.rawValue)
        }
    }
}

// MARK: - Détail (artiste / album / genre)

struct GroupDetailView: View {
    let group: SongGroup
    let kind: GroupKind

    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var ui: UIState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var sortRaw: String
    @State private var ascending = true
    @State private var editing = false
    @State private var addToPlaylist = false

    init(group: SongGroup, kind: GroupKind) {
        self.group = group
        self.kind = kind
        _sortRaw = State(initialValue: kind == .album ? SongSort.album.rawValue : SongSort.title.rawValue)
    }

    private var sort: SongSort { SongSort(rawValue: sortRaw) ?? .title }

    /// Titres à jour (si on modifie les tags, la page se met à jour).
    private var live: [Song] {
        let found = library.songs(ids: group.songs.map(\.id))
        return found.isEmpty ? group.songs : found
    }

    private var songs: [Song] { SongSorter.sorted(live, by: sort, ascending: ascending) }

    private var options: [SongSort] {
        switch kind {
        case .artist: return [.title, .album, .dateAdded]
        case .album: return [.album, .title, .dateAdded]
        case .genre: return [.title, .artist, .album, .dateAdded]
        }
    }

    private func label(_ s: SongSort) -> String {
        (kind == .album && s == .album) ? "N° de piste" : s.label
    }

    private func direction(_ s: SongSort, _ asc: Bool) -> String {
        (kind == .album && s == .album) ? (asc ? "1 → 9" : "9 → 1") : s.directionLabel(asc)
    }

    /// Albums de l'artiste : par année de sortie, ceux sans année à la fin.
    private var artistAlbums: [SongGroup] {
        let all = Library.albumGroups(from: live)
        func byName(_ a: SongGroup, _ b: SongGroup) -> Bool {
            Collate.compare(a.name.sortKey, b.name.sortKey) == .orderedAscending
        }
        let known = all.filter { $0.year != nil }.sorted { a, b in
            let ya = a.year ?? 0, yb = b.year ?? 0
            return ya == yb ? byName(a, b) : ya < yb
        }
        return known + all.filter { $0.year == nil }.sorted(by: byName)
    }

    private var footerText: String {
        let n = songs.count
        let mins = Int((live.reduce(0) { $0 + $1.duration } / 60).rounded())
        return "\(n) titre\(n > 1 ? "s" : ""), \(mins) minute\(mins > 1 ? "s" : "")"
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar

            List {
                header
                    .frame(maxWidth: .infinity)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 12, trailing: 16))

                if kind == .artist && !artistAlbums.isEmpty {
                    albumsRow
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                }

                if kind != .album {
                    sortRow
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 2, trailing: 16))
                }

                ForEach(songs) { s in
                    SongRow(song: s, songs: songs,
                            showArtwork: kind != .album,
                            showTrackNumber: kind == .album && sort == .album,
                            showArtist: kind != .album || group.artistName == "Artistes variés")
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 8))
                }

                Text(footerText)
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 20, trailing: 16))
                ListBottomSpace()
            }
            .listStyle(.plain)
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $editing) { TagEditorView(songs: live) }
        .sheet(isPresented: $addToPlaylist) {
            PlaylistPicker(songIDs: live.map(\.id)).presentationDetents([.medium])
        }
        .onChange(of: sortRaw) { newValue in
            ascending = (newValue != SongSort.dateAdded.rawValue)
        }
        .onDisappear { ui.endSelecting() }
    }

    // MARK: Barre du haut (retour, +, ⋯)

    private var topBar: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 46, height: 46)
                    .glassCircle()
            }

            Spacer()

            HStack(spacing: 0) {
                Menu {
                    Button { playNextAll() } label: { Label("Lire ensuite", systemImage: "text.insert") }
                    Button { queueAll() } label: { Label("Ajouter à la file", systemImage: "text.append") }
                    Button { addToPlaylist = true } label: { Label("Ajouter à une playlist", systemImage: "music.note.list") }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 52, height: 46)
                }
                Menu {
                    Button { ui.startSelecting(all: songs.map(\.id)) } label: {
                        Label("Sélectionner", systemImage: "checkmark.circle")
                    }
                    Button { editing = true } label: { Label("Modifier les infos (et la pochette)", systemImage: "pencil") }
                    Picker("Trier par", selection: $sortRaw) {
                        ForEach(options) { s in Text(label(s)).tag(s.rawValue) }
                    }
                    Picker("Ordre", selection: $ascending) {
                        Text(direction(sort, true)).tag(true)
                        Text(direction(sort, false)).tag(false)
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 52, height: 46)
                }
            }
            .glassCapsule()
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 4)
    }

    private func playNextAll() {
        if player.queue.isEmpty { player.play(songs); return }
        for s in songs.reversed() { player.playNext(s) }
    }

    private func queueAll() {
        if player.queue.isEmpty { player.play(songs); return }
        for s in songs { player.addToQueue(s) }
    }

    // MARK: En-tête

    private var header: some View {
        VStack(spacing: 10) {
            switch kind {
            case .album:
                ArtworkView(song: live.first, size: sizeClass == .regular ? 380 : 310, corner: 16)
                    .shadow(color: .black.opacity(0.18), radius: 16, y: 8)
                    .padding(.bottom, 6)
                Text(group.name)
                    .font(.system(size: 32, weight: .bold))
                    .multilineTextAlignment(.center)
                Text(group.artistName.isEmpty ? "Artiste inconnu" : group.artistName)
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .multilineTextAlignment(.center)
                Text("Album" + (group.year.map { " · \($0)" } ?? ""))
                    .font(.system(size: 18))
                    .foregroundStyle(.secondary)
            case .artist:
                ArtworkView(song: live.first, size: 140, corner: 70)
                    .padding(.bottom, 4)
                Text(group.name)
                    .font(.system(size: 30, weight: .bold))
                    .multilineTextAlignment(.center)
            case .genre:
                Text(group.name)
                    .font(.system(size: 30, weight: .bold))
                    .multilineTextAlignment(.center)
            }
            PlayShuffleBar(songs: songs)
                .padding(.top, 6)
        }
    }

    private var albumsRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Albums")
                .font(.system(size: 18, weight: .semibold))
                .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(artistAlbums) { a in
                        NavigationLink(value: Route.album(a)) {
                            VStack(alignment: .leading, spacing: 5) {
                                ArtworkView(song: a.songs.first, size: 124, corner: 12)
                                Text(a.name).font(.system(size: 14, weight: .medium)).lineLimit(1)
                                Text(a.year.map { String($0) } ?? "\(a.songs.count) titre\(a.songs.count > 1 ? "s" : "")")
                                    .font(.system(size: 12)).foregroundStyle(.secondary)
                            }
                            .frame(width: 124, alignment: .leading)
                            .foregroundStyle(.primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private var sortRow: some View {
        HStack {
            Text("\(songs.count) titre\(songs.count > 1 ? "s" : "")")
                .font(.system(size: 13)).foregroundStyle(.secondary)
            Spacer()
            Menu {
                Picker("Trier par", selection: $sortRaw) {
                    ForEach(options) { s in Text(label(s)).tag(s.rawValue) }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(label(sort))
                    Image(systemName: "chevron.down").font(.system(size: 10))
                }
                .font(.system(size: 14, weight: .medium))
            }
            Button { ascending.toggle() } label: {
                HStack(spacing: 4) {
                    Image(systemName: ascending ? "arrow.up" : "arrow.down")
                    Text(direction(sort, ascending))
                }
                .font(.system(size: 13, weight: .medium))
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Theme.accent.opacity(0.12), in: Capsule())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.accent)
        }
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
        VStack(spacing: 0) {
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
                ListBottomSpace()
            }
            .listStyle(.plain)
            .alert("Nouvelle playlist", isPresented: $creating) {
                TextField("Nom", text: $newName)
                Button("Créer") { library.createPlaylist(name: newName); newName = "" }
                Button("Annuler", role: .cancel) { newName = "" }
            }
        }
        .navigationTitle("Playlists")
        .navigationBarTitleDisplayMode(.inline)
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

enum PlaylistSort: String, CaseIterable, Identifiable {
    case manual, artist, title, album
    var id: String { rawValue }

    var label: String {
        switch self {
        case .manual: return "Ordre d'ajout (à ma façon)"
        case .artist: return "Artiste"
        case .title: return "Ordre alphabétique"
        case .album: return "Album"
        }
    }

    func directionLabel(_ ascending: Bool) -> String {
        switch self {
        case .manual: return ascending ? "Du premier ajouté au dernier" : "Du dernier ajouté au premier"
        default: return ascending ? "A → Z" : "Z → A"
        }
    }
}

struct PlaylistDetailView: View {
    let playlistID: UUID
    @EnvironmentObject var library: Library
    @State private var renaming = false
    @State private var name = ""
    @AppStorage private var sortRaw: String
    @AppStorage private var ascending: Bool

    init(playlistID: UUID) {
        self.playlistID = playlistID
        let fav = playlistID == PlaylistsView.favoritesID
        _sortRaw = AppStorage(wrappedValue: fav ? PlaylistSort.title.rawValue : PlaylistSort.manual.rawValue,
                              "playlistSort.\(playlistID.uuidString)")
        _ascending = AppStorage(wrappedValue: true, "playlistAsc.\(playlistID.uuidString)")
    }

    private var isFavorites: Bool { playlistID == PlaylistsView.favoritesID }
    private var playlist: Playlist? { library.playlists.first { $0.id == playlistID } }

    private var sort: PlaylistSort {
        let s = PlaylistSort(rawValue: sortRaw) ?? .manual
        // Les favoris n'ont pas d'ordre manuel
        return (isFavorites && s == .manual) ? .title : s
    }

    private var options: [PlaylistSort] {
        isFavorites ? [.title, .artist, .album] : PlaylistSort.allCases
    }

    private var songs: [Song] {
        let base = isFavorites ? library.favoriteSongs : library.songs(ids: playlist?.songIDs ?? [])
        switch sort {
        case .manual: return ascending ? base : Array(base.reversed())
        case .artist: return SongSorter.sorted(base, by: .artist, ascending: ascending)
        case .title: return SongSorter.sorted(base, by: .title, ascending: ascending)
        case .album: return SongSorter.sorted(base, by: .album, ascending: ascending)
        }
    }

    /// On ne peut déplacer les titres à la main que dans l'ordre d'ajout normal.
    private var canMove: Bool { !isFavorites && sort == .manual && ascending }

    private var moveAction: ((IndexSet, Int) -> Void)? {
        guard canMove else { return nil }
        return { from, to in library.moveSongs(in: playlistID, from: from, to: to) }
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
            .onMove(perform: moveAction)
            ListBottomSpace()
        }
        .listStyle(.plain)
        .navigationTitle(isFavorites ? "Favoris" : (playlist?.name ?? ""))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Picker("Trier par", selection: Binding(
                        get: { sort.rawValue },
                        set: { sortRaw = $0; ascending = true }
                    )) {
                        ForEach(options) { o in Text(o.label).tag(o.rawValue) }
                    }
                    Picker("Ordre", selection: $ascending) {
                        Text(sort.directionLabel(true)).tag(true)
                        Text(sort.directionLabel(false)).tag(false)
                    }
                    if !isFavorites && !canMove {
                        Text("Pour réarranger à la main : « Ordre d'ajout », du premier au dernier.")
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
            }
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
