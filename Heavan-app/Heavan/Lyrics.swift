import Foundation
import AVFoundation
import CryptoKit

// MARK: - Modèle

struct LyricLine: Identifiable, Hashable {
    let id: Int
    let time: Double?     // nil si paroles non synchronisées
    let text: String
}

struct LyricsResult {
    let lines: [LyricLine]
    let synced: Bool
    let source: String    // "Perso", "Fichier .lrc", "Dans le MP3", "En ligne"
    let raw: String
}

enum LyricsParser {
    private static let tag = try! NSRegularExpression(pattern: #"\[(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)\]"#)
    private static let meta = try! NSRegularExpression(pattern: #"^\[[a-zA-Z]+:[^\]]*\]$"#)

    static func parse(_ raw: String, source: String) -> LyricsResult? {
        let text = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var timed: [(Double, String)] = []
        var plain: [String] = []

        for lineSub in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(lineSub)
            let ns = line as NSString
            let range = NSRange(location: 0, length: ns.length)

            // Lignes de métadonnées [ar:...], [ti:...]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if meta.firstMatch(in: trimmed, range: NSRange(location: 0, length: (trimmed as NSString).length)) != nil,
               tag.firstMatch(in: trimmed, range: NSRange(location: 0, length: (trimmed as NSString).length)) == nil {
                continue
            }

            let matches = tag.matches(in: line, range: range)
            if matches.isEmpty {
                plain.append(line.trimmingCharacters(in: .whitespaces))
                continue
            }
            let content = tag.stringByReplacingMatches(in: line, range: range, withTemplate: "")
                .trimmingCharacters(in: .whitespaces)
            for m in matches {
                let mins = Double(ns.substring(with: m.range(at: 1))) ?? 0
                let secs = Double(ns.substring(with: m.range(at: 2)).replacingOccurrences(of: ":", with: ".")) ?? 0
                timed.append((mins * 60 + secs, content))
            }
        }

        if !timed.isEmpty {
            let sorted = timed.sorted { $0.0 < $1.0 }
            let lines = sorted.enumerated().map { LyricLine(id: $0.offset, time: $0.element.0, text: $0.element.1) }
            return LyricsResult(lines: lines, synced: true, source: source, raw: raw)
        }

        // Paroles simples : on retire les lignes vides en début et fin
        var p = plain
        while p.first?.isEmpty == true { p.removeFirst() }
        while p.last?.isEmpty == true { p.removeLast() }
        guard !p.isEmpty else { return nil }
        let lines = p.enumerated().map { LyricLine(id: $0.offset, time: nil, text: $0.element) }
        return LyricsResult(lines: lines, synced: false, source: source, raw: raw)
    }
}

// MARK: - Stockage + recherche

@MainActor
final class LyricsStore: ObservableObject {
    @Published var result: LyricsResult?
    @Published var loading = false
    @Published var message: String?

    private var currentID: String?

