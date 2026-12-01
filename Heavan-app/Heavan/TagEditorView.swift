import SwiftUI
import PhotosUI

/// Modification des infos (tags) d'un titre, ou de plusieurs titres d'un coup (album, artiste, genre).
struct TagEditorView: View {
    let songs: [Song]

    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @Environment(\.dismiss) private var dismiss

    private struct Values: Equatable {
        var title = ""
        var artist = ""
        var album = ""
        var albumArtist = ""
        var genre = ""
        var track = ""
        var year = ""
    }

    private let original: Values
    @State private var v: Values
    @State private var saving = false
    @State private var pickerItem: PhotosPickerItem?
    @State private var newCover: UIImage?
    @State private var removeCover = false
    @State private var errorMessage = ""
    @State private var showError = false

    private var single: Bool { songs.count == 1 }

    init(songs: [Song]) {
        self.songs = songs

        /// Valeur commune à tous les titres, sinon vide.
        func common(_ f: (Song) -> String) -> String {
            guard let first = songs.first.map(f) else { return "" }
            return songs.allSatisfy { f($0) == first } ? first : ""
        }

        let o = Values(
            title: common { $0.title },
            artist: common { $0.artist },
            album: common { $0.album },
            albumArtist: common { $0.albumArtist },
            genre: common { $0.genre },
            track: common { $0.trackNumber > 0 ? String($0.trackNumber) : "" },
            year: common { ($0.year ?? 0) > 0 ? String($0.year ?? 0) : "" }
        )
        original = o
        _v = State(initialValue: o)
    }

    // MARK: - Changements

    private var changes: ID3Writer.Changes {
        var c = ID3Writer.Changes()
        if single {
            if v.title != original.title { c.title = v.title }
            if v.track != original.track { c.track = Int(v.track.trimmingCharacters(in: .whitespaces)) ?? 0 }
        }
        if v.artist != original.artist { c.artist = v.artist }
        if v.album != original.album { c.album = v.album }
        if v.albumArtist != original.albumArtist { c.albumArtist = v.albumArtist }
        if v.genre != original.genre { c.genre = v.genre }
        if v.year != original.year { c.year = Int(v.year.trimmingCharacters(in: .whitespaces)) ?? 0 }
        if let img = newCover { c.cover = img.jpegData(compressionQuality: 0.88) }
        if removeCover { c.removeCover = true }
        return c
    }

    // MARK: - Vue

    var body: some View {
        NavigationStack {
            Form {
                coverSection

                Section {
                    if single {
                        field("Titre", $v.title)
                    }
                    field("Artiste", $v.artist)
                    field("Album", $v.album)
                    field("Artiste de l'album", $v.albumArtist)
                    field("Genre", $v.genre)
                    if single {
                        field("N° de piste", $v.track, numeric: true)
                    }
                    field("Année", $v.year, numeric: true)
                } footer: {
                    Text(single
                         ? "Les infos sont écrites directement dans le fichier MP3. L'audio et les paroles intégrées ne sont pas touchés. La pochette ne change que si tu en choisis une."
                         : "Seuls les champs que tu modifies sont changés pour les \(songs.count) titres. Un champ qui affiche « Plusieurs valeurs » reste tel quel tant que tu n'y écris rien.")
                }
            }
            .disabled(saving)
            .overlay {
                if saving {
                    ProgressView("Écriture des tags…")
                        .padding(20)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                }
            }
            .navigationTitle(single ? "Modifier les infos" : "Modifier \(songs.count) titres")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") { save() }
                        .disabled(saving || changes.isEmpty)
                }
            }
            .alert("Modification incomplète", isPresented: $showError) {
                Button("OK") { dismiss() }
            } message: {
                Text(errorMessage)
            }
        }
    }

    // MARK: - Pochette

    private var coverSection: some View {
        Section {
            HStack(spacing: 16) {
                Group {
                    if let img = newCover {
                        Image(uiImage: img).resizable().scaledToFill()
                            .frame(width: 100, height: 100)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    } else if removeCover {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Theme.artBackground)
                            .frame(width: 100, height: 100)
                            .overlay(Image(systemName: "music.note").font(.system(size: 34, weight: .light)).foregroundStyle(.secondary))
                    } else {
                        ArtworkView(song: songs.first, size: 100, corner: 12)
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        Label("Choisir une photo", systemImage: "photo")
                    }
                    if newCover != nil || removeCover {
                        Button("Garder l'ancienne pochette") { newCover = nil; removeCover = false; pickerItem = nil }
                            .foregroundStyle(.secondary)
                    } else {
                        Button("Retirer la pochette", role: .destructive) { removeCover = true }
                    }
                }
                .font(.system(size: 15))
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)
            .buttonStyle(.borderless)
            .onChange(of: pickerItem) { item in
                guard let item else { return }
                Task {
                    guard let data = try? await item.loadTransferable(type: Data.self),
                          let img = UIImage(data: data) else { return }
                    newCover = Self.shrink(img)
                    removeCover = false
                }
            }
        } header: {
            Text("Pochette")
        } footer: {
            if !single { Text("La pochette choisie sera appliquée aux \(songs.count) titres.") }
        }
    }

    /// Réduit l'image (1000 px max) pour ne pas alourdir les fichiers MP3.
    private static func shrink(_ img: UIImage) -> UIImage {
        let m = max(img.size.width, img.size.height)
        guard m > 1000 else { return img }
        let k = 1000 / m
        let size = CGSize(width: (img.size.width * k).rounded(), height: (img.size.height * k).rounded())
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        return UIGraphicsImageRenderer(size: size, format: fmt).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
    }

    private func field(_ label: String, _ text: Binding<String>, numeric: Bool = false) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer(minLength: 12)
            TextField(single ? "" : "Plusieurs valeurs", text: text)
                .multilineTextAlignment(.trailing)
                .autocorrectionDisabled()
                .keyboardType(numeric ? .numberPad : .default)
        }
    }

    // MARK: - Enregistrement

    private func save() {
        let c = changes
        saving = true
        Task {
            let result = await library.applyTagChanges(c, to: songs)
            saving = false
            if c.cover != nil || c.removeCover { for s in songs { player.refreshArtwork(songID: s.id) } }
            if result.failed.isEmpty {
                dismiss()
            } else {
                let names = result.failed.prefix(3).joined(separator: ", ")
                errorMessage = "\(result.done) titre(s) modifié(s). \(result.failed.count) n'ont pas pu être modifiés (format de tag non géré) : \(names)\(result.failed.count > 3 ? "…" : ""). Les fichiers concernés n'ont pas été touchés."
                showError = true
            }
        }
    }
}
