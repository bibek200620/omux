import Foundation
import OmuxSessions

enum CompatibilityError: Error {
    case invalidMode, unexpectedResult(String)
}

let host = "mac-host.example"
let port: UInt16 = 9876
let key = Data(repeating: 0xfb, count: 32)

switch CommandLine.arguments.dropFirst().first {
case "generate":
    let invitation = try SessionPairing(host: host, port: port, key: key, isInvitation: true)
    let enrolled = try SessionPairing(host: host, port: port, key: key)
    print("invitation\t" + invitation.link)
    print("enrolled\t" + enrolled.link)
    print("reject\t" + invitation.link.replacingOccurrences(of: "&port=\(port)", with: ""))
    print("reject\t" + invitation.link.replacingOccurrences(of: "v=3", with: "v=99"))
    print("reject\tomux-remote://pair?v=3&host=mac-host.example&port=9876#invalid")
case "verify":
    while let line = readLine() {
        let fields = line.split(separator: "\t", maxSplits: 1).map(String.init)
        let (expected, link) = (fields[0], fields[1])
        let pairing = try? SessionPairing(link: link)
        if expected == "reject" {
            guard pairing == nil else { throw CompatibilityError.unexpectedResult(expected) }
        } else {
            guard let pairing, pairing.host == host, pairing.port == port,
                  pairing.isInvitation == (expected == "invitation"), pairing.link == link else {
                throw CompatibilityError.unexpectedResult(expected)
            }
        }
    }
default:
    throw CompatibilityError.invalidMode
}
