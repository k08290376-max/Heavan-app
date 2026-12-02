import SwiftUI

// MARK: - Une page du Wrap (fond dégradé + contenu)

struct WrapSlide<Content: View>: View {
    let hex: [String]
    let content: Content

    init(_ hex: [String], @ViewBuilder content: () -> Content) {
        self.hex = hex
        self.content = content()
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: hex.map { Color(hex: $0) }, startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
            content
                .padding(.horizontal, 28)
                .padding(.top, 70)
                .padding(.bottom, 60)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(.white)
    }
}

// MARK: - Carte résumé (partageable en image)

struct WrapSummaryCard: View {
    let title: String
    let summary: StatsSummary

    var body: some View {
        ZStack {
            LinearGradient(colors: ["111827", "5B21B6", "DB2777"].map { Color(hex: $0) },
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(alignment: .leading, spacing: 12) {
                Text("Mon Wrap").font(.system(size: 34, weight: .heavy, design: .rounded))
                Text(title).font(.system(size: 20, weight: .bold, design: .rounded)).opacity(0.9)
                Text("\(StatsFmt.duration(summary.minutes)) de musique · \(summary.plays) écoutes")
                    .font(.system(size: 14, weight: .medium)).opacity(0.9)

                block("Titres", summary.topSongs.prefix(5).map { $0.name })
                block("Artistes", summary.topArtists.prefix(5).map { $0.name })
                if let g = summary.topGenres.first {
                    block("Genre n°1", [g.name])
                }
                Spacer(minLength: 0)
                Text("Heavan").font(.system(size: 15, weight: .heavy, design: .rounded)).opacity(0.7)
            }
            .padding(26)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(width: 360, height: 640)
        .foregroundStyle(.white)
    }

    private func block(_ head: String, _ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(head.uppercased()).font(.system(size: 11, weight: .bold)).opacity(0.65)
            ForEach(Array(lines.enumerated()), id: \.offset) { i, t in
                Text("\(i + 1). \(t)").font(.system(size: 15, weight: .semibold)).lineLimit(1)
            }
        }
        .padding(.top, 4)
    }
}

// MARK: - Le Wrap

struct WrapView: View {
    let period: StatsPeriod

