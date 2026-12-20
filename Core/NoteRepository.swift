import Foundation

final class NoteRepository {
    private let file: URL
    init(directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        file = directory.appendingPathComponent("notes.json")
    }
    func load() throws -> [Note] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        return try JSONDecoder().decode([Note].self, from: Data(contentsOf: file))
            .sorted { $0.createdAt > $1.createdAt }
    }
    func save(_ notes: [Note]) throws {
        try JSONEncoder().encode(notes).write(to: file, options: .atomic)
    }
}
