import SwiftUI

struct SemesterEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State var term: Semester
    @State private var newHoliday = Date()
    var body: some View {
        Form {
            Section("学期信息") {
                TextField("学期名称", text: $term.name)
                DatePicker("第一教学周起始日期", selection: dateBinding(\.startDate), displayedComponents: .date)
                DatePicker("结束日期", selection: dateBinding(\.endDate), displayedComponents: .date)
                LabeledContent("教学周数", value: "\(term.weekCount)")
                Text("第一周从起始日期所在的周一计算；起始日期前不生成课程。").font(.footnote).foregroundStyle(.secondary)
            }
            Section("课表时间") {
                NavigationLink { PeriodEditor(periods: $term.periods) } label: { Label("设置节数与时间", systemImage: "clock") }
                LabeledContent("每日节数", value: "\(term.periods.count)")
            }
            Section("节假日 / 停课日期") {
                DatePicker("日期", selection: $newHoliday, displayedComponents: .date)
                Button("加入停课日期", icon: "calendar.badge.minus") {
                    let key = SchoolClock.day(newHoliday)
                    if term.contains(newHoliday), !term.holidays.contains(key) { term.holidays.append(key); term.holidays.sort() }
                    else { store.message = "日期必须在学期内且不能重复" }
                }
                ForEach(term.holidays, id: \.self) { day in
                    HStack {
                        Text(day)
                        Spacer()
                        Button(role: .destructive) { term.holidays.removeAll { $0 == day } } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
                    }
                }
                Text("特殊补课可在课程详情中单独指定日期，覆盖停课规则。").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("学期")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("取消", icon: "xmark") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存", icon: "checkmark") { if store.saveTerm(term) { dismiss() } }
            }
        }
        .storeAlert()
    }
    func dateBinding(_ key: WritableKeyPath<Semester,String>) -> Binding<Date> {
        Binding(get: { SchoolClock.parse(term[keyPath:key]) ?? Date() },
                set: { term[keyPath:key] = SchoolClock.day($0) })
    }
}
struct PeriodEditor: View {
    @Binding var periods: [Period]
    var body: some View {
        Form {
            Section {
                Stepper("每日 \(periods.count) 节", value: Binding(get: { periods.count }, set: resize), in: 1...24)
                Button("恢复默认节次", icon: "arrow.counterclockwise") { periods = Period.standard }
            }
            Section("各节时间") {
                ForEach(periods.indices, id: \.self) { i in
                    VStack(alignment: .leading) {
                        Text("第 \(i+1) 节").font(.headline)
                        DatePicker("上课", selection: timeBinding(i,\.start), displayedComponents: .hourAndMinute)
                        DatePicker("下课", selection: timeBinding(i,\.end), displayedComponents: .hourAndMinute)
                    }
                }
            }
            Section { Text("保存学期时会检查时间是否重叠，并验证已有课程的节次和周次。").font(.footnote).foregroundStyle(.secondary) }
        }.navigationTitle("课表设置").navigationBarTitleDisplayMode(.inline)
    }
    func resize(_ count: Int) {
        if count < periods.count { periods = Array(periods.prefix(count)); return }
        while periods.count < count {
            let end = SchoolClock.minutes(periods.last?.end ?? "07:50") ?? 470
            let start = min(1438, end+5)
            let finish = min(1439,start+40)
            periods.append(.init(number:periods.count+1,start:SchoolClock.time(start),end:SchoolClock.time(finish)))
        }
    }
    func timeBinding(_ i: Int, _ key: WritableKeyPath<Period,String>) -> Binding<Date> {
        Binding(get: { periods.indices.contains(i) ? SchoolClock.at(Date(),periods[i][keyPath:key]) ?? Date() : Date() },
                set: { if periods.indices.contains(i) { periods[i][keyPath:key] = NLFormat.time($0) } })
    }
}
struct CourseEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State var course: Course
    let semester: Semester
    @State private var conflictCount = 0
    @State private var showConflict = false
    var body: some View {
        Form {
            Section("课程信息") {
                TextField("课程名称", text: $course.name)
                TextField("任课教师", text: $course.teacher)
                TextField("上课地点", text: $course.location)
                HexPicker(hex: $course.color)
                TextField("备注", text: $course.notes, axis: .vertical).lineLimit(2...6)
            }
            if course.extraOnly == true {
                Section("课次类型"){Text("仅额外加课 · 在加课记录中安排日期与节次。").foregroundStyle(.secondary)}
            } else {
            Section("时间安排") {
                Picker("星期", selection: $course.weekday) {
                    ForEach(1...7,id:\.self) { Text(NLFormat.weekdays[$0-1]).tag($0) }
                }
                Picker("开始节次", selection: $course.startPeriod) {
                    ForEach(semester.periods) { p in Text("第 \(p.number) 节 · \(p.start)").tag(p.number) }
                }
                Picker("结束节次", selection: $course.endPeriod) {
                    ForEach(semester.periods.filter { $0.number >= course.startPeriod }) { p in
                        Text("第 \(p.number) 节 · \(p.end)").tag(p.number)
                    }
                }.onChange(of: course.startPeriod) { n in if course.endPeriod < n { course.endPeriod = n } }
            }
            Section("教学周") {
                HStack {
                    Button("全选", icon: "checkmark.circle") { course.weeks = Array(1...max(1,semester.weekCount)) }
                    Spacer()
                    Button("单周", icon: "1.circle") { course.weeks = Array(1...max(1,semester.weekCount)).filter { $0 % 2 == 1 } }
                    Spacer()
                    Button("双周", icon: "2.circle") { course.weeks = Array(1...max(1,semester.weekCount)).filter { $0 % 2 == 0 } }
                    Spacer()
                    Button("清空", icon: "eraser") { course.weeks = [] }
                }.buttonStyle(.borderless)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(),spacing:6),count:6),spacing:8) {
                    ForEach(1...max(1,semester.weekCount),id:\.self) { week in
                        Button {
                            if course.weeks.contains(week) { course.weeks.removeAll { $0 == week } }
                            else { course.weeks.append(week); course.weeks.sort() }
                        } label: {
                            Text("\(week)").font(.subheadline.weight(.medium))
                                .frame(maxWidth:.infinity).padding(.vertical,9)
                                .background(course.weeks.contains(week) ? Color.accentColor : Color.secondary.opacity(0.1),in:RoundedRectangle(cornerRadius:8))
                                .foregroundStyle(course.weeks.contains(week) ? Color.white : Color.primary)
                        }.buttonStyle(.plain).accessibilityAddTraits(course.weeks.contains(week) ? .isSelected : [])
                    }
                }
            }
            }
        }.navigationTitle("编辑课程").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消", icon: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("保存", icon: "checkmark") { validate() } }
            }
            .confirmationDialog("检测到 \(conflictCount) 处课程冲突", isPresented: $showConflict, titleVisibility: .visible) {
                Button("仍然保存", icon: "checkmark") { save() }
                Button("返回编辑", icon: "pencil", role:.cancel) {}
            } message: { Text("冲突课程会继续显示，请确认是否为实际并行安排。") }
            .storeAlert()
    }
    func validate() {
        do {
            try NLValidate.course(course,semester)
            var trial = store.data
            trial.courses.removeAll { $0.id == course.id }
            trial.courses.append(course)
            try NLValidate.data(trial)
            conflictCount = ScheduleEngine.conflicts(trial,semester:semester).filter { $0.0.courseID == course.id || $0.1.courseID == course.id }.count
            if conflictCount > 0 { showConflict = true } else { save() }
        } catch { store.report(error) }
    }
    func save() { if store.saveCourse(course) { dismiss() } }
}
struct EventEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State var event: PersonalEvent
    var body: some View {
        Form {
            Section("事项") {
                TextField("标题",text:$event.title)
                Picker("类型",selection:$event.kind) {
                    ForEach(["个人日程","作业","考试","待办","其他"],id:\.self) { Text($0).tag($0) }
                }
                TextField("地点",text:$event.location)
                Picker("关联课程",selection:$event.courseID) {
                    Text("不关联").tag(Optional<UUID>.none)
                    ForEach(store.data.semesters){s in
                        Section(s.name){ForEach(store.data.courses.filter{$0.semesterID==s.id}){c in Text(c.name).tag(Optional(c.id))}}
                    }
                }
                TextField("备注",text:$event.notes,axis:.vertical).lineLimit(3...8)
                Toggle("已完成",isOn:$event.done)
            }
            Section("时间") {
                Toggle("全天",isOn:$event.allDay).onChange(of:event.allDay) { allDay in
                    if allDay {
                        event.start = SchoolClock.calendar.startOfDay(for:event.start)
                        event.end = max(SchoolClock.add(1,event.start),SchoolClock.calendar.startOfDay(for:event.end))
                    }
                }
                DatePicker("开始",selection:$event.start,displayedComponents:event.allDay ? [.date] : [.date,.hourAndMinute])
                DatePicker(event.allDay ? "结束日期（不含）" : "结束",selection:$event.end,displayedComponents:event.allDay ? [.date] : [.date,.hourAndMinute])
                HexPicker(hex:$event.color)
            }
        }.navigationTitle("个人日程").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消", icon: "xmark") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button("保存", icon: "checkmark") {
                        if event.allDay { event.start = SchoolClock.calendar.startOfDay(for:event.start); event.end = SchoolClock.calendar.startOfDay(for:event.end) }
                        if store.saveEvent(event) { dismiss() }
                    }
                }
            }.storeAlert()
    }
}
struct ChangeEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let course: Course
    let term: Semester
    @State var change: CourseChange
    var body: some View {
        Form {
            Section {
                LabeledContent("课程",value:course.name)
                LabeledContent("原定日期",value:change.originalDate)
                Toggle("本次停课",isOn:$change.cancelled)
            }
            if !change.cancelled {
                Section("调课（替换原课次）") {
                    DatePicker("新日期",selection:Binding(get:{SchoolClock.parse(change.newDate) ?? Date()},set:{change.newDate=SchoolClock.day($0)}),displayedComponents:.date)
                    Picker("开始节次",selection:$change.startPeriod) {
                        ForEach(term.periods) { Text("第 \($0.number) 节").tag($0.number) }
                    }.onChange(of:change.startPeriod) { n in if change.endPeriod < n { change.endPeriod=n } }
                    Picker("结束节次",selection:$change.endPeriod) {
                        ForEach(term.periods.filter{$0.number>=change.startPeriod}) { Text("第 \($0.number) 节").tag($0.number) }
                    }
                    TextField("教室",text:$change.location)
                }
            }
            if store.data.changes.contains(where:{$0.id==change.id}) {
                Section {
                    Button("撤销本次调整", icon: "arrow.uturn.backward", role:.destructive) {
                        if store.perform({ $0.changes.removeAll { $0.id == change.id } }) { dismiss() }
                    }
                }
            }
        }.navigationTitle("调整单次课程").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消", icon: "xmark") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) { Button("保存", icon: "checkmark") {
                    if store.perform({d in d.changes.removeAll{$0.courseID==change.courseID && $0.originalDate==change.originalDate}; d.changes.append(change)}) { dismiss() }
                } }
            }.storeAlert()
    }
}
struct OccurrenceDetail: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let item: Occurrence
    @State private var sheet: Edit?
    @State private var delete = false
    enum Edit: String, Identifiable {
        case course, event, change, note, task
        var id: String { rawValue }
    }
    var course: Course? { store.data.courses.first{$0.id==item.courseID} }
    var term: Semester? { store.data.semesters.first{$0.id==course?.semesterID} }
    var event: PersonalEvent? { store.data.scheduleEvents.first{$0.id==item.eventID} }
    var body: some View {
        List {
            Section {
                Label(item.title,systemImage:item.courseID == nil ? "calendar" : "graduationcap.fill")
                    .font(.title2.bold()).foregroundStyle(Color(hex:item.color))
                LabeledContent("日期",value:SchoolClock.day(item.start))
                LabeledContent("时间",value:NLFormat.range(item))
                if !item.location.isEmpty { LabeledContent("地点",value:item.location) }
                if !item.teacher.isEmpty { LabeledContent("教师",value:item.teacher) }
                if !item.notes.isEmpty { Text(item.notes) }
            }
            if let course, let term {
                Section("课程") {
                    LabeledContent("所属学期",value:term.name)
                    LabeledContent("周次",value:course.extraOnly == true ? "仅额外加课" : course.weeks.map(String.init).joined(separator:", "))
                    if let kind=item.kind {LabeledContent("课次类型",value:kind)}
                    Button("编辑课程信息", icon: "pencil") { sheet = .course }
                    Button(item.extraLessonID == nil ? "单次停课 / 调课" : "修改 / 取消额外加课", icon: "calendar.badge.exclamationmark") { sheet = .change }
                    Button("创建关联任务", icon: "checklist") { sheet = .task }
                    Button("新建关联笔记", icon: "note.text.badge.plus") { sheet = .note }
                    if store.data.settings.liveActivities && item.end>Date() {
                        Button("启动实时活动", icon: "timer") { store.startLive(item) }
                        if #available(iOS 26.0,*), item.start.addingTimeInterval(-Double(store.data.settings.liveLead*60))>Date() {
                            Button("预约实时活动", icon: "clock.badge.checkmark") { store.startLive(item,scheduled:true) }
                        }
                    }
                }
                let notes = store.data.notes.filter{$0.courseID==course.id && $0.deleted==nil}
                if !notes.isEmpty {
                    Section("关联笔记") {
                        ForEach(notes) { n in NavigationLink(n.title.isEmpty ? "无标题" : n.title) { NoteEditor(note:n, presented:false) } }
                    }
                }
            } else if let event {
                Section {
                    if !event.allDay && event.end > Date() && store.data.settings.liveActivities {
                        Button("开始\(event.kind == "考试" ? "考试" : "事项")倒计时", icon: "timer") { store.startLive(item) }
                    }
                    Button("编辑事项", icon: "pencil") { sheet = .event }
                    Button(event.done ? "标记未完成" : "标记完成", icon: event.done ? "circle" : "checkmark.circle") {
                        store.perform { $0.setCompleted(event.id) }
                    }
                }
            }
            Section { Button(item.extraLessonID != nil ? "删除本次加课" : item.courseID == nil ? "删除事项" : "删除整个重复课程",role:.destructive) { delete=true } }
        }.navigationTitle("详情").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("关闭", icon: "xmark") { dismiss() } } }
            .confirmationDialog("确认删除？",isPresented:$delete,titleVisibility:.visible) {
                Button("删除", icon: "trash", role:.destructive) {
                    if let id=item.extraLessonID { store.perform { $0.extras.removeAll { $0.id == id } } }
                    else if let id=item.courseID { store.deleteCourse(id) }
                    if let id=item.eventID { store.perform{$0.removeScheduleItem(id)} }
                    dismiss()
                }
            } message: { Text("重复课程删除将移除所有周次与调课，关联笔记会保留。") }
            .sheet(item:$sheet,onDismiss:{ if sheet == nil { } }) { e in
                NavigationStack {
                    switch e {
                    case .course: if let course,let term { CourseEditor(course:course,semester:term) }
                    case .event:
                        if let event {
                            if let task=store.data.tasks.first(where:{$0.id==event.id}){StudyTaskEditor(task:task)}
                            else if let exam=store.data.exams.first(where:{$0.id==event.id}){ExamEditor(exam:exam)}
                            else{EventEditor(event:event)}
                        }
                    case .change:
                        if let course, let term, let id = item.extraLessonID, let extra = store.data.extras.first(where: {$0.id == id}) {
                            ExtraLessonEditor(course: course, term: term, lesson: extra)
                        } else if let course,let term,let original=item.originalDate {
                            ChangeEditor(course:course,term:term,change:store.data.changes.first{$0.courseID==course.id && $0.originalDate==original} ??
                                CourseChange(courseID:course.id,originalDate:original,newDate:SchoolClock.day(item.start),
                                             startPeriod:item.firstPeriod ?? course.startPeriod,endPeriod:item.lastPeriod ?? course.endPeriod,location:item.location))
                        }
                    case .note: NoteEditor(note:Note(courseID:item.courseID))
                    case .task: EventEditor(event: CourseQuickEditor.task(for: item))
                    }
                }
            }.storeAlert()
    }
}

