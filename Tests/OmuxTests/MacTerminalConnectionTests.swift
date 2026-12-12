import Foundation
import Network
import Testing
@testable import OmuxSessions
@testable import Omux

@MainActor
@Suite struct MacTerminalConnectionTests {
    @Test func mobileScreenIncludesHistoryWhenRequested() async throws {
        let fixture = try MacTerminalConnectionFixture()
        let client = RemoteTerminalClient()
        defer {
            client.disconnect()
            fixture.close()
        }

        let invitation = try await fixture.start()
        _ = try await pair(client, to: invitation, on: fixture.host)
        let terminal = try await fixture.listShell(using: client, step: "Find the shell for mobile scrollback")
        let command = #"printf '\nOMUX_OLD_LINE\n'; i=0; while [ "$i" -lt 96 ]; do printf 'history filler %s\n' "$i"; i=$((i + 1)); done; printf 'OMUX_CURRENT_LINE\n'"#
        try await fixture.send(command, using: client, step: "Write enough output to scroll")
        _ = try await fixture.snapshot(from: client, step: "Wait for the newest output") { $0 == "OMUX_CURRENT_LINE" }

        let screenOnly = try await client.screen(for: terminal.id)
        let screenWithHistory = try await client.screen(for: terminal.id, includeScrollback: true)
        #expect(screenOnly.scrollback == nil)
        #expect(!screenWithHistory.lines.contains("OMUX_OLD_LINE"))
        #expect(screenWithHistory.scrollback?.contains("OMUX_OLD_LINE") == true)
        #expect(screenWithHistory.lines.contains("OMUX_CURRENT_LINE"))
    }

    @Test func reconnectPreservesTheSameRunningShell() async throws {
        let fixture = try MacTerminalConnectionFixture()
        let first = RemoteTerminalClient()
        defer {
            first.disconnect()
            fixture.close()
        }

        let invitation = try await fixture.start()
        let pairing = try await runStep("Connect the first client") { try await pair(first, to: invitation, on: fixture.host) }
        let original = try await fixture.listShell(using: first, step: "List the shell on the first connection")
        #expect(fixture.host.clientCount == 1)
        #expect(original.workspaceID == fixture.workspaceID)
        #expect(URL(fileURLWithPath: original.directory).resolvingSymlinksInPath().path == fixture.directory.resolvingSymlinksInPath().path)
        #expect(original.isRunning)

        let initial = try await fixture.snapshot(from: first, step: "Read the starting snapshot") {
            $0.hasPrefix("OMUX_READY:")
        }
        let ready = try #require(initial.first { $0.hasPrefix("OMUX_READY:") })
        let pid = try #require(Int32(ready.dropFirst("OMUX_READY:".count)), "The disposable shell did not print its PID.")
        #expect(pid > 0)
        #expect(!initial.contains { $0.hasPrefix("OMUX_RESULT:") }, "A command result appeared before input was sent.")

        let command = #"omux_count=$((omux_count + 1)); printf '\nOMUX_RESULT:%s:%s\n' "$$" "$omux_count""#
        let firstMarker = "OMUX_RESULT:\(pid):1"
        try await fixture.send(command, using: first, step: "Send the first command")
        let beforeDisconnect = try await fixture.snapshot(from: first, step: "Read the first command result") { $0 == firstMarker }
        #expect(beforeDisconnect.filter { $0.hasPrefix("OMUX_RESULT:") } == [firstMarker])

        first.disconnect()
        await #expect(throws: RemoteSessionError.self, "The disconnected client still received a list reply.") {
            try await first.sessions()
        }
        _ = try await waitFor("Wait for the host to release the disconnected client") {
            fixture.host.clientCount == 0 ? true : nil
        }
        try #require(fixture.host.enabled && fixture.shell.isRunning, "The host and shell must stay up during disconnect.")

        _ = try await runStep("Reconnect the same phone") { try await first.connect(to: pairing) }
        let restored = try await fixture.listShell(using: first, step: "List the same shell after reconnect")
        #expect(restored.id == original.id && restored.isRunning)
        let resumed = try await fixture.snapshot(from: first, step: "Read retained output after reconnect") { $0 == firstMarker }
        #expect(resumed.contains(ready))

        try await fixture.send(command, using: first, step: "Send a command after reconnect")
        let countCheck = #"printf '\nOMUX_COUNT_CHECK:%s:%s\n' "$$" "$omux_count""#
        try await fixture.send(countCheck, using: first, step: "Check the shell counter after the command")
        let secondMarker = "OMUX_RESULT:\(pid):2"
        let afterReconnect = try await fixture.snapshot(from: first, step: "Read the counter from the original shell") {
            $0.hasPrefix("OMUX_COUNT_CHECK:")
        }
        #expect(afterReconnect.contains("OMUX_COUNT_CHECK:\(pid):2"), "The original shell should run each command once.")
        #expect(afterReconnect.filter { $0.hasPrefix("OMUX_RESULT:") } == [firstMarker, secondMarker])

