import SwiftUI
import Translation

/// Traduction des paroles avec le module de traduction d'Apple (iOS 18 et plus).
@available(iOS 18.0, *)
struct LyricsTranslator: ViewModifier {
    let lines: [LyricLine]
    let target: String
    let trigger: Int
    @Binding var translations: [Int: String]
    @Binding var failed: Bool

    @State private var config: TranslationSession.Configuration?

    func body(content: Content) -> some View {
        content
            .onChange(of: trigger) { _ in
                let new = TranslationSession.Configuration(source: nil, target: Locale.Language(identifier: target))
                if config == new { config?.invalidate() } else { config = new }
            }
            .translationTask(config) { session in
                let requests = lines.filter { !$0.text.isEmpty }.map {
                    TranslationSession.Request(sourceText: $0.text, clientIdentifier: String($0.id))
                }
                guard !requests.isEmpty else { return }
                do {
                    let responses = try await session.translations(from: requests)
                    var out: [Int: String] = [:]
                    for r in responses {
                        if let id = r.clientIdentifier, let i = Int(id) { out[i] = r.targetText }
                    }
                    translations = out
                    failed = false
                } catch {
                    failed = true
                }
            }
    }
}

/// Ne s'applique que sur iOS 18+ ; sur un iOS plus ancien, rien ne change.
struct TranslatorIfAvailable: ViewModifier {
    let lines: [LyricLine]
    let target: String
    let trigger: Int
    @Binding var translations: [Int: String]
    @Binding var failed: Bool

    static var isSupported: Bool {
        if #available(iOS 18.0, *) { return true }
        return false
    }

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.modifier(LyricsTranslator(lines: lines, target: target, trigger: trigger,
                                              translations: $translations, failed: $failed))
        } else {
            content
        }
    }
}

// MARK: - Traduction en ligne (Google Traduction, sans clé)

enum GoogleTranslate {
    private static let unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    private static func enc(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
    }

    /// Traduit les lignes (langue d'origine détectée automatiquement). Renvoie nil si rien n'a pu être traduit.
    static func translate(_ lines: [LyricLine], to target: String) async -> [Int: String]? {
        let items = lines.filter { !$0.text.isEmpty }
        guard !items.isEmpty else { return [:] }

        // Lots de lignes dont la taille une fois encodée reste raisonnable pour une adresse web
        var batches: [[LyricLine]] = []
        var current: [LyricLine] = []
        var size = 0
        for l in items {
            let n = enc(l.text).count + 3
            if size + n > 3200 && !current.isEmpty {
                batches.append(current)
                current = []
                size = 0
            }
            current.append(l)
            size += n
        }
        if !current.isEmpty { batches.append(current) }

        var out: [Int: String] = [:]
        for chunk in batches {
            if Task.isCancelled { return nil }
            guard let text = await request(chunk.map(\.text).joined(separator: "\n"), target: target) else {
                return out.isEmpty ? nil : out
            }
            let parts = text.components(separatedBy: "\n")
            if parts.count == chunk.count {
                for (l, p) in zip(chunk, parts) { out[l.id] = p.trimmingCharacters(in: .whitespaces) }
            } else {
                // Les lignes ne se retrouvent pas une à une : on retraduit ligne par ligne
                for l in chunk {
                    if let t = await request(l.text, target: target) {
                        out[l.id] = t.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
                    }
                }
            }
        }
        return out.isEmpty ? nil : out
    }

    private static func request(_ text: String, target: String) async -> String? {
        let q = "client=gtx&sl=auto&tl=\(enc(target))&dt=t&q=\(enc(text))"
        guard let url = URL(string: "https://translate.googleapis.com/translate_a/single?\(q)") else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [Any],
              let segments = json.first as? [Any] else { return nil }

        var result = ""
        for seg in segments {
            if let arr = seg as? [Any], let piece = arr.first as? String { result += piece }
        }
        return result.isEmpty ? nil : result
    }
}
