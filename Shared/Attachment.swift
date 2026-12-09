import Foundation

/// Portable JSON keeps the legacy inline `data` field. The local database uses
/// FileAttachment instead, so listing notes never opens the original file.
struct Attachment: Codable, Hashable, Identifiable {
    var id: UUID
    var name: String
    private var inlineBytes: Data?
    var file: FileAttachment?
    init(id: UUID = UUID(), name: String, data: Data) {
        self.id = id; self.name = name; self.inlineBytes = data; self.file = nil
    }
    init(file: FileAttachment) {
        self.id = file.id; self.name = file.name; self.inlineBytes = nil; self.file = file
    }
    var byteCount: Int { inlineBytes?.count ?? file?.byteCount ?? 0 }
    func readData() throws -> Data {
        if let inlineBytes { return inlineBytes }
        guard let file else { throw NLFailure("附件索引丢失：\(name)") }
        let data = try Data(contentsOf: AttachmentDisk.url(file.key), options: .mappedIfSafe)
        guard data.count == file.byteCount else { throw NLFailure("附件大小不匹配：\(name)") }
        return data
    }
    // Compatibility for existing preview code. Exports use readData() / Codable,
    // which surface failures rather than silently replacing the missing file.
    var data: Data { (try? readData()) ?? Data() }
    enum CodingKeys: String, CodingKey { case id, name, data }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(UUID.self, forKey: .id),
                  name: try c.decode(String.self, forKey: .name),
                  data: try c.decode(Data.self, forKey: .data))
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(name, forKey: .name)
        try c.encode(readData(), forKey: .data)
    }
    static func ==(a: Self, b: Self) -> Bool {
        guard a.id == b.id, a.name == b.name, a.byteCount == b.byteCount else { return false }
        if let x = a.file, let y = b.file { return x.key == y.key }
        if let x = a.inlineBytes, let y = b.inlineBytes { return x == y }
        return (try? a.readData()) == (try? b.readData())
    }
    func hash(into hasher: inout Hasher) { hasher.combine(id); hasher.combine(name); hasher.combine(byteCount) }
}
struct FileAttachment: Codable, Hashable, Identifiable {
    var id: UUID
    var name: String
    var key: String
    var byteCount: Int
}
enum AttachmentDisk {
    static let limit = 100_000_000
    static func directory() throws -> URL {
        let url = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true).appendingPathComponent("nailong/Attachments", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    static func url(_ key: String) throws -> URL {
        guard UUID(uuidString: key) != nil else { throw NLFailure("无效附件文件索引") }
        return try directory().appendingPathComponent(key)
    }
    static func externalize(_ a: Attachment) throws -> FileAttachment {
        if let f = a.file {
            let size = try url(f.key).resourceValues(forKeys: [.fileSizeKey]).fileSize
            guard size == f.byteCount else { throw NLFailure("附件不可读：\(a.name)") }
            return f
        }
        let bytes = try a.readData()
        guard bytes.count <= limit else { throw NLFailure("附件不能为空或超过 100 MB") }
        var key = a.id.uuidString
        var target = try url(key)
        if FileManager.default.fileExists(atPath: target.path) {
            if try Data(contentsOf: target, options: .mappedIfSafe) == bytes {
                return FileAttachment(id: a.id, name: a.name, key: key, byteCount: bytes.count)
            }
            key = UUID().uuidString; target = try url(key)
        }
        #if os(iOS)
        try bytes.write(to: target, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try bytes.write(to: target, options: .atomic)
        #endif
        return FileAttachment(id: a.id, name: a.name, key: key, byteCount: bytes.count)
    }
}