    @EnvironmentObject var library: Library
    @Environment(\.dismiss) private var dismiss
    @State private var summary: StatsSummary?
    @State private var page = 0
    @State private var shareImage: UIImage?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let s = summary {
                if s.isEmpty {
                    emptySlide
                } else {
                    pager(s)
                }
            } else {
                ProgressView().tint(.white)
            }
        }
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(.black.opacity(0.3)))
            }
            .padding(.top, 14)
            .padding(.trailing, 16)
        }
        .preferredColorScheme(.dark)
        .onAppear {
            let s = StatsSummary.make(events: StatsStore.shared.events, in: period.interval())
            summary = s
            if !s.isEmpty {
                let r = ImageRenderer(content: WrapSummaryCard(title: period.title, summary: s))
                r.scale = 3
                shareImage = r.uiImage
            }
        }
    }

    private var emptySlide: some View {
        WrapSlide(["4C1D95", "9D174D"]) {
            VStack(spacing: 14) {
                Spacer()
                Text("🎧").font(.system(size: 60))
                Text("Pas encore de Wrap").font(.system(size: 30, weight: .heavy, design: .rounded))
                Text("Heavan note ce que tu écoutes à partir de maintenant. Écoute de la musique (au moins 30 secondes par titre) et reviens ici !")
                    .multilineTextAlignment(.center).opacity(0.9)
                Spacer()
            }
        }
    }

    private func pager(_ s: StatsSummary) -> some View {
        let pages = slides(s)
        return TabView(selection: $page) {
            ForEach(pages.indices, id: \.self) { i in
                pages[i].tag(i)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .always))
        .indexViewStyle(.page(backgroundDisplayMode: .never))
        .ignoresSafeArea()
    }

    // MARK: Les pages

    private func slides(_ s: StatsSummary) -> [AnyView] {
        var out: [AnyView] = []
        out.append(AnyView(intro))
        out.append(AnyView(minutesSlide(s)))
        out.append(AnyView(discoverSlide(s)))
        if let top = s.topSongs.first { out.append(AnyView(topSongSlide(top))) }
        if s.topSongs.count > 1 {
            out.append(AnyView(listSlide("Ton top titres", ["EC4899", "7C3AED"], s.topSongs, art: true) {
                "\($0.plays)×"
            }))
        }
        if let top = s.topArtists.first { out.append(AnyView(topArtistSlide(top))) }
        if s.topArtists.count > 1 {
            out.append(AnyView(listSlide("Ton top artistes", ["F97316", "DB2777"], s.topArtists, art: true) {
                StatsFmt.duration($0.minutes)
            }))
        }
        if !s.topGenres.isEmpty { out.append(AnyView(genreSlide(s))) }
        out.append(AnyView(hoursSlide(s)))
        out.append(AnyView(daysSlide(s)))
        if s.monthlyTop.count >= 2 { out.append(AnyView(monthlySlide(s))) }
        out.append(AnyView(finalSlide(s)))
        return out
    }

    private func kicker(_ text: String) -> some View {
        Text(text).font(.system(size: 19, weight: .semibold)).opacity(0.9).multilineTextAlignment(.center)
    }

    private var intro: some View {
        WrapSlide(["6D28D9", "DB2777"]) {
            VStack(spacing: 14) {
                Spacer()
                Text("✨").font(.system(size: 64))
                Text("Ton Wrap").font(.system(size: 52, weight: .heavy, design: .rounded))
                Text(period.title).font(.system(size: 30, weight: .bold, design: .rounded))
                Text("Heavan a gardé la trace de tout ce que tu as écouté. Prête ?")
                    .multilineTextAlignment(.center).opacity(0.9).padding(.top, 8)
                Spacer()
                Text("Glisse pour continuer →").font(.system(size: 14)).opacity(0.7)
            }
        }
    }

    private func minutesSlide(_ s: StatsSummary) -> some View {
        let mins = Int(s.minutes.rounded())
        let albums = Int((s.minutes / 40).rounded())
        let long: String = s.minutes >= 1440
            ? String(format: "soit %.1f jours sans s'arrêter", s.minutes / 1440)
            : "soit \(StatsFmt.duration(s.minutes))"
        return WrapSlide(["0EA5E9", "6366F1"]) {
            VStack(spacing: 12) {
                Spacer()
                kicker("Tu as passé")
                Text(mins.formatted())
                    .font(.system(size: 76, weight: .heavy, design: .rounded)).minimumScaleFactor(0.4).lineLimit(1)
                Text("minutes avec ta musique").font(.system(size: 24, weight: .bold, design: .rounded))
                Text(long).opacity(0.9)
                if albums >= 1 {
                    Text("Environ \(albums) album\(albums > 1 ? "s" : "") d'affilée 🎶").opacity(0.9).padding(.top, 6)
                }
                Spacer()
            }
        }
    }

    private func discoverSlide(_ s: StatsSummary) -> some View {
        let total = library.songs.count
        let pct = total > 0 ? Int((Double(s.distinctSongs) / Double(total) * 100).rounded()) : 0
        return WrapSlide(["059669", "0EA5E9"]) {
            VStack(spacing: 12) {
                Spacer()
                kicker("Tu as écouté")
                Text("\(s.distinctSongs)")
                    .font(.system(size: 76, weight: .heavy, design: .rounded))
                Text("titres différents").font(.system(size: 24, weight: .bold, design: .rounded))
                Text("de \(s.distinctArtists) artiste\(s.distinctArtists > 1 ? "s" : "")").opacity(0.9)
                if total > 0 && pct > 0 {
                    Text("C'est \(pct) % de ta bibliothèque").opacity(0.9).padding(.top, 6)
                }
                Spacer()
            }
        }
    }

    private func topSongSlide(_ r: Ranked) -> some View {
        WrapSlide(["F59E0B", "EF4444"]) {
            VStack(spacing: 14) {
                Spacer()
                kicker("Ton titre n°1")
                ArtworkView(song: library.song(id: r.songID), size: 230, corner: 22)
                    .shadow(color: .black.opacity(0.3), radius: 18, y: 10)
                Text(r.name).font(.system(size: 30, weight: .heavy, design: .rounded))
                    .multilineTextAlignment(.center).minimumScaleFactor(0.6)
                Text(r.detail).font(.system(size: 19, weight: .medium)).opacity(0.9)
                Text("écouté \(r.plays) fois").font(.system(size: 17, weight: .semibold))
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(Capsule().fill(.white.opacity(0.2)))
                Spacer()
            }
        }
    }

    private func topArtistSlide(_ r: Ranked) -> some View {
        WrapSlide(["10B981", "0F766E"]) {
            VStack(spacing: 14) {
                Spacer()
                kicker("Ton artiste n°1")
                ArtworkView(song: library.song(id: r.songID), size: 210, corner: 105)
                    .shadow(color: .black.opacity(0.3), radius: 18, y: 10)
                Text(r.name).font(.system(size: 34, weight: .heavy, design: .rounded))
                    .multilineTextAlignment(.center).minimumScaleFactor(0.5)
                Text("\(StatsFmt.duration(r.minutes)) ensemble").font(.system(size: 19, weight: .medium)).opacity(0.9)
                Spacer()
            }
        }
    }

    private func listSlide(_ title: String, _ colors: [String], _ items: [Ranked], art: Bool,
                           value: @escaping (Ranked) -> String) -> some View {
        WrapSlide(colors) {
            VStack(alignment: .leading, spacing: 18) {
                Text(title).font(.system(size: 32, weight: .heavy, design: .rounded))
                ForEach(Array(items.prefix(5).enumerated()), id: \.element.id) { i, r in
                    HStack(spacing: 12) {
                        Text("\(i + 1)").font(.system(size: 28, weight: .heavy, design: .rounded)).frame(width: 32)
                        if art { ArtworkView(song: library.song(id: r.songID), size: 50, corner: 9) }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(r.name).font(.system(size: 18, weight: .semibold)).lineLimit(1)
                            if !r.detail.isEmpty {
                                Text(r.detail).font(.system(size: 14)).opacity(0.8).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 6)
                        Text(value(r)).font(.system(size: 13, weight: .medium)).opacity(0.9)
                    }
                }
                Spacer()
            }
        }
    }

    private func genreSlide(_ s: StatsSummary) -> some View {
        let items = Array(s.topGenres.prefix(5))
        let total = max(s.topGenres.reduce(0) { $0 + $1.minutes }, 0.0001)
        return WrapSlide(["4F46E5", "0EA5E9"]) {
            VStack(alignment: .leading, spacing: 14) {
                Spacer()
                kicker("Ton genre préféré")
                Text(items[0].name).font(.system(size: 46, weight: .heavy, design: .rounded))
                    .minimumScaleFactor(0.5).lineLimit(2)
                ForEach(items) { g in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(g.name).font(.system(size: 15, weight: .semibold))
                            Spacer()
                            Text("\(Int((g.minutes / total * 100).rounded())) %").font(.system(size: 13)).opacity(0.9)
                        }
                        GeometryReader { geo in
                            Capsule().fill(.white.opacity(0.2))
                                .overlay(alignment: .leading) {
                                    Capsule().fill(.white).frame(width: geo.size.width * CGFloat(g.minutes / total))
                                }
                        }
                        .frame(height: 8)
                    }
                }
                Spacer()
            }
        }
    }

    private func hoursSlide(_ s: StatsSummary) -> some View {
        WrapSlide(["1E1B4B", "7C3AED"]) {
            VStack(spacing: 14) {
                Spacer()
                kicker("Tu es plutôt…")
                if let part = s.dayPart {
                    Text(part.1).font(.system(size: 60))
                    Text(part.0).font(.system(size: 34, weight: .heavy, design: .rounded)).multilineTextAlignment(.center)
                }
                if let h = s.peakHour {
                    Text("Ton heure de pointe : \(h) h").opacity(0.9)
                }
                BarsView(values: s.hourMinutes, labels: (0..<24).map { $0 % 6 == 0 ? "\($0)h" : "" },
                         tint: .white, labelColor: .white.opacity(0.7), height: 110)
                    .padding(.top, 10)
                Spacer()
            }
        }
    }

    private func daysSlide(_ s: StatsSummary) -> some View {
        let names = ["dimanche", "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi"]
        var favDay: String?
        if let m = s.weekdayMinutes.max(), m > 0, let i = s.weekdayMinutes.firstIndex(of: m) {
            favDay = names[i]
        }
        return WrapSlide(["BE185D", "F59E0B"]) {
            VStack(spacing: 14) {
                Spacer()
                if let d = s.bestDay {
                    kicker("Ton jour le plus musical")
                    Text(StatsFmt.day(d)).font(.system(size: 32, weight: .heavy, design: .rounded)).multilineTextAlignment(.center)
                    Text("\(StatsFmt.duration(s.bestDayMinutes)) d'écoute").opacity(0.9)
                }
                if let f = favDay {
                    Text("Ton jour préféré : le \(f)").font(.system(size: 18, weight: .semibold)).padding(.top, 14)
                }
                if s.streak > 1 {
                    Text("🔥 \(s.streak) jours d'affilée").font(.system(size: 22, weight: .bold, design: .rounded)).padding(.top, 6)
                }
                BarsView(values: s.weekdayMinutes, labels: StatsFmt.weekdays,
                         tint: .white, labelColor: .white.opacity(0.7), height: 100)
                    .padding(.top, 14)
                Spacer()
            }
        }
    }

    private func monthlySlide(_ s: StatsSummary) -> some View {
        WrapSlide(["0F766E", "65A30D"]) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Ton titre de chaque mois").font(.system(size: 28, weight: .heavy, design: .rounded))
                ForEach(Array(s.monthlyTop.enumerated()), id: \.offset) { _, m in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(StatsFmt.monthName(m.month)).font(.system(size: 14, weight: .bold)).opacity(0.85)
                            .frame(width: 92, alignment: .leading)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(m.song.name).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                            Text(m.song.detail).font(.system(size: 13)).opacity(0.8).lineLimit(1)
                        }
                    }
                }
                Spacer()
            }
        }
    }

    private func finalSlide(_ s: StatsSummary) -> some View {
        WrapSlide(["0F0F1A", "3B0764"]) {
            GeometryReader { geo in
                let scale = min(1, (geo.size.height - 70) / 640, geo.size.width / 360)
                VStack(spacing: 14) {
                    WrapSummaryCard(title: period.title, summary: s)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .scaleEffect(scale)
                        .frame(width: 360 * scale, height: 640 * scale)
                    if let img = shareImage {
                        ShareLink(item: Image(uiImage: img),
                                  preview: SharePreview("Mon Wrap Heavan", image: Image(uiImage: img))) {
                            Label("Partager", systemImage: "square.and.arrow.up")
                                .font(.system(size: 16, weight: .semibold))
                                .padding(.horizontal, 22).padding(.vertical, 11)
                                .background(Capsule().fill(.white.opacity(0.2)))
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}
