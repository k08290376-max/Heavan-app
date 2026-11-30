import SwiftUI
import UniformTypeIdentifiers

struct SongsView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var ui: UIState

    @AppStorage("songSort") private var sortRaw = SongSort.title.rawValue
    @AppStorage("songAscending") private var ascending = true
    @State private var search = ""
    @State private var importing = false
    @FocusState private var searchFocused: Bool

    private var sort: SongSort { SongSort(rawValue: sortRaw) ?? .title }

    private var filtered: [Song] {
        let q = search.trimmingCharacters(in: .whitespaces).sortKey
        guard !q.isEmpty else { return library.songs }
        return library.songs.filter {
            $0.title.sortKey.contains(q) || $0.artist.sortKey.contains(q) || $0.album.sortKey.contains(q)
        }
    }

    private var sections: [SongSection] {
        SongSorter.sections(for: filtered, sort: sort, ascending: ascending)
    }

    private var flat: [Song] { sections.flatMap(\.songs) }

    var body: some View {
        VStack(spacing: 0) {
            header

            if library.songs.isEmpty {
                if library.isScanning {
                    scanning
                } else {
                    EmptyState(icon: "music.note.list",
                               title: "Aucun titre",
                               message: "Ajoute tes MP3 avec le bouton Ajouter, ou copie-les dans Heavan depuis l'app Fichiers ou iTunes (Partage de fichiers).")
                }
            } else {
                list
            }
        }
        .onChange(of: sortRaw) { newValue in
            // Date d'ajout : on commence par les plus récents. Les autres : A → Z.
            ascending = (newValue != SongSort.dateAdded.rawValue)
        }
        .onChange(of: ui.searchActive) { active in
            if active { searchFocused = true } else { search = "" }
        }
        .fileImporter(isPresented: $importing,
                      allowedContentTypes: [.mp3, .folder],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result {
                Task { await library.importFiles(urls) }
            }
        }
    }

    // MARK: En-tête : boutons en verre, gros titre, lecture

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button { importing = true } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus")
                        Text("Ajouter")
                    }
                    .font(.system(size: 17, weight: .semibold))
                    .padding(.horizontal, 18)
                    .frame(height: 46)
                    .glassCapsule()
                }
                .buttonStyle(.plain)
                .foregroundStyle(.primary)

                Spacer()

                Menu {
                    Picker("Trier par", selection: $sortRaw) {
                        ForEach(SongSort.allCases) { s in Text(s.label).tag(s.rawValue) }
                    }
                    Picker("Ordre", selection: $ascending) {
                        Text(sort.directionLabel(true)).tag(true)
                        Text(sort.directionLabel(false)).tag(false)
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 46, height: 46)
                        .glassCircle()
                }
            }

            Text("Titres")
                .font(.system(size: 38, weight: .heavy))

            if ui.searchActive {
                searchField
            }

            if !library.songs.isEmpty {
                PlayShuffleBar(songs: flat)

                HStack(spacing: 6) {
                    Text("\(filtered.count) titre\(filtered.count > 1 ? "s" : "")")
                    Text("·")
                    Text(sort.label)
                    Image(systemName: ascending ? "arrow.up" : "arrow.down").font(.system(size: 11, weight: .semibold))
                }
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 8)
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Rechercher un titre, un artiste…", text: $search)
                    .focused($searchFocused)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !search.isEmpty {
                    Button { search = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 11)
            .glassRounded(14)

            Button("Annuler") {
                search = ""
                searchFocused = false
                ui.searchActive = false
            }
            .foregroundStyle(Theme.accent)
        }
    }

    private var scanning: some View {
        VStack(spacing: 14) {
            ProgressView(value: library.scanProgress)
                .frame(width: 180)
            Text("Lecture de ta bibliothèque…")
                .font(.system(size: 14)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Liste

    private var list: some View {
        ScrollViewReader { proxy in
            ZStack(alignment: .trailing) {
                List {
                    if library.isScanning {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Analyse de nouveaux titres…").font(.system(size: 13)).foregroundStyle(.secondary)
                        }
                        .listRowSeparator(.hidden)
                    }
                    ForEach(sections) { section in
                        Section {
                            ForEach(section.songs) { song in
                                SongRow(song: song, songs: flat)
                                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 30))
                            }
                        } header: {
                            Text(section.title)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                                .id(section.id)
                        }
                    }
                }
                .listStyle(.plain)

                if sort != .dateAdded && sections.count > 1 {
                    IndexBar(letters: sections.map(\.id)) { letter in
                        proxy.scrollTo(letter, anchor: .top)
                    }
                    .padding(.trailing, 2)
                }
            }
        }
    }
}

// MARK: - Index alphabétique

struct IndexBar: View {
    let letters: [String]
    var onSelect: (String) -> Void
    @State private var last = ""

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                ForEach(letters, id: \.self) { l in
                    Text(l)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .frame(maxHeight: .infinity)
                }
            }
            .frame(width: 18)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { value in
                    guard !letters.isEmpty else { return }
                    let step = geo.size.height / CGFloat(letters.count)
                    let i = min(max(Int(value.location.y / step), 0), letters.count - 1)
                    if letters[i] != last {
                        last = letters[i]
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        onSelect(letters[i])
                    }
                }
                .onEnded { _ in last = "" }
            )
        }
        .frame(width: 18)
        .padding(.vertical, 8)
    }
}

// MARK: - Récemment ajoutés

struct RecentView: View {
    @EnvironmentObject var library: Library

    var body: some View {
        let songs = library.recentlyAdded
        if songs.isEmpty {
            EmptyState(icon: "clock", title: "Rien de récent", message: "Les derniers titres ajoutés apparaîtront ici.")
        } else {
            List {
                Section {
                    PlayShuffleBar(songs: songs)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                }
                ForEach(songs) { song in
                    SongRow(song: song, songs: songs)
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                }
            }
            .listStyle(.plain)
        }
    }
}
