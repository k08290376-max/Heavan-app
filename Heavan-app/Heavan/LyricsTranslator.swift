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
