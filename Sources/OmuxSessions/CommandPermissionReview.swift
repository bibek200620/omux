import CryptoKit
import Foundation

public struct CommandPermissionReview: Codable, Equatable, Sendable {
    private static let tokenKey = SymmetricKey(size: .bits256)
    public let summary: String
    public let token: Data

    struct Prompt {
        let review: CommandPermissionReview
        let denial: Data
    }

    static func current(in lines: [String]) -> Prompt? {
        let visible = lines.map { $0.trimmingCharacters(in: .whitespaces) }
        guard let heading = visible.lastIndex(of: "Would you like to run the following command?"),
              let end = visible[heading...].firstIndex(where: { $0.hasPrefix("Press enter to confirm or esc to cancel") }) else { return nil }
        let prompt = visible[heading...end]
        guard let command = prompt.first(where: { $0.hasPrefix("$ ") }),
              prompt.contains(where: { $0.range(of: #"^[›>]?\s*\d+\. Yes, proceed \(y\)$"#, options: .regularExpression) != nil }) else { return nil }
        let denial: Data
        if prompt.contains(where: {
            $0.range(of: #"^[›>]?\s*\d+\. No, continue without running it \(n\)$"#, options: .regularExpression) != nil
        }) {
            denial = Data("n".utf8)
        } else if prompt.contains(where: {
            $0.range(of: #"^[›>]?\s*\d+\. No, and tell Codex what to do differently \(esc\)$"#, options: .regularExpression) != nil
        }) {
            denial = Data([0x1b])
        } else {
            return nil
        }
        let tool = command.dropFirst(2).split(whereSeparator: \.isWhitespace).first
        // The terminal text can contain credentials or control characters. Only fixed descriptions leave the Mac.
        let summary = switch tool {
        case "git": "Codex wants to run a Git command on your Mac."
        case "npm", "pnpm", "yarn": "Codex wants to run a JavaScript package-manager command on your Mac."
        case "python", "python3": "Codex wants to run Python on your Mac."
        case "swift", "xcodebuild": "Codex wants to run an Apple development tool on your Mac."
        case "cargo", "rustc": "Codex wants to run a Rust development tool on your Mac."
        default: "Codex wants to run a shell command on your Mac."
        }
        let token = Data(HMAC<SHA256>.authenticationCode(for: Data(prompt.joined(separator: "\n").utf8), using: tokenKey))
        return Prompt(review: CommandPermissionReview(summary: summary, token: token), denial: denial)
    }
}
