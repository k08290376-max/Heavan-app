import Foundation
import AVFoundation
import SwiftUI

@MainActor
final class Library: ObservableObject {
    @Published var songs: [Song] = [] {
        didSet { _artists = nil; _albums = nil; _genres = nil; _recentAlbums = nil }
    }
    @Published var playlists: [Playlist] = []
    @Published var favorites: Set<String> = []
    @Published var isScanning = false
    @Published var scanProgress: Double = 0

    private var cache: [String: Song] = [:]
    private var _artists: [SongGroup]?
    private var _albums: [SongGroup]?
    private var _genres: [SongGroup]?
    private var _recentAlbums: [SongGroup]?
    private var songIndex: [String: Song] = [:]

    private var cacheURL: URL { Paths.support.appendingPathComponent("library.json") }
    private var playlistsURL: URL { Paths.support.appendingPathComponent("playlists.json") }
    private var favoritesURL: URL { Paths.support.appendingPathComponent("favorites.json") }

    init() {
        loadFromDisk()
        Task { await scan() }
    }

    // MARK: - Accès

    func song(id: String) -> Song? { songIndex[id] }

    func songs(ids: [String]) -> [Song] { ids.compactMap { songIndex[$0] } }

    var recentlyAdded: [Song] {
        Array(songs.sorted { $0.dateAdded > $1.dateAdded }.prefix(50))
    }

    // MARK: - Groupes

    private func group(_ keyPath: KeyPath<Song, String>, unknown: String, prefix: String) -> [SongGroup] {
        var dict: [String: [Song]] = [:]
        var names: [String: String] = [:]
        for s in songs {
            let raw = s[keyPath: keyPath].trimmingCharacters(in: .whitespacesAndNewlines)
            let name = raw.isEmpty ? unknown : raw
            let key = name.sortKey
            dict[key, default: []].append(s)
            if names[key] == nil { names[key] = name }
        }
        return dict.map { key, value in
            SongGroup(id: prefix + key, name: names[key] ?? key, artistName: value.first?.artist ?? "", songs: value)
        }
        .sorted { Collate.compare($0.name.sortKey, $1.name.sortKey) == .orderedAscending }
    }

    var artists: [SongGroup] {
        if let a = _artists { return a }
        let a = group(\.artist, unknown: "Artiste inconnu", prefix: "artist:")
        _artists = a
        return a
    }
    /// Albums : même nom + même artiste d'album = même album.
    var albums: [SongGroup] {
        if let a = _albums { return a }
        let a = Library.albumGroups(from: songs)
        _albums = a
        return a
    }

    static func albumGroups(from source: [Song]) -> [SongGroup] {
        var dict: [String: [Song]] = [:]
        var names: [String: String] = [:]
        for s in source {
            let raw = s.album.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = raw.isEmpty ? "Album inconnu" : raw
            let aa = s.albumArtist.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = name.sortKey + "|" + aa.sortKey
            dict[key, default: []].append(s)
            if names[key] == nil { names[key] = name }
        }
        return dict.map { key, value in
            var artist = value.first(where: { !$0.albumArtist.isEmpty })?.albumArtist ?? ""
            if artist.isEmpty {
                let distinct = Set(value.map { $0.artist.sortKey }.filter { !$0.isEmpty })
                artist = distinct.count > 1 ? "Artistes variés" : (value.first?.artist ?? "")
            }
            return SongGroup(id: "album:" + key, name: names[key] ?? key, artistName: artist, songs: value)
        }
        .sorted { Collate.compare($0.name.sortKey, $1.name.sortKey) == .orderedAscending }
    }

    /// Les albums ajoutés le plus récemment (pour la grille « Récents »).
    var recentAlbums: [SongGroup] {
        if let r = _recentAlbums { return r }
        func newest(_ g: SongGroup) -> Date { g.songs.map(\.dateAdded).max() ?? .distantPast }
        let list = Array(albums.sorted { newest($0) > newest($1) }.prefix(12))
        _recentAlbums = list
        return list
    }

    var genres: [SongGroup] {
        if let g = _genres { return g }
        let g = group(\.genre, unknown: "Genre inconnu", prefix: "genre:")
        _genres = g
        return g
    }

    // MARK: - Playlists

