import Foundation

/// En-tête d'un .mogg : octet 0 = version, octets 4–7 = offset (UInt32 little-endian) du flux Ogg.
public struct MoggHeader: Equatable {
    public static let supportedVersion: UInt8 = 0x0A
    /// Versions 0x0B…0x11 : variantes chiffrées (non gérées).
    static let encryptedVersions: ClosedRange<UInt8> = 0x0B...0x11

    public let version: UInt8
    public let oggOffset: UInt32
    public let fileSize: UInt64

    public static func read(from url: URL) throws -> MoggHeader {
        let handle: FileHandle
        do { handle = try FileHandle(forReadingFrom: url) }
        catch { throw MoggError.unreadable(error.localizedDescription) }
        defer { try? handle.close() }

        do {
            let head = [UInt8](try handle.read(upToCount: 8) ?? Data())
            guard head.count == 8 else { throw MoggError.tooShort }
            let size = try handle.seekToEnd()

            let version = head[0]
            if encryptedVersions.contains(version) { throw MoggError.encrypted(version: version) }
            guard version == supportedVersion else { throw MoggError.unsupportedVersion(version) }

            let offset = UInt32(head[4]) | UInt32(head[5]) << 8 | UInt32(head[6]) << 16 | UInt32(head[7]) << 24
            guard offset >= 8, UInt64(offset) + 4 <= size else {
                throw MoggError.invalidOffset(offset: offset, fileSize: size)
            }

            try handle.seek(toOffset: UInt64(offset))
            let magic = [UInt8](try handle.read(upToCount: 4) ?? Data())
            guard magic == Array("OggS".utf8) else { throw MoggError.notOgg }

            return MoggHeader(version: version, oggOffset: offset, fileSize: size)
        } catch let e as MoggError {
            throw e
        } catch {
            throw MoggError.unreadable(error.localizedDescription)
        }
    }
}
