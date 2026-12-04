import CStbVorbis
import Foundation

/// Décodeur Ogg Vorbis (stb_vorbis) lisant le flux à partir d'un offset du fichier.
/// Les canaux sont restitués dans l'ordre natif du flux Vorbis, sans réordonnancement.
final class OggDecoder {
    private var handle: OpaquePointer?

    let channels: Int
    let sampleRate: UInt32
    /// Nombre total de frames annoncé par le flux (0 si inconnu).
    let totalFrames: UInt64
    /// Faux si la dernière page Ogg n'a pas le drapeau de fin : fichier probablement tronqué.
    let isStreamComplete: Bool

    init(url: URL, offset: UInt64) throws {
        var code: Int32 = 0
        let opened = url.path.withCString { mogg_open($0, offset, &code) }
        guard let d = opened else {
            switch code {
            case MOGG_ERR_OPEN: throw MoggError.unreadable("ouverture impossible")
            case MOGG_ERR_NOT_OGG: throw MoggError.notOgg
            case MOGG_ERR_CHANNELS: throw MoggError.tooManyChannels
            default: throw MoggError.invalidOgg
            }
        }
        handle = d
        channels = Int(mogg_channels(d))
        sampleRate = mogg_sample_rate(d)
        totalFrames = mogg_total_frames(d)
        isStreamComplete = mogg_stream_complete(d) != 0
    }

    deinit { if let h = handle { mogg_close(h) } }

    /// Décode jusqu'à `maxFrames` frames entrelacées. Retourne 0 en fin de flux (ou en cas d'erreur : voir `failed`).
    func read(into buffer: UnsafeMutablePointer<Float>, maxFrames: Int) -> Int {
        guard let h = handle else { return 0 }
        return Int(mogg_read(h, buffer, Int32(maxFrames)))
    }

    var failed: Bool { handle.map { mogg_failed($0) != 0 } ?? false }
}
