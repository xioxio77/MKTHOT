import Foundation
import ImageIO
import XCTest
@testable import MKTHOTCore

final class DOCXImageReaderTests: XCTestCase {
    func testReadsMemberWithoutWritingExpandedCopy() throws {
        let fixture = try makeDOCXFixture()
        let before = try Set(FileManager.default.contentsOfDirectory(atPath: fixture.root.path))

        let data = try DOCXImageReader().read(
            archivePath: fixture.archive.path,
            member: "word/media/image1.png"
        )

        XCTAssertEqual(data, fixture.imageData)
        XCTAssertEqual(try Set(FileManager.default.contentsOfDirectory(atPath: fixture.root.path)), before)
    }

    func testRejectsTraversalAndZIPPatterns() throws {
        let fixture = try makeDOCXFixture()
        let reader = DOCXImageReader()
        for member in ["../image1.png", "word/media/../image1.png", "word/media/*.png", "/word/media/image1.png"] {
            XCTAssertThrowsError(try reader.read(archivePath: fixture.archive.path, member: member)) {
                XCTAssertEqual($0 as? DOCXImageReaderError, .unsafeMember)
            }
        }
    }

    func testRejectsRelativeArchiveAndArticleArchiveMismatch() throws {
        let fixture = try makeDOCXFixture()
        let reader = DOCXImageReader()
        XCTAssertThrowsError(
            try reader.read(archivePath: "fixture.docx", member: "word/media/image1.png")
        ) { error in
            XCTAssertEqual(error as? DOCXImageReaderError, .unsafeArchive)
        }
        XCTAssertThrowsError(
            try reader.read(archivePath: "/tmp/../fixture.docx", member: "word/media/image1.png")
        ) { error in
            XCTAssertEqual(error as? DOCXImageReaderError, .unsafeArchive)
        }
        let image = OriginalImage(
            id: "image", archive: fixture.archive.path,
            member: "word/media/image1.png", bytes: fixture.imageData.count
        )
        XCTAssertThrowsError(
            try reader.read(image, expectedArchivePath: fixture.root.appendingPathComponent("other.docx").path)
        ) { error in
            XCTAssertEqual(error as? DOCXImageReaderError, .mismatchedArchiveReference)
        }
    }

    func testHonorsDeclaredAndActualByteLimit() throws {
        let fixture = try makeDOCXFixture()
        XCTAssertThrowsError(
            try DOCXImageReader(maximumImageBytes: 4).read(
                OriginalImage(
                    id: "large", archive: fixture.archive.path,
                    member: "word/media/image1.png", bytes: 5
                )
            )
        ) { error in
            XCTAssertEqual(error as? DOCXImageReaderError, .imageTooLarge)
        }
        XCTAssertThrowsError(
            try DOCXImageReader(maximumImageBytes: fixture.imageData.count - 1).read(
                archivePath: fixture.archive.path,
                member: "word/media/image1.png"
            )
        ) { error in
            XCTAssertEqual(error as? DOCXImageReaderError, .imageTooLarge)
        }
    }

    func testExistingThreeOriginalArticlesExposeAllEighteenDOCXImages() throws {
        guard let directory = ProcessInfo.processInfo.environment["MKTHOT_LEGACY_FIXTURE_DIR"] else {
            throw XCTSkip("显式选择旧版原件目录后运行 18 图验收")
        }
        let importsURL = URL(fileURLWithPath: directory, isDirectory: true).appendingPathComponent("imports.json")

        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mkthot-docx-real-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PrivateWorkspaceStore(repositoryRoot: root)
        _ = try LegacyImporter().importFiles(importsURL: importsURL, into: store)
        let originals = try store.read().originals

        XCTAssertEqual(originals.articles.count, 3)
        XCTAssertEqual(originals.images.count, 18)
        XCTAssertEqual(originals.articles.reduce(0) { $0 + $1.imageIds.count }, 18)
        let reader = DOCXImageReader()
        var opened: Set<String> = []
        for article in originals.articles {
            let file = try XCTUnwrap(originals.files.first { $0.id == article.localFileId })
            for id in article.imageIds {
                let image = try XCTUnwrap(originals.images.first { $0.id == id })
                let bytes = try reader.read(image, expectedArchivePath: file.path)
                XCTAssertEqual(bytes.count, image.bytes, id)
                let source = try XCTUnwrap(CGImageSourceCreateWithData(bytes as CFData, nil), id)
                let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
                XCTAssertNotNil(CGImageSourceCreateImageAtIndex(source, 0, options), id)
                opened.insert(id)
            }
        }
        XCTAssertEqual(opened.count, 18)
    }

    private func makeDOCXFixture() throws -> (root: URL, archive: URL, imageData: Data) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mkthot-docx-fixture-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let media = root.appendingPathComponent("word/media", isDirectory: true)
        try FileManager.default.createDirectory(at: media, withIntermediateDirectories: true)
        let imageData = Data(base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
        )!
        try imageData.write(to: media.appendingPathComponent("image1.png"))
        let archive = root.appendingPathComponent("fixture.docx")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.currentDirectoryURL = root
        process.arguments = ["-q", archive.path, "word/media/image1.png"]
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        return (root, archive, imageData)
    }
}
