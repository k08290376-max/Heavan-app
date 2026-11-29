import SwiftUI

@main
struct HeavanApp: App {
    @StateObject private var library = Library()
    @StateObject private var player = Player()
    @StateObject private var lyrics = LyricsStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(library)
                .environmentObject(player)
                .environmentObject(lyrics)
                .tint(Theme.accent)
        }
    }
}

// MARK: - Thème minimaliste

enum Theme {
    static let accent = Color(red: 0.36, green: 0.42, blue: 0.95)
    static let secondary = Color.secondary
    static let artBackground = Color(UIColor.secondarySystemFill)
}

// MARK: - Racine

struct RootView: View {
    @EnvironmentObject var player: Player
    @State private var tab: Tab = .songs
    @State private var showNowPlaying = false

    enum Tab: String, CaseIterable, Identifiable {
        case songs = "Titres"
        case recent = "Récents"
        case playlists = "Playlists"
        case artists = "Artistes"
        case albums = "Albums"
        case genres = "Genres"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            TabBar(tab: $tab)

            Group {
                switch tab {
                case .songs: SongsView()
                case .recent: RecentView()
                case .playlists: PlaylistsView()
                case .artists: GroupListView(kind: .artist)
                case .albums: AlbumsGridView()
                case .genres: GroupListView(kind: .genre)
                }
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
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 22) {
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
                        }
                        .buttonStyle(.plain)
                        .id(t)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
            }
            .onChange(of: tab) { newValue in
                withAnimation { proxy.scrollTo(newValue, anchor: .center) }
            }
        }
        .background(Color(UIColor.systemBackground))
        .overlay(alignment: .bottom) { Divider() }
    }
}