    private var dir: URL {
        let u = Paths.support.appendingPathComponent("lyrics", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    private func key(_ song: Song) -> String {
        SHA256.hash(data: Data(song.id.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func customURL(_ s: Song) -> URL { dir.appendingPathComponent("custom-\(key(s)).txt") }
    private func autoURL(_ s: Song) -> URL { dir.appendingPathComponent("auto-\(key(s)).txt") }
    private func noneURL(_ s: Song) -> URL { dir.appendingPathComponent("none-\(key(s)).flag") }

    // MARK: Chargement (ordre : perso > .lrc > MP3 > cache > en ligne)

    func load(_ song: Song) async {
        currentID = song.id
        result = nil
        message = nil
        loading = true
        defer { if currentID == song.id { loading = false } }

        if let r = local(song) { result = r; return }

        if let text = await Self.embeddedLyrics(url: song.url),
           let r = LyricsParser.parse(text, source: "Dans le MP3") {
            guard currentID == song.id else { return }
            result = r
            return
        }

        if let t = try? String(contentsOf: autoURL(song), encoding: .utf8),
           let r = LyricsParser.parse(t, source: "En ligne") {
            result = r
            return
        }

        if FileManager.default.fileExists(atPath: noneURL(song).path) {
            message = "Aucune parole trouvée."
            return
        }

        await fetchOnline(song, saveAsCustom: false)
    }

    private func local(_ song: Song) -> LyricsResult? {
        if let t = try? String(contentsOf: customURL(song), encoding: .utf8),
           let r = LyricsParser.parse(t, source: "Perso") { return r }
        let lrc = song.url.deletingPathExtension().appendingPathExtension("lrc")
        if let t = try? String(contentsOf: lrc, encoding: .utf8),
           let r = LyricsParser.parse(t, source: "Fichier .lrc") { return r }
        return nil
    }

    /// Bouton "Rechercher en ligne" : remplace ce qui est affiché si on trouve mieux.
    func searchOnline(_ song: Song) async {
        currentID = song.id
        loading = true
        message = nil
        defer { if currentID == song.id { loading = false } }
        try? FileManager.default.removeItem(at: noneURL(song))
        await fetchOnline(song, saveAsCustom: true)
    }

    private func fetchOnline(_ song: Song, saveAsCustom: Bool) async {
        let text = await LRCLib.lyrics(for: song)
        guard currentID == song.id else { return }
        if let text, let r = LyricsParser.parse(text, source: "En ligne") {
            try? text.write(to: saveAsCustom ? customURL(song) : autoURL(song), atomically: true, encoding: .utf8)
            result = r
        } else if text == nil {
            // Pas de réponse utile (hors-ligne ou introuvable) : on ne mémorise "introuvable"
            // que si le serveur a bien répondu, ce que LRCLib signale par une chaîne vide.
            message = "Paroles introuvables (vérifie ta connexion, ou colle-les à la main)."
        } else {
            try? Data().write(to: noneURL(song))
            message = "Aucune parole trouvée pour ce titre."
        }
    }

    // MARK: Édition manuelle

    func saveCustom(_ text: String, for song: Song) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty {
            try? FileManager.default.removeItem(at: customURL(song))
        } else {
            try? clean.write(to: customURL(song), atomically: true, encoding: .utf8)
        }
        try? FileManager.default.removeItem(at: noneURL(song))
        Task { await load(song) }
    }

    func resetLyrics(for song: Song) {
        try? FileManager.default.removeItem(at: customURL(song))
        try? FileManager.default.removeItem(at: autoURL(song))
        try? Data().write(to: noneURL(song))
        result = nil
        message = "Paroles supprimées."
    }

    // MARK: Paroles intégrées au MP3 (tag USLT)

    private nonisolated static func embeddedLyrics(url: URL) async -> String? {
        let asset = AVURLAsset(url: url)
        guard let items = try? await asset.load(.metadata) else { return nil }
        for item in items {
            let id = (item.identifier?.rawValue ?? "").lowercased()
            guard id.contains("uslt") || id.contains("lyrics") else { continue }
            if let s = try? await item.load(.stringValue), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return s
            }
        }
        return nil
    }
}

// MARK: - LRCLIB (service gratuit de paroles, sans clé)

enum LRCLib {
    private struct Entry: Decodable {
        let syncedLyrics: String?
        let plainLyrics: String?
        let instrumental: Bool?
    }

    /// Renvoie le texte trouvé, "" si le serveur a répondu sans rien trouver, nil si erreur réseau.
    static func lyrics(for song: Song) async -> String? {
        var sawResponse = false

        func request(_ path: String, _ items: [URLQueryItem]) async -> Data? {
            var c = URLComponents(string: "https://lrclib.net/api/\(path)")!
            c.queryItems = items
            guard let url = c.url else { return nil }
            var req = URLRequest(url: url, timeoutInterval: 12)
            req.setValue("Heavan/1.0 (personal music player)", forHTTPHeaderField: "User-Agent")
            guard let (data, resp) = try? await URLSession.shared.data(for: req),
                  let http = resp as? HTTPURLResponse else { return nil }
            sawResponse = true
            return http.statusCode == 200 ? data : nil
        }

        func pick(_ e: Entry) -> String? {
            if let s = e.syncedLyrics, !s.isEmpty { return s }
            if let p = e.plainLyrics, !p.isEmpty { return p }
            return nil
        }

        let title = song.title
        let artist = song.artist

        // 1) Correspondance exacte (titre + artiste + durée)
        if !artist.isEmpty {
            var q = [URLQueryItem(name: "track_name", value: title),
                     URLQueryItem(name: "artist_name", value: artist)]
            if !song.album.isEmpty { q.append(URLQueryItem(name: "album_name", value: song.album)) }
            if song.duration > 0 { q.append(URLQueryItem(name: "duration", value: String(Int(song.duration.rounded())))) }
            if let d = await request("get", q), let e = try? JSONDecoder().decode(Entry.self, from: d), let t = pick(e) {
                return t
            }
        }

        // 2) Recherche plus large
        var q = [URLQueryItem(name: "track_name", value: title)]
        if !artist.isEmpty { q.append(URLQueryItem(name: "artist_name", value: artist)) }
        if let d = await request("search", q), let list = try? JSONDecoder().decode([Entry].self, from: d) {
            // On préfère une version synchronisée
            if let e = list.first(where: { ($0.syncedLyrics ?? "").isEmpty == false }), let t = pick(e) { return t }
            if let e = list.first(where: { pick($0) != nil }), let t = pick(e) { return t }
        }

        return sawResponse ? "" : nil
    }
}
