// The PTY launcher sends one replay block before switching to raw terminal output.
final class TerminalReplay {
    struct Size {
        let columns: Int
        let rows: Int
    }

    struct Part {
        let size: Size?
        let bytes: ArraySlice<UInt8>
    }

    private let previousSize: Size?
    private var buffer: [UInt8] = []

    init(columns: Int?, rows: Int?) {
        previousSize = if let columns, let rows { Self.size(columns, rows) } else { nil }
    }

    func append(_ bytes: ArraySlice<UInt8>) -> (parts: [Part], live: ArraySlice<UInt8>)? {
        buffer.append(contentsOf: bytes)
        guard buffer.count >= 8 else { return nil }
        let length = Int(read(UInt32.self, at: 0))
        let count = Int(read(UInt32.self, at: 4))
        guard length <= 1024 * 1024, count <= 4096 else { return ([], []) }
        let start = 8 + count * 8
        let end = start + length
        guard buffer.count >= end else { return nil }

        var parts: [Part] = []
        var size = previousSize
        var cursor = start
        for record in stride(from: 8, to: start, by: 8) {
            let offset = start + Int(read(UInt32.self, at: record))
            guard (cursor...end).contains(offset) else { continue }
            if cursor < offset {
                parts.append(Part(size: size, bytes: buffer[cursor..<offset]))
            }
            size = Self.size(Int(read(UInt16.self, at: record + 4)),
                             Int(read(UInt16.self, at: record + 6)))
            cursor = offset
        }
        parts.append(Part(size: size, bytes: buffer[cursor..<end]))
        return (parts, buffer[end...])
    }

    private func read<T: FixedWidthInteger>(_ type: T.Type, at offset: Int) -> T {
        buffer.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: type) }
    }

    private static func size(_ columns: Int, _ rows: Int) -> Size? {
        guard (1...2048).contains(columns), (1...1024).contains(rows) else { return nil }
        return Size(columns: columns, rows: rows)
    }
}
