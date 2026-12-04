import XCTest
@testable import MoggKit

/// La fixture test8.mogg est synthétique (voir scripts/make-test-mogg.sh) :
/// 8 canaux, 44,1 kHz, 3,5 s ; le canal n (ordre Vorbis) porte une sinusoïde connue.
final class MoggKitTests: XCTestCase {
    static let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/test8.mogg")
    /// Fréquences attendues par canal, dans l'ordre natif Vorbis 7.1 (FL FC FR SL SR BL BR LFE).
    static let expectedHz: [Double] = [220, 660, 440, 1540, 1760, 1100, 1320, 880]
    static let totalFrames: UInt64 = 154_350

    var tmp: URL!

    override func setUpWithError() throws {
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent("mogg-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: tmp) }

    /// Variante de la fixture dont on modifie la version et/ou les données.
    private func variant(_ name: String, patch: (inout Data) -> Void) throws -> URL {
        var d = try Data(contentsOf: Self.fixture)
        patch(&d)
        let url = tmp.appendingPathComponent(name)
        try d.write(to: url)
        return url
    }

    // MARK: En-tête et erreurs

    func testHeaderParsing() throws {
        let h = try MoggHeader.read(from: Self.fixture)
        XCTAssertEqual(h.version, 0x0A)
        XCTAssertEqual(h.oggOffset, 64)
    }

    func testEncryptedIsRejected() throws {
        let url = try variant("enc.mogg") { $0[0] = 0x0B }
        XCTAssertThrowsError(try MoggHeader.read(from: url)) { XCTAssertEqual($0 as? MoggError, .encrypted(version: 0x0B)) }
    }

    func testUnsupportedVersion() throws {
        let url = try variant("v09.mogg") { $0[0] = 0x09 }
        XCTAssertThrowsError(try MoggHeader.read(from: url)) { XCTAssertEqual($0 as? MoggError, .unsupportedVersion(0x09)) }
    }

    func testOffsetOutOfRange() throws {
        let url = try variant("off.mogg") { $0.replaceSubrange(4..<8, with: [0xFF, 0xFF, 0xFF, 0x7F]) }
        XCTAssertThrowsError(try MoggHeader.read(from: url)) {
            guard case .invalidOffset = $0 as? MoggError else { return XCTFail("\($0)") }
        }
    }

    func testMissingOggMagic() throws {
        let url = try variant("bad.mogg") { $0.replaceSubrange(64..<68, with: Array("XXXX".utf8)) }
        XCTAssertThrowsError(try MoggHeader.read(from: url)) { XCTAssertEqual($0 as? MoggError, .notOgg) }
    }

    func testCorruptedOggBody() throws {
        // En-têtes Ogg intacts mais données Vorbis détruites : doit échouer proprement, sans WAV résiduel.
        let url = try variant("corrupt.mogg") { d in
            for i in 64 + 300..<d.count { d[i] = 0xAA }
        }
        XCTAssertThrowsError(try MoggSplitter.split(input: url, outputRoot: tmp, options: SplitOptions()))
    }

    func testTooShort() throws {
        let url = tmp.appendingPathComponent("short.mogg")
        try Data([0x0A, 0, 0]).write(to: url)
        XCTAssertThrowsError(try MoggHeader.read(from: url)) { XCTAssertEqual($0 as? MoggError, .tooShort) }
    }

    // MARK: Découpage

    func testSplitMono24() throws {
        let r = try MoggSplitter.split(input: Self.fixture, outputRoot: tmp, options: SplitOptions(layout: .mono, bitDepth: .twentyFour))
        XCTAssertEqual(r.sourceChannels, 8)
        XCTAssertEqual(r.sampleRate, 44_100)
        XCTAssertEqual(r.frames, Self.totalFrames)
        XCTAssertEqual(r.duration, 3.5, accuracy: 0.001)
        XCTAssertFalse(r.truncated)
        XCTAssertEqual(r.outputDirectory.lastPathComponent, "test8")
        XCTAssertEqual(r.files.map { $0.url.lastPathComponent }, (1...8).map { String(format: "piste_%02d.wav", $0) })
        for f in r.files {
            XCTAssertEqual(f.info.channels, 1)
            XCTAssertEqual(f.info.bitsPerSample, 24)
            XCTAssertEqual(f.info.frames, Self.totalFrames)
            XCTAssertEqual(f.info.duration, 3.5, accuracy: 0.001)
        }
    }

    func testEachTrackCarriesItsOwnChannel() throws {
        let r = try MoggSplitter.split(input: Self.fixture, outputRoot: tmp, options: SplitOptions(layout: .mono, bitDepth: .twentyFour))
        for (i, f) in r.files.enumerated() {
            // Fréquence estimée par comptage des passages par zéro (échantillons 24 bits après l'en-tête de 44 octets).
            let bytes = [UInt8](try Data(contentsOf: f.url))
            var crossings = 0
            var previous = 0
            for k in 0..<Int(f.info.frames) {
                let o = 44 + k * 3
                var v = Int(bytes[o]) | Int(bytes[o + 1]) << 8 | Int(bytes[o + 2]) << 16
                if v >= 1 << 23 { v -= 1 << 24 }
                if previous < 0 && v >= 0 { crossings += 1 }
                previous = v
            }
            let hz = Double(crossings) / f.info.duration
            XCTAssertEqual(hz, Self.expectedHz[i], accuracy: Self.expectedHz[i] * 0.02, "piste_\(i + 1)")
        }
    }

    func testSplitStereoPairs16() throws {
        let r = try MoggSplitter.split(input: Self.fixture, outputRoot: tmp, options: SplitOptions(layout: .stereoPairs, bitDepth: .sixteen))
        XCTAssertEqual(r.files.count, 4)
        XCTAssertEqual(r.files.map(\.sourceChannels), [[1, 2], [3, 4], [5, 6], [7, 8]])
        for f in r.files {
            XCTAssertEqual(f.info.channels, 2)
            XCTAssertEqual(f.info.bitsPerSample, 16)
            XCTAssertEqual(f.info.frames, Self.totalFrames)
        }
    }

    func testTruncatedStreamIsFlagged() throws {
        let url = try variant("trunc.mogg") { $0 = $0.prefix(40_000) }
        let r = try MoggSplitter.split(input: url, outputRoot: tmp, options: SplitOptions())
        XCTAssertTrue(r.truncated)
        XCTAssertLessThan(r.frames, Self.totalFrames)
    }

    func testCancellationRemovesPartialFiles() throws {
        XCTAssertThrowsError(try MoggSplitter.split(input: Self.fixture, outputRoot: tmp, options: SplitOptions(), isCancelled: { true })) {
            XCTAssertEqual($0 as? MoggError, .cancelled)
        }
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: tmp.appendingPathComponent("test8").path)
        XCTAssertTrue(leftovers.isEmpty)
    }

    func testProgressReachesOne() throws {
        var values: [Double] = []
        _ = try MoggSplitter.split(input: Self.fixture, outputRoot: tmp, options: SplitOptions(), progress: { values.append($0) })
        XCTAssertEqual(values.last, 1)
        XCTAssertEqual(values, values.sorted())
    }
}