struct ExtraLessonEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let course: Course
    let term: Semester
    @State var lesson: ExtraLesson
    var body: some View {
        Form {
            Section("独立课次") {
                LabeledContent("课程", value: course.name)
                Text("额外加课不会移动、覆盖或停掉原定课程。").font(.footnote).foregroundStyle(.secondary)
                DatePicker("加课日期", selection: Binding(get: { SchoolClock.parse(lesson.date) ?? Date() },
                    set: { lesson.date = SchoolClock.day($0) }), displayedComponents: .date)
                Picker("开始节次", selection: $lesson.startPeriod) {
                    ForEach(term.periods) { Text("第 \($0.number) 节").tag($0.number) }
                }.onChange(of: lesson.startPeriod) { n in lesson.endPeriod = max(n,lesson.endPeriod) }
                Picker("结束节次", selection: $lesson.endPeriod) {
                    ForEach(term.periods.filter { $0.number >= lesson.startPeriod }) { Text("第 \($0.number) 节").tag($0.number) }
                }
                TextField("地点", text: $lesson.location)
            }
            if store.data.extras.contains(where: { $0.id == lesson.id }) {
                Button("取消这次额外加课", role: .destructive) {
                    if store.perform({ $0.extras.removeAll { $0.id == lesson.id } }) { dismiss() }
                }
            }
        }.navigationTitle("额外加课")
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消", icon: "xmark") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button("保存", icon: "checkmark") {
                        if store.perform({ d in
                            if let i = d.extras.firstIndex(where: { $0.id == lesson.id }) { d.extras[i] = lesson }
                            else { d.extras.append(lesson) }
                        }) { dismiss() }
                    }
                }
            }.storeAlert()
    }
}
struct CourseQuickEditor: View {
    @EnvironmentObject private var store: AppStore
    let request: CourseQuickSheet
    static func task(for item: Occurrence) -> PersonalEvent {
        let start = max(Date(),item.end)
        return PersonalEvent(title: item.title + " · 作业", start: start, end: start.addingTimeInterval(3600), notes: "关联课程：" + item.title, kind: "作业", courseID:item.courseID)
    }
    var body: some View {
        let item = request.item
        if let course = store.data.courses.first(where: { $0.id == item.courseID }),
           let term = store.data.semesters.first(where: { $0.id == course.semesterID }) {
            switch request.action {
            case .edit: CourseEditor(course:course,semester:term)
            case .change:
                if let id = item.extraLessonID, let extra = store.data.extras.first(where: { $0.id == id }) {
                    ExtraLessonEditor(course:course,term:term,lesson:extra)
                } else if let original = item.originalDate {
                    ChangeEditor(course:course,term:term,change:store.data.changes.first { $0.courseID == course.id && $0.originalDate == original } ??
                        CourseChange(courseID:course.id,originalDate:original,newDate:SchoolClock.day(item.start),
                            startPeriod:item.firstPeriod ?? course.startPeriod,endPeriod:item.lastPeriod ?? course.endPeriod,location:item.location))
                }
            case .note: NoteEditor(note: Note(title: item.title, courseID: course.id))
            case .task: EventEditor(event: Self.task(for:item))
            }
        } else { Text("该课程已不存在") }
    }
}

