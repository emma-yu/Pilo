import Carbon
import Darwin
import XCTest
@testable import Pilo

final class MarkdownPreviewSourceTests: XCTestCase {
    @MainActor
    func testFinderOpenDocumentsEventPreservesPathsAndAllSelectedFiles() {
        let first = URL(fileURLWithPath: "/tmp/Pilo notes/预览.md")
        let second = URL(fileURLWithPath: "/tmp/Another Note.MARKDOWN")
        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEOpenDocuments),
            targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID)
        )
        XCTAssertEqual(AppDelegate.documentURLs(in: event), [])

        let documents = NSAppleEventDescriptor.list()
        documents.insert(NSAppleEventDescriptor(fileURL: first), at: 1)
        documents.insert(NSAppleEventDescriptor(fileURL: second), at: 2)
        event.setParam(documents, forKeyword: AEKeyword(keyDirectObject))
        XCTAssertEqual(AppDelegate.documentURLs(in: event), [first, second])

        event.setParam(NSAppleEventDescriptor(fileURL: second), forKeyword: AEKeyword(keyDirectObject))
        XCTAssertEqual(AppDelegate.documentURLs(in: event), [second])
    }

    func testExternalFileUsesSharedRendererAndKeepsOriginalBytes() throws {
        try withDirectory { directory in
            let url = directory.appendingPathComponent("样例.md")
            let original = Data("# Sample\n\nA searchable phrase.\n".utf8)
            try original.write(to: url)

            let source = MarkdownPreviewSource(fileURL: url)
            let preview = try source.load().get()
            XCTAssertTrue(source.isTemporary)
            XCTAssertEqual(source.title, "样例.md")
            XCTAssertEqual(MarkdownSearchEngine.find(in: preview.document, query: "searchable").count, 1)
            XCTAssertEqual(Data(preview.text.utf8), original)
            XCTAssertEqual(try Data(contentsOf: url), original)
        }
    }

    func testTablePreviewKeepsSourceBytesAndUsesItsOwnInkLayout() throws {
        try withDirectory { directory in
            let url = directory.appendingPathComponent("Table.md")
            let bytes = Data("| Item | Price |\n| --- | ---: |\n| Pilo | 42 |\n".utf8)
            try bytes.write(to: url)

            let preview = try MarkdownPreviewSource(fileURL: url).load().get()
            XCTAssertEqual(preview.document.widestTable, 2)
            XCTAssertNotEqual(preview.inkKey, MarkdownInkStore.Key(fileURL: url, contents: bytes))
            XCTAssertEqual(Data(preview.text.utf8), bytes)
            XCTAssertEqual(try Data(contentsOf: url), bytes)
        }
    }

    @MainActor
    func testInkReopensThroughEitherPreviewAndLeavesMarkdownUntouched() throws {
        try withDirectory { directory in
            let contents = Data("# Sample\n\nA sentence to mark.\n".utf8)
            let url = directory.appendingPathComponent("Example.md")
            try contents.write(to: url)
            let external = try MarkdownPreviewSource(fileURL: url).load().get()
            let repoDoc = RepoDoc(kind: .generic, relativePath: url.lastPathComponent, name: url.lastPathComponent,
                                  sizeBytes: contents.count, modifiedAt: .now)
            let project = try MarkdownPreviewSource(doc: repoDoc, repoPath: directory.path).load().get()
            XCTAssertEqual(external.inkKey, project.inkKey)

            let store = MarkdownInkStore(directory: directory.appendingPathComponent("Ink"))
            let firstSession = MarkdownInkSession(key: external.inkKey, store: store)
            let frames = [1: CGRect(x: 0, y: 0, width: 500, height: 50)]
            var draw = MarkdownInkGesture(page: firstSession.page, width: 500, tool: .pen(.highlighter))
            draw.move(to: CGPoint(x: 10, y: 20), in: frames)
            draw.move(to: CGPoint(x: 100, y: 20), in: frames)
            firstSession.commit(draw)
            XCTAssertNil(firstSession.issue)

            let reopened = MarkdownInkSession(key: project.inkKey, store: store)
            let saved = try XCTUnwrap(reopened.page)
            XCTAssertEqual(saved, draw.page)
            XCTAssertEqual(saved.width, 500)

            var erase = MarkdownInkGesture(page: saved, width: 500, tool: .eraser)
            erase.move(to: CGPoint(x: 55, y: 20), in: frames)
            reopened.commit(erase)
            let erased = try XCTUnwrap(store.load(project.inkKey))
            XCTAssertEqual(erased.strokes.count, 2)
            XCTAssertEqual(erased.strokes.first?.points.first, saved.strokes.first?.points.first)
            XCTAssertEqual(erased.strokes.last?.points.last, saved.strokes.last?.points.last)

            reopened.undo()
            XCTAssertEqual(try store.load(project.inkKey), saved)
            XCTAssertEqual(try Data(contentsOf: url), contents)
            XCTAssertNil(try store.load(.init(fileURL: url, contents: Data("A different revision".utf8))))
            XCTAssertNil(try store.load(.init(fileURL: directory.appendingPathComponent("Copy.md"), contents: contents)))
        }
    }

    func testInkCoordinatesTravelWithLazyRowsAndSkipUnrenderedRowsDuringErasing() throws {
        let first = CGRect(x: 0, y: 15, width: 500, height: 30)
        let second = CGRect(x: 0, y: 45, width: 500, height: 40)
        let frames = [0: first, 1: second]
        var draw = MarkdownInkGesture(page: nil, width: 500, tool: .pen(.blue))
        draw.move(to: CGPoint(x: 10, y: 20), in: frames)
        draw.move(to: CGPoint(x: 70, y: 70), in: frames)
        let page = try XCTUnwrap(draw.page)
        let stroke = try XCTUnwrap(page.strokes.first)
        let scrolled = [0: first.offsetBy(dx: -5, dy: -18), 1: second.offsetBy(dx: -5, dy: -18)]
        XCTAssertEqual(stroke.points.first?.position(in: scrolled), CGPoint(x: 5, y: 2))
        XCTAssertEqual(stroke.points.last?.position(in: scrolled), CGPoint(x: 65, y: 52))

        var erase = MarkdownInkGesture(page: page, width: page.width, tool: .eraser)
        erase.move(to: CGPoint(x: 70, y: 70), in: [1: second])
        XCTAssertEqual(erase.strokes.first?.points.filter { $0.block == 0 }, stroke.points.filter { $0.block == 0 })
        XCTAssertNotEqual(erase.strokes.last?.points.last, stroke.points.last)
    }

    @MainActor
    func testInkRetriesAWriteFailureWithoutDiscardingTheStroke() throws {
        try withDirectory { directory in
            let blockedStore = directory.appendingPathComponent("Ink")
            let key = MarkdownInkStore.Key(fileURL: directory.appendingPathComponent("Notes.md"), contents: Data("Notes".utf8))
            let store = MarkdownInkStore(directory: blockedStore)
            let session = MarkdownInkSession(key: key, store: store)
            let frames = [0: CGRect(x: 0, y: 0, width: 500, height: 50)]
            var draw = MarkdownInkGesture(page: nil, width: 500, tool: .pen(.red))
            draw.move(to: CGPoint(x: 10, y: 20), in: frames)
            try Data().write(to: blockedStore)
            session.commit(draw)
            XCTAssertEqual(session.issue, .write)
            XCTAssertEqual(session.page, draw.page)

            try FileManager.default.removeItem(at: blockedStore)
            session.retry()
            XCTAssertNil(session.issue)
            XCTAssertEqual(try store.load(key), draw.page)
        }
    }

    func testRejectsOversizedInvalidAndNonRegularFiles() throws {
        try withDirectory { directory in
            let large = directory.appendingPathComponent("large.md")
            try Data(repeating: 65, count: MarkdownRenderer.maxFileBytes + 1).write(to: large)
            assertLoadError(large, .tooLarge)

            let binary = directory.appendingPathComponent("binary.md")
            try Data([0x00, 0xff]).write(to: binary)
            assertLoadError(binary, .notText)

            let pipe = directory.appendingPathComponent("pipe.md")
            XCTAssertEqual(mkfifo(pipe.path, 0o600), 0)
            assertLoadError(pipe, .notText)
            assertLoadError(directory, .notText)
            assertLoadError(directory.appendingPathComponent("missing.md"), .fileNotFound)
        }
    }

    private func assertLoadError(
        _ url: URL, _ expected: MarkdownPreviewSource.LoadError,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        switch MarkdownPreviewSource(fileURL: url).load() {
        case .failure(let error):
            XCTAssertEqual(error, expected, file: file, line: line)
        case .success:
            XCTFail("Expected \(expected)", file: file, line: line)
        }
    }

    private func withDirectory(_ run: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        try run(directory)
    }
}
