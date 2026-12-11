import Foundation
import OmuxSessions

struct LocalBrowserSignIn {
    static let lifetime: TimeInterval = 300

    let callback: URL
    let page: URL
    let expires: Date

    init(scheme: String = Bundle.main.bundleIdentifier ?? BrowserSignInAttempt.scheme) throws {
        let nonce = UUID().uuidString.lowercased()
        guard let callback = URL(string: "\(scheme)://local-session/approve/\(nonce)") else {
            throw URLError(.badURL)
        }
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "omux-local-\(nonce)", directoryHint: .isDirectory)
        let page = directory.appending(path: "approve.html")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        do {
            try Self.html(callback: callback).write(to: page, atomically: true, encoding: .utf8)
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
        self.callback = callback
        self.page = page
        expires = .now.addingTimeInterval(Self.lifetime)
    }

    func accepts(_ url: URL, now: Date = .now) -> Bool {
        now < expires && url.absoluteString == callback.absoluteString
    }

    func removePage() {
        try? FileManager.default.removeItem(at: page.deletingLastPathComponent())
    }

    private static func html(callback: URL) -> String {
        """
        <!doctype html>
        <html lang="en">
        <head>
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width, initial-scale=1">
          <meta name="referrer" content="no-referrer">
          <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
          <title>Approve omux local sign-in</title>
          <style>
            :root { color-scheme: dark; }
            body { margin: 0; min-height: 100vh; display: grid; place-items: center;
                   background: #111; color: #f4f4f4; font: 16px system-ui, sans-serif; }
            main { width: min(30rem, calc(100% - 3rem)); padding: 2rem 0; }
            h1 { margin: 0 0 .75rem; font-size: 1.8rem; letter-spacing: -.025em; }
            p { color: #bfbfbf; line-height: 1.5; }
            a { display: inline-block; margin: .5rem 0 .25rem; padding: .65rem 1rem; border-radius: .35rem;
                color: #111; background: #f4f4f4; text-decoration: none; font-weight: 600; }
            a:focus-visible { outline: 2px solid #fff; outline-offset: 4px; }
          </style>
        </head>
        <body>
          <main>
            <h1>Approve omux sign-in</h1>
            <p>Start a local omux session on this Mac.</p>
            <a href="\(callback.absoluteString)">Approve Local Session</a>
            <p>If your browser asks, choose Open omux.</p>
          </main>
        </body>
        </html>
        """
    }
}
