import Foundation

/// Erreurs remontées à l'utilisateur (messages en français).
public enum MoggError: LocalizedError, Equatable {
    case unreadable(String)
    case tooShort
    case encrypted(version: UInt8)
    case unsupportedVersion(UInt8)
    case invalidOffset(offset: UInt32, fileSize: UInt64)
    case notOgg
    case invalidOgg
    case tooManyChannels
    case emptyStream
    case decodeFailed(atFrame: UInt64)
    case outputFailed(String)
    case verificationFailed(String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .unreadable(let why):
            return "Fichier illisible : \(why)"
        case .tooShort:
            return "Fichier trop court pour être un .mogg."
        case .encrypted(let v):
            return String(format: "Fichier chiffré (version 0x%02X) : seuls les .mogg non chiffrés (version 0x0A) sont pris en charge.", v)
        case .unsupportedVersion(let v):
            return String(format: "Version de .mogg non prise en charge (0x%02X) : seule la version 0x0A est gérée.", v)
        case .invalidOffset(let off, let size):
            return "Offset du flux Ogg invalide (\(off) pour un fichier de \(size) octets)."
        case .notOgg:
            return "Flux Ogg invalide : signature « OggS » absente à l'offset indiqué par l'en-tête."
        case .invalidOgg:
            return "Flux Ogg Vorbis invalide ou corrompu."
        case .tooManyChannels:
            return "Trop de canaux pour le décodeur (maximum 16)."
        case .emptyStream:
            return "Le flux Ogg ne contient aucun échantillon audio."
        case .decodeFailed(let frame):
            return "Erreur de décodage Vorbis après \(frame) échantillons (flux corrompu)."
        case .outputFailed(let why):
            return "Écriture impossible : \(why)"
        case .verificationFailed(let why):
            return "Vérification des WAV échouée : \(why)"
        case .cancelled:
            return "Annulé."
        }
    }
}
