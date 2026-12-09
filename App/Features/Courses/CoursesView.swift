import SwiftUI
import UniformTypeIdentifiers

struct CoursesView: View {
    @EnvironmentObject private var store: AppStore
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
    enum CourseSheet: String, Identifiable {
        case course, term, event, changes, importSchedule
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            if let notice = importNotice {
                importSuccessBanner(notice)
            }
            Picker("视图", selection: $mode) {
                ForEach(["周课表", "月历", "课程列表"], id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding([.horizontal, .top])
            .padding(.bottom, 6)
            if mode == "课程列表" {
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
                    Button("调课与停课记录", icon: "calendar.badge.clock") { edit = .changes }
                }
            } label: { Image(systemName: "ellipsis.circle").font(.title3) }
        }
        ToolbarItem(placement: .navigationBarTrailing) {
            Menu {
                Button("添加课程", icon: "graduationcap") { edit = store.data.activeSemester == nil ? .term : .course }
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
        let dates = (0..<7).map { SchoolClock.add($0, monday) }
        let items = ScheduleEngine.occurrences(store.data, from: monday, to: SchoolClock.add(7, monday))
        let courseItems = items.filter { $0.courseID != nil }
        return ScrollView {
            VStack(spacing: 14) {
                if let s = store.data.activeSemester {
                    weekGridCard(s, dates: dates, items: courseItems)
                    if courseItems.isEmpty { emptyWeekHint(s, monday: monday) }
                    weekConflicts(s, monday: monday)
                } else {
                    noSemesterCard
                }
                weekList(dates: dates, items: items)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 24)
        }
    }

    private func weekGridCard(_ s: Semester, dates: [Date], items: [Occurrence]) -> some View {
        GeometryReader { geo in
            WeekGrid(term: s, dates: dates, items: items,
                     columnWidth: WeekGridMetrics.columnWidth(total: geo.size.width - 8),
                     onSelect: { selection = $0 })
        }
        .frame(height: WeekGridMetrics.totalHeight(periods: s.periods.count))
        .padding(.horizontal, 4)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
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
                                RoundedRectangle(cornerRadius: 3).fill(Color(hex: c.color)).frame(width: 4, height: 35)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(c.name).font(.headline)
                                    Text("\(NLFormat.weekdays[c.weekday - 1]) 第 \(c.startPeriod)–\(c.endPeriod) 节 · \(c.location)")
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
                if store.data.events.isEmpty { Text("暂无学习事项").foregroundStyle(.secondary) }
                ForEach(store.data.events.sorted { $0.start < $1.start }) { e in
                    NavigationLink { EventEditor(event: e) } label: {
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
                if let id = eventDelete { store.perform { $0.events.removeAll { $0.id == id } } }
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
                let days = (0..<7).map { SchoolClock.add($0, start) }
                let items = ScheduleEngine.occurrences(data, from: start, to: SchoolClock.add(7, start), includePersonal: false)
                export = ExportItem(name: "nailong-周课表.png", type: .png, data: try ExportService.weekImage(term: term, days: days, items: items))
            } else {
                export = ExportItem(name: "nailong-课表.ics", type: type, data: ExportService.ics(data, term))
            }
        } catch { store.report(error) }
    }
}

// MARK: - Week grid
// Keep view builders small: geometry is computed outside ViewBuilders. The same grid is
// used by the PNG exporter, which is why it has a fixed default column width.

private enum WeekGridMetrics {
    static let cell: CGFloat = 54
    static let spacing: CGFloat = 2
    static let headerHeight: CGFloat = 40
    static let axisWidth: CGFloat = 32
    static var stride: CGFloat { cell + spacing }

    static func columnWidth(total: CGFloat) -> CGFloat {
        let usable = total - axisWidth - spacing * 7
        return max(36, floor(usable / 7))
    }
    static func totalHeight(periods: Int) -> CGFloat {
        headerHeight + CGFloat(periods) * stride + 16
    }
}

struct WeekGrid: View {
    let term: Semester
    let dates: [Date]
    let items: [Occurrence]
    var columnWidth: CGFloat = 83
    var onSelect: ((Occurrence) -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: WeekGridMetrics.spacing) {
            WeekGridPeriodAxis(periods: term.periods)
            ForEach(dates, id: \.self) { day in
                WeekGridDayColumn(
                    day: day,
                    periods: term.periods,
                    items: courses(on: day),
                    column: columnWidth,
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
            Text("")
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
        VStack(spacing: 1) {
            Text(String(period.number))
                .font(.caption.bold())
            Text(period.start)
                .font(.system(size: 8))
                .monospacedDigit()
            Text(period.end)
                .font(.system(size: 8))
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
    let column: CGFloat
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

    private var cellColor: Color {
        let opacity: Double = isToday ? 0.10 : 0.05
        return Color.secondary.opacity(opacity)
    }

    private var gridHeight: CGFloat {
        CGFloat(periods.count) * WeekGridMetrics.stride - WeekGridMetrics.spacing
    }

    // Ordinary Swift function, outside the ViewBuilder.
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
            let laneWidth: CGFloat = column / CGFloat(laneCount)
            let span: CGFloat = CGFloat(last - first + 1)
            let width: CGFloat = max(10.0, laneWidth - 1.0)
            let height: CGFloat = max(20.0, span * WeekGridMetrics.stride - WeekGridMetrics.spacing)
            let x: CGFloat = CGFloat(slot) * laneWidth
            let y: CGFloat = CGFloat(first - 1) * WeekGridMetrics.stride
            result.append(WeekGridPlacement(item: item, width: width, height: height, x: x, y: y))
        }
        return result
    }

    private var header: some View {
        VStack(spacing: 2) {
            Text(weekdayTitle).font(.caption2)
            Text(dayTitle)
                .font(.subheadline.bold())
                .frame(width: 26, height: 22)
                .foregroundStyle(isToday ? Color.white : Color.primary)
                .background(isToday ? Color.accentColor : Color.clear, in: Capsule())
        }
        .frame(width: column, height: WeekGridMetrics.headerHeight)
        .foregroundStyle(isToday ? Color.accentColor : Color.secondary)
    }

    private var backgroundCells: some View {
        VStack(spacing: WeekGridMetrics.spacing) {
            ForEach(periods) { _ in
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(cellColor)
                    .frame(width: column, height: WeekGridMetrics.cell)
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
        .frame(width: column, height: gridHeight, alignment: .topLeading)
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
        VStack(alignment: .leading, spacing: 2) {
            Text(item.title)
                .font(.system(size: 10, weight: .semibold))
                .lineLimit(4)
                .minimumScaleFactor(0.85)
            if !item.location.isEmpty {
                Text(item.location)
                    .font(.system(size: 9))
                    .lineLimit(3)
                    .foregroundStyle(Color.secondary)
            }
        }
        .foregroundStyle(Color.primary)
        .padding(.leading, 6)
        .padding(.trailing, 2)
        .padding(.vertical, 3)
        .frame(width: width, height: height, alignment: .topLeading)
    }

    private var stripe: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(courseColor)
            .frame(width: 3, height: height)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(courseColor.opacity(0.28))
            .frame(width: width, height: height)
    }

    var body: some View {
        ZStack(alignment: .leading) {
            cardBackground
            cardText
            stripe
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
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
                        NavigationLink { ChangeDatePicker(course:c,term:term) } label: { Label(c.name, systemImage: "graduationcap") }
                    }
                }
            } else { Text("暂无学期") }
        }.navigationTitle("调课与停课").toolbar {ToolbarItem(placement:.cancellationAction){Button("关闭", icon: "xmark"){dismiss()}}}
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
