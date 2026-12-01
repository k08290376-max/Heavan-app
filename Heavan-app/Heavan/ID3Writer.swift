import Foundation

/// Écriture des tags ID3v2 dans un MP3.
///
/// Principes de sécurité :
/// - le fichier original n'est remplacé qu'à la toute fin, avec un fichier temporaire complet ;
/// - si le tag existant n'est pas compris à 100 %, on ne touche à rien (erreur) ;
/// - tous les champs non modifiés (pochette, paroles, etc.) sont recopiés tels quels ;
/// - l'audio n'est jamais modifié.
enum ID3Writer {

    struct Changes {
        var title: String?
        var artist: String?
        var album: String?
        var albumArtist: String?
        var genre: String?
        var track: Int?     // 0 = effacer
        var year: Int?      // 0 = effacer
        var cover: Data?    // nouvelle pochette (JPEG)
        var removeCover = false

        var isEmpty: Bool {
            title == nil && artist == nil && album == nil && albumArtist == nil
                && genre == nil && track == nil && year == nil
                && cover == nil && !removeCover
        }
    }

    enum WriteError: Error {
        case unsupported   // format de tag non géré
        case corrupt       // tag illisible : on n'y touche pas
        case io            // échec d'écriture
    }

    private struct Frame {
        var id: String
        var flags: UInt16
        var body: Data
    }

    // MARK: - Point d'entrée

    static func apply(_ changes: Changes, to url: URL) throws {
        guard !changes.isEmpty else { return }

        let data = try Data(contentsOf: url)
        var version = 3
        var frames: [Frame] = []
        var audioStart = 0

        if data.count >= 10, data[0] == 0x49, data[1] == 0x44, data[2] == 0x33 {   // "ID3"
            version = Int(data[3])
            guard version == 3 || version == 4 else { throw WriteError.unsupported }

            let flags = data[5]
            guard flags & 0x80 == 0 else { throw WriteError.unsupported }   // tag "désynchronisé"

            let tagSize = syncsafe(data, 6)
            let end = 10 + tagSize
            guard end <= data.count else { throw WriteError.corrupt }

            var pos = 10
            if flags & 0x40 != 0 {                                          // en-tête étendu
                pos += (version == 3) ? 4 + be32(data, pos) : syncsafe(data, pos)
            }
            guard pos <= end else { throw WriteError.corrupt }

            while pos + 10 <= end {
                if data[pos] == 0 { break }                                  // début du remplissage
                let idData = data.subdata(in: pos..<(pos + 4))
                guard let id = String(data: idData, encoding: .isoLatin1),
                      id.allSatisfy({ $0.isASCII && ($0.isUppercase || $0.isNumber) }) else { break }

                let size = (version == 4) ? syncsafe(data, pos + 4) : be32(data, pos + 4)
                let fl = (UInt16(data[pos + 8]) << 8) | UInt16(data[pos + 9])
                let start = pos + 10
                guard size >= 0, start + size <= end else { break }

                frames.append(Frame(id: id, flags: fl, body: data.subdata(in: start..<(start + size))))
                pos = start + size
            }

            // Tout ce qui reste dans le tag doit être du remplissage (zéros). Sinon, on n'a pas tout compris.
            if pos < end {
                for i in pos..<end where data[i] != 0 { throw WriteError.corrupt }
            }

            audioStart = end + ((flags & 0x10 != 0 && version == 4) ? 10 : 0)   // pied de tag v2.4
            guard audioStart <= data.count else { throw WriteError.corrupt }
        }

        // Retirer les champs modifiés
        var remove = Set<String>()
        if changes.title != nil { remove.insert("TIT2") }
        if changes.artist != nil { remove.insert("TPE1") }
        if changes.album != nil { remove.insert("TALB") }
        if changes.albumArtist != nil { remove.insert("TPE2") }
        if changes.genre != nil { remove.insert("TCON") }
        if changes.track != nil { remove.insert("TRCK") }
        if changes.year != nil { remove.formUnion(["TYER", "TDRC"]) }
        if changes.cover != nil || changes.removeCover { remove.insert("APIC") }
        frames.removeAll { remove.contains($0.id) }

        // Ajouter les nouvelles valeurs (vide = effacé)
        func add(_ id: String, _ text: String?) {
            guard let t = text?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return }
            frames.append(Frame(id: id, flags: 0, body: encodeText(t, version: version)))
        }
        add("TIT2", changes.title)
        add("TPE1", changes.artist)
        add("TALB", changes.album)
        add("TPE2", changes.albumArtist)
        add("TCON", changes.genre)
        if let n = changes.track, n > 0 { add("TRCK", String(n)) }
        if let y = changes.year, y > 0 { add(version == 4 ? "TDRC" : "TYER", String(y)) }

