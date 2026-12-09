import SwiftUI
import UniformTypeIdentifiers

struct CoursesView: View {
    @EnvironmentObject private var store: AppStore
    @State private var date = Date()
    @State private var mode = "周课表"
    @State private var selection: Occurrence?
    @State private var edit: CourseSheet?
    @State private var importing = false
    @State private var importPreview: ImportPreview?
    @State private var export: ExportItem?
    enum CourseSheet: String, Identifiable {
        case course, term, event, changes
        var id: String { rawValue }
    }
    var body: some View {
        VStack(spacing: 0) {
            Picker("视图",selection:$mode) {
                ForEach(["周课表","月历","课程列表"],id:\.self) { Text($0).tag($0) }
            }.pickerStyle(.segmented).padding([.horizontal,.top])
            if mode == "课程列表" { courseList }
            else {
                dateControls
                if mode == "周课表" { weekView }
                else { monthView }
            }
        }
        .navigationTitle("课程")
        .toolbar {
            ToolbarItem(placement:.navigationBarLeading) {
                Menu {
                    Button { importing=true } label: { Label("导入 JSON 课表", systemImage: "square.and.arrow.down") }
                    Button { template() } label: { Label("下载 JSON 模板", systemImage: "doc.badge.arrow.down") }
                    if store.data.activeSemester != nil {
                        Button("导出 JSON 课表") { exportSchedule(.json) }
                        Button("导出 ICS 日历") { exportSchedule(UTType(filenameExtension:"ics") ?? .plainText) }
                        Button("导出 CSV") { exportSchedule(.commaSeparatedText) }
                        Button("分享本周课表图片") { exportSchedule(.png) }
                        Button("调课与停课记录") { edit = .changes }
                    }
                } label: { Image(systemName:"ellipsis.circle").font(.title3) }
            }
            ToolbarItem(placement:.navigationBarTrailing) {
                Menu {
                    Button { edit=store.data.activeSemester == nil ? .term : .course } label: { Label("添加课程", systemImage: "graduationcap") }
                    Button { edit = .event } label: { Label("添加个人日程", systemImage: "calendar.badge.plus") }
                    Button { edit = .term } label: { Label("新建学期", systemImage: "plus") }
                } label: { Image(systemName:"plus.circle").font(.title3) }
            }
        }
        .sheet(item:$edit) { e in
            NavigationStack {
                switch e {
                case .term: SemesterEditor(term:.draft())
                case .course:
                    if let s=store.data.activeSemester {
                        CourseEditor(course:Course(semesterID:s.id,weekday:SchoolClock.weekday(date),endPeriod:min(2,s.periods.count),
                                                   weeks:Array(1...max(1,s.weekCount))),semester:s)
                    }
                case .event:
                    let start=SchoolClock.at(date,"09:00") ?? date
                    EventEditor(event:PersonalEvent(start:start,end:start.addingTimeInterval(3600)))
                case .changes: ChangesList()
                }
            }
        }
        .sheet(item:$selection) { item in NavigationStack { OccurrenceDetail(item:item) } }
        .sheet(item:$importPreview) { p in ScheduleImportSheet(preview:p) }
        .sheet(item:$export) { item in ExportSheet(item:item) }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.json]) { result in
            do {
                let raw=try FileAccess.read(result.get(),limit:5_000_000)
                let file=try NLJSON.decode(ScheduleFile.self,raw)
                let incoming=try file.materialize()
                importPreview=ImportPreview(data:incoming)
            } catch { store.report(error) }
        }.storeAlert()
    }
    var dateControls: some View {
        HStack {
            Button { shift(-1) } label: { Image(systemName:"chevron.left").frame(width:35,height:35) }
            Spacer()
            VStack(spacing:3) {
                if mode == "周课表" {
                    let monday=SchoolClock.monday(date)
                    Text("\(SchoolClock.day(monday)) — \(SchoolClock.day(SchoolClock.add(6,monday)))").font(.footnote.weight(.semibold)).monospacedDigit()
                    if let s=store.data.activeSemester,let start=SchoolClock.parse(s.startDate) {
                        let w=SchoolClock.week(date,start:start)
                        Text(s.contains(date) ? "第 \(w) 教学周" : "非教学日期").font(.caption2).foregroundStyle(.secondary)
                    }
                } else { Text(date.formatted(.dateTime.year().month(.wide))).font(.headline) }
            }
            Spacer()
            Button { shift(1) } label: { Image(systemName:"chevron.right").frame(width:35,height:35) }
            Button("今天") { date=Date() }.font(.footnote)
        }.padding(.horizontal,8).padding(.vertical,6)
    }
    func shift(_ amount:Int) {
        if mode == "周课表" { date=SchoolClock.add(7*amount,date) }
        else { date=SchoolClock.calendar.date(byAdding:.month,value:amount,to:date) ?? date }
    }
    var weekView: some View {
        ScrollView {
            let monday=SchoolClock.monday(date)
            let dates=(0..<7).map{SchoolClock.add($0,monday)}
            let items=ScheduleEngine.occurrences(store.data,from:monday,to:SchoolClock.add(7,monday))
            if let s=store.data.activeSemester {
                ScrollView(.horizontal) {
                    WeekGrid(term:s,dates:dates,items:items.filter{$0.courseID != nil},onSelect:{selection=$0})
                        .padding(.horizontal,8)
                }
                let conflicts=ScheduleEngine.conflicts(store.data,semester:s).filter { $0.0.start>=monday && $0.0.start<SchoolClock.add(7,monday) }
                if !conflicts.isEmpty {
                    Label("本周存在 \(conflicts.count) 处重叠课程；点击课程列表查看详情。",systemImage:"exclamationmark.triangle.fill")
                        .foregroundStyle(.orange).font(.footnote).padding()
                }
            } else {
                EmptyState(icon:"calendar",title:"尚未创建学期",subtitle:"从菜单导入 JSON 课表，或创建一个新学期。")
                Button("创建学期") { edit = .term }.buttonStyle(.borderedProminent)
            }
            VStack(alignment:.leading,spacing:8) {
                Text("本周日程").font(.headline).padding(.top,8)
                if items.isEmpty { Text("暂无课程或个人事项").font(.subheadline).foregroundStyle(.secondary) }
                ForEach(dates,id:\.self) { day in
                    let rows=items.filter{$0.start<SchoolClock.add(1,day) && $0.end>day}
                    if !rows.isEmpty {
                        Text("\(NLFormat.weekdays[SchoolClock.weekday(day)-1]) · \(SchoolClock.day(day))").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                        ForEach(rows) { item in
                            Button { selection=item } label: { OccurrenceRow(item:item) }.buttonStyle(.plain)
                            Divider()
                        }
                    }
                }
            }.padding(16)
        }
    }
    var monthView: some View {
        let cal=SchoolClock.calendar
        let interval=cal.dateInterval(of:.month,for:date)
        let first=interval?.start ?? date
        let gridStart=SchoolClock.monday(first)
        let days=(0..<42).map{SchoolClock.add($0,gridStart)}
        let rows=ScheduleEngine.occurrences(store.data,from:gridStart,to:SchoolClock.add(42,gridStart))
        return ScrollView {
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:4),count:7),spacing:6) {
                ForEach(NLFormat.weekdays,id:\.self) { Text($0).font(.caption2).foregroundStyle(.secondary) }
                ForEach(days,id:\.self) { day in
                    let count=rows.filter{$0.start<SchoolClock.add(1,day) && $0.end>day}.count
                    let selected=cal.isDate(day,inSameDayAs:date)
                    Button { date=day } label: {
                        VStack(spacing:5) {
                            Text("\(cal.component(.day,from:day))").font(.subheadline.weight(selected ? .bold : .regular))
                            HStack(spacing:2) {
                                ForEach(0..<min(3,count),id:\.self) { _ in Circle().fill(selected ? Color.white : Color.accentColor).frame(width:4,height:4) }
                            }.frame(height:5)
                        }.frame(maxWidth:.infinity).frame(height:44)
                            .foregroundStyle(selected ? Color.white : cal.isDate(day,equalTo:first,toGranularity:.month) ? Color.primary : Color.secondary.opacity(0.5))
                            .background(selected ? Color.accentColor : Color.secondary.opacity(cal.isDateInToday(day) ? 0.14 : 0.04),in:RoundedRectangle(cornerRadius:9))
                    }.buttonStyle(.plain)
                }
            }.padding()
            VStack(alignment:.leading,spacing:8) {
                Text(date.formatted(.dateTime.month().day().weekday(.wide))).font(.headline)
                let items=ScheduleEngine.day(store.data,date)
                if items.isEmpty { EmptyState(icon:"calendar",title:"当天没有安排",subtitle:"可以从右上角添加日程。") }
                ForEach(items) { item in
                    Button { selection=item } label:{OccurrenceRow(item:item)}.buttonStyle(.plain)
                    Divider()
                }
            }.padding()
        }
    }
    var courseList: some View {
        List {
            if let s=store.data.activeSemester {
                Section(s.name) {
                    let courses=store.data.courses.filter{$0.semesterID==s.id}
                    if courses.isEmpty { Text("暂无课程").foregroundStyle(.secondary) }
                    ForEach(courses) { c in
                        NavigationLink {
                            CourseEditor(course:c,semester:s)
                        } label: {
                            HStack {
                                RoundedRectangle(cornerRadius:3).fill(Color(hex:c.color)).frame(width:4,height:35)
                                VStack(alignment:.leading,spacing:3) {
                                    Text(c.name).font(.headline)
                                    Text("\(NLFormat.weekdays[c.weekday-1]) 第 \(c.startPeriod)–\(c.endPeriod) 节 · \(c.location)").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }.swipeActions {
                            Button(role:.destructive) { eventDelete=nil; pendingDelete=c.id; confirmDelete=true } label:{Label("删除",systemImage:"trash")}
                        }
                    }
                }
            } else { EmptyState(icon:"calendar",title:"没有学期",subtitle:"先创建或导入课表。") }
            Section("个人事项") {
                if store.data.events.isEmpty { Text("暂无个人事项").foregroundStyle(.secondary) }
                ForEach(store.data.events.sorted{$0.start<$1.start}) { e in
                    NavigationLink { EventEditor(event:e) } label: {
                        VStack(alignment:.leading) {
                            Text(e.title).strikethrough(e.done)
                            Text(e.start.formatted()).font(.caption).foregroundStyle(.secondary)
                        }
                    }.swipeActions { Button(role:.destructive) { pendingDelete=nil; eventDelete=e.id; confirmDelete=true } label:{Label("删除",systemImage:"trash")} }
                }
            }
        }.confirmationDialog("确认删除此记录？",isPresented:$confirmDelete,titleVisibility:.visible) {
            Button("删除",role:.destructive) {
                if let id=pendingDelete { store.deleteCourse(id) }
                if let id=eventDelete { store.perform{$0.events.removeAll{$0.id==id}} }
                pendingDelete=nil;eventDelete=nil
            }
            Button("取消",role:.cancel) { pendingDelete=nil;eventDelete=nil }
        }
    }
    @State private var pendingDelete: UUID?
    @State private var eventDelete: UUID?
    @State private var confirmDelete=false
    func template() {
        do {
            guard let url=Bundle.main.url(forResource:"course-template",withExtension:"json") else { throw NLFailure("内置模板资源缺失") }
            export=ExportItem(name:"nailong-course-template.json",type:.json,data:try Data(contentsOf:url))
        } catch { store.report(error) }
    }
    func exportSchedule(_ type:UTType) {
        do {
            guard let term=store.data.activeSemester else { throw NLFailure("请先创建学期") }
            let data=store.data
            if type == .json {
                export=ExportItem(name:"nailong-\(FileAccess.safeName(term.name)).json",type:.json,data:try NLJSON.encode(ScheduleFile.make(data,term)))
            } else if type == .commaSeparatedText {
                export=ExportItem(name:"nailong-课程.csv",type:.commaSeparatedText,data:ExportService.csv(data,term))
            } else if type == .png {
                let start=SchoolClock.monday(date)
                let days=(0..<7).map{SchoolClock.add($0,start)}
                let items=ScheduleEngine.occurrences(data,from:start,to:SchoolClock.add(7,start),includePersonal:false)
                export=ExportItem(name:"nailong-周课表.png",type:.png,data:try ExportService.weekImage(term:term,days:days,items:items))
            } else { export=ExportItem(name:"nailong-课表.ics",type:type,data:ExportService.ics(data,term)) }
        } catch { store.report(error) }
    }
}
// Keep view builders small: calculate geometry before constructing SwiftUI views.
// This also keeps the same grid usable by the PNG exporter.
private enum WeekGridMetrics {
    static let column: CGFloat = 83
    static let cell: CGFloat = 58
    static let spacing: CGFloat = 2
    static let headerHeight: CGFloat = 40
    static let axisWidth: CGFloat = 48
    static var stride: CGFloat { cell + spacing }
}

struct WeekGrid: View {
    let term: Semester
    let dates: [Date]
    let items: [Occurrence]
    var onSelect: ((Occurrence) -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: WeekGridMetrics.spacing) {
            WeekGridPeriodAxis(periods: term.periods)
            ForEach(dates, id: \.self) { day in
                WeekGridDayColumn(
                    day: day,
                    periods: term.periods,
                    items: courses(on: day),
                    onSelect: onSelect
                )
            }
        }
        .padding(.vertical, 8)
    }

    private func courses(on day: Date) -> [Occurrence] {
        let calendar = SchoolClock.calendar
        return items.filter { calendar.isDate($0.start, inSameDayAs: day) }
    }
}

