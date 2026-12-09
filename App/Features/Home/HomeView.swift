import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var store: AppStore
    @State private var edit: HomeEdit?
    @State private var selected: Occurrence?
    @State private var systemSelected: SystemEvent?
    @State private var showTimer=false
    @State private var showCompletedCourses=false
    @ObservedObject private var systemCalendar = SystemCalendarModel.shared
    enum HomeEdit: String, Identifiable {
        case semester, course, event, note
        var id: String { rawValue }
    }
    var body: some View {
        ScrollView {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                let now = context.date
                let items = ScheduleEngine.day(store.data, now)
                let courses = items.filter { $0.courseID != nil }
                let next = courses.first { $0.end > now }
                let done = courses.filter { $0.end <= now }.count
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(now.formatted(.dateTime.year().month().day().weekday(.wide))).font(.subheadline).foregroundStyle(.secondary)
                        if let s = store.data.activeSemester, let a = SchoolClock.parse(s.startDate) {
                            Text(s.contains(now) ? "\(s.name) · 第 \(SchoolClock.week(now,start:a)) 教学周" : "\(s.name) · 非教学日期")
                                .font(.subheadline.weight(.medium)).foregroundStyle(Color.accentColor)
                        }
                    }
                    if let next {
                        Button { selected = next } label: {
                            InfoCard {
                                Label(next.start <= now ? "正在上课" : "下一节课程", systemImage: "graduationcap.fill").font(.subheadline.weight(.medium)).foregroundStyle(Color.accentColor)
                                Text(next.title).font(.title.bold()).foregroundStyle(.primary)
                                Text([NLFormat.range(next), next.location, next.teacher].filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.subheadline).foregroundStyle(.secondary)
                                Divider()
                                HStack(alignment: .firstTextBaseline) {
                                    Text(next.start <= now ? "距离下课" : "距离上课").foregroundStyle(.secondary)
                                    Spacer()
                                    CourseTimer(start: next.start,end: next.end,now: now).font(.title2.weight(.semibold)).foregroundStyle(Color.accentColor)
                                }
                            }
                        }.buttonStyle(.plain)
                        if store.data.settings.liveActivities {
                            HStack {
                                Button { store.startLive(next) } label: { Label("启动实时活动", systemImage: "timer") }
                                    .buttonStyle(.bordered)
                                if #available(iOS 26, *), next.start.addingTimeInterval(-Double(store.data.settings.liveLead * 60)) > now {
                                    Button { store.startLive(next, scheduled: true) } label: { Label("预约", systemImage: "clock.badge.checkmark") }
                                        .buttonStyle(.bordered)
                                }
                            }
                        }
                    } else {
                        InfoCard {
                            EmptyState(icon: "sun.max", title: store.data.activeSemester == nil ? "开始你的第一个学期" : courses.isEmpty ? "今天没有课程" : "今日课程已结束",
                                       subtitle: store.data.activeSemester == nil ? "创建学期，或从 JSON 导入课表。" : "给自己留一点时间，整理笔记或休息吧。")
                            if store.data.activeSemester == nil {
                                Button("创建学期", icon: "plus") { edit = .semester }.buttonStyle(.borderedProminent)
                            }
                        }
                    }
                    InfoCard {
                        HStack {
                            Text("今日课程").font(.headline)
                            Spacer()
                            Text("\(done)/\(courses.count) 已结束").font(.caption).foregroundStyle(.secondary)
                        }
                        ProgressView(value: Double(done), total: Double(max(courses.count,1)))
                        if courses.isEmpty { Text("没有排课").font(.subheadline).foregroundStyle(.secondary) }
                        let remaining = courses.filter {$0.end > now}
                        ForEach(remaining) { item in
                            Button { selected = item } label: { OccurrenceRow(item:item,now:now) }.buttonStyle(.plain)
                            if item.id != remaining.last?.id { Divider() }
                        }
                        if done > 0 {
                            DisclosureGroup("已结束课程（\(done)）", isExpanded: $showCompletedCourses) {
                                ForEach(courses.filter {$0.end <= now}) { item in
                                    Button { selected = item } label: { OccurrenceRow(item:item,now:now) }.buttonStyle(.plain)
                                }
                            }.font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    let personal = items.filter { $0.eventID != nil }
                    InfoCard {
                        HStack {
                            Label("今日学习事项", systemImage: "checklist").font(.headline)
                            Spacer()
                            Button { edit = .event } label: { Image(systemName: "plus.circle") }
                                .accessibilityLabel("添加学习事项")
                        }
                        if personal.isEmpty { Text("暂无作业、考试或待办").foregroundStyle(.secondary).font(.subheadline) }
                        ForEach(personal) { item in
                            HStack {
                                Button {
                                    if let id = item.eventID { store.perform { $0.setCompleted(id) } }
                                } label: { Image(systemName: item.done ? "checkmark.circle.fill" : "circle").font(.title3) }.buttonStyle(.plain)
                                Button { selected = item } label: { OccurrenceRow(item:item,now:now) }.buttonStyle(.plain)
                            }
                        }
                    }
                    let due = store.data.tasks.filter { task in
                        !task.status.closed && (task.due.map { $0 < SchoolClock.add(1,SchoolClock.calendar.startOfDay(for: now)) } ?? false)
                    }
                    if !due.isEmpty {
                        InfoCard {
                            Label("待完成任务", systemImage: "checklist").font(.headline)
                            ForEach(due.prefix(5)) { task in
                                NavigationLink { StudyTaskEditor(task: task) } label: { StudyTaskRow(task: task) }
                            }
                        }
                    }
                    TimerPanel(now:now,onCreate:{showTimer=true})
                    if systemCalendar.access == .granted { systemCard(now) }
                    HStack(spacing: 10) {
                        quick("添加课程", "graduationcap") { edit = store.data.activeSemester == nil ? .semester : .course }
                        quick("学习事项", "checklist") { edit = .event }
                        quick("新建日程", "calendar.badge.plus") { NotificationCenter.default.post(name: .nailongNewScheduleEvent, object: nil) }
                        quick("记录笔记", "square.and.pencil") { edit = .note }
                    }
                }.padding(16)
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("今天")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button { edit = store.data.activeSemester == nil ? .semester : .course } label: { Label("添加课程", systemImage: "graduationcap") }
                    Button { edit = .event } label: { Label("添加学习事项", systemImage: "checklist") }
                    Button { NotificationCenter.default.post(name: .nailongNewScheduleEvent, object: nil) } label: { Label("新建日历日程", systemImage: "calendar.badge.plus") }
                    Button { edit = .note } label: { Label("新建笔记", systemImage: "square.and.pencil") }
                } label: { Image(systemName: "plus.circle").font(.title3) }
            }
        }
        .sheet(item: $edit) { item in
            NavigationStack {
                switch item {
                case .semester: SemesterEditor(term: .draft())
                case .course:
                    if let s = store.data.activeSemester { CourseEditor(course: Course(semesterID: s.id, endPeriod: min(2,s.periods.count),weeks:Array(1...max(1,s.weekCount))), semester:s) }
                case .event: EventEditor(event: PersonalEvent())
                case .note: NoteEditor(note: Note())
                }
            }
        }
        .sheet(isPresented:$showTimer){NavigationStack{TimerEditor()}}
        .sheet(item: $selected) { item in NavigationStack { OccurrenceDetail(item:item) } }
        .sheet(item: $systemSelected) { item in NavigationStack { SystemEventDetail(event: item) } }
        .onAppear { systemCalendar.refreshAccess() }
    }
    @ViewBuilder
    func systemCard(_ now: Date) -> some View {
        let list = systemCalendar.events(on: now, excludingManaged: true)
        InfoCard {
            HStack {
                Label("今日日程（Apple 日历）", systemImage: "calendar").font(.headline)
                Spacer()
                Button { NotificationCenter.default.post(name: .nailongNewScheduleEvent, object: nil) } label: { Image(systemName: "plus.circle") }
                    .accessibilityLabel("新建日程")
            }
            if list.isEmpty { Text("系统日历今天没有日程").foregroundStyle(.secondary).font(.subheadline) }
            ForEach(list) { event in
                Button { systemSelected = event } label: { SystemEventRow(event: event, day: now) }.buttonStyle(.plain)
            }
        }
    }
    func quick(_ text: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.title2)
                Text(text).font(.caption)
            }.frame(maxWidth:.infinity).padding(.vertical,14)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius:16, style: .continuous))
        }.buttonStyle(.plain).foregroundStyle(Color.accentColor)
    }
}
