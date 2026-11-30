import Foundation
import Citadel
import NIOCore

struct FileItem: Identifiable, Hashable {
    let id: String
    let name: String
    let path: String
    let isDirectory: Bool
    let size: Int64

    var fileExtension: String {
        (name as NSString).pathExtension.lowercased()
    }
}

protocol FileProvider {
    var rootPath: String { get }
    func listDirectory(at path: String) async throws -> [FileItem]
    func readFile(at path: String) async throws -> String
    func writeFile(at path: String, content: String) async throws
    func createDirectory(at path: String) async throws
    func deleteItem(at path: String, isDirectory: Bool) async throws
}

final class LocalFileProvider: FileProvider {
    let rootPath: String
    private let fm = FileManager.default

    init() {
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first!
        let workspace = docs.appendingPathComponent("Projects", isDirectory: true)
        if !fm.fileExists(atPath: workspace.path) {
            try? fm.createDirectory(at: workspace, withIntermediateDirectories: true)
        }
        self.rootPath = workspace.path
    }

    func listDirectory(at path: String) async throws -> [FileItem] {
        let url = URL(fileURLWithPath: path)
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey]
        let urls = try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])

        return urls.compactMap { itemURL in
            let values = try? itemURL.resourceValues(forKeys: Set(keys))
            let isDir = values?.isDirectory ?? false
            let size = Int64(values?.fileSize ?? 0)
            return FileItem(
                id: itemURL.path,
                name: itemURL.lastPathComponent,
                path: itemURL.path,
                isDirectory: isDir,
                size: size
            )
        }.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    func readFile(at path: String) async throws -> String {
        try String(contentsOfFile: path, encoding: .utf8)
    }

    func writeFile(at path: String, content: String) async throws {
        try content.write(toFile: path, atomically: true, encoding: .utf8)
    }

    func createDirectory(at path: String) async throws {
        try fm.createDirectory(atPath: path, withIntermediateDirectories: true)
    }

    func deleteItem(at path: String, isDirectory: Bool) async throws {
        try fm.removeItem(atPath: path)
    }
}

final class SFTPFileProvider: FileProvider {
    let rootPath: String
    private let sftp: SFTPClient

    init(sftp: SFTPClient, rootPath: String) {
        self.sftp = sftp
        self.rootPath = rootPath
    }

    func listDirectory(at path: String) async throws -> [FileItem] {
        let entries = try await sftp.listDirectory(atPath: path)
        let components = entries.flatMap(\.components)
        let normalizedBase = path.hasSuffix("/") ? String(path.dropLast()) : path

        return components.compactMap { entry in
            let name = entry.filename
            guard name != "." && name != ".." else { return nil }
            let fullPath = normalizedBase.isEmpty ? "/\(name)" : "\(normalizedBase)/\(name)"
            let permissions = entry.attributes.permissions ?? 0
            let isDir = (permissions & 0o040000) != 0
            let size = Int64(entry.attributes.size ?? 0)
            return FileItem(
                id: fullPath,
                name: name,
                path: fullPath,
                isDirectory: isDir,
                size: size
            )
        }.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    func readFile(at path: String) async throws -> String {
        let buffer = try await sftp.withFile(filePath: path, flags: .read) { file in
            try await file.readAll()
        }
        return String(buffer: buffer)
    }

    func writeFile(at path: String, content: String) async throws {
        let data = ByteBuffer(string: content)
        try await sftp.withFile(filePath: path, flags: [.write, .create, .truncate]) { file in
            try await file.write(data)
        }
    }

    func createDirectory(at path: String) async throws {
        try await sftp.createDirectory(atPath: path)
    }

    func deleteItem(at path: String, isDirectory: Bool) async throws {
        if isDirectory {
            try await sftp.rmdir(at: path)
        } else {
            try await sftp.remove(at: path)
        }
    }
}
