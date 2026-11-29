import SwiftUI
import UniformTypeIdentifiers

struct SongsView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player

    @AppStorage("songSort") private var sortRaw = SongSort.title.rawValue
    @AppStorage("songAscending") private var ascending = true
    @State private var search = ""
    @State private var importing = false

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
                               message: "Ajoute tes MP3 avec le bouton + ci-dessus, ou copie-les dans Heavan depuis l'app Fichiers ou iTunes (Partage de fichiers).")
                }
            } else {
                list
            }
        }
        .onChange(of: sortRaw) { newValue in
            // Date d'ajout : on commence par les plus récents. Les autres : A → Z.
            ascending = (newValue != SongSort.dateAdded.rawValue)
        }
        .fileImporter(isPresented: $importing,
                      allowedContentTypes: [.mp3, .folder],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result {
                Task { await library.importFiles(urls) }
            }
        }
    }

    // MARK: En-tête : recherche + tri

    private var header: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Rechercher", text: $search)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !search.isEmpty {
                        Button { search = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(Theme.artBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                Button { importing = true } label: {
                    Image(systemName: "plus").font(.system(size: 17, weight: .medium))
                        .frame(width: 40, height: 40)
                        .background(Theme.artBackground, in: Circle())
                }
                .foregroundStyle(.primary)
            }

            HStack {
                Text("\(filtered.count) titre\(filtered.count > 1 ? "s" : "")")
                    .font(.system(size: 13)).foregroundStyle(.secondary)
                Spacer()
                Menu {
                    Picker("Trier par", selection: $sortRaw) {
                        ForEach(SongSort.allCases) { s in Text(s.label).tag(s.rawValue) }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(sort.label)
                        Image(systemName: "chevron.down").font(.system(size: 10))
                    }
                    .font(.system(size: 14, weight: .medium))
                }
                Button { ascending.toggle() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: ascending ? "arrow.up" : "arrow.down")
                        Text(sort.directionLabel(ascending))
                    }
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Theme.accent.opacity(0.12), in: Capsule())
                }
                .foregroundStyle(Theme.accent)
            }

            PlayShuffleBar(songs: flat)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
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
                                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 36))
                                    .listRowSeparator(.hidden)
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
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
        }
    }
}
