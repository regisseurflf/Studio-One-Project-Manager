import Foundation

public enum ChannelLayout: String, CaseIterable, Identifiable {
    /// Un WAV mono par canal.
    case mono
    /// Canaux regroupés par paires (1+2, 3+4…) en WAV stéréo ; un éventuel dernier canal impair reste mono.
    case stereoPairs
    public var id: String { rawValue }
}

public struct SplitOptions {
    public var layout: ChannelLayout
    public var bitDepth: BitDepth
    public init(layout: ChannelLayout = .mono, bitDepth: BitDepth = .twentyFour) {
        self.layout = layout
        self.bitDepth = bitDepth
    }
}

public struct OutputFile {
    public let url: URL
    /// Canaux source contenus dans ce fichier (indices à partir de 1).
    public let sourceChannels: [Int]
    public let info: WavInfo
}

public struct SplitResult {
    public let outputDirectory: URL
    public let sourceChannels: Int
    public let sampleRate: UInt32
    public let frames: UInt64
    public let files: [OutputFile]
    /// Vrai si le flux Ogg n'a pas de page de fin : sortie partielle d'un fichier tronqué.
    public let truncated: Bool
    public var duration: Double { Double(frames) / Double(sampleRate) }
}

public enum MoggSplitter {
    static let chunkFrames = 8192

    /// Extrait le flux Ogg d'un .mogg, le décode et écrit les WAV dans `outputRoot/<nom du fichier>/piste_NN.wav`.
    /// - Parameters:
    ///   - progress: appelée avec une valeur 0…1 (au plus ~200 fois), depuis le thread appelant.
    ///   - isCancelled: interrogée à chaque bloc ; si vrai, les fichiers partiels sont supprimés.
    public static func split(
        input: URL,
        outputRoot: URL,
        options: SplitOptions,
        progress: ((Double) -> Void)? = nil,
        isCancelled: (() -> Bool)? = nil
    ) throws -> SplitResult {
        let header = try MoggHeader.read(from: input)
        let decoder = try OggDecoder(url: input, offset: UInt64(header.oggOffset))
        let channels = decoder.channels
        guard channels > 0, decoder.sampleRate > 0 else { throw MoggError.invalidOgg }

        let outDir = outputRoot.appendingPathComponent(input.deletingPathExtension().lastPathComponent, isDirectory: true)
        do { try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true) }
        catch { throw MoggError.outputFailed(error.localizedDescription) }

        // Regroupement des canaux : un groupe = un fichier WAV.
        let groups: [[Int]] = options.layout == .mono
            ? (0..<channels).map { [$0] }
            : stride(from: 0, to: channels, by: 2).map { Array($0..<min($0 + 2, channels)) }

        var writers: [WavWriter] = []
        func abortAll() { writers.forEach { $0.abort() } }

        do {
            for (i, g) in groups.enumerated() {
                let url = outDir.appendingPathComponent(String(format: "piste_%02d.wav", i + 1))
                writers.append(try WavWriter(url: url, channels: g.count, sampleRate: decoder.sampleRate, bitDepth: options.bitDepth))
            }

            let bps = options.bitDepth.bytesPerSample
            let floats = UnsafeMutablePointer<Float>.allocate(capacity: chunkFrames * channels)
            defer { floats.deallocate() }
            var scratch = groups.map { [UInt8](repeating: 0, count: chunkFrames * $0.count * bps) }

            var frames: UInt64 = 0
            var lastReported = -1
            while true {
                if isCancelled?() == true { throw MoggError.cancelled }
                let n = decoder.read(into: floats, maxFrames: chunkFrames)
                if n == 0 { break }

                for (gi, group) in groups.enumerated() {
                    let used = n * group.count * bps
                    scratch[gi].withUnsafeMutableBufferPointer { out in
                        encode(floats, frames: n, stride: channels, group: group, depth: options.bitDepth, into: out)
                    }
                    try writers[gi].append(Data(scratch[gi][0..<used]))
                }
                frames += UInt64(n)

                if let progress, decoder.totalFrames > 0 {
                    let step = Int(min(1.0, Double(frames) / Double(decoder.totalFrames)) * 200)
                    if step != lastReported { lastReported = step; progress(Double(step) / 200) }
                }
            }

            if decoder.failed { throw MoggError.decodeFailed(atFrame: frames) }
            if frames == 0 { throw MoggError.emptyStream }

            try writers.forEach { try $0.finish() }
            progress?(1)

            // Vérification : relit chaque WAV et compare canaux / fréquence / durée au décodage.
            var files: [OutputFile] = []
            for (gi, w) in writers.enumerated() {
                let info = try WavInfo.read(from: w.url)
                guard info.channels == groups[gi].count, info.sampleRate == decoder.sampleRate,
                      info.bitsPerSample == options.bitDepth.rawValue, info.frames == frames else {
                    throw MoggError.verificationFailed(
                        "\(w.url.lastPathComponent) : \(info.channels) canal(aux), \(info.frames) échantillons (attendu \(groups[gi].count), \(frames))")
                }
                files.append(OutputFile(url: w.url, sourceChannels: groups[gi].map { $0 + 1 }, info: info))
            }

            return SplitResult(outputDirectory: outDir, sourceChannels: channels, sampleRate: decoder.sampleRate,
                               frames: frames, files: files, truncated: !decoder.isStreamComplete)
        } catch {
            abortAll()
            throw error
        }
    }

    /// Convertit `frames` frames float entrelacées (pas de `stride` canaux) en PCM little-endian pour les canaux de `group`.
    static func encode(_ src: UnsafePointer<Float>, frames: Int, stride: Int, group: [Int],
                       depth: BitDepth, into out: UnsafeMutableBufferPointer<UInt8>) {
        var o = 0
        switch depth {
        case .sixteen:
            for k in 0..<frames {
                for c in group {
                    let x = max(-1, min(1, src[k * stride + c]))
                    let v = Int16(max(-32768, min(32767, (x * 32768).rounded())))
                    out[o] = UInt8(truncatingIfNeeded: v)
                    out[o + 1] = UInt8(truncatingIfNeeded: v >> 8)
                    o += 2
                }
            }
        case .twentyFour:
            for k in 0..<frames {
                for c in group {
                    let x = max(-1, min(1, src[k * stride + c]))
                    let v = Int32(max(-8_388_608, min(8_388_607, (x * 8_388_608).rounded())))
                    out[o] = UInt8(truncatingIfNeeded: v)
                    out[o + 1] = UInt8(truncatingIfNeeded: v >> 8)
                    out[o + 2] = UInt8(truncatingIfNeeded: v >> 16)
                    o += 3
                }
            }
        }
    }
}
