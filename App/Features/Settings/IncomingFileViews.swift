import SwiftUI
import UniformTypeIdentifiers

struct InboxList:View {
    @State private var files:[IncomingFile]=[]
    @State private var selection:IncomingFile?
    @State private var batch=false
    @EnvironmentObject private var store:AppStore
    var body:some View {
        List {
            if files.isEmpty {EmptyState(icon:"tray",title:"没有待处理文件",subtitle:"从文件 App 打开 JSON，或在分享菜单选择 nailong。")}
            ForEach(files){file in
                Button{selection=file}label:{Label(file.name,systemImage:"doc")}
                    .swipeActions {
                        Button("删除暂存",role:.destructive){do{try IncomingFiles.remove(file);reload()}catch{store.report(error)}}
                    }
            }
            if files.count>1{
                Section{Button("批量保存为一篇附件笔记",icon:"paperclip"){batch=true}}
            }
            Section {Text("共享文件先暂存，不会自动修改课表或备份数据。").font(.footnote).foregroundStyle(.secondary)}
        }.navigationTitle("待处理文件").onAppear(perform:reload)
            .confirmationDialog("将所有待处理文件作为附件保存？",isPresented:$batch){
                Button("保存附件笔记"){saveBatch()}
            }
            .sheet(item:$selection,onDismiss:reload){file in NavigationStack{IncomingFileReview(file:file)}}
            .storeAlert()
    }
    private func reload(){files=IncomingFiles.list()}
    private func saveBatch(){
        let selected=files
        Task{
            do{
                let attachments=try await Task.detached(priority:.utility){
                    try selected.map{file in
                        let a=Attachment(name:file.name,data:try FileAccess.read(file.url,limit:AttachmentDisk.limit))
                        return Attachment(file:try AttachmentDisk.externalize(a))
                    }
                }.value
                let body=attachments.map{"[\(NoteLinks.label($0.name))](nailong-attachment://\($0.id.uuidString))"}.joined(separator:"\n")
                if store.saveNote(Note(title:"分享收集",body:body,attachments:attachments)){
                    for f in selected{try IncomingFiles.remove(f)}
                    reload()
                }
            }catch{store.report(error);reload()}
        }
    }
}
struct IncomingFileReview:View {
    let file:IncomingFile
    @EnvironmentObject private var store:AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var backup:BackupPreview?
    @State private var detectedBackup:BackupFile?
    @State private var detectedSchedule:NLData?
    @State private var textContent:String?
    @State private var attachmentAvailable=false
    @State private var checked=false
    @State private var size=0
    @State private var problem:String?
    @State private var confirmSchedule=false
    @State private var confirmDelete=false
    @State private var processed=false
    var body:some View {
        List {
            Section("收到文件") {
                Label(file.name,systemImage:"doc")
                if checked{Text(ByteCountFormatter.string(fromByteCount:Int64(size),countStyle:.file)).foregroundStyle(.secondary)}
                Text("文件尚未导入，所有更改需由你确认。").font(.footnote).foregroundStyle(.secondary)
            }
            if !checked {ProgressView("正在校验文件")}
            if let value=detectedBackup {
                Section("识别为 nailong 完整备份") {
                    LabeledContent("学期",value:String(value.data.semesters.count))
                    LabeledContent("课程",value:String(value.data.courses.count))
                    LabeledContent("额外加课",value:String(value.data.extras.count))
                    LabeledContent("笔记",value:String(value.data.notes.count))
                    Button("选择恢复方式",icon:"arrow.uturn.backward"){backup=BackupPreview(file:value)}
                }
            }
            if let value=detectedSchedule {
                Section("识别为课表 JSON") {
                    LabeledContent("学期",value:value.activeSemester?.name ?? "")
                    LabeledContent("课程",value:String(value.courses.count))
                    LabeledContent("独立加课",value:String(value.extras.count))
                    Button("导入课表",icon:"calendar.badge.plus"){confirmSchedule=true}
                }
            }
            if let problem {Text(problem).font(.footnote).foregroundStyle(.secondary)}
            if checked {
                Section("其他操作") {
                    if textContent != nil {
                        Button("将文本保存为新笔记",icon:"note.text.badge.plus"){saveText()}
                    }
                    if attachmentAvailable {
                        Button("作为附件保存到新笔记",icon:"paperclip"){saveAttachment()}
                    }
                    Button("删除暂存文件",icon:"trash",role:.destructive){confirmDelete=true}
                    Text("不执行任何操作也可以返回，文件会留在设置 → 待处理文件中。").font(.footnote).foregroundStyle(.secondary)
                }
            }
        }.navigationTitle("处理分享文件").navigationBarTitleDisplayMode(.inline)
            .toolbar{ToolbarItem(placement:.cancellationAction){Button("稍后处理"){dismiss()}}}
            .task {if !checked{inspect()}}
            .sheet(item:$backup,onDismiss:{if processed{dismiss()}}){p in
                RestoreSheet(preview:p,onSuccess:{
                    processed=true
                    do{try IncomingFiles.remove(file)}catch{store.report(error)}
                })
            }
            .confirmationDialog("选择导入方式",isPresented:$confirmSchedule,titleVisibility:.visible) {
                Button("作为新学期导入"){importSchedule(false)}
                Button("替换同名同日期学期",role:.destructive){importSchedule(true)}
                Button("取消",role:.cancel){}
            } message:{Text("替换课次与导入的调课记录；匹配的课次保留 ID，旧课程主档及笔记保留。")}
            .confirmationDialog("删除此暂存文件？",isPresented:$confirmDelete,titleVisibility:.visible){
                Button("删除",role:.destructive){finish()}
            }.storeAlert()
    }
    private func inspect() {
        do {
            let data=try FileAccess.read(file.url,limit:IncomingFiles.limit)
            size=data.count
            attachmentAvailable=size<=AttachmentDisk.limit
            if let candidate=try? NLJSON.decode(BackupFile.self,data) {
                do{_=try candidate.checked();detectedBackup=candidate}
                catch{problem="备份校验失败："+error.localizedDescription}
            }
            if detectedBackup==nil,let schedule=try? ScheduleImportDecoder.decode(data){detectedSchedule=schedule}
            if detectedBackup==nil && detectedSchedule==nil && problem==nil{problem="未识别为有效 nailong 备份或课表，可选择其他操作。"}
            if size<=1_000_000 {
                if let t=String(data:data,encoding:.utf8),!t.contains("\u{0000}"){textContent=t}
                else if data.starts(with:[0xFF,0xFE]) || data.starts(with:[0xFE,0xFF]) {textContent=String(data:data,encoding:.utf16)}
            }
        }catch{problem=error.localizedDescription}
        checked=true
    }
    private func importSchedule(_ replace:Bool) {
        guard let data=detectedSchedule else{return}
        do{try store.importSchedule(data,replaceSameTerm:replace);finish();store.message="课表导入完成"}
        catch{store.report(error)}
    }
    private func saveText() {
        guard let textContent else{return}
        if store.saveNote(Note(title:file.name,body:textContent)){finish()}
    }
    private func saveAttachment() {
        do {
            let data=try FileAccess.read(file.url,limit:AttachmentDisk.limit)
            let attachment=Attachment(name:file.name,data:data)
            let isImage=UTType(filenameExtension:(file.name as NSString).pathExtension)?.conforms(to:.image)==true
            let link=(isImage ? "!" : "")+"[\(NoteLinks.label(file.name))](nailong-attachment://\(attachment.id.uuidString))"
            if store.saveNote(Note(title:file.name,body:link,attachments:[attachment])){finish()}
        }catch{store.report(error)}
    }
    private func finish() {
        do{try IncomingFiles.remove(file);dismiss()}
        catch{store.report(error)}
    }
}
