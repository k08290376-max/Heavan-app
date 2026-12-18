import SwiftUI

struct LyricsView: View {
    @EnvironmentObject var player: Player
    @EnvironmentObject var store: LyricsStore
    @Environment(\.dismiss) var dismiss

    @State private var editing = false
    @State private var draft = ""

    @AppStorage("lyricsShowTranslation") private var showTranslation = false
    @AppStorage(Pref.lang) private var targetLang = "fr"
    @AppStorage(Pref.engine) private var engine = "google"
    @State private var googleTask: Task<Void, Never>?
    @State private var translations: [Int: String] = [:]
    @State private var translateTrigger = 0
    @State private var translateFailed = false

    @AppStorage("lyricsShowRoman") private var showRoman = false
    @State private var romanization: [Int: String] = [:]
    @State private var romanTask: Task<Void, Never>?

    private var hasAsianText: Bool {
        store.result?.lines.contains { Romanizer.needs($0.text) } ?? false
    }

    private var song: Song? { player.current }

    var body: some View {
        NavigationStack {
            Group {
                if store.loading && store.result == nil {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("Recherche des paroles…").font(.system(size: 14)).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let r = store.result {
                    lyricsBody(r)
                } else {
                    EmptyState(icon: "text.quote",
                               title: "Pas de paroles",
                               message: store.message ?? "Aucune parole pour ce titre.")
                }
            }
            .navigationTitle(song?.title ?? "Paroles")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { menu }
            }
            .sheet(isPresented: $editing) { editor }
            .modifier(TranslatorIfAvailable(lines: store.result?.lines ?? [], target: targetLang,
                                            trigger: translateTrigger,
                                            translations: $translations, failed: $translateFailed))
            .onChange(of: targetLang) { _ in
                if showTranslation { translations = [:]; startTranslation() }
            }
            .onChange(of: engine) { _ in
                if showTranslation { translations = [:]; startTranslation() }
            }
            .onChange(of: store.result?.raw) { _ in
                googleTask?.cancel()
                translations = [:]
                if showTranslation && store.result != nil { startTranslation() }
                romanTask?.cancel()
                romanization = [:]
                if showRoman && store.result != nil { startRomanization() }
            }
            .onAppear {
                if showRoman && store.result != nil && romanization.isEmpty { startRomanization() }
            }
        }
        .task(id: song?.id) {
            if let s = song { await store.load(s) }
        }
    }

    // MARK: Traduction

    private var useApple: Bool { engine == "apple" && TranslatorIfAvailable.isSupported }

    private func startTranslation() {
        translateFailed = false
        googleTask?.cancel()
        if useApple {
            translateTrigger += 1
            return
        }
        guard let lines = store.result?.lines else { return }
        let target = targetLang
        googleTask = Task { @MainActor in
            let out = await GoogleTranslate.translate(lines, to: target)
            if Task.isCancelled { return }
            if let out, !out.isEmpty {
                translations = out
                translateFailed = false
            } else {
                translateFailed = true
            }
        }
    }

    // MARK: Romanisation

    private func startRomanization() {
        romanTask?.cancel()
        guard let lines = store.result?.lines else { return }
        // Tout de suite : transcription hors-ligne ; ensuite : version Google, plus naturelle
        romanization = Romanizer.offline(lines)
        romanTask = Task { @MainActor in
            let online = await Romanizer.google(lines)
            if Task.isCancelled { return }
            for (id, r) in online { romanization[id] = r }
        }
    }

    // MARK: Menu

