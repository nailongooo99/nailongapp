import SwiftUI
import UniformTypeIdentifiers

struct StudyTaskRow: View {
    let task: StudyTask
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(task.title).strikethrough(task.status == .completed).foregroundStyle(.primary)
                Spacer()
                if task.priority != .none { Text(task.priority.rawValue).font(.caption.weight(.medium)).foregroundStyle(task.priority == .high ? Color.orange : Color.secondary) }
            }
            HStack(spacing: 8) {
                Text(task.status.rawValue)
                if let date = task.due { Label(date.formatted(date: .abbreviated,time: .shortened), systemImage: "clock") }
                if !task.subtasks.isEmpty { Text("\(task.subtasks.filter(\.done).count)/\(task.subtasks.count)") }
            }.font(.caption).foregroundStyle(.secondary)
        }.padding(.vertical, 3)
    }
}
struct TasksView: View {
    @EnvironmentObject private var store: AppStore
    @State private var search = ""
    @State private var filter = "未完成"
    @State private var edit: StudyTask?
    @State private var delete: StudyTask?
    var body: some View {
        List {
            Picker("筛选", selection: $filter) {
                ForEach(["未完成","全部","已关闭"], id: \.self) {Text($0)}
            }.pickerStyle(.segmented)
            let list = store.data.tasks.filter {
                (filter == "全部" || (filter == "未完成" ? !$0.status.closed : $0.status.closed)) &&
                (search.isEmpty || ($0.title + $0.details + $0.project).localizedCaseInsensitiveContains(search))
            }.sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
            if list.isEmpty { EmptyState(icon: "checklist", title: "没有任务", subtitle: "任务可以只有标题，不必占用日程时间。") }
            ForEach(list) { t in
                HStack {
                    Button { store.perform { $0.setCompleted(t.id) } } label: {
                        Image(systemName: t.status == .completed ? "checkmark.circle.fill" : "circle").font(.title3)
                    }.buttonStyle(.borderless).accessibilityLabel(t.status == .completed ? "重新打开任务" : "完成任务")
                    Button { edit = t } label: { StudyTaskRow(task: t) }.buttonStyle(.plain)
                }.swipeActions { Button(role: .destructive) { delete = t } label: { Label("删除",systemImage:"trash") } }
            }
        }.navigationTitle("任务")
            .searchable(text: $search)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button { edit = StudyTask() } label: { Image(systemName:"plus.circle") } } }
            .sheet(item: $edit) { t in NavigationStack { StudyTaskEditor(task: t) } }
            .confirmationDialog("删除任务？", isPresented: Binding(get:{delete != nil},set:{if !$0 {delete=nil}})) {
                Button("删除",role:.destructive) { if let t=delete { store.perform {$0.removeScheduleItem(t.id)} }; delete=nil }
            }.storeAlert()
    }
}
struct StudyTaskEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State var task: StudyTask
    @State private var sub = ""
    @State private var link = ""
    @State private var reminder = Date().addingTimeInterval(3600)
    @State private var importFiles = false
    @State private var exporting = false
    @State private var attachmentExport: ExportItem?
    var body: some View {
        Form {
            Section("任务") {
                TextField("标题（必填）", text: $task.title)
                TextField("备注",text:$task.details,axis:.vertical)
                Picker("优先级",selection:$task.priority) { ForEach(StudyPriority.allCases){Text($0.rawValue).tag($0)} }
                Picker("状态",selection:$task.status) { ForEach(StudyStatus.allCases){Text($0.rawValue).tag($0)} }
                optionalDate("截止时间", date: $task.due)
                optionalDate("计划执行", date: $task.plannedStart)
                if task.plannedStart != nil { Stepper("计划 \(task.plannedMinutes) 分钟",value:$task.plannedMinutes,in:1...1440) }
                Picker("重复",selection:$task.repetition) { ForEach(StudyRepeat.allCases){Text($0.rawValue).tag($0)} }
                if task.repetition != .never && task.due == nil && task.plannedStart == nil { Text("重复任务需要截止或计划时间。").font(.caption).foregroundStyle(.secondary) }
            }
            Section("关联") {
                Picker("课程",selection:$task.subjectID) {
                    Text("无").tag(Optional<UUID>.none)
                    ForEach(store.data.subjects){Text($0.name).tag(Optional($0.id))}
                }
                Picker("笔记",selection:$task.noteID) {
                    Text("无").tag(Optional<UUID>.none)
                    ForEach(store.data.notes.filter{$0.deleted == nil}){Text($0.title.isEmpty ? "无标题" : $0.title).tag(Optional($0.id))}
                }
                Picker("考试",selection:$task.examID) {
                    Text("无").tag(Optional<UUID>.none)
                    ForEach(store.data.exams){Text($0.title).tag(Optional($0.id))}
                }
                TextField("项目名称（可选）",text:$task.project)
            }
            Section("子任务") {
                ForEach($task.subtasks) { $item in Toggle(isOn:$item.done){TextField("子任务",text:$item.title)} }
                    .onDelete{task.subtasks.remove(atOffsets:$0)}
                HStack {
                    TextField("添加子任务",text:$sub)
                    Button { if !ExtendedDomain.key(sub).isEmpty {task.subtasks.append(StudySubtask(title:sub));sub=""} } label:{Image(systemName:"plus.circle")}
                        .buttonStyle(.borderless)
                }
            }
            Section("多个提醒") {
                ForEach(task.reminders.sorted(), id:\.self) { date in
                    HStack { Text(date.formatted()); Spacer()
                        Button(role:.destructive){task.reminders.removeAll{$0==date}}label:{Image(systemName:"minus.circle")}.buttonStyle(.borderless)
                    }
                }
                DatePicker("提醒时间",selection:$reminder)
                Button("添加提醒",icon:"bell.badge") { if !task.reminders.contains(reminder),task.reminders.count<16{task.reminders.append(reminder)} }
                if !store.data.settings.reminders { Text("请在设置中开启系统通知；任务仍可本地保存。").font(.caption).foregroundStyle(.secondary) }
            }
            Section("附件与网页") {
                ForEach(task.attachments){ a in
                    Button(a.name,icon:"doc"){ do { attachmentExport=ExportItem(name:FileAccess.safeName(a.name),type:UTType(filenameExtension:(a.name as NSString).pathExtension) ?? .data,data:try a.readData()) } catch {store.report(error)} }
                }.onDelete{task.attachments.remove(atOffsets:$0)}
                Button("添加文件",icon:"paperclip"){importFiles=true}
                ForEach(task.links,id:\.self){ value in
                    if let url=URL(string:value){Link(value,destination:url)}
                }.onDelete{task.links.remove(atOffsets:$0)}
                HStack {
                    TextField("https://",text:$link).keyboardType(.URL).textInputAutocapitalization(.never)
                    Button("添加"){if let u=URL(string:link),["http","https"].contains(u.scheme ?? ""),u.host != nil,!task.links.contains(link){task.links.append(link);link=""}}.buttonStyle(.borderless)
                }
            }
            Section("Apple 提醒事项（可选）") {
                Button(task.reminderIdentifier == nil ? "保存并导出到提醒事项" : "保存并更新系统提醒事项",icon:"checklist") {
                    guard save() else {return}
                    exporting=true
                    Task {
                        defer {exporting=false}
                        do {
                            let id=try await AppleReminderBridge.shared.export(task)
                            task.reminderIdentifier=id
                            if save() {store.message="已写入 Apple 提醒事项"}
                        }catch{store.report(error)}
                    }
                }.disabled(exporting)
                Text("手动单向写入/更新，不读取或覆盖系统其他提醒事项。").font(.caption).foregroundStyle(.secondary)
            }
        }.navigationTitle("任务详情")
            .toolbar{ToolbarItem(placement:.confirmationAction){Button("保存"){if save(){dismiss()}}.disabled(exporting)}}
            .fileImporter(isPresented:$importFiles,allowedContentTypes:[.data],allowsMultipleSelection:true){ result in
                do { for u in try result.get() {
                    let a=Attachment(name:u.lastPathComponent,data:try FileAccess.read(u,limit:AttachmentDisk.limit))
                    task.attachments.append(Attachment(file:try AttachmentDisk.externalize(a)))
                }}catch{store.report(error)}
            }.sheet(item:$attachmentExport){ExportSheet(item:$0)}.storeAlert()
    }
    private func optionalDate(_ title:String,date:Binding<Date?>)->some View {
        VStack(alignment:.leading) {
            Toggle(title,isOn:Binding(get:{date.wrappedValue != nil},set:{date.wrappedValue=$0 ? Date() : nil}))
            if date.wrappedValue != nil { DatePicker(title,selection:Binding(get:{date.wrappedValue ?? Date()},set:{date.wrappedValue=$0})).labelsHidden() }
        }
    }
    private func save()->Bool {
        task.title=task.title.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !task.title.isEmpty else {store.message="任务标题不能为空";return false}
        guard task.repetition == .never || task.due != nil || task.plannedStart != nil else {store.message="重复任务需要一个时间锚点";return false}
        task.modified=Date()
        return store.perform { d in
            let old=d.tasks.first(where:{$0.id==task.id})
            if let i=d.tasks.firstIndex(where:{$0.id==task.id}){d.tasks[i]=task}else{d.tasks.append(task)}
            if old?.status != .completed,task.status == .completed,task.spawnedNextID==nil,let next=task.nextOccurrence(){
                if let index=d.tasks.firstIndex(where:{$0.id==task.id}){d.tasks[index].spawnedNextID=next.id}
                task.spawnedNextID=next.id;d.tasks.append(next)
            }
        }
    }
}
struct ExamsView: View {
    @EnvironmentObject private var store:AppStore
    @State private var edit:ExamRecord?
    @State private var deleting:ExamRecord?
    var body:some View {
        List {
            if store.data.exams.isEmpty{EmptyState(icon:"doc.text",title:"暂无考试",subtitle:"记录考试时间、地点与成绩。")}
            ForEach(store.data.exams.sorted{$0.start<$1.start}) { e in
                Button{edit=e}label:{
                    VStack(alignment:.leading,spacing:4){
                        Text(e.title).foregroundStyle(.primary).strikethrough(e.completed)
                        Text(e.start.formatted()+" · "+e.location).font(.caption).foregroundStyle(.secondary)
                        if !e.grade.isEmpty{Text("成绩 "+e.grade).font(.caption)}
                    }
                }.swipeActions{Button(role:.destructive){deleting=e}label:{Label("删除",systemImage:"trash")}}
            }
        }.navigationTitle("考试")
            .toolbar{ToolbarItem(placement:.navigationBarTrailing){Button{edit=ExamRecord()}label:{Image(systemName:"plus.circle")}}}
            .sheet(item:$edit){e in NavigationStack{ExamEditor(exam:e)}}
            .confirmationDialog("删除考试？",isPresented:Binding(get:{deleting != nil},set:{if !$0{deleting=nil}})){
                Button("删除",role:.destructive){if let e=deleting{store.perform{$0.removeScheduleItem(e.id)}};deleting=nil}
            }.storeAlert()
    }
}
struct ExamEditor: View {
    @EnvironmentObject private var store:AppStore
    @Environment(\.dismiss) private var dismiss
    @State var exam:ExamRecord
    var body:some View{
        Form{
            TextField("考试名称",text:$exam.title)
            Toggle("全天",isOn:Binding(get:{exam.allDay ?? false},set:{exam.allDay=$0}))
            DatePicker("开始",selection:$exam.start,displayedComponents:exam.allDay==true ? [.date] : [.date,.hourAndMinute])
            DatePicker("结束",selection:$exam.end,displayedComponents:exam.allDay==true ? [.date] : [.date,.hourAndMinute])
            TextField("地点",text:$exam.location)
            TextField("备注",text:$exam.notes,axis:.vertical)
            Picker("关联课程",selection:$exam.subjectID){
                Text("无").tag(Optional<UUID>.none)
                ForEach(store.data.subjects){Text($0.name).tag(Optional($0.id))}
            }
            TextField("成绩（可选）",text:$exam.grade)
            Toggle("已完成",isOn:$exam.completed)
        }.navigationTitle("考试详情").toolbar{ToolbarItem(placement:.confirmationAction){
            Button("保存"){if store.perform({d in
                if let i=d.exams.firstIndex(where:{$0.id==exam.id}){d.exams[i]=exam}else{d.exams.append(exam)}
            }){dismiss()}}
        }}.storeAlert()
    }
}
struct FocusCenterView: View {
    @EnvironmentObject private var store: AppStore
    @State private var create=false
    var body:some View{
        ScrollView{
            TimelineView(.periodic(from:.now,by:1)){context in
                VStack(alignment:.leading,spacing:16){
                    TimerPanel(now:context.date,onCreate:{create=true})
                    let records=store.data.focusHistory.sorted{$0.start>$1.start}
                    let today=records.filter{SchoolClock.calendar.isDate($0.start,inSameDayAs:context.date)}
                    InfoCard{
                        Label("今日学习时长",systemImage:"chart.bar").font(.headline)
                        Text("\(today.filter{$0.mode != .breakTime}.reduce(0){$0+$1.seconds}/60) 分钟").font(.largeTitle.bold()).foregroundStyle(Color.accentColor)
                        Text("累计 \(records.count) 次计时").font(.caption).foregroundStyle(.secondary)
                    }
                    InfoCard{
                        Text("计时历史").font(.headline)
                        if records.isEmpty{Text("完成一次计时后将在这里保留记录。").foregroundStyle(.secondary)}
                        ForEach(records.prefix(100)){record in
                            HStack{
                                Image(systemName:record.mode.icon).foregroundStyle(Color.accentColor)
                                VStack(alignment:.leading){Text(record.title);Text(record.start.formatted()).font(.caption).foregroundStyle(.secondary)}
                                Spacer();Text("\(record.seconds/60) 分钟").font(.subheadline)
                            }
                        }
                    }
                }.padding(16)
            }
        }.background(Color(uiColor:.systemGroupedBackground)).navigationTitle("专注")
            .sheet(isPresented:$create){NavigationStack{TimerEditor()}}
            .onAppear{store.finishExpiredTimer()}
    }
}