private struct WeekGridPeriodAxis: View {
    let periods: [Period]

    var body: some View {
        VStack(spacing: WeekGridMetrics.spacing) {
            Text("节次")
                .font(.caption2)
                .frame(width: WeekGridMetrics.axisWidth, height: WeekGridMetrics.headerHeight)
            ForEach(periods) { period in
                WeekGridPeriodLabel(period: period)
            }
        }
    }
}

private struct WeekGridPeriodLabel: View {
    let period: Period

    var body: some View {
        VStack(spacing: 2) {
            Text(String(period.number))
                .font(.subheadline.bold())
            Text(period.start)
                .font(.system(size: 9))
                .monospacedDigit()
            Text(period.end)
                .font(.system(size: 9))
                .monospacedDigit()
        }
        .frame(width: WeekGridMetrics.axisWidth, height: WeekGridMetrics.cell)
        .foregroundStyle(.secondary)
    }
}

private struct WeekGridPlacement: Identifiable {
    let item: Occurrence
    let width: CGFloat
    let height: CGFloat
    let x: CGFloat
    let y: CGFloat

    var id: String { item.id }
}

private struct WeekGridDayColumn: View {
    let day: Date
    let periods: [Period]
    let items: [Occurrence]
    let onSelect: ((Occurrence) -> Void)?

