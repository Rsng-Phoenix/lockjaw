import CommonCrypto
import Foundation
import Security

/// What is stored in the Keychain: never the password, only a salted PBKDF2 hash of it.
struct PasswordRecord: Codable, Equatable {
    var version = 1
    let salt: Data
    let length: Int
    let rounds: UInt32
    let hash: Data
}

enum PasswordHasherError: Error {
    case randomFailed
}

enum PasswordHasher {
    static func makeRecord(for tokens: [KeyToken],
                           rounds: UInt32 = Config.hashRounds) throws -> PasswordRecord {
        var salt = Data(count: Config.saltBytes)
        let status = salt.withUnsafeMutableBytes { buffer -> Int32 in
            guard let base = buffer.baseAddress else { return errSecParam }
            return SecRandomCopyBytes(kSecRandomDefault, Config.saltBytes, base)
        }
        guard status == errSecSuccess else { throw PasswordHasherError.randomFailed }
        return PasswordRecord(salt: salt, length: tokens.count, rounds: rounds,
                              hash: hash(tokens, salt: salt, rounds: rounds))
    }

    static func matches<C: Collection>(_ tokens: C, record: PasswordRecord) -> Bool
    where C.Element == KeyToken {
        guard tokens.count == record.length else { return false }
        return constantTimeEqual(hash(tokens, salt: record.salt, rounds: record.rounds),
                                 record.hash)
    }

    static func hash<C: Collection>(_ tokens: C, salt: Data, rounds: UInt32) -> Data
    where C.Element == KeyToken {
        var input = [CChar]()
        input.reserveCapacity(tokens.count * 4)
        for token in tokens {
            withUnsafeBytes(of: token.raw.littleEndian) { bytes in
                input.append(contentsOf: bytes.map { CChar(bitPattern: $0) })
            }
        }
        var output = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        let saltBytes = [UInt8](salt)
        let status = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), input, input.count,
                                          saltBytes, saltBytes.count,
                                          CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds,
                                          &output, output.count)
        // Wipe the plain key codes from memory as soon as they are hashed.
        for index in input.indices { input[index] = 0 }
        guard status == kCCSuccess else { return Data() }
        return Data(output)
    }

    /// Compares every byte so the time taken does not hint at how much matched.
    static func constantTimeEqual(_ lhs: Data, _ rhs: Data) -> Bool {
        guard lhs.count == rhs.count, !lhs.isEmpty else { return false }
        var difference: UInt8 = 0
        for (left, right) in zip(lhs, rhs) { difference |= left ^ right }
        return difference == 0
    }
}
