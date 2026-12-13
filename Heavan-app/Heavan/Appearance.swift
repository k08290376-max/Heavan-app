import SwiftUI
import UniformTypeIdentifiers

// MARK: - Clés de réglages

enum Pref {
    static let accent = "accentHex"
    static let theme = "themeMode"
    static let artStyle = "artStyle"
    static let font = "fontStyle"
    static let covers = "showCoversInLists"
    static let engine = "translationEngine"
    static let lang = "lyricsTargetLang"

    static let defaultAccent = "5C6BF2"
}

enum ThemeMode: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var label: String {
        switch self {
        case .system: return "Auto"
        case .light: return "Clair"
        case .dark: return "Sombre"
        }
    }
    var scheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

enum ArtStyle: String, CaseIterable, Identifiable {
    case rounded, square, circle
    var id: String { rawValue }
    var label: String {
        switch self {
        case .rounded: return "Arrondies"
        case .square: return "Carrées"
        case .circle: return "Rondes"
        }
    }
}

enum FontStyle: String, CaseIterable, Identifiable {
    case standard, rounded, serif, mono
    var id: String { rawValue }
    var label: String {
        switch self {
        case .standard: return "Standard"
        case .rounded: return "Arrondie"
        case .serif: return "Avec empattements"
        case .mono: return "Machine à écrire"
        }
    }
    var design: Font.Design {
        switch self {
        case .standard: return .default
        case .rounded: return .rounded
        case .serif: return .serif
        case .mono: return .monospaced
        }
    }
}

enum LyricsLanguage {
    static let all: [(code: String, name: String)] = [
        ("fr", "Français"), ("en", "English"), ("es", "Español"), ("pt", "Português"),
        ("de", "Deutsch"), ("it", "Italiano"), ("ar", "العربية")
    ]
}

// MARK: - Accès aux réglages (lus à chaque affichage)

enum Appearance {
    private static let d = UserDefaults.standard

    static var accentHex: String { d.string(forKey: Pref.accent) ?? Pref.defaultAccent }
    static var artStyle: ArtStyle { ArtStyle(rawValue: d.string(forKey: Pref.artStyle) ?? "") ?? .rounded }
    static var showCovers: Bool { (d.object(forKey: Pref.covers) as? Bool) ?? true }
}

/// État partagé : ouverture de l'écran de réglages.
@MainActor
final class AppearanceStore: ObservableObject {
    @Published var showSettings = false
}

// MARK: - Couleurs

extension Color {
    init(hex: String) {
        var h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        if h.count != 6 { h = Pref.defaultAccent }
        var v: UInt64 = 0
        Scanner(string: h).scanHexInt64(&v)
        self.init(red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255)
    }

    var hexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "%02X%02X%02X", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }
}

struct FontDesignModifier: ViewModifier {
    let design: Font.Design
    func body(content: Content) -> some View {
        if #available(iOS 16.1, *) {
            content.fontDesign(design)
        } else {
            content
        }
    }
}

// MARK: - Écran de réglages

struct SettingsView: View {
    var showsDone = true
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @State private var importing = false
    @Environment(\.dismiss) private var dismiss

    @AppStorage(Pref.accent) private var accentHex = Pref.defaultAccent
    @AppStorage(Pref.theme) private var themeRaw = ThemeMode.system.rawValue
    @AppStorage(Pref.artStyle) private var artRaw = ArtStyle.rounded.rawValue
    @AppStorage(Pref.font) private var fontRaw = FontStyle.standard.rawValue
    @AppStorage(Pref.covers) private var showCovers = true
    @AppStorage(Pref.engine) private var engine = "google"
    @AppStorage(Pref.lang) private var lang = "fr"

    private let presets: [(name: String, hex: String)] = [
        ("Indigo", "5C6BF2"), ("Rose", "E8508A"), ("Rouge", "E5484D"), ("Orange", "F2994A"),
        ("Vert", "30A46C"), ("Turquoise", "14B8A6"), ("Violet", "8B5CF6"), ("Graphite", "6B7280")
    ]

