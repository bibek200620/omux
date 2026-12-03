import AppKit
import Testing
@testable import Omux

@MainActor
@Test func mouseReportingDoesNotReceiveNativeSelectionGestures() throws {
    let terminal = ShellView(frame: NSRect(x: 0, y: 0, width: 680, height: 400))
    terminal.feed(text: "\u{1b}[?1002h\u{1b}[?1006hLocal selection stays in Omux")
    var reported = ""
    terminal.externalInput = { reported += String(decoding: $0, as: UTF8.self) }

    func event(_ type: NSEvent.EventType, x: CGFloat, clicks: Int = 1,
               modifiers: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(
            with: type, location: NSPoint(x: x, y: 392), modifierFlags: modifiers,
            timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0,
            clickCount: clicks, pressure: type == .leftMouseUp ? 0 : 1
        ))
    }

    terminal.mouseDown(with: try event(.leftMouseDown, x: 4))
    terminal.mouseDragged(with: try event(.leftMouseDragged, x: 120))
    terminal.mouseUp(with: try event(.leftMouseUp, x: 120))
    #expect(terminal.selection.getSelectedText().contains("Local selection"))
    #expect(reported.isEmpty)

    terminal.mouseDown(with: try event(.leftMouseDown, x: 24, clicks: 2))
    terminal.mouseUp(with: try event(.leftMouseUp, x: 24, clicks: 2))
    #expect(reported.isEmpty)

    terminal.mouseDown(with: try event(.leftMouseDown, x: 24))
    terminal.mouseUp(with: try event(.leftMouseUp, x: 24))
    #expect(reported.contains("M"))
    #expect(reported.contains("m"))

    reported = ""
    terminal.mouseDown(with: try event(.leftMouseDown, x: 24, modifiers: .option))
    terminal.mouseDragged(with: try event(.leftMouseDragged, x: 120, modifiers: .option))
    terminal.mouseUp(with: try event(.leftMouseUp, x: 120, modifiers: .option))
    #expect(reported.contains("[<40;"))
}

@MainActor
@Test func restoredTerminalQueriesDoNotReachTheLiveShell() {
    let terminal = ShellView(frame: NSRect(x: 0, y: 0, width: 680, height: 400))
    let cursorQuery = Array("\u{1b}[6n".utf8)
    var responses = 0
    terminal.externalInput = { _ in responses += 1 }
    terminal.replay = TerminalReplay(columns: nil, rows: nil)
    var header = [UInt32(cursorQuery.count), 0].withUnsafeBytes { Array($0) }
    header.append(contentsOf: cursorQuery)
    terminal.dataReceived(slice: header[...3])
    #expect(terminal.replay != nil)
    terminal.dataReceived(slice: header[4...])
    #expect(responses == 0)
    terminal.dataReceived(slice: cursorQuery[...])
    #expect(responses == 1)
}

@MainActor
@Test func codexShiftReturnUsesNewlineWhenExtendedKeysAreUnavailable() throws {
    let terminal = ShellView(frame: NSRect(x: 0, y: 0, width: 680, height: 400))
    var bytes: [UInt8] = []
    terminal.externalInput = { bytes.append(contentsOf: $0) }
    func event(_ modifiers: NSEvent.ModifierFlags) throws -> NSEvent {
        try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers,
                                      timestamp: 0, windowNumber: 0, context: nil, characters: "\r",
                                      charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
    }
    let shift = try event(.shift)
    #expect(!terminal.handleShiftReturn(shift))
    terminal.codexActive = true
    #expect(terminal.handleShiftReturn(shift))
    #expect(bytes == [10])
    #expect(try !terminal.handleShiftReturn(event([])))
    terminal.feed(text: "\u{1b}[>1u")
    #expect(!terminal.handleShiftReturn(shift))
}
