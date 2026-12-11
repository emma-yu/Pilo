import CryptoKit
import Foundation
import Observation

struct MarkdownInkStore {
    struct Key: Hashable, Sendable {
        let digest: String

        init(fileURL: URL, contents: Data, layoutVersion: String? = nil) {
            let path = fileURL.resolvingSymlinksInPath().standardizedFileURL.path
            var hash = SHA256()
            hash.update(data: Data(path.utf8))
            hash.update(data: Data([0]))
            hash.update(data: contents)
            if let layoutVersion {
                hash.update(data: Data([0]))
                hash.update(data: Data(layoutVersion.utf8))
            }
            digest = hash.finalize().map { String(format: "%02x", $0) }.joined()
        }
    }

    let directory: URL

    func load(_ key: Key) throws -> MarkdownInkPage? {
        do {
            let data = try Data(contentsOf: file(for: key))
            let page = try JSONDecoder().decode(MarkdownInkPage.self, from: data)
            guard page.width.isFinite, page.width > 0 else { throw CocoaError(.fileReadCorruptFile) }
            return page
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
    }

    func save(_ page: MarkdownInkPage, for key: Key) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(page).write(to: file(for: key), options: .atomic)
    }

    private func file(for key: Key) -> URL {
        directory.appendingPathComponent(key.digest).appendingPathExtension("json")
    }
}

@MainActor
@Observable
final class MarkdownInkSession {
    enum StorageIssue: Equatable { case read, write }

    private final class Reference {
        weak var session: MarkdownInkSession?

        init(_ session: MarkdownInkSession) { self.session = session }
    }

    private static var openSessions: [MarkdownInkStore.Key: Reference] = [:]

    static func open(_ key: MarkdownInkStore.Key) -> MarkdownInkSession {
        if let existing = openSessions[key]?.session { return existing }
        let session = MarkdownInkSession(key: key, store: MarkdownInkStore(directory: AppPaths.markdownInkDirectory))
        openSessions = openSessions.filter { $0.value.session != nil }
        openSessions[key] = Reference(session)
        return session
    }

    private let key: MarkdownInkStore.Key
    private let store: MarkdownInkStore
    private(set) var page: MarkdownInkPage?
    private(set) var issue: StorageIssue?
    private var undoHistory: [MarkdownInkPage] = []

    var canUndo: Bool { !undoHistory.isEmpty }

    init(key: MarkdownInkStore.Key, store: MarkdownInkStore) {
        self.key = key
        self.store = store
        load()
    }

    func commit(_ gesture: MarkdownInkGesture) {
        guard issue != .read, page == gesture.originalPage, let nextPage = gesture.page, nextPage != page else { return }
        undoHistory.append(page ?? MarkdownInkPage(width: nextPage.width, strokes: []))
        if undoHistory.count > 30 { undoHistory.removeFirst() }
        page = nextPage
        save()
    }

    func undo() {
        guard let previous = undoHistory.popLast() else { return }
        page = previous
        save()
    }

    func retry() {
        if issue == .read { load() } else { save() }
    }

    private func load() {
        do {
            page = try store.load(key)
            issue = nil
        } catch {
            issue = .read
        }
    }

    private func save() {
        guard let page else { return }
        do {
            try store.save(page, for: key)
            issue = nil
        } catch {
            issue = .write
        }
    }
}