struct StandaloneLessonEditor:View {
    @EnvironmentObject private var store:AppStore
    @Environment(\.dismiss) private var dismiss
    let term:Semester
    @State private var title=""
    @State private var teacher=""
    @State private var room=""
    @State private var date=Date()
    @State private var start=1
    @State private var end=1
    @State private var color="#6F83BC"
    var body:some View {
        Form {
            Section("独立课程") {
                TextField("课程名称",text:$title)
                TextField("教师",text:$teacher)
                TextField("地点",text:$room)
                HexPicker(hex:$color)
                Text("新建课程信息及一个独立课次，不创建重复课程。").font(.footnote).foregroundStyle(.secondary)
            }
            Section("课次") {
                DatePicker("日期",selection:$date,displayedComponents:.date)
                Picker("开始节次",selection:$start){ForEach(term.periods){Text("第 \($0.number) 节").tag($0.number)}}
                    .onChange(of:start){end=max(end,$0)}
                Picker("结束节次",selection:$end){ForEach(term.periods.filter{$0.number>=start}){Text("第 \($0.number) 节").tag($0.number)}}
            }
        }.navigationTitle("新建一次性加课").onAppear{date=term.focusDate()}
            .toolbar {
                ToolbarItem(placement:.cancellationAction){Button("取消",icon:"xmark"){dismiss()}}
                ToolbarItem(placement:.confirmationAction){Button("保存",icon:"checkmark"){
                    let course=Course(semesterID:term.id,name:title,teacher:teacher,location:room,weekday:SchoolClock.weekday(date),
                        startPeriod:start,endPeriod:end,weeks:[],color:color,extraOnly:true)
                    let extra=ExtraLesson(courseID:course.id,date:SchoolClock.day(date),startPeriod:start,endPeriod:end,location:room)
                    if store.perform({$0.courses.append(course);$0.extras.append(extra)}){dismiss()}
                }}
            }.storeAlert()
    }
}
