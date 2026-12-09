import SwiftUI
import UniformTypeIdentifiers
import UIKit
import QuickLook

enum NoteFilter: String, CaseIterable, Identifiable, Hashable {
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
    @State private var pageSize = 50
    @State private var pageIDs:[UUID]?
    @State private var pageTotal=0
    @State private var reloadGeneration=UUID()
    private struct PageRequest:Hashable{
        let filter:NoteFilter;let folder:UUID?;let search:String;let limit:Int;let generation:UUID
    }
    private var pageRequest:PageRequest{PageRequest(filter:filter,folder:folder,search:search,limit:pageSize,generation:reloadGeneration)}
    private var useSQL:Bool{
        search.isEmpty || !store.data.subjects.contains{$0.name.localizedCaseInsensitiveContains(search)}
    }
    private var visibleNotes:[Note]{
        if useSQL,let pageIDs{
            let lookup=Dictionary(uniqueKeysWithValues:store.data.notes.map{($0.id,$0)})
            return pageIDs.compactMap{lookup[$0]}
        }
        return Array(notes.prefix(pageSize))
    }
    private var totalNotes:Int{useSQL && pageIDs != nil ? pageTotal : notes.count}
    var notes:[Note] {
        store.data.notes.filter { n in
            if filter == .trash { guard n.deleted != nil else { return false } }
            else { guard n.deleted == nil else { return false }; if filter == .favorite && !n.favorite { return false } }
            if let folder,filter != .trash,n.folderID != folder {return false}
            if search.isEmpty {return true}
            let course=store.data.subjects.first{$0.id==n.subjectID}?.name ?? store.data.courses.first{$0.id==n.courseID}?.name ?? ""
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
                        ForEach(store.data.folders) { f in Text(ExtendedDomain.folderPath(f,folders:store.data.folders)).tag(Optional(f.id)) }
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
            if visibleNotes.isEmpty {
                EmptyState(icon:filter == .trash ? "trash" : "note.text",title:filter == .trash ? "没有已删除笔记" : "没有笔记",
                           subtitle:filter == .trash ? "删除的笔记将在这里保留，直到手动清空。" : "点击右上角记录你的想法。")
            }
            ForEach(visibleNotes) { note in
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
            if totalNotes > pageSize {
                Button("加载更多（\(totalNotes-pageSize) 篇）"){pageSize += 50}
            }
        }.navigationTitle("笔记")
            .onChange(of:search){_ in pageSize=50;pageIDs=nil}
            .onChange(of:filter){_ in pageSize=50;pageIDs=nil}
            .onChange(of:folder){_ in pageSize=50;pageIDs=nil}
            .onChange(of:store.data.notes){_ in reloadGeneration=UUID()}
            .task(id:pageRequest){
                guard useSQL else{pageIDs=nil;return}
                let requested=pageRequest
                do{
                    let page=try await store.notePage(search:requested.search,folder:requested.folder,filter:requested.filter.rawValue,limit:requested.limit)
                    guard !Task.isCancelled,pageRequest==requested else{return}
                    pageIDs=page.ids;pageTotal=page.total
                }catch{pageIDs=nil}
            }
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
    @State private var parentID:UUID?
    @State private var rename:NoteFolder?
    @State private var delete:NoteFolder?
    var body:some View {
        List {
            Section("新建文件夹") {
                TextField("名称",text:$newName)
                Picker("父级文件夹",selection:$parentID){
                    Text("根目录").tag(Optional<UUID>.none)
                    ForEach(store.data.folders){f in Text(ExtendedDomain.folderPath(f,folders:store.data.folders)).tag(Optional(f.id))}
                }
                Button("创建", icon: "plus"){
                    let name=newName.trimmingCharacters(in:.whitespacesAndNewlines)
                    if !name.isEmpty,store.perform({$0.folders.append(NoteFolder(name:name,parentID:parentID))}){newName=""}
                }.disabled(newName.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
            Section("文件夹") {
                ForEach(store.data.folders){ f in
                    HStack {
                        Label(ExtendedDomain.folderPath(f,folders:store.data.folders),systemImage:"folder")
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
                    if let f=delete{store.perform{d in d.folders.removeAll{$0.id==f.id};for i in d.folders.indices where d.folders[i].parentID==f.id{d.folders[i].parentID=f.parentID};for i in d.notes.indices where d.notes[i].folderID==f.id{d.notes[i].folderID=nil}}}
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
        Form{
            TextField("名称",text:$folder.name)
            Picker("父级",selection:$folder.parentID){
                Text("根目录").tag(Optional<UUID>.none)
                ForEach(store.data.folders.filter{$0.id != folder.id}){f in Text(ExtendedDomain.folderPath(f,folders:store.data.folders)).tag(Optional(f.id))}
            }
        }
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
    @State private var savingInBackground=false
    @State private var saveAgain=false
    @State private var outline=false
    @State private var findReplace=false
    @State private var drawing=false
    @State private var drawingFile: Attachment?
    @State private var recording=false
    @State private var bookmark=false
    @State private var pdf:Attachment?
    @State private var undoStack:[String]=[]
    @State private var redoStack:[String]=[]
    @State private var priorBody=""
    @State private var skipUndo=false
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
                            Button("大纲",icon:"list.bullet.indent"){outline=true}
                            Button("查找替换",icon:"magnifyingglass"){findReplace=true}
                            Button("撤销",icon:"arrow.uturn.backward"){undoBody()}.disabled(undoStack.isEmpty)
                            Button("重做",icon:"arrow.uturn.forward"){redoBody()}.disabled(redoStack.isEmpty)
                            Button("手写",icon:"pencil.tip"){drawing=true}
                            Button("录音",icon:"mic"){recording=true}
                            Button("网页收藏",icon:"link.badge.plus"){bookmark=true}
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
                    ForEach(store.data.folders){f in Text(ExtendedDomain.folderPath(f,folders:store.data.folders)).tag(Optional(f.id))}
                }
                Picker("关联课程",selection:Binding(get:{note.subjectID ?? store.data.subjectForRule(note.courseID)},set:{id in
                    note.subjectID=id;note.courseID=nil
                })){
                    Text("不关联").tag(Optional<UUID>.none)
                    ForEach(store.data.subjects){s in Text(s.name).tag(Optional(s.id))}
                }
                TextField("标签（逗号分隔）",text:$tags).textInputAutocapitalization(.never)
                Divider()
                HStack{Text("附件").font(.headline);Spacer();Button{attachmentPicker=true}label:{Label("添加",systemImage:"paperclip")}}
                if note.attachments.isEmpty{Text("可添加图片、PDF 与普通文件（每个不超过 100 MB）").font(.footnote).foregroundStyle(.secondary)}
                ForEach(note.attachments){a in
                    HStack {
                        Image(systemName:"doc").foregroundStyle(Color.accentColor)
                        VStack(alignment:.leading){
                            Text(a.name).lineLimit(2)
                            Text(ByteCountFormatter.string(fromByteCount:Int64(a.byteCount),countStyle:.file)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Menu{
                            Button("预览", icon: "eye"){showAttachment(a)}
                            if UTType(filenameExtension:(a.name as NSString).pathExtension)?.conforms(to:.image) == true {
                                Button("识别图片文字",icon:"text.viewfinder"){recognize(a)}
                            }
                            if (a.name as NSString).pathExtension.lowercased() == "pdf" {
                                Button("阅读与批注",icon:"highlighter"){pdf=a}
                            }
                            if a.name.hasSuffix(".drawing") {Button("继续手写",icon:"pencil.tip"){drawingFile=a;drawing=true}}
                            Button("插入正文",icon:"paperclip"){insertAttachment(a)}
                            Button("导出", icon: "square.and.arrow.up"){
                                do{export=ExportItem(name:FileAccess.safeName(a.name),type:UTType(filenameExtension:(a.name as NSString).pathExtension) ?? .data,data:try a.readData())}
                                catch{self.error=error.localizedDescription}
                            }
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
                    if let draft=NoteDraftVault.all().first(where:{$0.id==note.id}), draft != saved {
                        if let saved {note=saved;tags=saved.tags.joined(separator:", ")}
                        pendingRecovery=draft
                    }
                    priorBody=note.body
                    initialized=true
                    cursor=NSRange(location:(note.body as NSString).length,length:0)
                }
            }
            .onChange(of:note){_ in queueSave()}
            .onChange(of:note.body){body in
                if !skipUndo && body != priorBody{undoStack=Array((undoStack+[priorBody]).suffix(100));redoStack=[]}
                priorBody=body;skipUndo=false
            }
            .onChange(of:tags){_ in queueSave()}
            .onChange(of:phase){p in if p != .active{_ = flush()}}
            .onDisappear{saveTask?.cancel();_ = flush()}
            .fileImporter(isPresented:$attachmentPicker,allowedContentTypes:[.data],allowsMultipleSelection:true){result in
                do {
                    let urls=try result.get()
                    Task {
                        do {
                            let list = try await Task.detached(priority:.utility) {
                                try urls.map { url -> Attachment in
                                    let a=Attachment(name:url.lastPathComponent,data:try FileAccess.read(url,limit:AttachmentDisk.limit))
                                    return Attachment(file:try AttachmentDisk.externalize(a))
                                }
                            }.value
                            note.attachments += list
                            for a in list {insertAttachment(a)}
                        }catch{self.error=error.localizedDescription}
                    }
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
                        Text("保留最近 30 个版本。新版历史保留附件引用；迁移前的旧版本不含附件记录。").font(.footnote).foregroundStyle(.secondary)
                    }.navigationTitle("版本历史").toolbar {
                        ToolbarItem(placement:.cancellationAction){Button("关闭"){showHistory=false}}
                    }.sheet(item:$revisionToRestore){revision in
                        NavigationStack{
                            VersionCompareView(title:"版本对比",leftTitle:"当前",left:note.body,rightTitle:"历史",right:revision.body,
                                leftAttachments:note.attachments.count,rightAttachments:revision.attachments?.count,
                                acceptTitle:"恢复历史版本",onAccept:{restoreRevision(revision);revisionToRestore=nil;showHistory=false},
                                onCancel:{revisionToRestore=nil})
                        }
                    }
                }
            }
            .sheet(item:$pendingRecovery){draft in
                NavigationStack {
                    VersionCompareView(title:"恢复草稿",leftTitle:"数据库版本",left:saved?.body ?? "",rightTitle:"安全草稿",right:draft.body,
                        leftAttachments:saved?.attachments.count ?? 0,rightAttachments:draft.attachments.count,
                        acceptTitle:"采用草稿",onAccept:{
                            note=draft;tags=draft.tags.joined(separator:", ");pendingRecovery=nil;queueSave()
                        },onCancel:{
                            NoteDraftVault.remove(draft.id)
                            if let saved{note=saved;tags=saved.tags.joined(separator:", ")}
                            else{note=Note(id:draft.id)}
                            pendingRecovery=nil
                        })
                }.interactiveDismissDisabled()
            }
            .sheet(isPresented:$outline){
                NavigationStack{
                    OutlineView(bodyText:note.body){range in mode="编辑";cursor=range;outline=false}
                }
            }
            .sheet(isPresented:$findReplace){NavigationStack{FindReplaceView(text:$note.body,selection:$cursor,onJump:{mode="编辑";findReplace=false})}}
            .sheet(isPresented:$bookmark){NavigationStack{BookmarkEditor{title,url in insertLiteral("\n[\(NoteLinks.label(title))](\(url))\n")}}}
            .sheet(isPresented:$drawing,onDismiss:{drawingFile=nil}){
                NavigationStack{
                    NativeDrawingEditor(initial:drawingFile?.data){data in
                        let a=Attachment(name:"手写-\(UUID().uuidString.prefix(8)).drawing",data:data)
                        note.attachments.append(a);insertAttachment(a)
                    }
                }
            }
            .sheet(isPresented:$recording){NavigationStack{NativeAudioEditor{a in note.attachments.append(a);insertAttachment(a)}}}
            .sheet(item:$pdf){a in
                NavigationStack{
                    NativePDFEditor(attachment:a){data in
                        let updated=Attachment(name:a.name,data:data)
                        note.attachments.removeAll{$0.id==a.id};note.attachments.append(updated)
                        note.body=note.body.replacingOccurrences(of:a.id.uuidString,with:updated.id.uuidString)
                    }
                }
            }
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
        if let attachments=revision.attachments{note.attachments=attachments}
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
        if savingInBackground{saveAgain=true;return}
        saveTask?.cancel()
        savedStatus="等待自动保存"
        saveTask=Task{@MainActor in
            do {
                try await Task.sleep(nanoseconds:350_000_000)
                guard !Task.isCancelled else{return}
                await autosave()
            }catch{}
        }
    }
    func autosave() async {
        guard !savingInBackground,pendingRecovery==nil else{return}
        var draft=normalizedDraft()
        if let saved {
            var compare=draft;compare.modified=saved.modified
            if compare==saved {savedStatus="已保存";return}
            if saved != store.data.notes.first(where:{$0.id==saved.id}){
                draft.modified=Date()
                try? await NoteDraftVault.saveAsync(draft)
                error="存在版本冲突，安全草稿已保留。关闭后可比较两份内容。"
                savedStatus="存在版本冲突";return
            }
            if saved.attachments != draft.attachments || ((saved.title != draft.title || saved.body != draft.body || saved.tags != draft.tags) &&
               (lastRevisionAt.map({Date().timeIntervalSince($0)>=300}) ?? true)) {
                draft.history=Array((draft.history+[NoteRevision(saved)]).suffix(30))
            }
        } else if draft.title.isEmpty && draft.body.isEmpty && draft.attachments.isEmpty && draft.tags.isEmpty && !draft.favorite && !draft.pinned {return}
        draft.modified=Date()
        savingInBackground=true
        savedStatus="后台保存中"
        defer {
            savingInBackground=false
            if saveAgain{saveAgain=false;queueSave()}
        }
        do {
            try await NoteDraftVault.saveAsync(draft)
            let result=try await store.saveNoteInBackground(draft,expected:saved)
            if result.history != (saved?.history ?? []) {lastRevisionAt=Date()}
            saved=result
            // Do not overwrite text or attachments typed while the save was running.
            if note.history != result.history {note.history=result.history}
            NoteDraftVault.remove(draft.id,matching:draft.modified)
            error=nil;savedStatus="已保存"
        }catch{
            self.error="自动保存失败，草稿保留：\(error.localizedDescription)"
            savedStatus="保存失败 · 请重试"
        }
    }
    @discardableResult func flush()->Bool{
        guard initialized, pendingRecovery == nil else{return pendingRecovery == nil}
        var draft=normalizedDraft()
        if savingInBackground {
            draft.modified=Date()
            try? NoteDraftVault.save(draft)
            saveAgain=true
            return false
        }
        saveTask?.cancel()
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
            if saved.attachments != draft.attachments || ((saved.title != draft.title || saved.body != draft.body || saved.tags != draft.tags) &&
               (lastRevisionAt.map({Date().timeIntervalSince($0) >= 300}) ?? true)) {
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
            saved=store.data.notes.first{$0.id==draft.id} ?? draft;if note.history != draft.history {note.history=draft.history}
            NoteDraftVault.remove(draft.id)
            error=nil;savedStatus="已保存";return true
        } catch {
            self.error="保存失败，未覆盖正式数据：\(error.localizedDescription)"
            savedStatus="保存失败 · 请重试或导出草稿"
            return false
        }
    }
    func undoBody(){
        guard let prior=undoStack.popLast() else{return}
        redoStack.append(note.body);skipUndo=true;note.body=prior
    }
    func redoBody(){
        guard let next=redoStack.popLast() else{return}
        undoStack.append(note.body);skipUndo=true;note.body=next
    }
    func recognize(_ a:Attachment){
        Task {
            do {
                let text=try await NativeOCR.recognize(a)
                if text.isEmpty{error="未识别到文字"}else{insertLiteral("\n"+text+"\n")}
            }catch{self.error=error.localizedDescription}
        }
    }
    func showAttachment(_ a:Attachment){
        do{
            let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            let url=dir.appendingPathComponent(FileAccess.safeName(a.name))
            try a.readData().write(to:url,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication]);previewURL=url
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