    private var isToday: Bool {
        SchoolClock.calendar.isDateInToday(day)
    }

    private var weekdayTitle: String {
        NLFormat.weekdays[SchoolClock.weekday(day) - 1]
    }

    private var dayTitle: String {
        String(SchoolClock.calendar.component(.day, from: day))
    }

    private var headerColor: Color {
        isToday ? Color.accentColor : Color.primary
    }

    private var cellColor: Color {
        let opacity: Double = isToday ? 0.09 : 0.045
        return Color.secondary.opacity(opacity)
    }

    // Ordinary Swift function, outside the ViewBuilder. The overlap behavior
    // and dimensions match the previous WeekGrid implementation.
    private func makePlacements() -> [WeekGridPlacement] {
        var result: [WeekGridPlacement] = []
        for item in items {
            let first: Int = item.firstPeriod ?? 1
            let last: Int = item.lastPeriod ?? first
            let overlapping: [Occurrence] = items.filter { candidate in
                let candidateFirst: Int = candidate.firstPeriod ?? 1
                let candidateLast: Int = candidate.lastPeriod ?? 1
                return candidateFirst <= last && candidateLast >= first
            }
            let slot: Int = overlapping.firstIndex { $0.id == item.id } ?? 0
            let laneCount: Int = max(1, overlapping.count)
            let laneWidth: CGFloat = WeekGridMetrics.column / CGFloat(laneCount)
            let span: CGFloat = CGFloat(last - first + 1)
            let width: CGFloat = max(10.0, laneWidth - 1.0)
            let height: CGFloat = max(20.0, span * WeekGridMetrics.stride - 2.0)
            let x: CGFloat = CGFloat(slot) * laneWidth
            let y: CGFloat = CGFloat(first - 1) * WeekGridMetrics.stride
            result.append(WeekGridPlacement(
                item: item, width: width, height: height, x: x, y: y
            ))
        }
        return result
    }

