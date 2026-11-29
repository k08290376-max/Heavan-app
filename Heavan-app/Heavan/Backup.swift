import SwiftUI
import UniformTypeIdentifiers

/// Fichier de sauvegarde (playlists + favoris) à transférer d'un appareil à l'autre.
struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct LibraryBackup: Codable {
    var version = 1
    var playlists: [Playlist]
    var favorites: [String]
}

extension Library {
    func backupData() -> Data {
        let backup = LibraryBackup(playlists: playlists, favorites: Array(favorites).sorted())
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return (try? enc.encode(backup)) ?? Data()
    }

    /// Fusionne la sauvegarde avec ce qui existe déjà (rien n'est supprimé). Renvoie un message à afficher.
    func importBackup(_ data: Data) -> String {
        guard let backup = try? JSONDecoder().decode(LibraryBackup.self, from: data) else {
            return "Ce fichier n'est pas une sauvegarde Heavan valide."
        }

        var created = 0
        var addedTracks = 0
        var missing = 0

        for p in backup.playlists {
            missing += p.songIDs.filter { song(id: $0) == nil }.count

            if let i = playlists.firstIndex(where: { $0.id == p.id })
                ?? playlists.firstIndex(where: { $0.name.sortKey == p.name.sortKey }) {
                for id in p.songIDs where !playlists[i].songIDs.contains(id) {
                    playlists[i].songIDs.append(id)
                    addedTracks += 1
                }
            } else {
                playlists.append(p)
                created += 1
                addedTracks += p.songIDs.count
            }
        }

        let newFavs = Set(backup.favorites).subtracting(favorites)
        favorites.formUnion(newFavs)

        persistAll()

        var msg = "\(created) playlist\(created > 1 ? "s" : "") ajoutée\(created > 1 ? "s" : ""), "
        msg += "\(addedTracks) titre\(addedTracks > 1 ? "s" : "") ajouté\(addedTracks > 1 ? "s" : "") dans les playlists, "
        msg += "\(newFavs.count) favori\(newFavs.count > 1 ? "s" : "") ajouté\(newFavs.count > 1 ? "s" : "")."
        if missing > 0 {
            msg += "\n\n\(missing) titre\(missing > 1 ? "s" : "") ne sont pas encore sur cet appareil : ils apparaîtront dès que tu copieras les MP3 (avec le même nom de fichier)."
        }
        return msg
    }
}
