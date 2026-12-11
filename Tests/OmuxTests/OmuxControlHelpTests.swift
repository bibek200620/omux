import Foundation
import Testing

private func runControl(_ arguments: [String]) throws -> (status: Int32, stdout: String, stderr: String) {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    let executable = root.appending(path: ".build/debug/omuxctl")
    try #require(FileManager.default.isExecutableFile(atPath: executable.path))

    // Give the subprocess its own temporary directory so it cannot reach a running Omux.
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }

    let process = Process()
    process.executableURL = executable
    process.arguments = arguments
    var environment = ProcessInfo.processInfo.environment
    environment["TMPDIR"] = directory.path
    environment.removeValue(forKey: "OMUX_TERMINAL_ID")
    process.environment = environment

    let stdout = Pipe()
    let stderr = Pipe()
    process.standardOutput = stdout
    process.standardError = stderr
    try process.run()
    process.waitUntilExit()
    return (process.terminationStatus,
            String(decoding: stdout.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self),
            String(decoding: stderr.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self))
}

@Test func omuxControlSubcommandHelpWorksWithoutOmux() throws {
    for flag in ["--help", "-h"] {
        let browser = try runControl(["browser", flag])
        #expect(browser.status == 0)
        #expect(browser.stderr.isEmpty)
        #expect(browser.stdout.hasPrefix("Usage: omuxctl browser"))
        #expect(browser.stdout.contains("omuxctl browser fill <tab-id> <selector> <text>"))
        #expect(browser.stdout.contains("Examples:"))
        #expect(browser.stdout.contains("omuxctl browser open https://example.com"))
        #expect(!browser.stdout.contains("omuxctl sidebar"))

        let sidebar = try runControl(["sidebar", flag])
        #expect(sidebar.status == 0)
        #expect(sidebar.stderr.isEmpty)
        #expect(sidebar.stdout.hasPrefix("Usage: omuxctl sidebar"))
        #expect(sidebar.stdout.contains("omuxctl sidebar progress <0...1> [label] [--workspace <id>]"))
        #expect(sidebar.stdout.contains("Examples:"))
        #expect(sidebar.stdout.contains("omuxctl sidebar status build"))
        #expect(!sidebar.stdout.contains("omuxctl browser"))

        let topLevel = try runControl([flag])
        #expect(topLevel.status == 0)
        #expect(topLevel.stderr.isEmpty)
        #expect(topLevel.stdout.contains("Usage: omuxctl ping"))
        #expect(topLevel.stdout.contains("omuxctl browser"))
        #expect(topLevel.stdout.contains("omuxctl sidebar"))
    }
}

@Test func omuxControlInvalidArgumentsStillFail() throws {
    let invalidArguments = [
        [],
        ["browser"], ["browser", "unknown"], ["browser", "navigate", "not-a-uuid"],
        ["browser", "--help", "extra"], ["browser", "-h", "extra"],
        ["sidebar"], ["sidebar", "unknown"], ["sidebar", "progress", "1.5"],
        ["sidebar", "state", "--workspace", "not-a-uuid"],
        ["sidebar", "--help", "extra"], ["sidebar", "-h", "extra"],
        ["--help", "extra"],
    ]
    for arguments in invalidArguments {
        let reply = try runControl(arguments)
        #expect(reply.status == 2, "Arguments: \(arguments)")
        #expect(reply.stdout.isEmpty)
        #expect(reply.stderr.hasPrefix("Usage: omuxctl ping"))
    }
}
