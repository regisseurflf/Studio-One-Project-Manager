import Foundation

public enum BitDepth: Int, CaseIterable, Identifiable {
    case sixteen = 16
    case twentyFour = 24
    public var id: Int { rawValue }
    public var bytesPerSample: Int { rawValue / 8 }
}

extension Data {
    mutating func appendLE<T: FixedWidthInteger>(_ value: T) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
}

/// Écrivain WAV PCM en flux : en-tête provisoire, puis tailles corrigées à la fin.
final class WavWriter {
    let url: URL
    let channels: Int
    let sampleRate: UInt32
    let bitDepth: BitDepth
    private let handle: FileHandle
    private(set) var dataBytes: UInt64 = 0

    init(url: URL, channels: Int, sampleRate: UInt32, bitDepth: BitDepth) throws {
        self.url = url
        self.channels = channels
        self.sampleRate = sampleRate
        self.bitDepth = bitDepth
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else {
            throw MoggError.outputFailed("impossible de créer \(url.path)")
        }
        do {
            handle = try FileHandle(forWritingTo: url)
            try handle.write(contentsOf: Self.header(channels: channels, sampleRate: sampleRate, bitDepth: bitDepth, dataBytes: 0))
        } catch {
            throw MoggError.outputFailed(error.localizedDescription)
        }
    }

    static func header(channels: Int, sampleRate: UInt32, bitDepth: BitDepth, dataBytes: UInt32) -> Data {
        let blockAlign = UInt16(channels * bitDepth.bytesPerSample)
        var d = Data(capacity: 44)
        d.append(contentsOf: Array("RIFF".utf8)); d.appendLE(36 &+ dataBytes)
        d.append(contentsOf: Array("WAVEfmt ".utf8)); d.appendLE(UInt32(16))
        d.appendLE(UInt16(1))                       // PCM
        d.appendLE(UInt16(channels))
        d.appendLE(sampleRate)
        d.appendLE(sampleRate * UInt32(blockAlign)) // débit en octets/s
        d.appendLE(blockAlign)
        d.appendLE(UInt16(bitDepth.rawValue))
        d.append(contentsOf: Array("data".utf8)); d.appendLE(dataBytes)
        return d
    }

    func append(_ data: Data) throws {
        do { try handle.write(contentsOf: data) }
        catch { throw MoggError.outputFailed(error.localizedDescription) }
        dataBytes += UInt64(data.count)
    }

    func finish() throws {
        guard dataBytes <= UInt64(UInt32.max) - 36 else {
            throw MoggError.outputFailed("fichier WAV de plus de 4 Go")
        }
        do {
            try handle.seek(toOffset: 0)
            try handle.write(contentsOf: Self.header(channels: channels, sampleRate: sampleRate, bitDepth: bitDepth, dataBytes: UInt32(dataBytes)))
            try handle.close()
        } catch {
            throw MoggError.outputFailed(error.localizedDescription)
        }
    }

    /// Ferme et supprime le fichier partiel.
    func abort() {
        try? handle.close()
        try? FileManager.default.removeItem(at: url)
    }
}

/// Lecture des métadonnées d'un WAV PCM (utilisée pour vérifier les fichiers produits).
public struct WavInfo: Equatable {
    public let channels: Int
    public let sampleRate: UInt32
    public let bitsPerSample: Int
    public let frames: UInt64
    public var duration: Double { sampleRate > 0 ? Double(frames) / Double(sampleRate) : 0 }

    public static func read(from url: URL) throws -> WavInfo {
        let d = [UInt8](try Data(contentsOf: url, options: .mappedIfSafe))
        func u16(_ o: Int) -> Int { Int(d[o]) | Int(d[o + 1]) << 8 }
        func u32(_ o: Int) -> UInt32 { UInt32(d[o]) | UInt32(d[o + 1]) << 8 | UInt32(d[o + 2]) << 16 | UInt32(d[o + 3]) << 24 }
        func tag(_ o: Int) -> String { String(decoding: d[o..<o + 4], as: UTF8.self) }

        guard d.count >= 12, tag(0) == "RIFF", tag(8) == "WAVE" else {
            throw MoggError.verificationFailed("\(url.lastPathComponent) n'est pas un WAV valide")
        }
        var pos = 12
        var fmt: (ch: Int, rate: UInt32, bits: Int)?
        while pos + 8 <= d.count {
            let id = tag(pos), size = Int(u32(pos + 4)), body = pos + 8
            if id == "fmt ", body + 16 <= d.count {
                fmt = (u16(body + 2), u32(body + 4), u16(body + 14))
            } else if id == "data" {
                guard let f = fmt, f.ch > 0, f.bits >= 8 else { break }
                // Si la taille est incohérente avec le fichier, on se fie à la taille réelle.
                let bytes = min(size, d.count - body)
                return WavInfo(channels: f.ch, sampleRate: f.rate, bitsPerSample: f.bits,
                               frames: UInt64(bytes / (f.ch * f.bits / 8)))
            }
            pos = body + size + (size & 1)
        }
        throw MoggError.verificationFailed("\(url.lastPathComponent) : en-tête WAV incomplet")
    }
}