    func createPlaylist(name: String, songIDs: [String] = []) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        playlists.append(Playlist(id: UUID(), name: clean, songIDs: songIDs, created: Date()))
        savePlaylists()
    }

    func deletePlaylist(_ id: UUID) {
        playlists.removeAll { $0.id == id }
        savePlaylists()
    }

    func renamePlaylist(_ id: UUID, to name: String) {
        guard let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        playlists[i].name = clean
        savePlaylists()
    }

    func add(songID: String, to playlistID: UUID) {
        guard let i = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        if !playlists[i].songIDs.contains(songID) {
            playlists[i].songIDs.append(songID)
            savePlaylists()
        }
    }

    func remove(songID: String, from playlistID: UUID) {
        guard let i = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        playlists[i].songIDs.removeAll { $0 == songID }
        savePlaylists()
    }

    func moveSongs(in playlistID: UUID, from: IndexSet, to: Int) {
        guard let i = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        playlists[i].songIDs.move(fromOffsets: from, toOffset: to)
        savePlaylists()
    }

    // MARK: - Favoris

    func isFavorite(_ id: String) -> Bool { favorites.contains(id) }

    func toggleFavorite(_ id: String) {
        if favorites.contains(id) { favorites.remove(id) } else { favorites.insert(id) }
        saveFavorites()
    }

    private func saveFavorites() {
        if let data = try? JSONEncoder().encode(Array(favorites)) {
            try? data.write(to: favoritesURL, options: .atomic)
        }
    }

    func persistAll() {
        savePlaylists()
        saveFavorites()
    }

    var favoriteSongs: [Song] { songs.filter { favorites.contains($0.id) } }

    // MARK: - Persistance

    private static let cacheVersion = 2

    private func loadFromDisk() {
        // Ancien format de cache (sans année de sortie) : on rescanne
        if UserDefaults.standard.integer(forKey: "libraryVersion") == Library.cacheVersion,
           let data = try? Data(contentsOf: cacheURL),
           let list = try? JSONDecoder().decode([Song].self, from: data) {
            cache = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            songs = list
            songIndex = cache
        }
        if let data = try? Data(contentsOf: playlistsURL),
           let list = try? JSONDecoder().decode([Playlist].self, from: data) {
            playlists = list
        }
        if let data = try? Data(contentsOf: favoritesURL),
           let list = try? JSONDecoder().decode([String].self, from: data) {
            favorites = Set(list)
        }
    }

    private func savePlaylists() {
        if let data = try? JSONEncoder().encode(playlists) {
            try? data.write(to: playlistsURL, options: .atomic)
        }
    }

    private func saveCache() {
        UserDefaults.standard.set(Library.cacheVersion, forKey: "libraryVersion")
        if let data = try? JSONEncoder().encode(songs) {
            try? data.write(to: cacheURL, options: .atomic)
        }
    }

    // MARK: - Modification des tags

    /// Écrit les nouveaux tags dans les fichiers MP3, puis met à jour la bibliothèque.
    /// Renvoie le nombre de fichiers modifiés et la liste des titres qui ont échoué.
    func applyTagChanges(_ changes: ID3Writer.Changes, to targets: [Song]) async -> (done: Int, failed: [String]) {
        guard !changes.isEmpty, !targets.isEmpty else { return (0, []) }
        let items = targets.map { ($0.id, $0.url) }

        let results: [String: Bool] = await Task.detached(priority: .userInitiated) {
            var r: [String: Bool] = [:]
            for (id, url) in items {
                do { try ID3Writer.apply(changes, to: url); r[id] = true } catch { r[id] = false }
            }
            return r
        }.value

        var done = 0
        var failed: [String] = []
        for s in targets {
            guard results[s.id] == true else { failed.append(s.title); continue }
            var n = s
            if let t = changes.title {
                let clean = t.trimmingCharacters(in: .whitespacesAndNewlines)
                n.title = clean.isEmpty ? URL(fileURLWithPath: s.id).deletingPathExtension().lastPathComponent : clean
            }
            if let v = changes.artist { n.artist = v.trimmingCharacters(in: .whitespacesAndNewlines) }
            if let v = changes.album { n.album = v.trimmingCharacters(in: .whitespacesAndNewlines) }
            if let v = changes.albumArtist { n.albumArtist = v.trimmingCharacters(in: .whitespacesAndNewlines) }
            if let v = changes.genre { n.genre = v.trimmingCharacters(in: .whitespacesAndNewlines) }
            if let v = changes.track { n.trackNumber = max(v, 0) }
            if let v = changes.year { n.year = v > 0 ? v : nil }
            if changes.cover != nil || changes.removeCover { Artwork.invalidate(s.id) }
            cache[s.id] = n
            songIndex[s.id] = n
            done += 1
        }
        songs = Array(cache.values)
        saveCache()
        return (done, failed)
    }

    // MARK: - Suppression

    /// Supprime définitivement le fichier MP3 et le retire partout (playlists, favoris).
    func delete(_ song: Song) { delete([song]) }

    func delete(_ list: [Song]) {
        guard !list.isEmpty else { return }
        let ids = Set(list.map(\.id))
        for song in list {
            try? FileManager.default.removeItem(at: song.url)
            cache[song.id] = nil
            songIndex[song.id] = nil
            Artwork.invalidate(song.id)
        }
        songs = Array(cache.values)
        let beforeFav = favorites.count
        favorites.subtract(ids)
        if favorites.count != beforeFav { saveFavorites() }
        var touched = false
        for i in playlists.indices where playlists[i].songIDs.contains(where: { ids.contains($0) }) {
            playlists[i].songIDs.removeAll { ids.contains($0) }
            touched = true
        }
        if touched { savePlaylists() }
        saveCache()
    }

    // MARK: - Import (depuis le sélecteur de fichiers)

    func importFiles(_ urls: [URL]) async {
        let docs = Paths.documents
        for url in urls {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            copyIfNeeded(url, to: docs)
        }
        await scan()
    }

    private nonisolated func copyIfNeeded(_ url: URL, to docs: URL) {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return }
        if isDir.boolValue {
            let dest = docs.appendingPathComponent(url.lastPathComponent)
            try? fm.createDirectory(at: dest, withIntermediateDirectories: true)
            let items = (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
            for item in items { copyIfNeeded(item, to: dest) }
        } else if url.pathExtension.lowercased() == "mp3" {
            let dest = docs.appendingPathComponent(url.lastPathComponent)
            if !fm.fileExists(atPath: dest.path) {
                try? fm.copyItem(at: url, to: dest)
            }
        }
    }

    // MARK: - Scan

    func scan() async {
        guard !isScanning else { return }
        isScanning = true
        scanProgress = 0
        defer { isScanning = false }

        let docs = Paths.documents
        let found = await Task.detached(priority: .utility) { Library.findMP3(in: docs) }.value

        // 1) Retirer les fichiers disparus, garder le cache pour les autres
        let foundIDs = Set(found.map { $0.id })
        var current = cache.filter { foundIDs.contains($0.key) }

        // 2) Lire les tags des nouveaux fichiers
        let newFiles = found.filter { current[$0.id] == nil }
        let total = max(newFiles.count, 1)
        var done = 0

        for batchStart in stride(from: 0, to: newFiles.count, by: 20) {
            let batch = Array(newFiles[batchStart..<min(batchStart + 20, newFiles.count)])
            let results = await withTaskGroup(of: Song.self) { group -> [Song] in
                for f in batch {
                    group.addTask { await Library.readSong(id: f.id, url: f.url, added: f.added) }
                }
                var out: [Song] = []
                for await s in group { out.append(s) }
                return out
            }
            for s in results { current[s.id] = s }
            done += batch.count
            scanProgress = Double(done) / Double(total)
        }

        cache = current
        songs = Array(current.values)
        songIndex = current
        saveCache()
    }

    private struct Found { let id: String; let url: URL; let added: Date }

    private nonisolated static func findMP3(in root: URL) -> [Found] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isRegularFileKey, .creationDateKey, .contentModificationDateKey]
        guard let en = fm.enumerator(at: root, includingPropertiesForKeys: keys,
                                     options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        let rootPath = root.standardizedFileURL.path
        var out: [Found] = []
        for case let url as URL in en {
            guard url.pathExtension.lowercased() == "mp3" else { continue }
            let values = try? url.resourceValues(forKeys: Set(keys))
            guard values?.isRegularFile == true else { continue }
            var rel = url.standardizedFileURL.path
            if rel.hasPrefix(rootPath) { rel = String(rel.dropFirst(rootPath.count)) }
            if rel.hasPrefix("/") { rel.removeFirst() }
            let date = values?.creationDate ?? values?.contentModificationDate ?? Date()
            out.append(Found(id: rel, url: url, added: date))
        }
        return out
    }

    private nonisolated static func readSong(id: String, url: URL, added: Date) async -> Song {
        let asset = AVURLAsset(url: url)
        var title = ""
        var artist = ""
        var album = ""
        var albumArtist = ""
        var genre = ""
        var track = 0
        var duration = 0.0
        var year: Int?

        if let d = try? await asset.load(.duration) { duration = d.seconds.isFinite ? d.seconds : 0 }

        if let items = try? await asset.load(.metadata) {
            for item in items {
                let value = try? await item.load(.stringValue)
                let number = try? await item.load(.numberValue)

                switch item.commonKey?.rawValue {
                case "title": if title.isEmpty { title = value ?? "" }
                case "artist": if artist.isEmpty { artist = value ?? "" }
                case "albumName": if album.isEmpty { album = value ?? "" }
                case "creationDate": if year == nil { year = parseYear(value) }
                default: break
                }

                let key = (item.identifier?.rawValue ?? "").lowercased()
                if key.contains("tpe2") || key.contains("albumartist") { if albumArtist.isEmpty { albumArtist = value ?? "" } }
                if year == nil, key.contains("tdrc") || key.contains("tyer") || key.contains("tdor") || key.contains("tory") {
                    year = parseYear(value)
                }
                if key.contains("tcon") || key.contains("genre") { if genre.isEmpty { genre = value ?? "" } }
                if key.contains("trck") || key.contains("tracknumber") {
                    if track == 0 {
                        if let v = value, let first = v.split(separator: "/").first, let n = Int(first) { track = n }
                        else if let n = number { track = n.intValue }
                    }
                }
            }
        }

        if title.isEmpty {
            title = url.deletingPathExtension().lastPathComponent
        }

        // Genres ID3v1 du type "(17)" : on les ignore proprement
        if genre.hasPrefix("("), genre.hasSuffix(")") { genre = "" }

        return Song(id: id, title: title, artist: artist, album: album, albumArtist: albumArtist,
                    genre: genre, trackNumber: track, duration: duration, dateAdded: added, year: year)
    }

    private nonisolated static func parseYear(_ s: String?) -> Int? {
        guard let s, s.count >= 4, let y = Int(s.prefix(4)), (1900...2100).contains(y) else { return nil }
        return y
    }
}

