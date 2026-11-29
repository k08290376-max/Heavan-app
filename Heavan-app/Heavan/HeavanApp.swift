import SwiftUI

@main
struct HeavanApp: App {
    @StateObject private var library = Library()
    @StateObject private var player = Player()
    @StateObject private var lyrics = LyricsStore()
    @StateObject private var appearance = AppearanceStore()

    var body: some Scene {
        WindowGroup {
            AppRoot()
                .environmentObject(library)
                .environmentObject(player)
                .environmentObject(lyrics)
                .environmentObject(appearance)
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

// MARK: - Racine : deux onglets

struct RootView: View {
    @EnvironmentObject var player: Player
    @State private var tab: Tab = .songs
    @State private var showNowPlaying = false

    enum Tab: String, CaseIterable, Identifiable {
        case songs = "Titres"
        case library = "Bibliothèque"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            TabBar(tab: $tab)

            // Les deux écrans restent en vie : on retrouve sa place et sa recherche en changeant d'onglet
            ZStack {
                SongsView()
                    .opacity(tab == .songs ? 1 : 0)
                    .allowsHitTesting(tab == .songs)
                    .accessibilityHidden(tab != .songs)
                LibraryHomeView()
                    .opacity(tab == .library ? 1 : 0)
                    .allowsHitTesting(tab == .library)
                    .accessibilityHidden(tab != .library)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if player.current != nil {
                MiniPlayer { showNowPlaying = true }
            }
        }
        .background(Color(UIColor.systemBackground))
        .fullScreenCover(isPresented: $showNowPlaying) {
            NowPlayingView()
        }
    }
}

// MARK: - Barre d'onglets (en haut, façon Samsung Music)

struct TabBar: View {
    @Binding var tab: RootView.Tab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(RootView.Tab.allCases) { t in
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { tab = t }
                } label: {
                    VStack(spacing: 6) {
                        Text(t.rawValue)
                            .font(.system(size: 17, weight: tab == t ? .semibold : .regular))
                            .foregroundStyle(tab == t ? Color.primary : Color.secondary)
                        Capsule()
                            .fill(tab == t ? Theme.accent : Color.clear)
                            .frame(height: 3)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .background(Color(UIColor.systemBackground))
        .overlay(alignment: .bottom) { Divider() }
    }
}
