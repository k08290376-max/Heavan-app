import Foundation

/// Romanisation des paroles : coréen (hangeul → alphabet latin) et thaï.
/// 1. Un résultat immédiat et hors-ligne (transcription d'iOS).
/// 2. Puis une meilleure romanisation via Google (en ligne), qui remplace la première quand elle arrive.
enum Romanizer {

    // MARK: Détection

    static func isHangul(_ u: Unicode.Scalar) -> Bool {
        (0xAC00...0xD7AF).contains(u.value) || (0x1100...0x11FF).contains(u.value) || (0x3130...0x318F).contains(u.value)
    }

    static func isThai(_ u: Unicode.Scalar) -> Bool {
        (0x0E00...0x0E7F).contains(u.value)
    }

    static func needs(_ text: String) -> Bool {
        text.unicodeScalars.contains { isHangul($0) || isThai($0) }
    }

    private static func language(of text: String) -> String {
        text.unicodeScalars.contains(where: isThai) ? "th" : "ko"
    }

    // MARK: Hors-ligne

    static func offline(_ text: String) -> String {
        let latin = text.applyingTransform(.toLatin, reverse: false) ?? text
        let plain = latin.applyingTransform(.stripDiacritics, reverse: false) ?? latin
        return plain.trimmingCharacters(in: .whitespaces)
    }

    static func offline(_ lines: [LyricLine]) -> [Int: String] {
        var out: [Int: String] = [:]
        for l in lines where needs(l.text) { out[l.id] = offline(l.text) }
        return out
    }

    // MARK: En ligne (Google)

    private static let unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    private static func enc(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
    }

    private static func googleLine(_ text: String, lang: String) async -> String? {
        let q = "client=gtx&sl=\(lang)&tl=en&dt=t&dt=rm&q=\(enc(text))"
        guard let url = URL(string: "https://translate.googleapis.com/translate_a/single?\(q)") else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 12)
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [Any],
              let segments = json.first as? [Any] else { return nil }
        // La romanisation de la langue d'origine est dans l'élément [null, null, "...", "romanisation"]
        for seg in segments {
            if let arr = seg as? [Any], arr.count >= 4, arr[0] is NSNull, arr[1] is NSNull,
               let r = arr[3] as? String {
                let t = r.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { return t }
            }
        }
        return nil
    }

    /// Romanise les lignes coréennes / thaïes. Les lignes que Google n'a pas pu traiter sont simplement absentes.
    static func google(_ lines: [LyricLine]) async -> [Int: String] {
        let items = lines.filter { needs($0.text) }.map { (id: $0.id, text: $0.text) }
        var out: [Int: String] = [:]
        var i = 0
        while i < items.count {
            if Task.isCancelled { break }
            let group = Array(items[i..<min(i + 6, items.count)])
            let results: [(Int, String?)] = await withTaskGroup(of: (Int, String?).self,
                                                                returning: [(Int, String?)].self) { g in
                for item in group {
                    let id = item.id
                    let text = item.text
                    g.addTask { (id, await googleLine(text, lang: language(of: text))) }
                }
                var arr: [(Int, String?)] = []
                for await r in g { arr.append(r) }
                return arr
            }
            for (id, r) in results { if let r { out[id] = r } }
            i += 6
        }
        return out
    }
}
