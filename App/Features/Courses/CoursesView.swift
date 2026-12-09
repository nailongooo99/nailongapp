import SwiftUI
import UniformTypeIdentifiers

struct CoursesView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var date = Date()
    @State private var mode = "周课表"
    @State private var selection: Occurrence?
    @State private var edit: CourseSheet?
    @State private var importNotice: String?
    @State private var export: ExportItem?
    @State private var alignedSemester: UUID?
    @State private var pendingDelete: UUID?
    @State private var eventDelete: UUID?
    @State private var confirmDelete = false
    @State private var quickSheet: CourseQuickSheet?
    enum CourseSheet: String, Identifiable {
        case course, term, event, changes, importSchedule, theme, standalone
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            if let notice = importNotice {
                importSuccessBanner(notice)
            }
            Picker("视图", selection: $mode) {
                ForEach(["周课表", "月历", "课程列表", "管理中心"], id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding([.horizontal, .top])
            .padding(.bottom, 6)
            if mode == "管理中心" {
                CourseCentersView()
            } else if mode == "课程列表" {
                courseList
            } else {
                dateControls
                outOfTermBanner
                if mode == "周课表" { weekView } else { monthView }
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("课程")
        .toolbar { toolbarContent }
        .sheet(item: $edit) { e in
            NavigationStack { sheetContent(e) }
        }
        .sheet(item: $selection) { item in NavigationStack { OccurrenceDetail(item: item) } }
        .sheet(item: $quickSheet) { item in NavigationStack { CourseQuickEditor(request: item) } }
        .sheet(item: $export) { item in ExportSheet(item: item) }
        .onAppear { alignToSemester() }
        .onChange(of: store.data.activeSemesterID) { _ in alignToSemester() }
        .storeAlert()
    }

    // MARK: Toolbar and sheets

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .navigationBarLeading) {
            Menu {
                Button("导入 JSON 课表", icon: "square.and.arrow.down") { edit = .importSchedule }
                Button("下载 JSON 模板", icon: "doc.badge.arrow.down") { template() }
                if store.data.activeSemester != nil {
                    Divider()
                    Button("导出 JSON 课表", icon: "curlybraces") { exportSchedule(.json) }
                    Button("导出 ICS 日历", icon: "calendar.badge.plus") { exportSchedule(UTType(filenameExtension: "ics") ?? .plainText) }
                    Button("导出 CSV", icon: "tablecells") { exportSchedule(.commaSeparatedText) }
                    Button("分享本周课表图片", icon: "photo") { exportSchedule(.png) }
                    Divider()
                    Button("调课、停课与额外加课", icon: "calendar.badge.clock") { edit = .changes }
                    Button("课表主题与密度", icon: "paintbrush") { edit = .theme }
                }
            } label: { Image(systemName: "ellipsis.circle").font(.title3) }
        }
        ToolbarItem(placement: .navigationBarTrailing) {
            Menu {
                Button("添加课程", icon: "graduationcap") { edit = store.data.activeSemester == nil ? .term : .course }
                Button("新建一次性加课",icon:"calendar.badge.plus"){edit = store.data.activeSemester == nil ? .term : .standalone}
                Button("添加学习事项", icon: "checklist") { edit = .event }
                Button("新建学期", icon: "plus.rectangle.on.folder") { edit = .term }
            } label: { Image(systemName: "plus.circle").font(.title3) }
        }
    }

    @ViewBuilder
    private func sheetContent(_ e: CourseSheet) -> some View {
        switch e {
        case .term:
            SemesterEditor(term: .draft())
        case .course:
            if let s = store.data.activeSemester {
                CourseEditor(course: Course(semesterID: s.id, weekday: SchoolClock.weekday(date),
                                            endPeriod: min(2, s.periods.count),
                                            weeks: Array(1...max(1, s.weekCount))), semester: s)
            }
        case .event:
            let start = SchoolClock.at(date, "09:00") ?? date
            EventEditor(event: PersonalEvent(start: start, end: start.addingTimeInterval(3600)))
        case .changes:
            ChangesList()
        case .theme:
            TimetableSettings()
        case .standalone:
            if let s=store.data.activeSemester {StandaloneLessonEditor(term:s)}
        case .importSchedule:
            ScheduleImportView(onImported: didImport)
        }
    }

    // MARK: Banners and date handling

    private func importSuccessBanner(_ notice: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
            Text(notice)
                .font(.footnote)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                importNotice = nil
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭导入成功提示")
        }
        .padding(12)
        .background(Color.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal)
        .padding(.top, 8)
    }

    @ViewBuilder
    private var outOfTermBanner: some View {
        if let s = store.data.activeSemester, !s.contains(date) {
            HStack(spacing: 8) {
                Image(systemName: "info.circle.fill").foregroundStyle(.orange)
                Text("所选日期不在「\(s.name)」（\(s.startDate) 至 \(s.endDate)）内，因此没有课程。")
                    .font(.caption)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("回到学期", icon: "arrow.uturn.backward") {
                    date = SchoolClock.parse(s.startDate) ?? Date()
                }
                .font(.caption.weight(.semibold))
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(10)
            .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.horizontal)
            .padding(.bottom, 6)
        }
    }

    /// Jump to a date where the active semester actually has classes.
    /// Runs on first appearance and whenever another semester becomes active.
    private func alignToSemester() {
        guard let s = store.data.activeSemester else { alignedSemester = nil; return }
        guard alignedSemester != s.id else { return }
        alignedSemester = s.id
        date = s.focusDate()
    }

    private func didImport(_ semester: Semester, _ count: Int) {
        alignedSemester = semester.id
        date = semester.focusDate()
        mode = "周课表"
        importNotice = "导入成功：\(semester.name)，共 \(count) 条课程安排。已切换至该学期。"
    }

    private var dateControls: some View {
        HStack(spacing: 6) {
            Button { shift(-1) } label: { Image(systemName: "chevron.left").frame(width: 36, height: 36) }
            Spacer()
            VStack(spacing: 3) {
                if mode == "周课表" {
                    let monday = SchoolClock.monday(date)
                    Text("\(SchoolClock.day(monday)) — \(SchoolClock.day(SchoolClock.add(6, monday)))")
                        .font(.footnote.weight(.semibold)).monospacedDigit()
                    if let s = store.data.activeSemester, let start = SchoolClock.parse(s.startDate) {
                        Text(s.contains(date) ? "第 \(SchoolClock.week(date, start: start)) 教学周" : "非教学日期")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                } else {
                    Text(date.formatted(.dateTime.year().month(.wide))).font(.headline)
                }
            }
            Spacer()
            Button { shift(1) } label: { Image(systemName: "chevron.right").frame(width: 36, height: 36) }
            Button("今天", icon: "scope") { date = Date() }
                .font(.footnote)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.horizontal, 12).padding(.vertical, 4)
    }

    private func shift(_ amount: Int) {
        if mode == "周课表" { date = SchoolClock.add(7 * amount, date) }
        else { date = SchoolClock.calendar.date(byAdding: .month, value: amount, to: date) ?? date }
    }

    // MARK: Week view

    private var weekView: some View {
        let monday = SchoolClock.monday(date)
        let items = ScheduleEngine.occurrences(store.data, from: monday, to: SchoolClock.add(7, monday))
        let courseItems = items.filter { $0.courseID != nil }
        let dates = ScheduleEngine.visibleDays(monday: monday, items: courseItems, theme: store.data.settings.theme)
        let allDates = (0..<7).map { SchoolClock.add($0, monday) }
        return ScrollView {
            VStack(spacing: 14) {
                if let s = store.data.activeSemester {
                    if store.data.settings.theme.nowLine {
                        TimelineView(.periodic(from:.now,by:30)){context in
                            let now=context.date
                            if dates.contains(where:{SchoolClock.calendar.isDate($0,inSameDayAs:now)}) {
                                let p=s.periods.first{p in
                                    guard let start=SchoolClock.at(now,p.start),let end=SchoolClock.at(now,p.end) else{return false}
                                    return start<=now && now<end
                                }
                                let label=p.map{"第 \($0.number) 节"} ?? "非上课节次 / 课间"
                                HStack{
                                    Label("当前 \(NLFormat.time(now)) · \(label)",systemImage:"clock")
                                    Spacer()
                                    Image(systemName:"arrow.left.and.right").accessibilityLabel("左右滑动切换教学周")
                                }.font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    weekGridCard(s, dates: dates, items: courseItems)
                    if courseItems.isEmpty { emptyWeekHint(s, monday: monday) }
                    weekConflicts(s, monday: monday)
                } else {
                    noSemesterCard
                }
                weekList(dates: allDates, items: items)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 24)
        }
    }

    private func weekGridCard(_ s: Semester, dates: [Date], items: [Occurrence]) -> some View {
        var theme = store.data.settings.theme
        if verticalSizeClass == .compact && theme.density == "auto" {theme.density="compact"}
        let metrics = WeekGridMetrics(periods: s.periods, items: items, theme: theme)
        return GeometryReader { geo in
            WeekGrid(term: s, dates: dates, items: items,
                     columnWidth: WeekGridMetrics.columnWidth(total: geo.size.width - 2, days: dates.count),
                     onSelect: { selection = $0 }, theme: theme, showCurrentTime: theme.nowLine,
                     onAction: { item, action in quickSheet = CourseQuickSheet(item: item, action: action) })
        }
        .frame(height: metrics.totalHeight)
        .padding(.horizontal, 4)
        .background(theme.background == "system" ? Color(uiColor: .secondarySystemGroupedBackground) : Color(hex: theme.background),
                    in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .simultaneousGesture(DragGesture(minimumDistance: 40).onEnded { value in
            let x = value.translation.width, y = value.translation.height
            if abs(x) > 55 && abs(x) > abs(y) * 1.6 { shift(x < 0 ? 1 : -1) }
        })
    }

    @ViewBuilder
    private func emptyWeekHint(_ s: Semester, monday: Date) -> some View {
        let hasCourses = store.data.courses.contains { $0.semesterID == s.id }
        InfoCard {
            Label(hasCourses ? "这一周没有课程" : "「\(s.name)」还没有课程", systemImage: "moon.zzz")
                .font(.subheadline.weight(.medium))
            if hasCourses {
                if let next = ScheduleEngine.nextCourseDate(store.data, semester: s, onOrAfter: SchoolClock.add(7, monday)) {
                    Button("跳到下一次有课的一周", icon: "forward.end") { date = next }
                        .buttonStyle(.bordered)
                } else if let first = SchoolClock.parse(s.startDate) {
                    Button("回到学期第一周", icon: "arrow.uturn.backward") { date = first }
                        .buttonStyle(.bordered)
                }
            } else {
                HStack {
                    Button("导入 JSON 课表", icon: "square.and.arrow.down") { edit = .importSchedule }
                        .buttonStyle(.borderedProminent)
                    Button("添加课程", icon: "plus") { edit = .course }
                        .buttonStyle(.bordered)
                }
            }
        }
    }

    @ViewBuilder
    private func weekConflicts(_ s: Semester, monday: Date) -> some View {
        let end = SchoolClock.add(7, monday)
        let conflicts = ScheduleEngine.conflicts(store.data, semester: s).filter { $0.0.start >= monday && $0.0.start < end }
        if !conflicts.isEmpty {
            Label("本周存在 \(conflicts.count) 处重叠课程；可在课程列表中检查。", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange).font(.footnote)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var noSemesterCard: some View {
        InfoCard {
            EmptyState(icon: "calendar", title: "尚未创建学期", subtitle: "导入 JSON 课表，或手动创建一个新学期。")
            HStack {
                Button("导入 JSON 课表", icon: "square.and.arrow.down") { edit = .importSchedule }
                    .buttonStyle(.borderedProminent)
                Button("创建学期", icon: "plus") { edit = .term }
                    .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func weekList(dates: [Date], items: [Occurrence]) -> some View {
        InfoCard {
            Label("本周安排", systemImage: "list.bullet.rectangle").font(.headline)
            if items.isEmpty { Text("暂无课程或学习事项").font(.subheadline).foregroundStyle(.secondary) }
            ForEach(dates, id: \.self) { day in
                let rows = items.filter { $0.start < SchoolClock.add(1, day) && $0.end > day }
                if !rows.isEmpty {
                    Text("\(NLFormat.weekdays[SchoolClock.weekday(day) - 1]) · \(SchoolClock.day(day))")
                        .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    ForEach(rows) { item in
                        Button { selection = item } label: { OccurrenceRow(item: item) }.buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: Month view

    private var monthView: some View {
        let cal = SchoolClock.calendar
        let first = cal.dateInterval(of: .month, for: date)?.start ?? date
        let gridStart = SchoolClock.monday(first)
        let days = (0..<42).map { SchoolClock.add($0, gridStart) }
        let rows = ScheduleEngine.occurrences(store.data, from: gridStart, to: SchoolClock.add(42, gridStart))
        return ScrollView {
            VStack(spacing: 14) {
                monthGrid(days: days, rows: rows, first: first)
                selectedDayCard
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 24)
        }
    }

    private func monthGrid(days: [Date], rows: [Occurrence], first: Date) -> some View {
        let cal = SchoolClock.calendar
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
            ForEach(NLFormat.weekdays, id: \.self) { Text($0).font(.caption2).foregroundStyle(.secondary) }
            ForEach(days, id: \.self) { day in
                let dayItems = rows.filter { $0.start < SchoolClock.add(1, day) && $0.end > day }
                let selected = cal.isDate(day, inSameDayAs: date)
                let inMonth = cal.isDate(day, equalTo: first, toGranularity: .month)
                Button { date = day } label: {
                    VStack(spacing: 5) {
                        Text("\(cal.component(.day, from: day))")
                            .font(.subheadline.weight(selected ? .bold : .regular))
                        HStack(spacing: 2) {
                            ForEach(Array(dayItems.prefix(3))) { item in
                                Circle().fill(selected ? Color.white : Color(hex: item.color)).frame(width: 5, height: 5)
                            }
                        }
                        .frame(height: 6)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .foregroundStyle(selected ? Color.white : inMonth ? Color.primary : Color.secondary.opacity(0.5))
                    .background(selected ? Color.accentColor : Color.secondary.opacity(cal.isDateInToday(day) ? 0.16 : 0.05),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(10)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var selectedDayCard: some View {
        let items = ScheduleEngine.day(store.data, date)
        return InfoCard {
            Label(date.formatted(.dateTime.month().day().weekday(.wide)), systemImage: "calendar.day.timeline.leading")
                .font(.headline)
            if items.isEmpty {
                Text("当天没有课程或学习事项").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(items) { item in
                Button { selection = item } label: { OccurrenceRow(item: item) }.buttonStyle(.plain)
            }
        }
    }

    // MARK: Course list

    private var courseList: some View {
        List {
            if let s = store.data.activeSemester {
                Section {
                    let courses = store.data.courses.filter { $0.semesterID == s.id }
                    if courses.isEmpty { Text("暂无课程").foregroundStyle(.secondary) }
                    ForEach(courses) { c in
                        NavigationLink {
                            CourseEditor(course: c, semester: s)
                        } label: {
                            HStack {
                                RoundedRectangle(cornerRadius: 3).fill(Color(hex:store.data.settings.theme.automaticColors ? ScheduleEngine.courseColor(c.name,palette:store.data.settings.theme.palette) : c.color)).frame(width: 4, height: 35)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(c.name).font(.headline)
                                    Text(c.extraOnly == true ? "仅额外加课 · "+c.location : "\(NLFormat.weekdays[c.weekday - 1]) 第 \(c.startPeriod)–\(c.endPeriod) 节 · \(c.location)")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                eventDelete = nil; pendingDelete = c.id; confirmDelete = true
                            } label: { Label("删除", systemImage: "trash") }
                        }
                    }
                } header: {
                    Label(s.name, systemImage: "graduationcap")
                }
            } else {
                EmptyState(icon: "calendar", title: "没有学期", subtitle: "先创建或导入课表。")
            }
            Section {
                if store.data.scheduleEvents.isEmpty { Text("暂无学习事项").foregroundStyle(.secondary) }
                ForEach(store.data.scheduleEvents.sorted { $0.start < $1.start }) { e in
                    NavigationLink {
                        if let task=store.data.tasks.first(where:{$0.id==e.id}){StudyTaskEditor(task:task)}
                        else if let exam=store.data.exams.first(where:{$0.id==e.id}){ExamEditor(exam:exam)}
                        else{EventEditor(event:e)}
                    } label: {
                        VStack(alignment: .leading) {
                            Text(e.title).strikethrough(e.done)
                            Text(e.start.formatted()).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            pendingDelete = nil; eventDelete = e.id; confirmDelete = true
                        } label: { Label("删除", systemImage: "trash") }
                    }
                }
            } header: {
                Label("学习事项（作业 / 考试 / 待办）", systemImage: "checklist")
            }
        }
        .confirmationDialog("确认删除此记录？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("删除", icon: "trash", role: .destructive) {
                if let id = pendingDelete { store.deleteCourse(id) }
                if let id = eventDelete { store.perform { $0.removeScheduleItem(id) } }
                pendingDelete = nil; eventDelete = nil
            }
            Button("取消", icon: "xmark", role: .cancel) { pendingDelete = nil; eventDelete = nil }
        }
    }

    // MARK: Templates and exports

    private func template() {
        do {
            guard let url = Bundle.main.url(forResource: "course-template", withExtension: "json") else { throw NLFailure("内置模板资源缺失") }
            export = ExportItem(name: "nailong-course-template.json", type: .json, data: try Data(contentsOf: url))
        } catch { store.report(error) }
    }

    private func exportSchedule(_ type: UTType) {
        do {
            guard let term = store.data.activeSemester else { throw NLFailure("请先创建学期") }
            let data = store.data
            if type == .json {
                export = ExportItem(name: "nailong-\(FileAccess.safeName(term.name)).json", type: .json,
                                    data: try NLJSON.encode(ScheduleFile.make(data, term)))
            } else if type == .commaSeparatedText {
                export = ExportItem(name: "nailong-课程.csv", type: .commaSeparatedText, data: ExportService.csv(data, term))
            } else if type == .png {
                let start = SchoolClock.monday(date)
                let items = ScheduleEngine.occurrences(data, from: start, to: SchoolClock.add(7, start), includePersonal: false)
                let days = ScheduleEngine.visibleDays(monday: start, items: items, theme: data.settings.theme)
                export = ExportItem(name: "nailong-周课表.png", type: .png, data: try ExportService.weekImage(term: term, days: days, items: items, theme: data.settings.theme))
            } else {
                export = ExportItem(name: "nailong-课表.ics", type: type, data: ExportService.ics(data, term))
            }
        } catch { store.report(error) }
    }
}


// MARK: - Adaptive week grid
private struct WeekGridMetrics {
    static let spacing: CGFloat = 2
    static let headerHeight: CGFloat = 40
    static let axisWidth: CGFloat = 32
    let heights: [CGFloat]
    init(periods: [Period], items: [Occurrence], theme: TimetableTheme) {
        let count = max(1, items.count)
        heights = periods.map { p in
            let hits = items.filter { ($0.firstPeriod ?? 1) <= p.number && ($0.lastPeriod ?? 1) >= p.number }
            switch theme.density {
            case "compact": return 43
            case "comfortable": return 72
            default:
                let base: CGFloat = count > 24 ? 42 : count > 14 ? 50 : 58
                return min(76, max(38, base + (hits.isEmpty ? -12 : 0) + (hits.contains { $0.firstPeriod == $0.lastPeriod } ? 8 : 0)))
            }
        }
    }
    static func columnWidth(total: CGFloat, days: Int) -> CGFloat {
        let n = CGFloat(max(1, days))
        return max(24, floor((total - axisWidth - spacing * n) / n))
    }
    func y(_ number: Int) -> CGFloat {
        heights.prefix(max(0, number - 1)).reduce(0, +) + CGFloat(max(0, number - 1)) * Self.spacing
    }
    var gridHeight: CGFloat { heights.reduce(0, +) + CGFloat(max(0, heights.count - 1)) * Self.spacing }
    var totalHeight: CGFloat { Self.headerHeight + Self.spacing + gridHeight + 16 }
    func span(_ first: Int, _ last: Int) -> CGFloat {
        guard first >= 1, last >= first, last <= heights.count else { return 0 }
        return y(last) + heights[last - 1] - y(first)
    }
    func position(_ date: Date, periods: [Period], day: Date) -> CGFloat? {
        guard SchoolClock.calendar.isDate(date, inSameDayAs: day), let first = periods.first,
              let last = periods.last, let start = SchoolClock.at(day, first.start),
              let end = SchoolClock.at(day, last.end), date >= start, date <= end else { return nil }
        for p in periods {
            guard let a = SchoolClock.at(day, p.start), let b = SchoolClock.at(day, p.end) else { continue }
            if date < a { return max(0, y(p.number) - Self.spacing / 2) }
            if date <= b {
                return y(p.number) + heights[p.number - 1] * CGFloat(date.timeIntervalSince(a) / max(1,b.timeIntervalSince(a)))
            }
        }
        return nil
    }
}
enum CourseQuickAction { case edit, change, note, task }
struct CourseQuickSheet: Identifiable {
    let item: Occurrence
    let action: CourseQuickAction
    var id: String { item.id + String(describing: action) }
}
struct WeekGrid: View {
    let term: Semester
    let dates: [Date]
    let items: [Occurrence]
    var columnWidth: CGFloat = 83
    var onSelect: ((Occurrence) -> Void)? = nil
    var theme = TimetableTheme()
    var showCurrentTime = false
    var onAction: ((Occurrence, CourseQuickAction) -> Void)? = nil
    private var metrics: WeekGridMetrics { .init(periods: term.periods, items: items, theme: theme) }
    var body: some View {
        Group {
            if showCurrentTime {
                TimelineView(.periodic(from: .now, by: 30)) { context in content(now: context.date) }
            } else { content(now: nil) }
        }.padding(.vertical, 8)
    }
    private func content(now: Date?) -> some View {
        HStack(alignment: .top, spacing: WeekGridMetrics.spacing) {
            VStack(spacing: WeekGridMetrics.spacing) {
                Color.clear.frame(width: WeekGridMetrics.axisWidth, height: WeekGridMetrics.headerHeight)
                ForEach(term.periods) { p in
                    VStack(spacing: 1) {
                        Text(String(p.number)).font(.caption.bold())
                        Text(p.start).font(.system(size: 8)).monospacedDigit()
                        Text(p.end).font(.system(size: 8)).monospacedDigit()
                    }.frame(width: WeekGridMetrics.axisWidth, height: metrics.heights[p.number - 1])
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(dates, id: \.self) { day in
                WeekGridDayColumn(day: day, periods: term.periods,
                    items: items.filter { SchoolClock.calendar.isDate($0.start, inSameDayAs: day) },
                    column: columnWidth, metrics: metrics, theme: theme, now: now, onSelect: onSelect, onAction: onAction)
            }
        }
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
    let column: CGFloat
    let metrics: WeekGridMetrics
    let theme: TimetableTheme
    let now: Date?
    let onSelect: ((Occurrence) -> Void)?
    let onAction: ((Occurrence, CourseQuickAction) -> Void)?
    private var isToday: Bool { SchoolClock.calendar.isDateInToday(day) }
    private func placements() -> [WeekGridPlacement] {
        // Connected interval clusters share one lane count; greedy assignment prevents overlaps.
        let sorted = items.sorted { a,b in a.start == b.start ? a.id < b.id : a.start < b.start }
        var groups: [[Occurrence]] = []
        var maxEnd: Date?
        for item in sorted {
            if let e = maxEnd, item.start < e, !groups.isEmpty {
                groups[groups.count - 1].append(item); maxEnd = max(e, item.end)
            } else { groups.append([item]); maxEnd = item.end }
        }
        return groups.flatMap { group -> [WeekGridPlacement] in
            var ends: [Date] = []
            var lanes: [(Occurrence, Int)] = []
            for item in group {
                let lane = ends.firstIndex { $0 <= item.start } ?? ends.count
                if lane == ends.count { ends.append(item.end) } else { ends[lane] = item.end }
                lanes.append((item, lane))
            }
            let width = column / CGFloat(max(1, ends.count))
            return lanes.compactMap { item,lane in
                guard let a = item.firstPeriod, let b = item.lastPeriod, metrics.span(a,b) > 0 else { return nil }
                return WeekGridPlacement(item: item, width: max(1,width-1), height: metrics.span(a,b),
                                         x: CGFloat(lane)*width, y: metrics.y(a))
            }
        }
    }
    var body: some View {
        VStack(spacing: WeekGridMetrics.spacing) {
            VStack(spacing: 2) {
                Text(NLFormat.weekdays[SchoolClock.weekday(day)-1]).font(.caption2)
                Text(String(SchoolClock.calendar.component(.day, from: day))).font(.subheadline.bold())
                    .frame(width: 25, height: 22)
                    .foregroundStyle(isToday ? Color.white : Color.primary)
                    .background(isToday ? Color.accentColor : Color.clear, in: Capsule())
            }.frame(width: column, height: WeekGridMetrics.headerHeight)
            ZStack(alignment: .topLeading) {
                VStack(spacing: WeekGridMetrics.spacing) {
                    ForEach(periods) { p in
                        RoundedRectangle(cornerRadius: 5).fill(Color.secondary.opacity(isToday ? 0.11 : 0.06))
                            .frame(width: column, height: metrics.heights[p.number-1])
                    }
                }
                ForEach(placements()) { p in
                    Button { onSelect?(p.item) } label: {
                        WeekGridCourseCard(item: p.item, width: p.width, height: p.height, theme: theme)
                    }.buttonStyle(.plain)
                    .accessibilityLabel("\(p.item.title)，\(NLFormat.range(p.item))，\(p.item.location)")
                    .contextMenu {
                        if let onAction {
                            Button("编辑课程", icon: "pencil") { onAction(p.item,.edit) }
                            Button(p.item.extraLessonID == nil ? "停课 / 调课" : "修改 / 取消加课", icon: "calendar.badge.clock") { onAction(p.item,.change) }
                            Button("创建笔记", icon: "note.text") { onAction(p.item,.note) }
                            Button("创建任务", icon: "checklist") { onAction(p.item,.task) }
                        }
                    }
                    .offset(x:p.x,y:p.y)
                }
                if let now, let y = metrics.position(now, periods: periods, day: day) {
                    Rectangle().fill(Color.red).frame(width: column,height: 2).offset(y: y)
                    Circle().fill(Color.red).frame(width: 6,height: 6).offset(x: -1,y: y-2)
                }
            }.frame(width:column,height:metrics.gridHeight,alignment:.topLeading)
        }
    }
}
private struct WeekGridCourseCard: View {
    let item: Occurrence
    let width: CGFloat
    let height: CGFloat
    let theme: TimetableTheme
    private var color: Color { Color(hex: item.color) }
    private var design: Font.Design {
        switch theme.font {
        case "rounded": return .rounded
        case "serif": return .serif
        case "monospaced": return .monospaced
        default: return .default
        }
    }
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: theme.card == "outline" ? 4 : 7)
        VStack(alignment:.leading,spacing:2) {
            Text(item.title).font(.system(size:theme.fontSize,weight:.semibold,design:design)).lineLimit(4).minimumScaleFactor(0.75)
            if !item.location.isEmpty {
                Text(item.location).font(.system(size:max(8,theme.fontSize-2),design:design)).lineLimit(2)
            }
            if item.extraLessonID != nil { Text("加课").font(.system(size:8,weight:.bold)) }
            else if item.kind == "调课" {Text("调课").font(.system(size:8,weight:.bold))}
        }
        .foregroundStyle(theme.card == "solid" ? Color.white : Color.primary)
        .padding(.leading,5).padding(.trailing,2).padding(.vertical,3)
        .frame(width:width,height:height,alignment:.topLeading)
        .background(shape.fill(color.opacity(theme.card == "solid" ? 1 : theme.card == "outline" ? 0.10 : 0.27)))
        .overlay { shape.strokeBorder(color, lineWidth: theme.card == "outline" ? 1 : 0) }
        .overlay(alignment:.leading) { Rectangle().fill(color).frame(width:3) }
        .clipShape(shape)
    }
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
                if changes.isEmpty { EmptyState(icon:"calendar.badge.clock",title:"没有调课记录",subtitle:"点击某次课程可停课、调课；额外加课独立管理。") }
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
                Section("额外加课") {
                    NavigationLink{StandaloneLessonEditor(term:term)}label:{Label("新建一次性加课",systemImage:"plus.rectangle.on.folder")}
                    ForEach(store.data.extras.filter { ids.contains($0.courseID) }) { extra in
                        if let course = courses.first(where: { $0.id == extra.courseID }) {
                            NavigationLink {
                                ExtraLessonEditor(course: course, term: term, lesson: extra)
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(course.name)
                                    Text("\(extra.date) · 第 \(extra.startPeriod)–\(extra.endPeriod) 节").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    ForEach(courses) { course in
                        NavigationLink {
                            ExtraLessonEditor(course: course, term: term, lesson: ExtraLesson(courseID: course.id,
                                date: SchoolClock.day(term.focusDate()), startPeriod: course.startPeriod, endPeriod: course.endPeriod, location: course.location))
                        } label: { Label("新增 \(course.name) 加课", systemImage: "plus.circle") }
                    }
                }
                Section("新增调整（改变原课次）") {
                    ForEach(courses.filter{$0.extraOnly != true}) { c in
                        NavigationLink { ChangeDatePicker(course:c,term:term) } label: { Label(c.name, systemImage: "graduationcap") }
                    }
                }
            } else { Text("暂无学期") }
        }.navigationTitle("调课、停课与加课").toolbar {ToolbarItem(placement:.cancellationAction){Button("关闭", icon: "xmark"){dismiss()}}}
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