        try await fixture.send("exit", using: first, step: "End the disposable shell")
        _ = try await waitFor("Wait for the disposable shell to exit") { fixture.shell.isRunning ? nil : true }
    }

    @Test func terminalStatusMatchesBetweenDesktopAndConnectedClient() async throws {
        let fixture = try MacTerminalConnectionFixture()
        let client = RemoteTerminalClient()
        defer {
            client.disconnect()
            fixture.close()
        }

        let invitation = try await fixture.start()
        _ = try await pair(client, to: invitation, on: fixture.host)

        // 1. Running state
        let runningListed = try await fixture.listShell(using: client, step: "Read running shell from session list")
        let runningSnapshot = try await client.screen(for: fixture.shell.id)
        #expect(fixture.shell.isRunning)
        #expect(fixture.shell.activity == nil)
        #expect(runningListed.isRunning == true)
        #expect(runningListed.activity == nil)
        #expect(runningListed.attentionID == nil)
        #expect(runningListed.requiresMacReview == nil)
        #expect(runningSnapshot.session == runningListed)

        // 2. Waiting for input (.blocked)
        fixture.shell.reportActivity(.blocked, newEvent: true)
        let blockedListed = try await waitFor("Wait for blocked state in session list") {
            let listed = try await fixture.listShell(using: client, step: "Check blocked shell")
            return listed.activity == .blocked ? listed : nil
        }
        let blockedSnapshot = try await client.screen(for: fixture.shell.id)
        #expect(fixture.shell.activity == .blocked)
        #expect(blockedListed.isRunning == true)
        #expect(blockedListed.attentionID != nil)
        #expect(blockedSnapshot.session == blockedListed)

        // 3. Prompt answered from connected client
        try await fixture.send("printf 'OMUX_ANSWERED\\n'", using: client, step: "Answer waiting prompt from client")
        _ = try await fixture.snapshot(from: client, step: "Wait for prompt answer output") { $0 == "OMUX_ANSWERED" }
        let workingListed = try await waitFor("Wait for blocked state to clear") {
            let listed = try await fixture.listShell(using: client, step: "Check cleared waiting state")
            return listed.activity == .working ? listed : nil
        }
        let workingSnapshot = try await client.screen(for: fixture.shell.id)
        #expect(fixture.shell.activity == .working)
        #expect(workingListed.isRunning == true)
        #expect(workingListed.attentionID == nil)
        #expect(workingSnapshot.session == workingListed)

        // 4. Exited state (clearing waiting/review state on exit)
        fixture.shell.reportActivity(.blocked, newEvent: true)
        try await fixture.send("exit 0", using: client, step: "Exit disposable shell")
        let exitedListed = try await waitFor("Wait for exited state in session list") {
            let listed = try await fixture.listShell(using: client, step: "Check exited shell")
            return !listed.isRunning ? listed : nil
        }
        let exitedSnapshot = try await client.screen(for: fixture.shell.id)
        #expect(!fixture.shell.isRunning)
        #expect(fixture.shell.activity == nil)
        #expect(exitedListed.isRunning == false)
        #expect(exitedListed.activity == nil)
        #expect(exitedListed.attentionID == nil)
        #expect(exitedListed.codexAction == nil)
        #expect(exitedListed.requiresMacReview == nil)
        #expect(exitedSnapshot.session == exitedListed)
    }
}

@MainActor
private struct MacTerminalConnectionFixture {
    let directory: URL
    let workspaceID = UUID()
    let host: RemoteSessionHost
    let shell: TerminalSession

    init() throws {
        directory = FileManager.default.temporaryDirectory
            .appending(path: "omux-terminal-\(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        let hub = SessionHub()
        host = RemoteSessionHost(hub: hub)
        // An interactive POSIX shell with a clean startup and no echoed input.
        let script = #"""
            export ENV=/dev/null PS1='omux-test> ' PS2='' omux_count=0
            /bin/stty -echo || exit 1
            printf 'OMUX_READY:%s\n' "$$"
            exec /bin/sh -i
            """#
        shell = TerminalSession(directory: directory, workspaceID: workspaceID, hub: hub,
                                localCommand: .init(executable: "/bin/sh", arguments: ["-c", script]))
    }

    func start() async throws -> SessionPairing {
        try #require(shell.isRunning, "Start the disposable shell.")
        host.start()
        host.issueInvitation(access: .init(readOnly: false))
        return try await waitFor("Start the loopback terminal host") {
            guard !host.starting else { return nil }
            guard let pairing = host.pairing(for: "127.0.0.1") else {
                throw HarnessFailure(detail: host.error ?? "The host did not provide a pairing link.")
            }
            return try SessionPairing(link: pairing.link)
        }
    }

    func listShell(using client: RemoteTerminalClient, step: String) async throws -> TerminalSessionInfo {
        let sessions = try await runStep(step) { try await client.sessions() }
        try #require(sessions.map(\.id) == [shell.id], Comment(rawValue: step))
        return try #require(sessions.first)
    }

    func send(_ command: String, using client: RemoteTerminalClient, step: String) async throws {
        try await runStep(step) { try await client.send(Data((command + "\r").utf8), to: shell.id) }
    }

    func snapshot(from client: RemoteTerminalClient, step: String, matching lineMatches: (String) -> Bool) async throws -> [String] {
        try await waitFor(step) {
            let snapshot = try await client.screen(for: shell.id)
            try #require(snapshot.session.id == shell.id, Comment(rawValue: step))
            let lines = snapshot.lines.map { $0.trimmingCharacters(in: .whitespaces) }
            return lines.contains(where: lineMatches) ? lines : nil
        }
    }

    func close() {
        host.stop()
        shell.close()
        do { try FileManager.default.removeItem(at: directory) }
        catch { Issue.record("Could not remove the disposable terminal directory: \(error.localizedDescription)") }
    }
}

private struct HarnessFailure: LocalizedError {
    let detail: String
    var errorDescription: String? { detail }
}

@MainActor
private func runStep<Value>(_ step: String, _ action: () async throws -> Value) async throws -> Value {
    do { return try await action() }
    catch { throw HarnessFailure(detail: "\(step): \(error.localizedDescription)") }
}

@MainActor
private func waitFor<Value>(_ step: String, _ observed: () async throws -> Value?) async throws -> Value {
    try await runStep(step) {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(5)
        repeat {
            if let value = try await observed() { return value }
            try await Task.sleep(for: .milliseconds(30))
        } while clock.now < deadline
        throw HarnessFailure(detail: "Timed out waiting for the expected state.")
    }
}
