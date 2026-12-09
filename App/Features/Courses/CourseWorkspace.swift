import SwiftUI

struct CourseCentersView: View {
    @EnvironmentObject private var store:AppStore
    @State private var search=""
    var body:some View {
        List {
            ForEach(store.data.semesters) { term in
                Section(term.name) {
                    let subjects=store.data.subjects.filter{$0.semesterID==term.id && (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search))}
                    if subjects.isEmpty{Text("暂无课程主档").foregroundStyle(.secondary)}
                    ForEach(subjects){subject in
                        NavigationLink{CourseWorkspace(subjectID:subject.id)}label:{
                            HStack{
                                RoundedRectangle(cornerRadius:4).fill(Color(hex:subject.color)).frame(width:5,height:38)
                                VStack(alignment:.leading,spacing:4){
                                    Text(subject.name).font(.headline)
                                    Text("\(store.data.courses.filter{$0.subjectID==subject.id}.count) 个课次规则 · \(store.data.notes(for:subject.id).count) 篇笔记").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            let archived=store.data.subjects.filter{s in !store.data.semesters.contains{$0.id==s.semesterID}}
            if !archived.isEmpty{
                Section("已归档课程"){ForEach(archived){s in NavigationLink(s.name){CourseWorkspace(subjectID:s.id)}}}
            }
        }.navigationTitle("课程管理中心").searchable(text:$search)
    }
}
struct CourseWorkspace: View {
    @EnvironmentObject private var store:AppStore
    let subjectID:UUID
    @State private var note:Note?
    @State private var task:StudyTask?
    @State private var exam:ExamRecord?
    @State private var master:CourseSubject?
    var body:some View{
        List{
            if let subject=store.data.subjects.first(where:{$0.id==subjectID}){
                Section{
                    VStack(alignment:.leading,spacing:8){
                        Text(subject.name).font(.largeTitle.bold())
                        if !subject.teacher.isEmpty{Label(subject.teacher,systemImage:"person")}
                        if !subject.notes.isEmpty{Text(subject.notes).foregroundStyle(.secondary)}
                        LabeledContent("课程成绩",value:subject.grade ?? "未记录")
                        let seconds=store.data.focusHistory.filter{$0.subjectID==subjectID && $0.mode != .breakTime}.reduce(0){$0+$1.seconds}
                        LabeledContent("学习时间",value:"\(seconds/60) 分钟")
                        Button("编辑课程主档",icon:"pencil"){master=subject}
                    }.padding(.vertical,8)
                }
                Section("课次规则"){
                    if let term=store.data.semesters.first(where:{$0.id==subject.semesterID}){
                        ForEach(store.data.courses.filter{$0.subjectID==subjectID}){rule in
                            NavigationLink{CourseEditor(course:rule,semester:term)}label:{
                                VStack(alignment:.leading){
                                    Text(rule.extraOnly==true ? "额外加课" : "\(NLFormat.weekdays[rule.weekday-1]) · 第 \(rule.startPeriod)–\(rule.endPeriod) 节")
                                    Text(rule.location+" · "+rule.teacher).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        NavigationLink{CourseEditor(course:Course(semesterID:term.id,name:subject.name,teacher:subject.teacher,color:subject.color,subjectID:subject.id),semester:term)}label:{Label("添加课次规则",systemImage:"plus")}
                    }else{Text("学期已归档；历史资料仍保留。").foregroundStyle(.secondary)}
                }
                Section("笔记与资料"){
                    ForEach(store.data.notes(for:subjectID)){n in
                        NavigationLink{NoteEditor(note:n,presented:false)}label:{Label(n.title.isEmpty ? "无标题":n.title,systemImage:"note.text")}
                    }
                    Button("新建关联笔记",icon:"square.and.pencil"){note=Note(subjectID:subjectID)}
                }
                Section("任务"){
                    ForEach(store.data.tasks.filter{$0.subjectID==subjectID}){t in NavigationLink{StudyTaskEditor(task:t)}label:{StudyTaskRow(task:t)}}
                    Button("添加任务",icon:"plus.circle"){task=StudyTask(subjectID:subjectID)}
                }
                Section("考试"){
                    ForEach(store.data.exams.filter{$0.subjectID==subjectID}){e in NavigationLink{ExamEditor(exam:e)}label:{VStack(alignment:.leading){Text(e.title);Text(e.start.formatted()).font(.caption).foregroundStyle(.secondary)}}}
                    Button("添加考试",icon:"plus.circle"){exam=ExamRecord(subjectID:subjectID)}
                }
            }else{Text("课程主档不存在")}
        }.navigationTitle("课程主页").navigationBarTitleDisplayMode(.inline)
            .sheet(item:$note){n in NavigationStack{NoteEditor(note:n)}}
            .sheet(item:$task){t in NavigationStack{StudyTaskEditor(task:t)}}
            .sheet(item:$exam){e in NavigationStack{ExamEditor(exam:e)}}
            .sheet(item:$master){s in NavigationStack{CourseMasterEditor(subject:s)}}.storeAlert()
    }
}
struct CourseMasterEditor:View{
    @EnvironmentObject private var store:AppStore
    @Environment(\.dismiss) private var dismiss
    @State var subject:CourseSubject
    var body:some View{
        Form{
            TextField("课程名称",text:$subject.name)
            TextField("教师",text:$subject.teacher)
            TextField("课程说明",text:$subject.notes,axis:.vertical)
            TextField("课程成绩",text:Binding(get:{subject.grade ?? ""},set:{subject.grade=$0.isEmpty ? nil:$0}))
        }.navigationTitle("课程主档").toolbar{ToolbarItem(placement:.confirmationAction){
            Button("保存"){
                if store.perform({d in
                    if let i=d.subjects.firstIndex(where:{$0.id==subject.id}){d.subjects[i]=subject}
                    for i in d.courses.indices where d.courses[i].subjectID==subject.id{d.courses[i].name=subject.name}
                }){dismiss()}
            }
        }}.storeAlert()
    }
}
