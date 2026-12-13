import SwiftUI

struct WrapRequest: Identifiable {
    let id = UUID()
    let period: StatsPeriod
}

// MARK: - Barres simples (heures, jours)

struct BarsView: View {
    let values: [Double]
    let labels: [String]
    var tint: Color = Theme.accent
    var labelColor: Color = .secondary
    var height: CGFloat = 90

    var body: some View {
        let top = max(values.max() ?? 0, 0.0001)
        HStack(alignment: .bottom, spacing: values.count > 10 ? 3 : 8) {
            ForEach(values.indices, id: \.self) { i in
                VStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(values[i] == top ? tint : tint.opacity(0.35))
                        .frame(height: max(CGFloat(values[i] / top) * height, 3))
                    Text(i < labels.count ? labels[i] : "")
                        .font(.system(size: 9))
                        .foregroundStyle(labelColor)
                        .lineLimit(1)
                        .fixedSize()
                        .frame(height: 11)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: height + 16, alignment: .bottom)
    }
}

// MARK: - Écran Statistiques

struct StatsView: View {
    @EnvironmentObject var library: Library

    private enum PeriodChoice: String, CaseIterable, Identifiable {
        case week, month, year, all
        var id: String { rawValue }
        var label: String {
            switch self {
            case .week: return "7 jours"
            case .month: return "Mois"
            case .year: return "Année"
            case .all: return "Tout"
            }
        }
    }

    @State private var range: PeriodChoice = .month
    @State private var summary = StatsSummary()
    @State private var wrap: WrapRequest?
    @State private var confirmErase = false

    private var year: Int { Calendar.current.component(.year, from: Date()) }

    private var period: StatsPeriod {
        switch range {
        case .week: return .week
        case .month: return .month
        case .year: return .year(year)
        case .all: return .all
        }
    }

    private func refresh() {
        summary = StatsSummary.make(events: StatsStore.shared.events, in: period.interval())
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Picker("Période", selection: $range) {
                    ForEach(PeriodChoice.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)

                wrapButtons

                if summary.isEmpty {
                    emptyBlock
                } else {
                    overview
                    rankSection("Titres les plus écoutés", summary.topSongs, art: true) { "\($0.plays) écoute\($0.plays > 1 ? "s" : "")" }
                    rankSection("Artistes", summary.topArtists, art: true) { StatsFmt.duration($0.minutes) }
                    rankSection("Albums", summary.topAlbums, art: true) { StatsFmt.duration($0.minutes) }
                    genresBlock
                    habitsBlock
                }

                Button(role: .destructive) { confirmErase = true } label: {
                    Text("Réinitialiser les statistiques").font(.system(size: 14))
                }
                .padding(.top, 8)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .padding(.bottom, 60)
        }
        .navigationTitle("Statistiques")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { refresh() }
        .onChange(of: range) { _ in refresh() }
        .fullScreenCover(item: $wrap) { WrapView(period: $0.period) }
        .confirmationDialog("Effacer toutes les statistiques ?", isPresented: $confirmErase, titleVisibility: .visible) {
            Button("Effacer", role: .destructive) { StatsStore.shared.erase(); refresh() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Ton historique d'écoute sera supprimé. Tes musiques ne sont pas touchées.")
        }
    }

    // MARK: Blocs

    private var wrapButtons: some View {
        HStack(spacing: 10) {
            wrapButton("Wrap du mois", .month, ["0EA5E9", "6366F1"])
            wrapButton("Wrap \(year)", .year(year), ["EC4899", "F59E0B"])
        }
    }

    private func wrapButton(_ title: String, _ p: StatsPeriod, _ hex: [String]) -> some View {
        Button { wrap = WrapRequest(period: p) } label: {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                Text(title).font(.system(size: 15, weight: .bold, design: .rounded))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(LinearGradient(colors: hex.map { Color(hex: $0) }, startPoint: .leading, endPoint: .trailing),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var emptyBlock: some View {
        VStack(spacing: 10) {
            Image(systemName: "chart.bar.xaxis").font(.system(size: 38, weight: .light)).foregroundStyle(.secondary)
            Text("Pas encore de stats sur cette période").font(.system(size: 17, weight: .medium))
            Text("Heavan note ce que tu écoutes à partir de maintenant. Une écoute compte après 30 secondes.")
                .font(.system(size: 14)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }

    private var overview: some View {
        let items: [(String, String)] = [
            (StatsFmt.duration(summary.minutes), "d'écoute"),
            ("\(summary.plays)", "écoutes"),
            ("\(summary.distinctSongs)", "titres différents"),
            ("\(summary.distinctArtists)", "artistes différents"),
            ("\(summary.activeDays)", "jours d'écoute"),
            ("\(summary.streak)", "jours d'affilée (record)")
        ]
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(items.indices, id: \.self) { i in
                VStack(alignment: .leading, spacing: 2) {
                    Text(items[i].0).font(.system(size: 24, weight: .bold, design: .rounded))
                    Text(items[i].1).font(.system(size: 13)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(Color(UIColor.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    private func rankSection(_ title: String, _ items: [Ranked], art: Bool, value: @escaping (Ranked) -> String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if !items.isEmpty {
                Text(title).font(.system(size: 20, weight: .bold))
                ForEach(Array(items.prefix(5).enumerated()), id: \.element.id) { i, r in
                    HStack(spacing: 12) {
                        Text("\(i + 1)").font(.system(size: 17, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.accent).frame(width: 22)
                        if art { ArtworkView(song: library.song(id: r.songID), size: 44, corner: 8) }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(r.name).font(.system(size: 16, weight: .medium)).lineLimit(1)
                            if !r.detail.isEmpty {
                                Text(r.detail).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 8)
                        Text(value(r)).font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var genresBlock: some View {
        let items = Array(summary.topGenres.prefix(5))
        let total = max(summary.topGenres.reduce(0) { $0 + $1.minutes }, 0.0001)
        return VStack(alignment: .leading, spacing: 10) {
            if !items.isEmpty {
                Text("Genres").font(.system(size: 20, weight: .bold))
                ForEach(items) { g in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(g.name).font(.system(size: 15, weight: .medium))
                            Spacer()
                            Text("\(Int((g.minutes / total * 100).rounded())) %").font(.system(size: 13)).foregroundStyle(.secondary)
                        }
                        GeometryReader { geo in
                            Capsule().fill(Theme.accent.opacity(0.15))
                                .overlay(alignment: .leading) {
                                    Capsule().fill(Theme.accent).frame(width: geo.size.width * CGFloat(g.minutes / total))
                                }
                        }
                        .frame(height: 7)
                    }
                }
            }
        }
    }

    private var habitsBlock: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Tes habitudes").font(.system(size: 20, weight: .bold))
            if let part = summary.dayPart {
                Text("\(part.1) \(part.0)").font(.system(size: 17, weight: .semibold))
            }
            if let h = summary.peakHour {
                Text("Heure de pointe : \(h) h").font(.system(size: 14)).foregroundStyle(.secondary)
            }
            BarsView(values: summary.hourMinutes, labels: (0..<24).map { $0 % 6 == 0 ? "\($0)h" : "" })
            Text("Par jour de la semaine").font(.system(size: 14)).foregroundStyle(.secondary).padding(.top, 6)
            BarsView(values: summary.weekdayMinutes, labels: StatsFmt.weekdays)
            if let d = summary.bestDay {
                Text("Ton jour le plus musical : \(StatsFmt.day(d)) (\(StatsFmt.duration(summary.bestDayMinutes)))")
                    .font(.system(size: 14)).foregroundStyle(.secondary)
            }
        }
    }
}
