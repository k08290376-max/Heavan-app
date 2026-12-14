import SwiftUI

@main
struct HeavanApp: App {
    @StateObject private var library = Library()
    @StateObject private var player = Player()
    @StateObject private var lyrics = LyricsStore()
    @StateObject private var appearance = AppearanceStore()
    @StateObject private var ui = UIState()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            AppRoot()
                .environmentObject(library)
                .environmentObject(player)
                .environmentObject(lyrics)
                .environmentObject(appearance)
                .environmentObject(ui)
                .environmentObject(player.clock)
                .onChange(of: scenePhase) { phase in
                    if phase != .active { StatsStore.shared.save() }
                }
        }
    }
}

// MARK: - Thème minimaliste (couleurs lues dans les réglages)

enum Theme {
    static var accent: Color { Color(hex: Appearance.accentHex) }
    static let secondary = Color.secondary
    static let artBackground = Color(UIColor.secondarySystemFill)
}

// MARK: - Application des réglages d'apparence

struct AppRoot: View {
    @EnvironmentObject var appearance: AppearanceStore

    @AppStorage(Pref.accent) private var accentHex = Pref.defaultAccent
    @AppStorage(Pref.theme) private var themeRaw = ThemeMode.system.rawValue
    @AppStorage(Pref.artStyle) private var artRaw = ArtStyle.rounded.rawValue
    @AppStorage(Pref.font) private var fontRaw = FontStyle.standard.rawValue
    @AppStorage(Pref.covers) private var showCovers = true

    var body: some View {
        ZStack {
            // L'identité change quand un réglage change : tout l'écran se redessine avec les nouveaux styles
            RootView()
                .id("\(accentHex)|\(artRaw)|\(fontRaw)|\(showCovers)")
        }
        .tint(Color(hex: accentHex))
        .modifier(FontDesignModifier(design: (FontStyle(rawValue: fontRaw) ?? .standard).design))
        .preferredColorScheme(ThemeMode(rawValue: themeRaw)?.scheme)
        .sheet(isPresented: $appearance.showSettings) {
            SettingsView()
        }
    }
}

// MARK: - État d'interface partagé

enum AppTab: String, CaseIterable, Identifiable {
    case library, settings
    var id: String { rawValue }

    var title: String {
        switch self {
        case .library: return "Bibliothèque"
        case .settings: return "Réglages"
        }
    }

    var icon: String {
        switch self {
        case .library: return "music.note.house.fill"
        case .settings: return "gearshape"
        }
    }
}

@MainActor
final class UIState: ObservableObject {
    @Published var tab: AppTab = .library
    @Published var searchActive = false
    @Published var showNowPlaying = false
    @Published var libraryPath = NavigationPath()
    @Published var chromeHeight: CGFloat = 0   // hauteur de la barre du bas (les listes s'en servent pour ne rien cacher)

    // Sélection de titres
    @Published var selecting = false
    @Published var selectedIDs: [String] = []
    private(set) var selectableIDs: [String] = []

    func startSelecting(all: [String], first: String? = nil) {
        selectableIDs = all
        selectedIDs = first.map { [$0] } ?? []
        selecting = true
    }

    func toggle(_ id: String) {
        if let i = selectedIDs.firstIndex(of: id) { selectedIDs.remove(at: i) } else { selectedIDs.append(id) }
    }

    func isSelected(_ id: String) -> Bool { selectedIDs.contains(id) }
    func selectAll() { selectedIDs = selectableIDs }

    func endSelecting() {
        guard selecting || !selectedIDs.isEmpty else { return }
        selecting = false
        selectedIDs = []
        selectableIDs = []
    }
}

// MARK: - Racine : deux écrans + barre flottante

struct ChromeHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct RootView: View {
    @EnvironmentObject var ui: UIState

    var body: some View {
        // Les écrans restent en vie : on retrouve sa place et sa recherche en changeant d'onglet
        ZStack {
            LibraryHomeView()
                .opacity(ui.tab == .library ? 1 : 0)
                .allowsHitTesting(ui.tab == .library)
                .accessibilityHidden(ui.tab != .library)
            SettingsView(showsDone: false)
                .opacity(ui.tab == .settings ? 1 : 0)
                .allowsHitTesting(ui.tab == .settings)
                .accessibilityHidden(ui.tab != .settings)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(UIColor.systemBackground).ignoresSafeArea())
        .overlay(alignment: .bottom) {
            // La barre flotte par-dessus ; les listes réservent elles-mêmes la place (ui.chromeHeight)
            Group {
                if ui.selecting {
                    SelectionBar()
                } else if !ui.searchActive {
                    BottomChrome()
                }
            }
            .background(
                GeometryReader { g in
                    Color.clear.preference(key: ChromeHeightKey.self, value: g.size.height)
                }
            )
        }
        .onPreferenceChange(ChromeHeightKey.self) { h in
            if abs(ui.chromeHeight - h) > 0.5 { ui.chromeHeight = h }
        }
        .onChange(of: ui.tab) { _ in ui.endSelecting() }
        .onChange(of: ui.libraryPath.count) { _ in ui.endSelecting() }
        .sheet(isPresented: $ui.showNowPlaying) {
            NowPlayingView()
                .presentationDragIndicator(.visible)
        }
    }
}

// MARK: - Mini-lecteur + barre d'onglets flottants

struct BottomChrome: View {
    @EnvironmentObject var ui: UIState
    @EnvironmentObject var player: Player

    var body: some View {
        VStack(spacing: 10) {
            MiniPlayer { if player.current != nil { ui.showNowPlaying = true } }

            HStack(spacing: 12) {
                HStack(spacing: 0) {
                    ForEach(AppTab.allCases) { t in
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) { ui.tab = t }
                        } label: {
                            VStack(spacing: 4) {
                                Image(systemName: t.icon).font(.system(size: 24, weight: .medium))
                                Text(t.title).font(.system(size: 13, weight: .semibold))
                            }
                            .foregroundStyle(ui.tab == t ? Theme.accent : Color.primary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background {
                                if ui.tab == t { Capsule().fill(Color(UIColor.systemBackground).opacity(0.6)) }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(5)
                .glassCapsule()

                Button {
                    // La recherche se fait dans la page Titres
                    ui.tab = .library
                    ui.libraryPath = NavigationPath([LibraryPage.songs])
                    ui.searchActive = true
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 21, weight: .medium))
                        .foregroundStyle(Color.primary)
                        .frame(width: 64, height: 64)
                        .glassCircle()
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 4)
    }
}
