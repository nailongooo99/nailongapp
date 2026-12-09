import Foundation

struct FolderManifest: Codable {
    var version=1
    var created=Date()
    var metadata:NLData
    var notes:[LocalNoteEnvelope]
    var tasks:[LocalTaskEnvelope]
    init(_ source:NLData)throws{
        metadata=source
        notes=try source.notes.map(LocalNoteEnvelope.init)
        tasks=try source.tasks.map(LocalTaskEnvelope.init)
        metadata.notes=[];metadata.tasks=[];metadata.timerSession=nil
        metadata.settings.calendarSync=false
    }
    var files:[FileAttachment]{
        notes.flatMap{$0.attachments+$0.revisions.flatMap{$0.attachments ?? []}} + tasks.flatMap(\.attachments)
    }
    func materialize()->NLData{
        var d=metadata;d.notes=notes.map(\.materialized);d.tasks=tasks.map(\.materialized);return d
    }
}
enum FolderBackupService {
    static let bookmarkKey="nailong.backup.folder.bookmark"
    static func remember(_ url:URL)throws{
        let access=url.startAccessingSecurityScopedResource()
        defer{if access{url.stopAccessingSecurityScopedResource()}}
        let data=try url.bookmarkData(options:[],includingResourceValuesForKeys:nil,relativeTo:nil)
        UserDefaults.standard.set(data,forKey:bookmarkKey)
        UserDefaults.standard.set(url.lastPathComponent,forKey:"nailong.backup.folder.name")
    }
    static func selected()throws->URL{
        guard let data=UserDefaults.standard.data(forKey:bookmarkKey)else{throw NLFailure("请先选择备份目录")}
        var stale=false
        let url=try URL(resolvingBookmarkData:data,options:[],relativeTo:nil,bookmarkDataIsStale:&stale)
        if stale{try remember(url)}
        return url
    }
    static func create(_ data:NLData,at folder:URL)throws->String{
        let access=folder.startAccessingSecurityScopedResource()
        defer{if access{folder.stopAccessingSecurityScopedResource()}}
        let stamp=ISO8601DateFormatter().string(from:Date()).replacingOccurrences(of:":",with:"-")
        let name="nailong-\(stamp)-\(UUID().uuidString.prefix(8)).backup"
        let stage=folder.appendingPathComponent(".stage-\(UUID().uuidString)",isDirectory:true)
        let target=folder.appendingPathComponent(name,isDirectory:true)
        let fm=FileManager.default
        var coordinationError:NSError?, operationError:Error?
        let coordinator=NSFileCoordinator(filePresenter:nil)
        coordinator.coordinate(writingItemAt:folder,options:.forMerging,error:&coordinationError){coordinated in
            let temp=coordinated.appendingPathComponent(stage.lastPathComponent,isDirectory:true)
            let final=coordinated.appendingPathComponent(target.lastPathComponent,isDirectory:true)
            do{
                let manifest=try FolderManifest(data)
                let files=temp.appendingPathComponent("files",isDirectory:true)
                try fm.createDirectory(at:files,withIntermediateDirectories:true)
                var done=Set<String>()
                for file in manifest.files where done.insert(file.key).inserted{
                    try fm.copyItem(at:AttachmentDisk.url(file.key),to:files.appendingPathComponent(file.key))
                }
                try LocalCodec.encode(manifest).write(to:temp.appendingPathComponent("manifest.json"),options:.atomic)
                try fm.moveItem(at:temp,to:final)
            }catch{try? fm.removeItem(at:temp);operationError=error}
        }
        if let coordinationError{throw coordinationError}
        if let operationError{throw operationError}
        return name
    }
    static func read(_ folder:URL)throws->NLData{
        let access=folder.startAccessingSecurityScopedResource()
        defer{if access{folder.stopAccessingSecurityScopedResource()}}
        var coordinationError:NSError?,result:Result<NLData,Error>?
        NSFileCoordinator(filePresenter:nil).coordinate(readingItemAt:folder,options:.withoutChanges,error:&coordinationError){url in
            result=Result{try readPackage(url)}
        }
        if let coordinationError{throw coordinationError}
        guard let result else{throw NLFailure("无法读取备份文件夹")}
        return try result.get()
    }
    private static func readPackage(_ url:URL)throws->NLData{
        let manifestURL=url.appendingPathComponent("manifest.json")
        let info=try manifestURL.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey])
        guard info.isRegularFile==true,info.isSymbolicLink != true,(info.fileSize ?? Int.max)<=160_000_000 else{throw NLFailure("无效或过大的备份清单")}
        var manifest=try LocalCodec.decode(FolderManifest.self,Data(contentsOf:manifestURL))
        guard manifest.version==1 else{throw NLFailure("不支持的备份格式")}
        // Validate structure before copying anything; attachment byte counts are in metadata.
        try NLValidate.data(manifest.materialize())
        let filesDir=url.appendingPathComponent("files",isDirectory:true)
        guard try filesDir.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink != true else{throw NLFailure("附件目录无效")}
        var mapped:[String:FileAttachment]=[:]
        func copy(_ f:FileAttachment)throws->FileAttachment{
            guard UUID(uuidString:f.key) != nil,f.byteCount>=0,f.byteCount<=AttachmentDisk.limit else{throw NLFailure("备份附件索引无效")}
            if let existing=mapped[f.key]{
                guard existing.byteCount==f.byteCount else{throw NLFailure("备份附件索引冲突")}
                return FileAttachment(id:f.id,name:f.name,key:existing.key,byteCount:f.byteCount)
            }
            let source=filesDir.appendingPathComponent(f.key)
            let values=try source.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
            guard values.isRegularFile==true,values.isSymbolicLink != true,values.fileSize==f.byteCount else{throw NLFailure("备份附件缺失或损坏：\(f.name)")}
            let bytes=try Data(contentsOf:source,options:.mappedIfSafe)
            let file=try AttachmentDisk.externalize(Attachment(id:f.id,name:f.name,data:bytes))
            mapped[f.key]=file;return file
        }
        for i in manifest.notes.indices{
            manifest.notes[i].attachments=try manifest.notes[i].attachments.map(copy)
            for j in manifest.notes[i].revisions.indices{
                manifest.notes[i].revisions[j].attachments=try manifest.notes[i].revisions[j].attachments?.map(copy)
            }
        }
        for i in manifest.tasks.indices{manifest.tasks[i].attachments=try manifest.tasks[i].attachments.map(copy)}
        return manifest.materialize()
    }
}