    private var menu: some View {
        Menu {
            Button {
                if let s = song { Task { await store.searchOnline(s) } }
            } label: { Label("Rechercher en ligne", systemImage: "magnifyingglass") }

            Button {
                draft = store.result?.raw ?? ""
                editing = true
            } label: { Label("Coller / modifier", systemImage: "square.and.pencil") }

            if store.result != nil {
                if showTranslation {
                    Button {
                        showTranslation = false
                        googleTask?.cancel()
                    } label: { Label("Masquer la traduction", systemImage: "character.bubble") }
                } else {
                    Button {
                        showTranslation = true
                        startTranslation()
                    } label: { Label("Traduire", systemImage: "character.bubble") }
                }
                if hasAsianText {
                    Button {
                        showRoman.toggle()
                        if showRoman { startRomanization() } else { romanTask?.cancel() }
                    } label: {
                        Label(showRoman ? "Masquer la romanisation" : "Romaniser (coréen / thaï)",
                              systemImage: "textformat.abc")
                    }
                }
                Menu {
                    Picker("Traduire en", selection: $targetLang) {
                        ForEach(LyricsLanguage.all, id: \.code) { Text($0.name).tag($0.code) }
                    }
                } label: {
                    Label("Traduire en : \(LyricsLanguage.all.first(where: { $0.code == targetLang })?.name ?? targetLang)",
                          systemImage: "globe")
                }
                Menu {
                    Picker("Moteur", selection: $engine) {
                        Text("Google (en ligne)").tag("google")
                        if TranslatorIfAvailable.isSupported {
                            Text("Apple (hors-ligne)").tag("apple")
                        }
                    }
                } label: {
                    Label("Moteur de traduction", systemImage: "gearshape")
                }
                Button(role: .destructive) {
                    if let s = song { store.resetLyrics(for: s) }
                } label: { Label("Supprimer", systemImage: "trash") }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
    }

    // MARK: Affichage

    // Seule cette partie suit l'horloge de lecture : le reste de l'écran (dont le menu ⋯) ne se redessine plus toutes les 0,5 s
    private func lyricsBody(_ r: LyricsResult) -> some View {
        ClockReader(result: r) { active in lyricsScroll(r, active) }
    }

    @ViewBuilder
    private func lyricsScroll(_ r: LyricsResult, _ active: Int?) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: r.synced ? 18 : 8) {
                    ForEach(r.lines) { line in
                        lineView(line, synced: r.synced, active: active)
                            .id(line.id)
                    }

                    if showTranslation && translateFailed && translations.isEmpty {
                        Text(useApple
                             ? "Traduction impossible : télécharge la langue quand iOS le propose, ou essaie le moteur Google."
                             : "Traduction impossible : vérifie ta connexion internet, ou essaie le moteur Apple dans le menu.")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    Text("Source : \(r.source)")
                        .font(.system(size: 11)).foregroundStyle(.tertiary)
                        .padding(.top, 24)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 28)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: active) { newValue in
                if let i = newValue {
                    withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo(i, anchor: .center) }
                }
            }
        }
    }

    @ViewBuilder
    private func lineView(_ line: LyricLine, synced: Bool, active: Int?) -> some View {
        if line.text.isEmpty {
            Spacer().frame(height: synced ? 4 : 10)
        } else if synced {
            let isActive = active == line.id
            Button {
                if let t = line.time { player.seek(to: t) }
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(line.text)
                        .font(.system(size: isActive ? 24 : 21, weight: .semibold))
                    if showRoman, let r = romanization[line.id] {
                        Text(r)
                            .font(.system(size: isActive ? 17 : 15, weight: .medium))
                            .foregroundStyle(Theme.accent.opacity(isActive ? 1 : 0.5))
                    }
                    if showTranslation, let tr = translations[line.id] {
                        Text(tr).font(.system(size: isActive ? 17 : 15))
                    }
                }
                .foregroundStyle(isActive ? Color.primary : Color.secondary.opacity(0.55))
                .multilineTextAlignment(.leading)
                .animation(.easeInOut(duration: 0.25), value: isActive)
            }
            .buttonStyle(.plain)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Text(line.text).font(.system(size: 18))
                if showRoman, let r = romanization[line.id] {
                    Text(r).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.accent)
                }
                if showTranslation, let tr = translations[line.id] {
                    Text(tr).font(.system(size: 15)).foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.leading)
        }
    }

    // MARK: Éditeur

    private var editor: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 8) {
                Text("Colle les paroles ici. Si tu les as au format .lrc (avec des temps comme [01:23.45]), elles défileront toutes seules.")
                    .font(.system(size: 13)).foregroundStyle(.secondary)
                    .padding(.horizontal, 16).padding(.top, 8)
                TextEditor(text: $draft)
                    .font(.system(size: 16))
                    .padding(.horizontal, 12)
            }
            .navigationTitle("Paroles")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { editing = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        if let s = song { store.saveCustom(draft, for: s) }
                        editing = false
                    }
                }
            }
        }
    }
}

/// Calcule la ligne en cours à partir de l'horloge, sans forcer tout l'écran des paroles à se redessiner.
struct ClockReader<Content: View>: View {
    @EnvironmentObject var clock: PlaybackClock
    let result: LyricsResult
    let content: (Int?) -> Content

    private var activeIndex: Int? {
        guard result.synced else { return nil }
        var found: Int?
        for l in result.lines {
            if let t = l.time, t <= clock.time + 0.25 { found = l.id } else { break }
        }
        return found
    }

    var body: some View { content(activeIndex) }
}
