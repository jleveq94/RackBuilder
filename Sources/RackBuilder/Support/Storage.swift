import Foundation
import UniformTypeIdentifiers
import RackCore

enum Storage {
    static let projectType = UTType(filenameExtension: "rackbuilder", conformingTo: .json) ?? .json
    static let libraryType = UTType(filenameExtension: "racklibrary", conformingTo: .json) ?? .json

    static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("RackBuilder", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Default home for projects that haven't been "Saved As" somewhere else.
    static var projectsDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("RackBuilder Projects", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var libraryURL: URL { supportDirectory.appendingPathComponent("library.json") }

    static func newProjectURL(for project: Project) -> URL {
        let safe = project.name.components(separatedBy: CharacterSet(charactersIn: "/:\\?%*|\"<>"))
            .joined(separator: "-")
        var url = projectsDirectory.appendingPathComponent(safe).appendingPathExtension("rackbuilder")
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = projectsDirectory.appendingPathComponent("\(safe) \(n)").appendingPathExtension("rackbuilder")
            n += 1
        }
        return url
    }

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return e
    }()

    static func load<T: Decodable>(_ type: T.Type, from url: URL) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(contentsOf: url))
    }

    static func save<T: Encodable>(_ value: T, to url: URL) throws {
        try encoder.encode(value).write(to: url, options: .atomic)
    }

    static let lastProjectKey = "lastProjectPath"

    /// A readable explanation of a load failure, including where in the file it went wrong.
    static func describe(_ error: Error) -> String {
        func path(_ ctx: DecodingError.Context) -> String {
            let keys = ctx.codingPath.map { $0.intValue.map { "[\($0)]" } ?? $0.stringValue }
            return keys.isEmpty ? "" : " (at \(keys.joined(separator: ".")))"
        }
        switch error {
        case DecodingError.dataCorrupted(let ctx):
            return "The file isn't a valid RackBuilder project: \(ctx.debugDescription)\(path(ctx))"
        case DecodingError.keyNotFound(let key, let ctx):
            return "The file is missing \"\(key.stringValue)\"\(path(ctx))."
        case DecodingError.typeMismatch(_, let ctx), DecodingError.valueNotFound(_, let ctx):
            return "\(ctx.debugDescription)\(path(ctx))"
        default:
            return error.localizedDescription
        }
    }

    /// The most recently modified project in the default projects folder.
    static func mostRecentProjectURL() -> URL? {
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: projectsDirectory, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return nil }
        func modified(_ url: URL) -> Date {
            (try? url.resourceValues(forKeys: Set(keys)).contentModificationDate) ?? .distantPast
        }
        return files.filter { $0.pathExtension == "rackbuilder" }.max { modified($0) < modified($1) }
    }
}
