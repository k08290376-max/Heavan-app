import Foundation
import SwiftUI

// MARK: - Une écoute

/// Une session d'écoute d'un titre. Les infos du titre sont copiées ici :
/// les stats restent justes même si tu modifies ou supprimes le fichier plus tard.
struct PlayEvent: Codable, Identifiable {
    var id = UUID()
    var songID: String
    var title: String
    var artist: String
    var album: String
    var genre: String
    var start: Date
    var seconds: Double      // temps réellement écouté
    var counted: Bool        // vraie écoute (au moins 30 s, ou la moitié d'un titre court)
}

// MARK: - Stockage (plays.json)

@MainActor
final class StatsStore {
    static let shared = StatsStore()

    private(set) var events: [PlayEvent] = []
    private var saveTask: Task<Void, Never>?

    private var url: URL { Paths.support.appendingPathComponent("plays.json") }

    private init() {
        if let data = try? Data(contentsOf: url),
           let list = try? JSONDecoder().decode([PlayEvent].self, from: data) {
            events = list
        }
    }

    /// Ajoute une écoute en cours et renvoie sa position pour la mettre à jour ensuite.
    func begin(_ song: Song, start: Date, seconds: Double, counted: Bool) -> Int {
        events.append(PlayEvent(songID: song.id, title: song.title, artist: song.artist,
                                album: song.album, genre: song.genre,
                                start: start, seconds: seconds, counted: counted))
        scheduleSave()
        return events.count - 1
    }

    func update(_ index: Int, seconds: Double, counted: Bool) {
        guard events.indices.contains(index) else { return }
        events[index].seconds = seconds
        events[index].counted = counted
        scheduleSave()
    }

    /// Écriture sur le disque : au plus une fois toutes les 20 secondes (et quand l'app passe en arrière-plan).
    private func scheduleSave() {
        guard saveTask == nil else { return }
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            guard let self else { return }
            self.save()
        }
    }

    func save() {
        saveTask?.cancel()
        saveTask = nil
        if let data = try? JSONEncoder().encode(events) {
            try? data.write(to: url, options: .atomic)
        }
    }

    func erase() {
        events = []
        save()
    }
}

// MARK: - Périodes

enum StatsPeriod: Hashable {
    case week, month, year(Int), all

    func interval(now: Date = Date()) -> DateInterval {
        let cal = Calendar.current
        switch self {
        case .week:
            return DateInterval(start: now.addingTimeInterval(-7 * 86_400), end: now.addingTimeInterval(1))
        case .month:
            let start = cal.date(from: cal.dateComponents([.year, .month], from: now)) ?? now
            let end = cal.date(byAdding: .month, value: 1, to: start) ?? now
            return DateInterval(start: start, end: end)
        case .year(let y):
            let start = cal.date(from: DateComponents(year: y, month: 1, day: 1)) ?? now
            let end = cal.date(byAdding: .year, value: 1, to: start) ?? now
            return DateInterval(start: start, end: end)
        case .all:
            return DateInterval(start: .distantPast, end: .distantFuture)
        }
    }

    var title: String {
        switch self {
        case .week: return "7 derniers jours"
        case .month:
            let f = DateFormatter()
            f.locale = Locale(identifier: "fr_FR")
            f.dateFormat = "LLLL yyyy"
            return f.string(from: Date()).capitalized
        case .year(let y): return String(y)
        case .all: return "Depuis le début"
        }
    }
}

// MARK: - Résultats calculés

struct Ranked: Identifiable {
    let id: String
    var name: String
    var detail: String
    var songID: String      // un titre représentatif (pour la pochette)
    var plays = 0
    var minutes = 0.0
}

struct StatsSummary {
    var minutes = 0.0
    var plays = 0
    var distinctSongs = 0
    var distinctArtists = 0
    var activeDays = 0
    var streak = 0
    var topSongs: [Ranked] = []
    var topArtists: [Ranked] = []
    var topAlbums: [Ranked] = []
    var topGenres: [Ranked] = []
    var hourMinutes = [Double](repeating: 0, count: 24)
    var weekdayMinutes = [Double](repeating: 0, count: 7)     // 0 = dimanche
    var bestDay: Date?
    var bestDayMinutes = 0.0
    var monthlyTop: [(month: Int, song: Ranked)] = []

    var isEmpty: Bool { plays == 0 && minutes < 1 }

    /// Moment de la journée préféré : 4 tranches.
    var dayPart: (title: String, emoji: String)? {
        guard minutes > 0 else { return nil }
        func sum(_ hours: [Int]) -> Double { hours.reduce(0) { $0 + hourMinutes[$1] } }
        let parts: [(String, String, Double)] = [
            ("Lève-tôt", "☀️", sum(Array(5..<11))),
            ("Âme de l'après-midi", "🌤️", sum(Array(11..<17))),
            ("Mélomane du soir", "🌆", sum(Array(17..<22))),
            ("Oiseau de nuit", "🌙", sum([22, 23, 0, 1, 2, 3, 4]))
        ]
        guard let best = parts.max(by: { $0.2 < $1.2 }) else { return nil }
        return (best.0, best.1)
    }