    private var accentBinding: Binding<Color> {
        Binding(get: { Color(hex: accentHex) }, set: { accentHex = $0.hexString })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button {
                        importing = true
                    } label: {
                        Label("Ajouter des titres", systemImage: "plus.circle")
                    }
                    if library.isScanning {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Analyse en cours…").foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Bibliothèque")
                } footer: {
                    Text("Choisis des fichiers MP3 ou un dossier entier. \(library.songs.count) titres dans Heavan.")
                }

                Section {
                    ForEach(EQPreset.allCases) { p in
                        Button { player.eqPreset = p } label: {
                            HStack(spacing: 12) {
                                Image(systemName: p.icon)
                                    .font(.system(size: 17))
                                    .foregroundStyle(Theme.accent)
                                    .frame(width: 26)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(p.label).foregroundStyle(.primary)
                                    Text(p.detail).font(.system(size: 12)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if player.eqPreset == p {
                                    Image(systemName: "checkmark").foregroundStyle(Theme.accent)
                                }
                            }
                        }
                    }
                } header: {
                    Text("Égaliseur")
                } footer: {
                    Text("Le réglage s'applique tout de suite, même pendant la lecture. Tu peux aussi le changer depuis le menu ⋯ du lecteur.")
                }

                Section("Couleur") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 14) {
                        ForEach(presets, id: \.hex) { p in
                            Button { accentHex = p.hex } label: {
                                VStack(spacing: 6) {
                                    Circle().fill(Color(hex: p.hex))
                                        .frame(width: 38, height: 38)
                                        .overlay {
                                            if accentHex.uppercased() == p.hex {
                                                Image(systemName: "checkmark").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                                            }
                                        }
                                    Text(p.name).font(.system(size: 11)).foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 6)
                    ColorPicker("Couleur personnalisée", selection: accentBinding, supportsOpacity: false)
                }

                Section("Thème") {
                    Picker("Thème", selection: $themeRaw) {
                        ForEach(ThemeMode.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                }

                Section("Pochettes et police") {
                    Picker("Forme des pochettes", selection: $artRaw) {
                        ForEach(ArtStyle.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                    Toggle("Pochettes dans les listes", isOn: $showCovers)
                    Picker("Police", selection: $fontRaw) {
                        ForEach(FontStyle.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                }

                Section {
                    Picker("Moteur", selection: $engine) {
                        Text("Google (en ligne)").tag("google")
                        if TranslatorIfAvailable.isSupported {
                            Text("Apple (hors-ligne)").tag("apple")
                        }
                    }
                    Picker("Traduire en", selection: $lang) {
                        ForEach(LyricsLanguage.all, id: \.code) { Text($0.name).tag($0.code) }
                    }
                } header: {
                    Text("Traduction des paroles")
                } footer: {
                    Text("Google comprend beaucoup plus de langues et traduit mieux que celui de l'iPhone, mais il a besoin d'internet et lui envoie les paroles à traduire.")
                }

                Section {
                    Button("Réinitialiser l'apparence", role: .destructive) {
                        accentHex = Pref.defaultAccent
                        themeRaw = ThemeMode.system.rawValue
                        artRaw = ArtStyle.rounded.rawValue
                        fontRaw = FontStyle.standard.rawValue
                        showCovers = true
                    }
                }

                if !showsDone {
                    Section { Color.clear.frame(height: 40).listRowBackground(Color.clear) }
                }
            }
            .fileImporter(isPresented: $importing,
                          allowedContentTypes: [.mp3, .folder],
                          allowsMultipleSelection: true) { result in
                if case .success(let urls) = result {
                    Task { await library.importFiles(urls) }
                }
            }
            .navigationTitle("Réglages")
            .navigationBarTitleDisplayMode(showsDone ? .inline : .large)
            .toolbar {
                if showsDone {
                    ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } }
                }
            }
        }
    }
}
