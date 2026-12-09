import SwiftUI
import UniformTypeIdentifiers
import UIKit
import QuickLook

enum NoteFilter: String, CaseIterable, Identifiable {
    case all = "全部", favorite = "收藏", trash = "最近删除"
    var id:String {rawValue}
}
struct NotesView: View {
    @EnvironmentObject private var store:AppStore
    @State private var filter:NoteFilter = .all
    @State private var folder:UUID?
    @State private var search=""
    @State private var create:Note?
    @State private var folders=false
    @State private var delete:Note?
    @State private var recoveryDrafts: [Note] = []
    var notes:[Note] {
        store.data.notes.filter { n in
            if filter == .trash { guard n.deleted != nil else { return false } }
            else { guard n.deleted == nil else { return false }; if filter == .favorite && !n.favorite { return false } }
            if let folder,filter != .trash,n.folderID != folder {return false}
            if search.isEmpty {return true}
            let course=store.data.courses.first{$0.id==n.courseID}?.name ?? ""
            return ([n.title,n.body,course]+n.tags).joined(separator:" ").localizedCaseInsensitiveContains(search)
        }.sorted { lhs,rhs in lhs.pinned != rhs.pinned ? lhs.pinned : lhs.modified>rhs.modified }
    }
    var body:some View {
        List {
            Section {
                Picker("筛选",selection:$filter) {
                    ForEach(NoteFilter.allCases) { f in Text(f.rawValue).tag(f) }
                }.pickerStyle(.segmented)
                if filter != .trash {
                    Picker("文件夹",selection:$folder) {
                        Text("全部文件夹").tag(Optional<UUID>.none)
                        ForEach(store.data.folders) { f in Text(f.name).tag(Optional(f.id)) }
                    }
                }
            }
            if !recoveryDrafts.isEmpty && filter != .trash {
                Section("未提交的安全草稿") {
                    ForEach(recoveryDrafts) { draft in
                        Button {
                            create = draft
                        } label: {
                            Label(draft.title.isEmpty ? "无标题 · 恢复草稿" : draft.title, systemImage:"arrow.uturn.backward.circle")
                        }.swipeActions {
                            Button("丢弃草稿", role:.destructive) { NoteDraftVault.remove(draft.id); reloadDrafts() }
                        }
                    }
                    Text("草稿尚未写入正式数据库，点击检查并保存。").font(.caption).foregroundStyle(.secondary)
                }
            }
            if notes.isEmpty {
                EmptyState(icon:filter == .trash ? "trash" : "note.text",title:filter == .trash ? "没有已删除笔记" : "没有笔记",
                           subtitle:filter == .trash ? "删除的笔记将在这里保留，直到手动清空。" : "点击右上角记录你的想法。")
            }
            ForEach(notes) { note in
                if filter == .trash {
                    noteRow(note).swipeActions(edge:.leading) {
                        Button { restore(note) } label:{Label("恢复",systemImage:"arrow.uturn.backward")}.tint(.green)
                    }.swipeActions {
                        Button(role:.destructive){delete=note}label:{Label("永久删除",systemImage:"trash")}
                    }
                    .contextMenu {
                        Button("恢复", icon: "arrow.uturn.backward"){restore(note)}
                        Button("永久删除", icon: "trash", role:.destructive){delete=note}
                    }
                } else {
                    NavigationLink { NoteEditor(note:note,presented:false) } label:{noteRow(note)}
                        .swipeActions {
                            Button(role:.destructive){trash(note)}label:{Label("删除",systemImage:"trash")}
                            Button{toggleFavorite(note)}label:{Label(note.favorite ? "取消收藏" : "收藏",systemImage:"star")}.tint(.orange)
                        }
                        .swipeActions(edge:.leading) {
                            Button{togglePin(note)}label:{Label(note.pinned ? "取消置顶" : "置顶",systemImage:"pin")}.tint(.accentColor)
                        }
                }
            }
        }.navigationTitle("笔记")
            .searchable(text:$search,prompt:"搜索标题、正文、标签、课程")
            .toolbar {
                ToolbarItem(placement:.navigationBarLeading) {
                    Button{folders=true}label:{Image(systemName:"folder")}
                }
                ToolbarItem(placement:.navigationBarTrailing) {
                    Button{create=Note(folderID:folder)}label:{Image(systemName:"square.and.pencil").font(.title3)}
                }
            }
            .sheet(item:$create,onDismiss:reloadDrafts){ n in NavigationStack { NoteEditor(note:n) } }
            .onAppear { reloadDrafts() }
            .sheet(isPresented:$folders){NavigationStack{FolderManager()}}
            .alert("永久删除笔记？",isPresented:Binding(get:{delete != nil},set:{if !$0 {delete=nil}})) {
                Button("永久删除", icon: "trash", role:.destructive) {if let n=delete{if store.perform({$0.notes.removeAll{$0.id==n.id}}) { NoteDraftVault.remove(n.id); reloadDrafts() }};delete=nil}
                Button("取消", icon: "xmark", role:.cancel){delete=nil}
            } message:{Text("笔记和所有附件将永久删除。")}
    }
    func reloadDrafts() { recoveryDrafts = NoteDraftVault.all() }
    func noteRow(_ n:Note)->some View {
        VStack(alignment:.leading,spacing:6) {
            HStack(spacing:5) {
                if n.pinned{Image(systemName:"pin.fill").foregroundStyle(Color.accentColor).font(.caption)}
                if n.favorite{Image(systemName:"star.fill").foregroundStyle(.orange).font(.caption)}
                Text(n.title.isEmpty ? "无标题" : n.title).font(.headline).lineLimit(1)
            }
            Text(n.body.isEmpty ? "空白笔记" : n.body).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            HStack {
                Text(n.modified.formatted(date:.abbreviated,time:.shortened))
                if let c=store.data.courses.first(where:{$0.id==n.courseID}) {Text(c.name)}
                if !n.attachments.isEmpty {Label("\(n.attachments.count)",systemImage:"paperclip")}
            }.font(.caption2).foregroundStyle(.secondary)
            if !n.tags.isEmpty {Text(n.tags.map{"#"+$0}.joined(separator:"  ")).font(.caption).foregroundStyle(Color.accentColor).lineLimit(1)}
        }.padding(.vertical,5)
    }
    func trash(_ n:Note){var copy=n;copy.deleted=Date();copy.modified=Date();_ = store.saveNote(copy)}
    func restore(_ n:Note){var copy=n;copy.deleted=nil;copy.modified=Date();_ = store.saveNote(copy)}
    func toggleFavorite(_ n:Note){var copy=n;copy.favorite.toggle();_ = store.saveNote(copy)}
    func togglePin(_ n:Note){var copy=n;copy.pinned.toggle();_ = store.saveNote(copy)}
}
struct FolderManager: View {
    @EnvironmentObject private var store:AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var newName=""
    @State private var rename:NoteFolder?
    @State private var delete:NoteFolder?
    var body:some View {
        List {
            Section("新建文件夹") {
                TextField("名称",text:$newName)
                Button("创建", icon: "plus"){
                    let name=newName.trimmingCharacters(in:.whitespacesAndNewlines)
                    if !name.isEmpty,store.perform({$0.folders.append(NoteFolder(name:name))}){newName=""}
                }.disabled(newName.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
            Section("文件夹") {
                ForEach(store.data.folders){ f in
                    HStack {
                        Label(f.name,systemImage:"folder")
                        Spacer()
                        Text("\(store.data.notes.filter{$0.folderID==f.id && $0.deleted==nil}.count)").foregroundStyle(.secondary)
                        Menu {
                            Button("重命名", icon: "pencil"){rename=f}
                            Button("删除", icon: "trash", role:.destructive){delete=f}
                        }label:{Image(systemName:"ellipsis.circle")}
                    }
                }
            }
        }.navigationTitle("文件夹")
            .toolbar{ToolbarItem(placement:.cancellationAction){Button("关闭", icon: "xmark"){dismiss()}}}
            .sheet(item:$rename){f in NavigationStack{FolderRename(folder:f)}}
            .alert("删除文件夹？",isPresented:Binding(get:{delete != nil},set:{if !$0{delete=nil}})){
                Button("删除", icon: "trash", role:.destructive){
                    if let f=delete{store.perform{d in d.folders.removeAll{$0.id==f.id};for i in d.notes.indices where d.notes[i].folderID==f.id{d.notes[i].folderID=nil}}}
                    delete=nil
                }
                Button("取消", icon: "xmark", role:.cancel){delete=nil}
            }message:{Text("文件夹中的笔记将保留，并移动至未分类。")}.storeAlert()
    }
}
struct FolderRename:View {
    @EnvironmentObject private var store:AppStore
    @Environment(\.dismiss) private var dismiss
    @State var folder:NoteFolder
    var body:some View{
        Form{TextField("名称",text:$folder.name)}
            .navigationTitle("重命名")
            .toolbar{
                ToolbarItem(placement:.cancellationAction){Button("取消", icon: "xmark"){dismiss()}}
                ToolbarItem(placement:.confirmationAction){Button("保存", icon: "checkmark"){
                    if store.perform({d in if let i=d.folders.firstIndex(where:{$0.id==folder.id}){d.folders[i]=folder}}){dismiss()}
                }}
            }.storeAlert()
    }
}
struct NoteEditor:View {
    @EnvironmentObject private var store:AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State var note:Note
    var presented=true
    @State private var tags=""
    @State private var mode = "编辑"
    @State private var cursor = NSRange(location:0,length:0)
    @State private var linkedNote: Note?
    @State private var chooseLink = false
    @State private var showHistory = false
    @State private var revisionToRestore: NoteRevision?
    @State private var pendingRecovery: Note?
    @State private var lastRevisionAt: Date?
    @State private var savedStatus = "自动保存"
    @State private var attachmentPicker=false
    @State private var export:ExportItem?
    @State private var previewURL:URL?
    @State private var saveTask:Task<Void,Never>?
    @State private var saved:Note?
    @State private var error:String?
    @State private var initialized=false
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                TextField("无标题",text:$note.title).font(.title.bold())
                HStack {
                    Text((saved?.modified ?? note.modified).formatted(date:.abbreviated,time:.shortened)).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button {note.pinned.toggle()} label:{Image(systemName:note.pinned ? "pin.fill" : "pin")}
                    Button {note.favorite.toggle()} label:{Image(systemName:note.favorite ? "star.fill" : "star")}
                }.buttonStyle(.plain).foregroundStyle(Color.accentColor)
                Divider()

                Picker("编辑方式",selection:$mode) {
                    Text("编辑").tag("编辑"); Text("实时预览").tag("实时预览"); Text("阅读").tag("阅读")
                }.pickerStyle(.segmented)
                if mode != "阅读" {
                    ScrollView(.horizontal, showsIndicators:false) {
                        HStack(spacing:12) {
                            Button("粗体",icon:"bold"){format("**","**","文字")}
                            Button("斜体",icon:"italic"){format("*","*","文字")}
                            Button("标题",icon:"textformat.size"){format("\n## ","","标题")}
                            Button("引用",icon:"quote.opening"){format("\n> ","","引用")}
                            Button("待办",icon:"checklist"){format("\n- [ ] ","","待办")}
                            Button("表格",icon:"tablecells"){insertLiteral("\n| 列一 | 列二 |\n| --- | --- |\n| 内容 | 内容 |\n")}
                            Button("代码",icon:"chevron.left.forwardslash.chevron.right"){format("\n```\n","\n```\n","代码")}
                            Button("公式",icon:"function"){format("\n$$\n","\n$$\n",#"\frac{a}{b}"#)}
                            Button("链接笔记",icon:"link"){chooseLink=true}
                            Button("插入图片或附件",icon:"paperclip"){attachmentPicker=true}
                        }.buttonStyle(.bordered).font(.caption)
                    }
                    CursorTextEditor(text:$note.body,selection:$cursor).frame(height:mode == "实时预览" ? 230 : 340)
                        .background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:10))
                }
                if mode != "编辑" {
                    if mode == "实时预览" { Text("实时渲染").font(.caption).foregroundStyle(.secondary) }
                    if note.body.isEmpty { Text("暂无正文").foregroundStyle(.secondary).frame(minHeight:100) }
                    else {
                        MarkdownPreview(text:note.body,attachments:note.attachments, onToggle:toggleTask,
                            onNote:openLinked, onAttachment:openAttachment)
                    }
                }
                HStack {
                    Label(savedStatus, systemImage:error == nil ? "checkmark.icloud" : "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(error == nil ? Color.secondary : Color.red)
                    Spacer()
                    Button("版本历史",icon:"clock.arrow.circlepath"){if flush(){showHistory=true}}
                }
                let outgoing = store.data.notes.filter { $0.id != note.id && $0.deleted == nil && note.linkedNoteIDs.contains($0.id) }
                let incoming = NoteLinks.backlinks(to:note.id,in:store.data.notes)
                if !outgoing.isEmpty || !incoming.isEmpty {
                    Divider()
                    Text("双向链接").font(.headline)
                    ForEach(outgoing) { n in Button("链接到 · "+(n.title.isEmpty ? "无标题" : n.title),icon:"arrow.up.right"){openLinked(n.id)} }
                    ForEach(incoming) { n in Button("反向链接 · "+(n.title.isEmpty ? "无标题" : n.title),icon:"arrow.down.left"){openLinked(n.id)} }
                }
                Divider()
                Picker("文件夹",selection:$note.folderID) {
                    Text("未分类").tag(Optional<UUID>.none)
                    ForEach(store.data.folders){Text($0.name).tag(Optional($0.id))}
                }
                Picker("关联课程",selection:$note.courseID){
                    Text("不关联").tag(Optional<UUID>.none)
                    ForEach(store.data.semesters){s in
                        Section(s.name){ForEach(store.data.courses.filter{$0.semesterID==s.id}){Text($0.name).tag(Optional($0.id))}}
                    }
                }
                TextField("标签（逗号分隔）",text:$tags).textInputAutocapitalization(.never)
                Divider()
                HStack{Text("附件").font(.headline);Spacer();Button{attachmentPicker=true}label:{Label("添加",systemImage:"paperclip")}}
                if note.attachments.isEmpty{Text("可添加图片、PDF 与普通文件（每个不超过 15 MB）").font(.footnote).foregroundStyle(.secondary)}
                ForEach(note.attachments){a in
                    HStack {
                        Image(systemName:"doc").foregroundStyle(Color.accentColor)
                        VStack(alignment:.leading){
                            Text(a.name).lineLimit(2)
                            Text(ByteCountFormatter.string(fromByteCount:Int64(a.data.count),countStyle:.file)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Menu{
                            Button("预览", icon: "eye"){showAttachment(a)}
                            Button("插入正文",icon:"paperclip"){insertAttachment(a)}
                            Button("导出", icon: "square.and.arrow.up"){export=ExportItem(name:FileAccess.safeName(a.name),type:UTType(filenameExtension:(a.name as NSString).pathExtension) ?? .data,data:a.data)}
                            Button("移除", icon: "minus.circle", role:.destructive){note.attachments.removeAll{$0.id==a.id}}
                        }label:{Image(systemName:"ellipsis.circle")}
                    }
                }
                if let error{Text(error).font(.footnote).foregroundStyle(.red)}
            }.padding(18)
        }.navigationTitle("笔记")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar{
                if presented {ToolbarItem(placement:.cancellationAction){Button("关闭", icon: "xmark"){if flush(){dismiss()}else if (try? NoteDraftVault.save(normalizedDraft())) != nil {dismiss()}}}}
                ToolbarItem(placement:.navigationBarTrailing){
                    Menu{
                        Button("保存", icon: "checkmark"){_ = flush()}
                        Button("创建历史版本",icon:"clock.badge.plus"){checkpoint()}
                        Button("版本历史",icon:"clock.arrow.circlepath"){if flush(){showHistory=true}}
                        Button("导出安全草稿 JSON",icon:"square.and.arrow.up") {
                            do { export=ExportItem(name:"nailong-note-draft.json",type:.json,data:try NLJSON.encode(normalizedDraft())) }
                            catch { self.error=error.localizedDescription }
                        }
                        Button("导出 Markdown", icon: "doc.plaintext"){exportNote(.plainText,suffix:"md")}
                        Button("导出 TXT", icon: "doc.text"){exportNote(.plainText,suffix:"txt")}
                        Button("导出 PDF", icon: "doc.richtext"){exportNote(.pdf,suffix:"pdf")}
                    }label:{Image(systemName:"ellipsis.circle")}
                }
            }
            .onAppear{
                if !initialized {
                    tags=note.tags.joined(separator:", ")
                    saved=store.data.notes.first{$0.id==note.id}
                    if let draft=NoteDraftVault.all().first(where:{$0.id==note.id}), draft != note, draft != saved {
                        pendingRecovery=draft
                    }
                    initialized=true
                    cursor=NSRange(location:(note.body as NSString).length,length:0)
                }
            }
            .onChange(of:note){_ in queueSave()}
            .onChange(of:tags){_ in queueSave()}
            .onChange(of:phase){p in if p != .active{_ = flush()}}
            .onDisappear{saveTask?.cancel();_ = flush()}
            .fileImporter(isPresented:$attachmentPicker,allowedContentTypes:[.data],allowsMultipleSelection:true){result in
                do{
                    var list:[Attachment]=[]
                    for url in try result.get(){
                        let data=try FileAccess.read(url,limit:15_000_000)
                        list.append(Attachment(name:url.lastPathComponent,data:data))
                    }
                    note.attachments += list
                    for a in list { insertAttachment(a) }
                }catch{self.error=error.localizedDescription}
            }
            .sheet(item:$export){item in ExportSheet(item:item)}
            .sheet(item:$linkedNote) { n in NavigationStack { NoteEditor(note:n) } }
            .sheet(isPresented:$chooseLink) {
                NavigationStack {
                    List(store.data.notes.filter{$0.id != note.id && $0.deleted == nil}) { n in
                        Button(n.title.isEmpty ? "无标题" : n.title) {
                            insertLiteral("[\(NoteLinks.label(n.title.isEmpty ? "无标题" : n.title))](nailong-note://\(n.id.uuidString))")
                            chooseLink=false
                        }
                    }.navigationTitle("选择关联笔记").toolbar {
                        ToolbarItem(placement:.cancellationAction){Button("取消"){chooseLink=false}}
                    }
                }
            }
            .sheet(isPresented:$showHistory) {
                NavigationStack {
                    List {
                        if note.history.isEmpty { Text("还没有历史版本").foregroundStyle(.secondary) }
                        ForEach(note.history.reversed()) { revision in
                            Button {
                                revisionToRestore=revision
                            } label: {
                                VStack(alignment:.leading,spacing:5) {
                                    Text(revision.title.isEmpty ? "无标题" : revision.title).font(.headline)
                                    Text(revision.date.formatted()).font(.caption)
                                    Text(revision.body).font(.caption).lineLimit(3)
                                }
                            }
                        }
                        Text("保留最近 30 个标题、正文与标签版本。附件本体不重复保存；已移除的附件无法通过历史找回。").font(.footnote).foregroundStyle(.secondary)
                    }.navigationTitle("版本历史").toolbar {
                        ToolbarItem(placement:.cancellationAction){Button("关闭"){showHistory=false}}
                    }.confirmationDialog("恢复此版本？当前内容将先保存为版本。",isPresented:Binding(get:{revisionToRestore != nil},set:{if !$0{revisionToRestore=nil}})) {
                        Button("恢复版本",role:.destructive) {
                            if let rev=revisionToRestore { restoreRevision(rev) }
                            revisionToRestore=nil;showHistory=false
                        }
                    }
                }
            }
            .alert("发现未提交的草稿",isPresented:Binding(get:{pendingRecovery != nil},set:{if !$0{pendingRecovery=nil}})) {
                Button("恢复草稿") { if let draft=pendingRecovery { note=draft;tags=draft.tags.joined(separator:", ");queueSave() };pendingRecovery=nil }
                Button("保留数据库版本",role:.destructive) { NoteDraftVault.remove(note.id);pendingRecovery=nil }
            } message:{Text("上次编辑可能未成功保存。请选择是否恢复本地安全草稿。")}
            .interactiveDismissDisabled(error != nil)
            .quickLookPreview($previewURL)
            .storeAlert()
    }
    func format(_ prefix:String,_ suffix:String="",_ placeholder:String="") {
        let result=NoteFormatting.insert(note.body,range:cursor,prefix:prefix,suffix:suffix,placeholder:placeholder)
        note.body=result.text;cursor=result.range
        if suffix.isEmpty && placeholder.isEmpty { cursor=NSRange(location:result.range.location+result.range.length,length:0) }
    }
    func insertLiteral(_ value:String) {
        let source=note.body as NSString
        let start=min(max(0,cursor.location),source.length)
        let range=NSRange(location:start,length:min(max(0,cursor.length),source.length-start))
        note.body=source.replacingCharacters(in:range,with:value)
        cursor=NSRange(location:start+(value as NSString).length,length:0)
    }
    func insertAttachment(_ a:Attachment) {
        let image = UTType(filenameExtension:(a.name as NSString).pathExtension)?.conforms(to:.image) == true
        let label=NoteLinks.label(a.name)
        insertLiteral("\n"+(image ? "!" : "")+"[\(label)](nailong-attachment://\(a.id.uuidString))\n")
    }
    func openAttachment(_ id:UUID) {
        if let a=note.attachments.first(where:{$0.id==id}) { showAttachment(a) }
        else { error="找不到附件，可能已经移除。" }
    }
    func openLinked(_ id:UUID) {
        guard id != note.id else { return }
        guard flush() else { return }
        if let n=store.data.notes.first(where:{$0.id==id && $0.deleted==nil}) { linkedNote=n }
        else { error="关联笔记不存在或已移入回收站。" }
    }
    @discardableResult func checkpoint()->Bool {
        guard flush() else { return false }
        var all=note.history
        all.append(NoteRevision(saved ?? note))
        note.history=Array(all.suffix(30))
        lastRevisionAt=Date()
        return flush()
    }
    func restoreRevision(_ revision:NoteRevision) {
        guard checkpoint() else{return}
        note.title=revision.title;note.body=revision.body;tags=revision.tags.joined(separator:", ")
        cursor=NSRange(location:(note.body as NSString).length,length:0)
        _=flush()
    }
    func toggleTask(_ index:Int){
        var lines=note.body.components(separatedBy:"\n")
        guard lines.indices.contains(index) else{return}
        if let range=lines[index].range(of:#"^\s*- \[ \] "#,options:.regularExpression) {
            let prefix=String(lines[index][range]);lines[index].replaceSubrange(range,with:prefix.replacingOccurrences(of:"[ ]",with:"[x]"))
        } else if let range=lines[index].range(of:#"^\s*- \[[xX]\] "#,options:.regularExpression) {
            let prefix=String(lines[index][range]);lines[index].replaceSubrange(range,with:prefix.replacingOccurrences(of:"[x]",with:"[ ]").replacingOccurrences(of:"[X]",with:"[ ]"))
        }
        note.body=lines.joined(separator:"\n")
    }
    func normalizedDraft() -> Note {
        var draft=note
        var seen=Set<String>()
        draft.tags=tags.components(separatedBy:CharacterSet(charactersIn:",，;；"))
            .map{$0.trimmingCharacters(in:.whitespacesAndNewlines)}.filter{!$0.isEmpty && seen.insert($0).inserted}
        return draft
    }
    func queueSave(){
        guard initialized, pendingRecovery == nil else{return}
        var draft=normalizedDraft()
        draft.modified=Date()
        do { try NoteDraftVault.save(draft);savedStatus="安全草稿已写入 · 保存中" }
        catch {self.error="安全草稿写入失败：\(error.localizedDescription)";savedStatus="保存保护失败"}
        saveTask?.cancel()
        saveTask=Task{@MainActor in
            do{try await Task.sleep(nanoseconds:550_000_000);if !Task.isCancelled{_ = flush()}}
            catch{}
        }
    }
    @discardableResult func flush()->Bool{
        guard initialized, pendingRecovery == nil else{return pendingRecovery == nil}
        var draft=normalizedDraft()
        if let saved{
            var comparison=draft;comparison.modified=saved.modified
            if comparison==saved {NoteDraftVault.remove(draft.id);savedStatus="已保存";return true}
            if let current=store.data.notes.first(where:{$0.id==draft.id}), current != saved {
                draft.modified=Date()
                try? NoteDraftVault.save(draft)
                error="该笔记在其他编辑器中已修改；为保护数据，当前草稿已保留，请关闭后检查恢复草稿。"
                savedStatus="存在版本冲突"
                return false
            }
            if (saved.title != draft.title || saved.body != draft.body || saved.tags != draft.tags),
               lastRevisionAt.map({Date().timeIntervalSince($0) >= 300}) ?? true {
                var history=draft.history
                history.append(NoteRevision(saved))
                draft.history=Array(history.suffix(30))
            }
        } else if draft.title.isEmpty && draft.body.isEmpty && draft.attachments.isEmpty && draft.tags.isEmpty && !draft.favorite && !draft.pinned {
            NoteDraftVault.remove(draft.id);return true
        }
        draft.modified=Date()
        do {
            try NoteDraftVault.save(draft)
            try store.commit{d in
                if let i=d.notes.firstIndex(where:{$0.id==draft.id}){d.notes[i]=draft}else{d.notes.append(draft)}
            }
            if draft.history != (saved?.history ?? []) {lastRevisionAt=Date()}
            saved=draft;if note.history != draft.history {note.history=draft.history}
            NoteDraftVault.remove(draft.id)
            error=nil;savedStatus="已保存";return true
        } catch {
            self.error="保存失败，未覆盖正式数据：\(error.localizedDescription)"
            savedStatus="保存失败 · 请重试或导出草稿"
            return false
        }
    }
    func showAttachment(_ a:Attachment){
        do{
            let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            let url=dir.appendingPathComponent(FileAccess.safeName(a.name))
            try a.data.write(to:url,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication]);previewURL=url
        }catch{self.error=error.localizedDescription}
    }
    func exportNote(_ type:UTType,suffix:String){
        guard flush()else{return}
        let n=saved ?? note
        let data:Data
        if type == .pdf{data=ExportService.notePDF(n)}
        else if suffix=="md"{data=Data(("# "+(n.title.isEmpty ? "无标题" : n.title)+"\n\n"+n.body).utf8)}
        else{data=Data(ExportService.plain(n).utf8)}
        export=ExportItem(name:FileAccess.safeName(n.title.isEmpty ? "无标题" : n.title)+"."+suffix,type:type,data:data)
    }
}