    var peakHour: Int? {
        guard let m = hourMinutes.max(), m > 0 else { return nil }
        return hourMinutes.firstIndex(of: m)
    }

    static func make(events all: [PlayEvent], in interval: DateInterval) -> StatsSummary {
        let cal = Calendar.current
        let evs = all.filter { interval.contains($0.start) && $0.seconds >= 1 }
        var s = StatsSummary()
        guard !evs.isEmpty else { return s }

        s.minutes = evs.reduce(0) { $0 + $1.seconds } / 60
        let counted = evs.filter(\.counted)
        s.plays = counted.count
        s.distinctSongs = Set(counted.map(\.songID)).count
        s.distinctArtists = Set(counted.map { artistKey($0) }).count

        // Heures, jours de la semaine, jours actifs
        var perDay: [Date: Double] = [:]
        for e in evs {
            let m = e.seconds / 60
            s.hourMinutes[cal.component(.hour, from: e.start)] += m
            s.weekdayMinutes[cal.component(.weekday, from: e.start) - 1] += m
            perDay[cal.startOfDay(for: e.start), default: 0] += m
        }
        s.activeDays = perDay.count
        if let best = perDay.max(by: { $0.value < $1.value }) {
            s.bestDay = best.key
            s.bestDayMinutes = best.value
        }

        // Plus longue série de jours consécutifs
        let days = perDay.keys.sorted()
        var run = 0, longest = 0
        var prev: Date?
        for d in days {
            if let p = prev, let next = cal.date(byAdding: .day, value: 1, to: p), cal.isDate(next, inSameDayAs: d) {
                run += 1
            } else {
                run = 1
            }
            longest = max(longest, run)
            prev = d
        }
        s.streak = longest

        // Classements
        s.topSongs = rank(counted, byMinutes: false,
                          key: { $0.songID },
                          name: { $0.title },
                          detail: { $0.artist.isEmpty ? "Artiste inconnu" : $0.artist })
        s.topArtists = rank(evs, byMinutes: true,
                            key: { artistKey($0) },
                            name: { $0.artist.trimmingCharacters(in: .whitespaces).isEmpty ? "Artiste inconnu" : $0.artist },
                            detail: { _ in "" })
        s.topAlbums = rank(evs.filter { !$0.album.trimmingCharacters(in: .whitespaces).isEmpty }, byMinutes: true,
                           key: { $0.album.sortKey },
                           name: { $0.album },
                           detail: { $0.artist })
        s.topGenres = rank(evs.filter { !$0.genre.trimmingCharacters(in: .whitespaces).isEmpty }, byMinutes: true,
                           key: { $0.genre.sortKey },
                           name: { $0.genre },
                           detail: { _ in "" })

        // Titre du mois (le plus écouté de chaque mois)
        let byMonth = Dictionary(grouping: counted) { cal.component(.month, from: $0.start) }
        for month in byMonth.keys.sorted() {
            if let top = rank(byMonth[month] ?? [], byMinutes: false,
                              key: { $0.songID }, name: { $0.title },
                              detail: { $0.artist }).first {
                s.monthlyTop.append((month, top))
            }
        }
        return s
    }

    private static func artistKey(_ e: PlayEvent) -> String {
        let k = e.artist.sortKey
        return k.isEmpty ? "artiste inconnu" : k
    }

    private static func rank(_ evs: [PlayEvent], byMinutes: Bool,
                             key: (PlayEvent) -> String,
                             name: (PlayEvent) -> String,
                             detail: (PlayEvent) -> String) -> [Ranked] {
        var dict: [String: Ranked] = [:]
        for e in evs {
            let k = key(e)
            var r = dict[k] ?? Ranked(id: k, name: name(e), detail: detail(e), songID: e.songID)
            if e.counted { r.plays += 1 }
            r.minutes += e.seconds / 60
            dict[k] = r
        }
        return dict.values.sorted { l, r in
            if byMinutes {
                if l.minutes != r.minutes { return l.minutes > r.minutes }
                if l.plays != r.plays { return l.plays > r.plays }
            } else {
                if l.plays != r.plays { return l.plays > r.plays }
                if l.minutes != r.minutes { return l.minutes > r.minutes }
            }
            return Collate.compare(l.name.sortKey, r.name.sortKey) == .orderedAscending
        }
    }
}

// MARK: - Petits outils d'affichage

enum StatsFmt {
    /// 75 → « 1 h 15 », 42 → « 42 min »
    static func duration(_ minutes: Double) -> String {
        let m = Int(minutes.rounded())
        if m < 60 { return "\(m) min" }
        let h = m / 60, r = m % 60
        return r == 0 ? "\(h) h" : "\(h) h \(String(format: "%02d", r))"
    }

    static func monthName(_ month: Int) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "fr_FR")
        return f.monthSymbols[max(0, min(11, month - 1))].capitalized
    }

    static func day(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.dateFormat = "EEEE d MMMM"
        return f.string(from: date)
    }

    static let weekdays = ["Dim", "Lun", "Mar", "Mer", "Jeu", "Ven", "Sam"]
}