        // Nouvelle pochette : image JPEG, type « pochette avant »
        if let cover = changes.cover, !cover.isEmpty {
            var body = Data([0])                                   // texte en ISO-8859-1
            body.append(Data("image/jpeg".utf8)); body.append(0)   // type MIME
            body.append(3)                                         // 3 = pochette avant
            body.append(0)                                         // description vide
            body.append(cover)
            frames.append(Frame(id: "APIC", flags: 0, body: body))
        }

        // Reconstruire le tag
        var tagBody = Data()
        for f in frames {
            guard let idBytes = f.id.data(using: .isoLatin1), idBytes.count == 4 else { continue }
            tagBody.append(idBytes)
            tagBody.append(version == 4 ? syncsafeBytes(f.body.count) : be32Bytes(f.body.count))
            tagBody.append(UInt8(f.flags >> 8))
            tagBody.append(UInt8(f.flags & 0xFF))
            tagBody.append(f.body)
        }
        guard tagBody.count < 0x0FFF_FFFF else { throw WriteError.unsupported }

        var out = Data([0x49, 0x44, 0x33, UInt8(version), 0, 0])
        out.append(syncsafeBytes(tagBody.count))
        out.append(tagBody)
        out.append(data.subdata(in: audioStart..<data.count))

        // Vérification : la taille doit correspondre exactement (tag neuf + audio d'origine)
        guard out.count == 10 + tagBody.count + (data.count - audioStart) else { throw WriteError.io }

        // Écriture dans un fichier temporaire, puis remplacement en une seule opération
        let tmp = url.deletingLastPathComponent().appendingPathComponent(".heavan-\(UUID().uuidString).tmp")
        do {
            try out.write(to: tmp)
            _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp)
        } catch {
            try? FileManager.default.removeItem(at: tmp)
            throw WriteError.io
        }
    }

    // MARK: - Encodage

    private static func encodeText(_ text: String, version: Int) -> Data {
        var body = Data()
        if version == 4 {
            body.append(3)                                   // UTF-8
            body.append(Data(text.utf8))
        } else {
            body.append(1)                                   // UTF-16 avec BOM
            body.append(contentsOf: [0xFF, 0xFE])
            body.append(text.data(using: .utf16LittleEndian) ?? Data())
        }
        return body
    }

    private static func syncsafe(_ d: Data, _ i: Int) -> Int {
        guard i + 4 <= d.count else { return 0 }
        return (Int(d[i] & 0x7F) << 21) | (Int(d[i + 1] & 0x7F) << 14) | (Int(d[i + 2] & 0x7F) << 7) | Int(d[i + 3] & 0x7F)
    }

    private static func be32(_ d: Data, _ i: Int) -> Int {
        guard i + 4 <= d.count else { return 0 }
        return (Int(d[i]) << 24) | (Int(d[i + 1]) << 16) | (Int(d[i + 2]) << 8) | Int(d[i + 3])
    }

    private static func syncsafeBytes(_ n: Int) -> Data {
        Data([UInt8((n >> 21) & 0x7F), UInt8((n >> 14) & 0x7F), UInt8((n >> 7) & 0x7F), UInt8(n & 0x7F)])
    }

    private static func be32Bytes(_ n: Int) -> Data {
        Data([UInt8((n >> 24) & 0xFF), UInt8((n >> 16) & 0xFF), UInt8((n >> 8) & 0xFF), UInt8(n & 0xFF)])
    }
}
