import Foundation

/// Read only the stored ZIP layout emitted by Orbit's Swift ZIP button.
/// Matching the returned texts against the shipped game is a separate step.
enum OrbitSourceArchive {
    private static let fileLimit = 1_024
    private static let textLimit = 1_000_000
    private static let nameLimit = 240 + "Orbit/".utf8.count
    // The exporter checks the offset before each file. Allow one last file,
    // its header, the entire central directory and the end record.
    private static let offsetLimit = 3_000_000
    static let byteLimit: Int = offsetLimit + 30 + nameLimit + textLimit + fileLimit * (46 + nameLimit) + 22

    enum Failure: LocalizedError, Equatable {
        case tooLarge, invalid, unsafePath, invalidText, incomplete

        var errorDescription: String? {
            switch self {
            case .tooLarge: "This archive exceeds the Orbit Swift ZIP size or file limit."
            case .invalid: "Choose an intact Swift ZIP downloaded from Orbit."
            case .unsafePath: "This ZIP contains an unexpected or duplicate file name."
            case .invalidText: "An Orbit file contains invalid UTF-8 or a null character."
            case .incomplete: "The ZIP is missing required Orbit files."
            }
        }
    }

    private static let crcTable: [UInt32] = (0..<256).map { byte in
        var value = UInt32(byte)
        for _ in 0..<8 { value = (value >> 1) ^ ((value & 1) == 0 ? 0 : 0xedb88320) }
        return value
    }

    static func read(_ archive: Data) throws -> [String: String] {
        guard archive.count <= byteLimit else { throw Failure.tooLarge }
        guard archive.count >= 22 else { throw Failure.invalid }
        let bytes = Array(archive)
        func word(_ i: Int) -> Int { Int(bytes[i]) | (Int(bytes[i + 1]) << 8) }
        func long(_ i: Int) -> UInt32 { UInt32(word(i)) | (UInt32(word(i + 2)) << 16) }

        let end = bytes.count - 22
        let count = word(end + 8)
        guard long(end) == 0x06054b50, long(end + 4) == 0, count == word(end + 10),
              word(end + 20) == 0, long(end + 16) <= UInt32(end) else { throw Failure.invalid }
        guard count <= fileLimit else { throw Failure.tooLarge }
        // On wasm32 a ZIP offset or size can exceed Int.max. Bound it first.
        let directory = Int(long(end + 16))
        guard long(end + 12) == UInt32(end - directory) else { throw Failure.invalid }

        // Earlier Orbit downloads wrapped the package in Orbit/ and used
        // DOS metadata. Require one exact format throughout the archive.
        let legacy = directory + 6 <= end && word(directory + 4) == 20
        let prefix = (legacy ? "Orbit/" : "").utf8
        let permissions: UInt32 = legacy ? 0 : 0o100644 << 16
        var local = 0, central = directory
        var files = [String: String]()
        var previous = ""
        for _ in 0..<count {
            guard local < offsetLimit else { throw Failure.tooLarge }
            guard local + 30 <= directory, central + 46 <= end,
                  long(local) == 0x04034b50, word(local + 4) == 20, word(local + 6) == 0x0800,
                  long(local + 8) == 0, word(local + 12) == 33, word(local + 28) == 0,
                  long(local + 18) == long(local + 22) else { throw Failure.invalid }
            let length = word(local + 26)
            guard length <= 240 + prefix.count, long(local + 18) <= UInt32(textLimit) else { throw Failure.tooLarge }
            let start = local + 30 + length
            let next = start + Int(long(local + 18))
            guard next <= directory, central + 46 + length <= end else { throw Failure.invalid }

            // Each directory entry mirrors the local metadata and filename,
            // with no comments, extra fields, links or gaps.
            let name = bytes[(local + 30)..<start]
            guard long(central) == 0x02014b50, word(central + 4) == (legacy ? 20 : 0x0314),
                  bytes[(central + 6)..<(central + 32)].elementsEqual(bytes[(local + 4)..<(local + 30)]),
                  bytes[(central + 32)..<(central + 38)].allSatisfy({ $0 == 0 }),
                  long(central + 38) == permissions,
                  long(central + 42) == UInt32(local),
                  name.elementsEqual(bytes[(central + 46)..<(central + 46 + length)]) else { throw Failure.invalid }

            guard name.starts(with: prefix) else { throw Failure.unsafePath }
            let path = try filePath(name.dropFirst(prefix.count))
            guard previous < path else { throw Failure.unsafePath }
            previous = path
            let payload = bytes[start..<next]
            var crc = UInt32.max
            for byte in payload {
                crc = crcTable[Int(UInt8(truncatingIfNeeded: crc) ^ byte)] ^ (crc >> 8)
            }
            guard ~crc == long(local + 14) else { throw Failure.invalid }
            guard !payload.contains(0), let text = exactUTF8(payload) else {
                throw Failure.invalidText
            }
            files[path] = text
            local = next
            central += 46 + length
        }
        guard local == directory, central == end else { throw Failure.invalid }
        for path in ["Package.swift", "LICENSE", "OrbitCredits.txt", "Sources/OrbitLibrary/Abilities/Gravity.swift",
                     "Sources/OrbitLibrary/Abilities/OpeningSettings.swift"] where files[path] == nil {
            throw Failure.incomplete
        }
        return files
    }

    private static func exactUTF8(_ bytes: ArraySlice<UInt8>) -> String? {
        let text = String(decoding: bytes, as: UTF8.self)
        return text.utf8.elementsEqual(bytes) ? text : nil
    }

    private static func filePath(_ bytes: ArraySlice<UInt8>) throws -> String {
        guard let path = exactUTF8(bytes),
              path == "Package.swift" || path == "Editor.swift" || path == "LICENSE" || path == "OrbitCredits.txt"
                || ((path.hasPrefix("Sources/") || path.hasPrefix("Tests/")) && path.hasSuffix(".swift")),
              !path.utf8.contains(92), !path.utf8.contains(58), path.rangeOfCharacter(from: .controlCharacters) == nil,
              path.utf8.split(separator: 47, omittingEmptySubsequences: false)
                .allSatisfy({ !$0.isEmpty && $0.first != 46 }) else { throw Failure.unsafePath }
        return path
    }
}
