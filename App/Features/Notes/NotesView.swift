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
            .sheet(item:$create){ n in NavigationStack { NoteEditor(note:n) } }
            .sheet(isPresented:$folders){NavigationStack{FolderManager()}}
            .alert("永久删除笔记？",isPresented:Binding(get:{delete != nil},set:{if !$0 {delete=nil}})) {
                Button("永久删除", icon: "trash", role:.destructive) {if let n=delete{store.perform{$0.notes.removeAll{$0.id==n.id}}};delete=nil}
                Button("取消", icon: "xmark", role:.cancel){delete=nil}
            } message:{Text("笔记和所有附件将永久删除。")}
    }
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
    @State private var preview=false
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
                HStack{
                    Button(preview ? "编辑正文" : "预览 Markdown", icon: preview ? "pencil" : "eye"){preview.toggle()}.buttonStyle(.bordered)
                    Spacer()
                    if !preview{
                        Menu{
                            Button("标题", icon: "textformat.size"){insert("\n## 标题\n")}
                            Button("粗体", icon: "bold"){insert("**粗体文字**")}
                            Button("斜体", icon: "italic"){insert("*斜体文字*")}
                            Button("无序列表", icon: "list.bullet"){insert("\n- 列表项\n")}
                            Button("待办清单", icon: "checklist"){insert("\n- [ ] 待办事项\n")}
                            Button("代码块", icon: "chevron.left.forwardslash.chevron.right"){insert("\n```\n代码\n```\n")}
                        }label:{Label("格式",systemImage:"textformat")}
                    }
                }
                if preview {
                    if note.body.isEmpty { Text("暂无正文").foregroundStyle(.secondary).frame(minHeight:180) }
                    else { MarkdownPreview(text:note.body, onToggle:{index in toggleTask(index)}) }
                }else{
                    ZStack(alignment:.topLeading) {
                        if note.body.isEmpty {Text("记录一些值得记住的事情…").foregroundStyle(.tertiary).padding(.top,8).padding(.leading,5).allowsHitTesting(false)}
                        TextEditor(text:$note.body).frame(minHeight:300).scrollContentBackground(.hidden)
                    }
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
                if presented {ToolbarItem(placement:.cancellationAction){Button("关闭", icon: "xmark"){if flush(){dismiss()}}}}
                ToolbarItem(placement:.navigationBarTrailing){
                    Menu{
                        Button("保存", icon: "checkmark"){_ = flush()}
                        Button("导出 Markdown", icon: "doc.plaintext"){exportNote(.plainText,suffix:"md")}
                        Button("导出 TXT", icon: "doc.text"){exportNote(.plainText,suffix:"txt")}
                        Button("导出 PDF", icon: "doc.richtext"){exportNote(.pdf,suffix:"pdf")}
                    }label:{Image(systemName:"ellipsis.circle")}
                }
            }
            .onAppear{
                if !initialized{tags=note.tags.joined(separator:", ");saved=store.data.notes.first{$0.id==note.id};initialized=true}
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
                }catch{self.error=error.localizedDescription}
            }
            .sheet(item:$export){item in ExportSheet(item:item)}
            .quickLookPreview($previewURL)
            .storeAlert()
    }
    func insert(_ snippet:String){note.body += snippet}
    func toggleTask(_ index:Int){
        var lines=note.body.components(separatedBy:"\n")
        guard lines.indices.contains(index) else{return}
        if lines[index].hasPrefix("- [ ] "){lines[index]=lines[index].replacingOccurrences(of:"- [ ] ",with:"- [x] ",range:lines[index].startIndex..<lines[index].index(lines[index].startIndex,offsetBy:6))}
        else if lines[index].hasPrefix("- [x] "){lines[index]=lines[index].replacingOccurrences(of:"- [x] ",with:"- [ ] ",range:lines[index].startIndex..<lines[index].index(lines[index].startIndex,offsetBy:6))}
        note.body=lines.joined(separator:"\n")
    }
    func queueSave(){
        guard initialized else{return}
        saveTask?.cancel()
        saveTask=Task{@MainActor in
            do{try await Task.sleep(nanoseconds:450_000_000);if !Task.isCancelled{_ = flush()}}
            catch{}
        }
    }
    @discardableResult func flush()->Bool{
        guard initialized else{return true}
        var draft=note
        var seen=Set<String>()
        draft.tags=tags.components(separatedBy:CharacterSet(charactersIn:",，;；"))
            .map{$0.trimmingCharacters(in:.whitespacesAndNewlines)}.filter{!$0.isEmpty && seen.insert($0).inserted}
        if let saved{
            var comparison=draft;comparison.modified=saved.modified
            if comparison==saved {return true}
        }else if draft.title.isEmpty && draft.body.isEmpty && draft.attachments.isEmpty && draft.tags.isEmpty && !draft.favorite && !draft.pinned{return true}
        draft.modified=Date()
        do{
            try store.commit{d in
                if let i=d.notes.firstIndex(where:{$0.id==draft.id}){d.notes[i]=draft}else{d.notes.append(draft)}
            }
            saved=draft;error=nil;return true
        }catch{self.error=error.localizedDescription;return false}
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
struct MarkdownPreview:View {
    let text:String
    var onToggle:(Int)->Void
    var lines:[String]{text.components(separatedBy:"\n")}
    var body:some View {
        VStack(alignment:.leading,spacing:9){
            ForEach(Array(lines.enumerated()),id:\.offset){i,line in
                if line.hasPrefix("- [ ] ") || line.hasPrefix("- [x] "){
                    Button{onToggle(i)}label:{
                        HStack(alignment:.top){Image(systemName:line.hasPrefix("- [x] ") ? "checkmark.circle.fill" : "circle").foregroundStyle(Color.accentColor);Text(String(line.dropFirst(6))).strikethrough(line.hasPrefix("- [x] ")).foregroundStyle(.primary)}
                    }.buttonStyle(.plain)
                }else if line.hasPrefix("### "){Text(String(line.dropFirst(4))).font(.headline)}
                else if line.hasPrefix("## "){Text(String(line.dropFirst(3))).font(.title3.bold())}
                else if line.hasPrefix("# "){Text(String(line.dropFirst(2))).font(.title2.bold())}
                else if line.hasPrefix("- "){HStack(alignment:.top){Text("•");inline(String(line.dropFirst(2)))}}
                else if line.hasPrefix("```"){Text(line).font(.caption.monospaced()).foregroundStyle(.secondary)}
                else{inline(line.isEmpty ? " " : line)}
            }
        }.frame(maxWidth:.infinity,alignment:.leading).textSelection(.enabled)
    }
    func inline(_ s:String)->Text{
        // Inline Markdown only; links are rendered as text, never fetched automatically.
        var attr=(try? AttributedString(markdown:s,options:.init(interpretedSyntax:.inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
        attr.link = nil
        return Text(attr)
    }
}
