import Foundation
import MKTHOTCore

struct HashRow: Codable {
    let file: String
    let id: String
    let hash: String
    let canonicalJSON: String?
}

do {
    let rawArguments = Array(CommandLine.arguments.dropFirst())
    let includeCanonical = rawArguments.contains("--include-canonical")
    let arguments = rawArguments.filter { $0 != "--include-canonical" }
    guard let directoryArgument = arguments.first else {
        throw NSError(domain: "MKTHOTV2Validator", code: 2, userInfo: [NSLocalizedDescriptionKey: "usage: MKTHOTV2Validator CASE_DIRECTORY [CASE_FILE]"])
    }
    let directory = URL(fileURLWithPath: directoryArgument, isDirectory: true)
    let files: [String]
    let values: [ResearchCase]
    if arguments.count > 1 {
        let file = arguments[1]
        guard file == URL(fileURLWithPath: file).lastPathComponent, file.hasSuffix(".json"), file != "index.json" else {
            throw CaseRepositoryError.unsafeFileName(file)
        }
        let resolvedDirectory = directory.resolvingSymlinksInPath().standardizedFileURL
        let candidate = directory.appendingPathComponent(file).resolvingSymlinksInPath().standardizedFileURL
        guard candidate.deletingLastPathComponent() == resolvedDirectory else {
            throw CaseRepositoryError.unsafeFileName(file)
        }
        files = [file]
        values = [try JSONDecoder().decode(ResearchCase.self, from: Data(contentsOf: candidate))]
    } else {
        let repository = CaseRepository(directoryURL: directory)
        files = try repository.loadIndex().cases.map(\.file)
        values = try repository.loadCases()
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    var rows: [HashRow] = []
    for (file, value) in zip(files, values) {
        var payload = value
        payload.contentHash = nil
        let canonical = try encoder.encode(payload)
        rows.append(HashRow(file: file, id: value.id, hash: try value.calculatedContentHash(), canonicalJSON: includeCanonical ? String(decoding: canonical, as: UTF8.self) : nil))
    }
    let output = JSONEncoder()
    output.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    FileHandle.standardOutput.write(try output.encode(rows))
    FileHandle.standardOutput.write(Data([0x0a]))
} catch {
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(1)
}
