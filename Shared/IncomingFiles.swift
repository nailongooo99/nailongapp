import Foundation

struct IncomingFile: Identifiable, Hashable {
    let url:URL
    var id:String {url.absoluteString}
    var name:String {
        let raw=url.lastPathComponent
        guard let split=raw.range(of:"--") else{return raw}
        return String(raw[split.upperBound...])
    }
}
enum IncomingFiles {
    static let limit=160_000_000
    static func sharedDirectory() -> URL? {
        #if os(iOS)
        let group=Bundle.main.object(forInfoDictionaryKey:"NailongAppGroup") as? String ?? "group.app.nailong.personal"
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:group)?
            .appendingPathComponent("IncomingFiles",isDirectory:true)
        #else
        return nil
        #endif
    }
    static func localDirectory() throws -> URL {
        try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
            .appendingPathComponent("nailong/IncomingFiles",isDirectory:true)
    }
    static func error(_ message:String)->NSError {
        NSError(domain:"nailong.incoming",code:1,userInfo:[NSLocalizedDescriptionKey:message])
    }
    static func safeName(_ name:String)->String {
        let invalid=CharacterSet(charactersIn:"/\\:\u{0000}\r\n")
        let value=name.components(separatedBy:invalid).joined(separator:"_")
        return value.isEmpty || value=="." || value==".." ? "shared.json" : String(value.prefix(90))
    }
    static func prepare(_ directory:URL,name:String)throws->(URL,URL) {
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        let final=directory.appendingPathComponent(UUID().uuidString+"--"+safeName(name))
        let temp=directory.appendingPathComponent(".stage-"+UUID().uuidString)
        return (temp,final)
    }
    static func finish(_ temporary:URL,_ final:URL)throws->IncomingFile {
        #if os(iOS)
        try FileManager.default.setAttributes([.protectionKey:FileProtectionType.completeUntilFirstUserAuthentication],ofItemAtPath:temporary.path)
        #endif
        try FileManager.default.moveItem(at:temporary,to:final)
        return IncomingFile(url:final)
    }
    static func stage(_ source:URL,name:String?=nil,directory:URL)throws->IncomingFile {
        let access=source.startAccessingSecurityScopedResource()
        defer{if access{source.stopAccessingSecurityScopedResource()}}
        let values=try source.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey,.isSymbolicLinkKey])
        guard values.isRegularFile==true,values.isSymbolicLink != true,
              let size=values.fileSize,size>0,size<=limit else{throw error("请选择不超过 160 MB 的普通文件")}
        let (temp,final)=try prepare(directory,name:name ?? source.lastPathComponent)
        defer{try? FileManager.default.removeItem(at:temp)}
        // Copy directly to disk so the share extension doesn't read a large backup into memory.
        try FileManager.default.copyItem(at:source,to:temp)
        let actual=try temp.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? limit+1
        guard actual<=limit else{throw error("文件超过大小限制")}
        return try finish(temp,final)
    }
    static func stage(_ data:Data,name:String,directory:URL)throws->IncomingFile {
        guard !data.isEmpty,data.count<=limit else{throw error("文件为空或超过 160 MB")}
        let (temp,final)=try prepare(directory,name:name)
        defer{try? FileManager.default.removeItem(at:temp)}
        try data.write(to:temp,options:.atomic)
        return try finish(temp,final)
    }
    static func list()->[IncomingFile] {
        let dirs=[try? localDirectory(),sharedDirectory()].compactMap{$0}
        return dirs.flatMap { directory -> [IncomingFile] in
            guard let files=try? FileManager.default.contentsOfDirectory(at:directory,includingPropertiesForKeys:[.isRegularFileKey,.isSymbolicLinkKey,.contentModificationDateKey],options:.skipsHiddenFiles) else{return []}
            return files.filter { url in
                let values=try? url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey])
                return values?.isRegularFile == true && values?.isSymbolicLink != true
            }.map{IncomingFile(url:$0)}
        }.sorted {
            let a=(try? $0.url.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let b=(try? $1.url.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return a>b
        }
    }
    static func remove(_ file:IncomingFile)throws {try FileManager.default.removeItem(at:file.url)}
}
