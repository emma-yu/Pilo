import Darwin
import Foundation

struct MarkdownPreviewSource: Identifiable, Sendable {
    let id = UUID()
    let fileURL: URL
    let title: String
    let repoPath: String?

    init(fileURL: URL) {
        self.fileURL = fileURL
        title = fileURL.lastPathComponent
        repoPath = nil
    }

    init(doc: RepoDoc, repoPath: String) {
        fileURL = URL(fileURLWithPath: repoPath).appendingPathComponent(doc.relativePath)
        title = doc.relativePath
        self.repoPath = repoPath
    }

    var isTemporary: Bool { repoPath == nil }

    struct Contents: Sendable {
        let text: String
        let document: MarkdownDocument
        let inkKey: MarkdownInkStore.Key
    }

    enum LoadError: Error, Equatable {
        case fileNotFound
        case notText
        case tooLarge
        case empty
    }

    func load() -> Result<Contents, LoadError> {
        guard fileURL.isFileURL else { return .failure(.fileNotFound) }

        // Validate the open descriptor before reading, including when a Finder item is a symlink.
        // Nonblocking open lets us reject named pipes without waiting for a writer.
        let descriptor = fileURL.withUnsafeFileSystemRepresentation { path in
            guard let path else { return Int32(-1) }
            return Darwin.open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        }
        guard descriptor >= 0 else { return .failure(.fileNotFound) }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? file.close() }

        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0 else { return .failure(.fileNotFound) }
        guard (metadata.st_mode & S_IFMT) == S_IFREG else { return .failure(.notText) }
        let limit = MarkdownRenderer.maxFileBytes
        guard metadata.st_size <= limit else { return .failure(.tooLarge) }

        // Also bound the read if the file grows after fstat.
        do {
            let data = try file.read(upToCount: limit + 1) ?? Data()
            guard data.count <= limit else { return .failure(.tooLarge) }
            guard let text = String(data: data, encoding: .utf8), !text.utf8.contains(0) else {
                return .failure(.notText)
            }
            let document = MarkdownRenderer.parse(text)
            if document.truncated { return .failure(.tooLarge) }
            if document.blocks.isEmpty { return .failure(.empty) }
            // Marks drawn over the former flattened paragraph use a different coordinate layout.
            let layoutVersion = document.widestTable > 0 ? "tables-v1" : nil
            return .success(Contents(text: text, document: document,
                                     inkKey: MarkdownInkStore.Key(fileURL: fileURL, contents: data,
                                                                  layoutVersion: layoutVersion)))
        } catch {
            return .failure(.fileNotFound)
        }
    }
}
