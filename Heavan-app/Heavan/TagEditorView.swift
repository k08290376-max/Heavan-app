import SwiftUI

/// Modification des infos (tags) d'un titre, ou de plusieurs titres d'un coup (album, artiste, genre).
struct TagEditorView: View {
    let songs: [Song]

    @EnvironmentObject var library: Library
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
        return c
    }

    // MARK: - Vue

    var body: some View {
        NavigationStack {
            Form {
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
                         ? "Les infos sont écrites directement dans le fichier MP3. L'audio, la pochette et les paroles intégrées ne sont pas touchés."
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