    private var header: some View {
        VStack(spacing: 3) {
            Text(weekdayTitle).font(.caption2)
            Text(dayTitle).font(.subheadline.bold())
        }
        .frame(width: WeekGridMetrics.column, height: WeekGridMetrics.headerHeight)
        .foregroundStyle(headerColor)
    }

    private var backgroundCells: some View {
        VStack(spacing: WeekGridMetrics.spacing) {
            ForEach(periods) { _ in
                RoundedRectangle(cornerRadius: 6)
                    .fill(cellColor)
                    .frame(width: WeekGridMetrics.column, height: WeekGridMetrics.cell)
            }
        }
    }

    private var grid: some View {
        ZStack(alignment: .topLeading) {
            backgroundCells
            ForEach(makePlacements()) { placement in
                WeekGridCourseButton(placement: placement, onSelect: onSelect)
            }
        }
    }

    var body: some View {
        VStack(spacing: WeekGridMetrics.spacing) {
            header
            grid
        }
    }
}

private struct WeekGridCourseButton: View {
    let placement: WeekGridPlacement
    let onSelect: ((Occurrence) -> Void)?

    var body: some View {
        Button {
            onSelect?(placement.item)
        } label: {
            WeekGridCourseCard(
                item: placement.item,
                width: placement.width,
                height: placement.height
            )
        }
        .buttonStyle(.plain)
        .offset(x: placement.x, y: placement.y)
    }
}

