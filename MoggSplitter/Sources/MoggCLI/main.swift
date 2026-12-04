import Foundation
import MoggKit

// mogg-cli : même moteur que l'app, pour valider le décodage en ligne de commande.
//   mogg-cli fichier.mogg [autre.mogg …] [-o dossier] [--bits 16|24] [--stereo]

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(2)
}

var inputs: [URL] = []
var outputRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
var options = SplitOptions()

var args = CommandLine.arguments.dropFirst().makeIterator()
while let a = args.next() {
    switch a {
    case "-o", "--output":
        guard let v = args.next() else { fail("-o attend un dossier") }
        outputRoot = URL(fileURLWithPath: v, isDirectory: true)
    case "--bits":
        guard let v = args.next(), let n = Int(v), let depth = BitDepth(rawValue: n) else { fail("--bits attend 16 ou 24") }
        options.bitDepth = depth
    case "--stereo":
        options.layout = .stereoPairs
    case "-h", "--help":
        print("usage: mogg-cli fichier.mogg… [-o dossier] [--bits 16|24] [--stereo]")
        exit(0)
    default:
        if a.hasPrefix("-") { fail("option inconnue : \(a)") }
        inputs.append(URL(fileURLWithPath: a))
    }
}
if inputs.isEmpty { fail("usage: mogg-cli fichier.mogg… [-o dossier] [--bits 16|24] [--stereo]") }

var failures = 0
for url in inputs {
    print("▶ \(url.lastPathComponent)")
    do {
        var lastPct = -1
        let r = try MoggSplitter.split(input: url, outputRoot: outputRoot, options: options, progress: { p in
            let pct = Int(p * 100) / 10 * 10
            if pct != lastPct { lastPct = pct; FileHandle.standardError.write(Data("\r  \(pct) %".utf8)) }
        })
        FileHandle.standardError.write(Data("\r        \r".utf8))
        print("  \(r.sourceChannels) canaux source, \(r.sampleRate) Hz, \(r.frames) échantillons, \(String(format: "%.3f", r.duration)) s")
        for f in r.files {
            let src = f.sourceChannels.map(String.init).joined(separator: "+")
            print("  \(f.url.lastPathComponent)  canaux \(src) → \(f.info.channels) canal(aux), \(f.info.bitsPerSample) bits, \(String(format: "%.3f", f.info.duration)) s")
        }
        print("  → \(r.outputDirectory.path)")
        if r.truncated { print("  ⚠︎ flux Ogg tronqué : résultat partiel") }
    } catch {
        failures += 1
        FileHandle.standardError.write(Data("  ✗ \(error.localizedDescription)\n".utf8))
    }
}
exit(failures == 0 ? 0 : 1)