// MARK: - Pochettes

enum Artwork {
    private static let cache = NSCache<NSString, UIImage>()
    private static let thumbs = NSCache<NSString, UIImage>()
    private static var revisions: [String: Int] = [:]

    /// Change quand la pochette d'un titre est modifiée (pour recharger l'affichage).
    static func revision(for id: String) -> Int { revisions[id] ?? 0 }

    /// À appeler après un changement de pochette : oublie l'ancienne image.
    static func invalidate(_ id: String) {
        revisions[id, default: 0] += 1
        cache.removeObject(forKey: id as NSString)
    }

    /// Miniature déjà en mémoire (affichage immédiat, sans attendre).
    static func cachedThumbnail(for song: Song, side: CGFloat) -> UIImage? {
        thumbs.object(forKey: "\(song.id)#\(revision(for: song.id))@\(Int(side))" as NSString)
    }

    /// Petite version de la pochette (bien plus légère à afficher dans les listes).
    static func thumbnail(for song: Song, side: CGFloat) async -> UIImage? {
        let key = "\(song.id)#\(revision(for: song.id))@\(Int(side))" as NSString
        if let hit = thumbs.object(forKey: key) { return hit }
        guard let full = await image(for: song) else { return nil }
        let px = side * UIScreen.main.scale
        let small = await Task.detached(priority: .utility) { () -> UIImage in
            let w = full.size.width, h = full.size.height
            let k = px / max(min(w, h), 1)
            if k >= 1 { return full }
            let target = CGSize(width: w * k, height: h * k)
            return full.preparingThumbnail(of: target) ?? full
        }.value
        thumbs.setObject(small, forKey: key)
        return small
    }

    static func image(for song: Song) async -> UIImage? {
        if let hit = cache.object(forKey: song.id as NSString) { return hit }
        let asset = AVURLAsset(url: song.url)
        guard let items = try? await asset.load(.metadata) else { return nil }
        for item in items {
            let isArt = item.commonKey?.rawValue == "artwork"
                || (item.identifier?.rawValue ?? "").lowercased().contains("apic")
            if isArt, let data = try? await item.load(.dataValue), let img = UIImage(data: data) {
                cache.setObject(img, forKey: song.id as NSString)
                return img
            }
        }
        return nil
    }
}