private struct WeekGridCourseCard: View {
    let item: Occurrence
    let width: CGFloat
    let height: CGFloat

    private var courseColor: Color {
        Color(hex: item.color)
    }

    private var cardText: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.title)
                .font(.caption.weight(.semibold))
                .lineLimit(3)
            if !item.location.isEmpty {
                Text(item.location)
                    .font(.system(size: 10))
                    .lineLimit(2)
            }
        }
        .foregroundStyle(Color.primary)
        .padding(5)
        .frame(width: width, height: height, alignment: .topLeading)
    }

    private var stripe: some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(courseColor)
            .frame(width: 3, height: height)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 7)
            .fill(courseColor.opacity(0.30))
            .frame(width: width, height: height)
    }

    var body: some View {
        ZStack(alignment: .leading) {
            cardBackground
            cardText
            stripe
        }
        .frame(width: width, height: height)
    }
}
struct ImportPreview: Identifiable {
    var id=UUID()
    var data: NLData
}
struct ScheduleImportSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let preview:ImportPreview
    @State private var replace=false
    @State private var confirm=false
    var term:Semester? {preview.data.activeSemester}
    var body: some View {
        NavigationStack {
            List {
                if let term {
                    Section("验证通过") {
                        LabeledContent("学期",value:term.name)
                        LabeledContent("时间",value:"\(term.startDate) 至 \(term.endDate)")
                        LabeledContent("节次 / 周数",value:"\(term.periods.count) / \(term.weekCount)")
                        LabeledContent("课程",value:"\(preview.data.courses.count)")
                        LabeledContent("调整",value:"\(preview.data.changes.count)")
                        let conflicts=ScheduleEngine.conflicts(preview.data,semester:term).count
                        if conflicts>0 { Label("存在 \(conflicts) 处重叠课程，请检查",systemImage:"exclamationmark.triangle").foregroundStyle(.orange) }
                    }
                    Section("预览课程") {
                        ForEach(preview.data.courses) { c in
                            VStack(alignment:.leading) {
                                Text(c.name).font(.headline)
                                Text("\(NLFormat.weekdays[c.weekday-1]) · 第 \(c.startPeriod)–\(c.endPeriod) 节 · \(c.weeks.count) 周").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Section {
                        Toggle("替换同名且日期相同的学期",isOn:$replace)
                        Text("默认新建学期并设为当前学期。替换会删除旧课表和调课，保留笔记正文、解除旧课程关联，不影响其他学期。").font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }.navigationTitle("导入预览")
                .toolbar {
                    ToolbarItem(placement:.cancellationAction) { Button("取消") {dismiss()} }
                    ToolbarItem(placement:.confirmationAction) { Button("导入") { if replace {confirm=true} else {runImport()} } }
                }
                .confirmationDialog("确认替换同名学期？",isPresented:$confirm,titleVisibility:.visible) {
                    Button("确认导入",role:.destructive) {runImport()}
                }.storeAlert()
        }
    }
    func runImport() { if store.importSchedule(preview.data,replaceSameTerm:replace) {dismiss()} }
}
struct ChangesList: View {
    @EnvironmentObject private var store:AppStore
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        List {
            if let term=store.data.activeSemester {
                let courses=store.data.courses.filter{$0.semesterID==term.id}
                let ids=Set(courses.map(\.id))
                let changes=store.data.changes.filter{ids.contains($0.courseID)}
                if changes.isEmpty { EmptyState(icon:"calendar.badge.clock",title:"没有调课记录",subtitle:"点击某次课程可设置停课或补课。") }
                ForEach(changes) { c in
                    if let course=courses.first(where:{$0.id==c.courseID}) {
                        NavigationLink {
                            ChangeEditor(course:course,term:term,change:c)
                        } label: {
                            VStack(alignment:.leading) {
                                Text(course.name)
                                Text(c.cancelled ? "\(c.originalDate) 已停课" : "\(c.originalDate) → \(c.newDate)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Section("新增调整") {
                    ForEach(courses) { c in
                        NavigationLink(c.name) { ChangeDatePicker(course:c,term:term) }
                    }
                }
            } else { Text("暂无学期") }
        }.navigationTitle("调课与停课").toolbar {ToolbarItem(placement:.cancellationAction){Button("关闭"){dismiss()}}}
    }
}
struct ChangeDatePicker: View {
    @EnvironmentObject private var store:AppStore
    let course:Course
    let term:Semester
    var body: some View {
        List {
            if let a=SchoolClock.parse(term.startDate),let b=SchoolClock.parse(term.endDate) {
                ForEach(SchoolClock.dates(a,b).filter{ScheduleEngine.baseMatches(course,term,$0)},id:\.self) { date in
                    let day=SchoolClock.day(date)
                    NavigationLink(day) {
                        ChangeEditor(course:course,term:term,change:store.data.changes.first{$0.courseID==course.id && $0.originalDate==day} ??
                            CourseChange(courseID:course.id,originalDate:day,newDate:day,startPeriod:course.startPeriod,endPeriod:course.endPeriod,location:course.location))
                    }
                }
            }
        }.navigationTitle("选择原定日期")
    }
}
