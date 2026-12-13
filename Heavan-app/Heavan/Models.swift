import Foundation

// MARK: - Chemins

enum Paths {
    static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static var support: URL {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

// MARK: - Modèles

struct Song: Identifiable, Codable, Hashable {
    let id: String            // chemin relatif dans le dossier Documents
    var title: String
    var artist: String
    var album: String
    var albumArtist: String
    var genre: String
    var trackNumber: Int
    var duration: Double
    var dateAdded: Date
    var year: Int? = nil      // année de sortie (tag du MP3), si connue

    var url: URL { Paths.documents.appendingPathComponent(id) }
}

struct Playlist: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var songIDs: [String]
    var created: Date
}

/// Un groupe de titres (artiste, album ou genre).
struct SongGroup: Identifiable, Hashable {
    let id: String
    let name: String
    let artistName: String
    let songs: [Song]

    /// Année de sortie la plus ancienne trouvée dans le groupe.
    var year: Int? { songs.compactMap(\.year).filter { $0 > 0 }.min() }

    static func == (l: SongGroup, r: SongGroup) -> Bool { l.id == r.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

enum Route: Hashable {
    case artist(SongGroup)
    case album(SongGroup)
    case genre(SongGroup)
    case playlist(UUID)
}

// MARK: - Outils de texte

extension String {
    /// Clé de tri : sans accents, sans majuscules.
    var sortKey: String {
        folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Comparaison de noms : tout ce qui ne commence pas par une lettre
/// (chiffres, parenthèses, symboles...) passe AVANT les lettres.
enum Collate {
    static func rank(_ key: String) -> Int {
        SongSorter.letter(key) == "#" ? 0 : 1
    }

    static func compare(_ a: String, _ b: String) -> ComparisonResult {
        let ra = rank(a), rb = rank(b)
        if ra != rb { return ra < rb ? .orderedAscending : .orderedDescending }
        return a.localizedStandardCompare(b)
    }
}

enum Fmt {
    static func time(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let t = Int(seconds.rounded())
        return String(format: "%d:%02d", t / 60, t % 60)
    }
}

// MARK: - Tri

enum SongSort: String, CaseIterable, Identifiable {
    case artist, title, album, dateAdded

    var id: String { rawValue }

    var label: String {
        switch self {
        case .artist: return "Artiste"
        case .title: return "Ordre alphabétique"
        case .album: return "Album"
        case .dateAdded: return "Date d'ajout"
        }
    }

    /// Libellé du sens de tri. `ascending == true` est le sens naturel (A → Z, ou plus récent d'abord).
    func directionLabel(_ ascending: Bool) -> String {
        switch self {
        case .dateAdded: return ascending ? "Plus ancien d'abord" : "Plus récent d'abord"
        default: return ascending ? "A → Z" : "Z → A"
        }
    }
}

struct SongSection: Identifiable {
    let id: String
    let title: String
    let songs: [Song]
}

enum SongSorter {
    private struct Keyed {
        let song: Song
        let t: String
        let a: String
        let al: String
    }

    static func sections(for songs: [Song], sort: SongSort, ascending: Bool) -> [SongSection] {
        let keyed = songs.map { Keyed(song: $0, t: $0.title.sortKey, a: $0.artist.sortKey, al: $0.album.sortKey) }

        func cmp(_ x: String, _ y: String) -> ComparisonResult { Collate.compare(x, y) }

        let sorted = keyed.sorted { l, r in
            var res: ComparisonResult
            switch sort {
            case .title:
                res = cmp(l.t, r.t)
                if res == .orderedSame { res = cmp(l.a, r.a) }
            case .artist:
                res = cmp(l.a, r.a)
                if res == .orderedSame { res = cmp(l.t, r.t) }
            case .album:
                res = cmp(l.al, r.al)
                if res == .orderedSame {
                    let x = l.song.trackNumber, y = r.song.trackNumber
                    res = x < y ? .orderedAscending : (x > y ? .orderedDescending : .orderedSame)
                }
                if res == .orderedSame { res = cmp(l.t, r.t) }
            case .dateAdded:
                let x = l.song.dateAdded, y = r.song.dateAdded
                res = x < y ? .orderedAscending : (x > y ? .orderedDescending : .orderedSame)
                if res == .orderedSame { res = cmp(l.t, r.t) }
            }
            return ascending ? res == .orderedAscending : res == .orderedDescending
        }

        var result: [SongSection] = []
        var currentTitle = ""
        var currentID = ""
        var seen = Set<String>()
        var bucket: [Song] = []

        func flush() {
            if !bucket.isEmpty { result.append(SongSection(id: currentID, title: currentTitle, songs: bucket)) }
            bucket = []
        }

        for k in sorted {
            let sectionID: String
            switch sort {
            case .title: sectionID = letter(k.t)
            case .artist: sectionID = letter(k.a)
            case .album: sectionID = letter(k.al)
            case .dateAdded: sectionID = dateTitle(k.song.dateAdded)
            }
            if sectionID != currentTitle {
                flush()
                currentTitle = sectionID
                // Deux sections avec la même lettre (ordre de tri non contigu) doivent avoir des identifiants différents
                currentID = seen.contains(sectionID) ? sectionID + "\u{200B}" + String(result.count) : sectionID
                seen.insert(sectionID)
            }
            bucket.append(k.song)
        }
        flush()
        return result
    }

    /// Titres triés à plat (pour les pages de détail).
    static func sorted(_ songs: [Song], by sort: SongSort, ascending: Bool = true) -> [Song] {
        sections(for: songs, sort: sort, ascending: ascending).flatMap(\.songs)
    }

    static func letter(_ key: String) -> String {
        guard let c = key.first else { return "#" }
        var s = String(String(c).uppercased().prefix(1))
        // Lettres qui ne se décomposent pas en « lettre + accent » : on les range avec leur lettre de base
        let base: [String: String] = ["Đ": "D", "Ð": "D", "Ø": "O", "Ł": "L", "Æ": "A", "Œ": "O", "Þ": "T", "Ħ": "H", "Ŋ": "N"]
        if let b = base[s] { s = b }
        let isLetter = s.unicodeScalars.first.map { CharacterSet.letters.contains($0) } ?? false
        return isLetter ? s : "#"
    }

    static func dateTitle(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "Aujourd'hui" }
        let days = cal.dateComponents([.day], from: date, to: Date()).day ?? 0
        if days < 7 { return "Cette semaine" }
        if days < 31 { return "Ce mois-ci" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.dateFormat = "LLLL yyyy"
        return f.string(from: date).capitalized
    }
}
