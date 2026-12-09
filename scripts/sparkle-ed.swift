// Sparkle EdDSA (Ed25519) key helper. Uses CryptoKit only: no Keychain access, no GUI prompts.
//
// Sparkle 2's private key file (generate_keys -x, sign_update --ed-key-file) is the base64 encoding of
// the 32-byte Ed25519 seed, which is what CryptoKit calls the raw representation of a signing key.
// The public key (SUPublicEDKey) is the base64 encoding of the 32-byte public key.
//
// Usage:
//   swift scripts/sparkle-ed.swift generate <private-key-file>   create a new key file (mode 600), print the public key
//   swift scripts/sparkle-ed.swift public-key <private-key-file> print the public key of a key file
//   swift scripts/sparkle-ed.swift verify <file> <signature> <public-key>
//                                                                 check a sparkle:edSignature against a public key
// The private key is never printed.
import CryptoKit
import Foundation

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("error: \(message)\n".utf8))
    exit(1)
}

func loadPrivateKey(_ path: String) -> Curve25519.Signing.PrivateKey {
    guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { fail("cannot read \(path)") }
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let seed = Data(base64Encoded: trimmed) else { fail("\(path) is not base64") }
    guard seed.count == 32 else { fail("\(path) must decode to a 32-byte seed (got \(seed.count) bytes)") }
    guard let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: seed) else { fail("invalid key in \(path)") }
    return key
}

let args = Array(CommandLine.arguments.dropFirst())
switch (args.first, args.count) {
case ("generate", 2):
    let path = args[1]
    guard !FileManager.default.fileExists(atPath: path) else { fail("\(path) already exists; refusing to overwrite") }
    let key = Curve25519.Signing.PrivateKey()
    let contents = Data(key.rawRepresentation.base64EncodedString().utf8)
    guard FileManager.default.createFile(atPath: path, contents: contents, attributes: [.posixPermissions: 0o600]) else {
        fail("cannot write \(path)")
    }
    print(key.publicKey.rawRepresentation.base64EncodedString())
case ("public-key", 2):
    print(loadPrivateKey(args[1]).publicKey.rawRepresentation.base64EncodedString())
case ("verify", 4):
    guard let data = FileManager.default.contents(atPath: args[1]) else { fail("cannot read \(args[1])") }
    guard let signature = Data(base64Encoded: args[2]) else { fail("signature is not base64") }
    guard let rawPublicKey = Data(base64Encoded: args[3]),
          let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: rawPublicKey) else {
        fail("invalid public key")
    }
    guard publicKey.isValidSignature(signature, for: data) else { fail("signature does NOT verify") }
    print("signature OK")
default:
    fail("usage: sparkle-ed.swift generate <key-file> | public-key <key-file> | verify <file> <signature> <public-key>")
}
