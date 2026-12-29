import CryptoKit
import Foundation

let args = CommandLine.arguments
guard args.count == 4,
      let key = Data(base64Encoded: args[1]),
      let signature = Data(base64Encoded: args[2]) else { exit(1) }
let verifier = try Curve25519.Signing.PublicKey(rawRepresentation: key)
let archive = try Data(contentsOf: URL(fileURLWithPath: args[3]), options: .mappedIfSafe)
guard verifier.isValidSignature(signature, for: archive) else {
    print("Sparkle signature does not match SUPublicEDKey")
    exit(1)
}
