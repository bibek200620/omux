import AppKit
import ImageIO
import UniformTypeIdentifiers

@MainActor
enum TerminalAttachments {
    private static let imageTypes: [NSPasteboard.PasteboardType] = [.png, .init(UTType.jpeg.identifier), .tiff]
    static let dragTypes = [.fileURL] + imageTypes + NSFilePromiseReceiver.readableDraggedTypes.map {
        NSPasteboard.PasteboardType($0)
    }

    private static let promiseQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.qualityOfService = .userInitiated
        return queue
    }()

    static func files(from pasteboard: NSPasteboard) -> [URL]? {
        let files = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        if let files, !files.isEmpty { return files }
        guard let type = pasteboard.availableType(from: imageTypes),
              let data = pasteboard.data(forType: type),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let sourceType = CGImageSourceGetType(source) as String?,
              let folder = makeTemporaryDirectory() else { return nil }
        let fileType = sourceType == UTType.jpeg.identifier ? UTType.jpeg : UTType.png
        let file = folder.appending(path: "Image").appendingPathExtension(fileType == .jpeg ? "jpg" : "png")
        if sourceType == fileType.identifier {
            if (try? data.write(to: file, options: .atomic)) != nil { return [file] }
        } else if let destination = CGImageDestinationCreateWithURL(file as CFURL, fileType.identifier as CFString, 1, nil) {
            CGImageDestinationAddImageFromSource(destination, source, 0, nil)
            if CGImageDestinationFinalize(destination) { return [file] }
        }
        try? FileManager.default.removeItem(at: folder)
        return nil
    }

    static func receive(_ promises: [NSFilePromiseReceiver], deliver: @escaping @MainActor @Sendable (URL) -> Void) -> Bool {
        var receiving = false
        for promise in promises {
            guard let directory = makeTemporaryDirectory() else { continue }
            receiving = true
            // AppKit calls this reader on promiseQueue, outside the main actor.
            promise.receivePromisedFiles(atDestination: directory, options: [:], operationQueue: promiseQueue) { @Sendable file, error in
                guard error == nil else { return }
                Task { @MainActor in deliver(file) }
            }
        }
        return receiving
    }

    static func pasteText(_ files: [URL], bracketed: Bool) -> String? {
        let paths = files.compactMap { file -> String? in
            guard file.isFileURL, file.host == nil || file.host == "" || file.host == "localhost" else { return nil }
            let path = file.path(percentEncoded: false)
            guard path.hasPrefix("/"), !path.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { return nil }
            return "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        }
        guard !paths.isEmpty else { return nil }
        if bracketed {
            // Each image must arrive as a separate paste so the composer can identify it.
            return paths.map { "\u{1b}[200~\($0)\u{1b}[201~" }.joined(separator: " ")
        }
        return paths.joined(separator: " ")
    }

    private static func makeTemporaryDirectory() -> URL? {
        let directory = FileManager.default.temporaryDirectory.appending(path: "omux-drop-\(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
            return directory
        } catch {
            return nil
        }
    }
}
