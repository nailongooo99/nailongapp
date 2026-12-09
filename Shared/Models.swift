import Foundation

struct NLFailure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum SchoolClock {
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2
        c.minimumDaysInFirstWeek = 4
        if let identifier = UserDefaults.standard.string(forKey: "nailong.school.timezone"),
           let zone = TimeZone(identifier: identifier) { c.timeZone = zone }
        return c
    }
    static func day(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 1, c.month ?? 1, c.day ?? 1)
    }
    static func parse(_ text: String) -> Date? {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]), (1900...2200).contains(y),
              let date = calendar.date(from: DateComponents(year: y, month: m, day: d)), day(date) == text else { return nil }
        return date
    }
    static func minutes(_ text: String) -> Int? {
        let p = text.split(separator: ":", omittingEmptySubsequences: false)
        guard p.count == 2, p[0].count == 2, p[1].count == 2, let h = Int(p[0]), let m = Int(p[1]),
              (0..<24).contains(h), (0..<60).contains(m) else { return nil }
        let total = h * 60 + m
        return time(total) == text ? total : nil
    }
    static func time(_ minute: Int) -> String { String(format: "%02d:%02d", minute / 60, minute % 60) }
    static func at(_ day: Date, _ time: String) -> Date? {
        guard let n = minutes(time) else { return nil }
        return calendar.date(bySettingHour: n / 60, minute: n % 60, second: 0, of: day)
    }
    static func add(_ n: Int, _ day: Date) -> Date { calendar.date(byAdding: .day, value: n, to: day) ?? day }
    static func monday(_ day: Date) -> Date {
        let date = calendar.startOfDay(for: day)
        return add(-((calendar.component(.weekday, from: date) + 5) % 7), date)
    }
    static func weekday(_ day: Date) -> Int { (calendar.component(.weekday, from: day) + 5) % 7 + 1 }
    static func week(_ day: Date, start: Date) -> Int {
        (calendar.dateComponents([.day], from: monday(start), to: monday(day)).day ?? 0) / 7 + 1
    }
    static func dates(_ start: Date, _ end: Date) -> [Date] {
        let count = calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: end)).day ?? -1
        guard (0...740).contains(count) else { return [] }
        return (0...count).map { add($0, calendar.startOfDay(for: start)) }
    }
}
struct Period: Codable, Hashable, Identifiable {
    var number: Int
    var start: String
    var end: String
    var id: Int { number }
    static let standard = [
        Period(number: 1, start: "08:00", end: "08:45"), .init(number: 2, start: "08:55", end: "09:40"),
        .init(number: 3, start: "10:00", end: "10:45"), .init(number: 4, start: "10:55", end: "11:40"),
        .init(number: 5, start: "14:00", end: "14:45"), .init(number: 6, start: "14:55", end: "15:40"),
        .init(number: 7, start: "16:00", end: "16:45"), .init(number: 8, start: "16:55", end: "17:40"),
        .init(number: 9, start: "19:00", end: "19:45"), .init(number: 10, start: "19:55", end: "20:40")
    ]
}
struct Semester: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    var startDate: String
    var endDate: String
    var periods = Period.standard
    var holidays: [String] = []
    var weekCount: Int {
        guard let a = SchoolClock.parse(startDate), let b = SchoolClock.parse(endDate) else { return 0 }
        return SchoolClock.week(b, start: a)
    }
    func contains(_ date: Date) -> Bool {
        let d = SchoolClock.day(date)
        return startDate <= d && d <= endDate
    }
    /// Date a timetable view should show for this semester: today when it is inside the
    /// semester, otherwise the first day, so imported courses are visible immediately.
    func focusDate(today: Date = Date()) -> Date {
        guard let first = SchoolClock.parse(startDate) else { return today }
        return contains(today) ? today : first
    }
    static func draft() -> Semester {
        let now = SchoolClock.monday(Date())
        return Semester(name: "新学期", startDate: SchoolClock.day(now), endDate: SchoolClock.day(SchoolClock.add(139, now)))
    }
}
struct Course: Codable, Hashable, Identifiable {
    var id = UUID()
    var semesterID: UUID
    var name = ""
    var teacher = ""
    var location = ""
    var weekday = 1
    var startPeriod = 1
    var endPeriod = 2
    var weeks: [Int] = [1]
    var color = "#6F83BC"
    var notes = ""
    var extraOnly: Bool? = nil
    var subjectID: UUID? = nil // stable course master; id remains the lesson-rule ID
}
struct CourseChange: Codable, Hashable, Identifiable {
    var id = UUID()
    var courseID: UUID
    var originalDate: String
    var cancelled = false
    var newDate: String
    var startPeriod: Int
    var endPeriod: Int
    var location: String
}
/// An independent lesson: no original occurrence is moved or suppressed.
struct ExtraLesson: Codable, Hashable, Identifiable {
    var id = UUID()
    var courseID: UUID
    var date: String
    var startPeriod: Int
    var endPeriod: Int
    var location: String
}
struct NoteRevision: Codable, Hashable, Identifiable {
    var id = UUID()
    var date = Date()
    var title: String
    var body: String
    var tags: [String]
    var attachments: [Attachment]? = nil // absent in pre-1.0 revisions
    init(_ note: Note) { title = note.title; body = note.body; tags = note.tags; attachments = note.attachments }
}
struct TimetableTheme: Codable, Hashable {
    var days = "auto" // auto, five (unless weekend has class), seven
    var density = "auto" // auto, compact, comfortable
    var font = "system" // system, rounded, serif, monospaced
    var fontSize = 11.0
    var background = "system"
    var card = "soft" // soft, outline, solid
    var automaticColors = true
    var palette = ["#6679B5", "#318779", "#A56B38", "#A76085", "#537FA5", "#7770A9", "#A56957", "#60874B"]
    var nowLine = true
}
enum LockMethod: String, Codable, CaseIterable, Identifiable {
    case face, touch, password, device
    var id: String { rawValue }
    var title: String {
        switch self {
        case .face: return "面容 ID"
        case .touch: return "触控 ID"
        case .password: return "独立应用密码"
        case .device: return "系统验证（旧版）"
        }
    }
}
enum TimerMode: String, Codable, CaseIterable, Identifiable {
    case breakTime = "课间", focus = "专注", exam = "考试", study = "自习"
    var id: String { rawValue }
    var defaultMinutes: Int {
        switch self { case .breakTime: return 10; case .focus: return 25; case .exam: return 90; case .study: return 45 }
    }
    var icon: String {
        switch self { case .breakTime: return "cup.and.saucer"; case .focus: return "scope"; case .exam: return "doc.text"; case .study: return "book" }
    }
}
struct TimerSession: Codable, Hashable, Identifiable {
    var id = UUID()
    var mode: TimerMode
    var title: String
    var start: Date
    var end: Date
    var subjectID: UUID? = nil
    var occurrence: Occurrence {
        Occurrence(id:"timer-"+id.uuidString,title:title,location:"",start:start,end:end,color:"#348F80",kind:mode.rawValue)
    }
}
struct PersonalEvent: Codable, Hashable, Identifiable {
    var id = UUID()
    var title = ""
    var start = Date()
    var end = Date().addingTimeInterval(3600)
    var allDay = false
    var location = ""
    var notes = ""
    var color = "#348F80"
    var kind = "个人日程"
    var done = false
    var courseID: UUID? = nil // optional task-to-course relation
}
struct NoteFolder: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    var parentID: UUID? = nil
}
struct Note: Codable, Hashable, Identifiable {
    var id = UUID()
    var title = ""
    var body = ""
    var folderID: UUID? = nil
    var courseID: UUID? = nil
    var subjectID: UUID? = nil
    var tags: [String] = []
    var pinned = false
    var favorite = false
    var created = Date()
    var modified = Date()
    var deleted: Date? = nil
    var attachments: [Attachment] = []
    var revisions: [NoteRevision]? = nil
    var history: [NoteRevision] { get { revisions ?? [] } set { revisions = newValue } }
    /// UUID links do not break when a note title changes.
    var linkedNoteIDs: Set<UUID> { NoteLinks.ids(body, scheme: "nailong-note") }
}
enum NoteFormatting {
    static func insert(_ text: String, range: NSRange, prefix: String, suffix: String = "", placeholder: String = "") -> (text: String, range: NSRange) {
        let source = text as NSString
        let location = min(max(0,range.location),source.length)
        let safe = NSRange(location: location, length: min(max(0,range.length), source.length-location))
        let selected = safe.length > 0 ? source.substring(with:safe) : placeholder
        let replacement = prefix + selected + suffix
        return (source.replacingCharacters(in:safe,with:replacement),
                NSRange(location:location + (prefix as NSString).length, length:(selected as NSString).length))
    }
}
enum NoteLinks {
    static func ids(_ body: String, scheme: String) -> Set<UUID> {
        let pattern = NSRegularExpression.escapedPattern(for: scheme) + "://([0-9A-Fa-f-]{36})"
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        return Set(re.matches(in: body, range: NSRange(body.startIndex..., in: body)).compactMap {
            guard let range = Range($0.range(at: 1), in: body) else { return nil }
            return UUID(uuidString: String(body[range]))
        })
    }
    static func label(_ title: String) -> String {
        title.replacingOccurrences(of: "[", with: "［").replacingOccurrences(of: "]", with: "］")
            .replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\\", with: "＼")
    }
    static func backlinks(to id: UUID, in notes: [Note]) -> [Note] {
        notes.filter { $0.id != id && $0.deleted == nil && $0.linkedNoteIDs.contains(id) }
    }
}

struct Preferences: Codable, Hashable {
    var reminders = false
    var reminderMinutes = 10
    var calendarSync = false
    var liveActivities = false
    var autoLive = false
    var liveLead = 10
    var widgetPrivate = false
    var appearance = "system"
    var accent = "#6F83BC"
    var appLock = false
    var timetable: TimetableTheme? = nil
    var lockMethods: [LockMethod]? = nil
    var schoolTimeZone: String? = nil
    var customTabs: [String]? = nil
    var spotlightEnabled: Bool? = nil
    var theme: TimetableTheme { get { timetable ?? TimetableTheme() } set { timetable = newValue } }
    var methods: [LockMethod] { get { lockMethods ?? (appLock ? [.device] : []) } set { lockMethods = newValue; appLock = !newValue.isEmpty } }
}
struct NLData: Codable, Hashable {
    var semesters: [Semester] = []
    var activeSemesterID: UUID? = nil
    var courses: [Course] = []
    var changes: [CourseChange] = []
    var extraLessons: [ExtraLesson]? = nil
    var extras: [ExtraLesson] { get { extraLessons ?? [] } set { extraLessons = newValue } }
    var events: [PersonalEvent] = []
    var timerSession: TimerSession? = nil
    var folders: [NoteFolder] = []
    var notes: [Note] = []
    var settings = Preferences()
    var courseSubjects: [CourseSubject]? = nil
    var studyTasks: [StudyTask]? = nil
    var examRecords: [ExamRecord]? = nil
    var focusRecords: [FocusRecord]? = nil
    var activeSemester: Semester? { semesters.first { $0.id == activeSemesterID } }
}
struct Occurrence: Codable, Hashable, Identifiable {
    var id: String
    var courseID: UUID? = nil
    var eventID: UUID? = nil
    var title: String
    var teacher: String = ""
    var location: String
    var start: Date
    var end: Date
    var color: String
    var allDay = false
    var done = false
    var originalDate: String? = nil
    var extraLessonID: UUID? = nil
    var kind: String? = nil
    var firstPeriod: Int? = nil
    var lastPeriod: Int? = nil
    var notes = ""
}
enum ScheduleEngine {
    static func courseColor(_ name: String, palette: [String]) -> String {
        let colors = palette.isEmpty ? TimetableTheme().palette : palette
        let key = name.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping.lowercased()
        let hash = key.utf8.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1)) &* 1099511628211 }
        return colors[Int(hash % UInt64(colors.count))]
    }
    static func visibleDays(monday: Date, items: [Occurrence], theme: TimetableTheme) -> [Date] {
        let hasWeekend = items.contains { $0.courseID != nil && SchoolClock.weekday($0.start) >= 6 }
        return (0..<(theme.days == "seven" || hasWeekend ? 7 : 5)).map { SchoolClock.add($0, monday) }
    }
    static func next(_ d: NLData, now: Date = Date()) -> Occurrence? {
        guard let s = d.activeSemester, let end = SchoolClock.parse(s.endDate) else { return nil }
        return occurrences(d, from: now, to: SchoolClock.add(1, end), includePersonal: false)
            .first { $0.start >= now }
    }
    static func baseMatches(_ course: Course, _ semester: Semester, _ day: Date) -> Bool {
        guard let first = SchoolClock.parse(semester.startDate), semester.contains(day) else { return false }
        return course.extraOnly != true && SchoolClock.weekday(day) == course.weekday && course.weeks.contains(SchoolClock.week(day, start: first))
    }
    static func occurrences(_ data: NLData, from: Date, to: Date, includePersonal: Bool = true, semesterID: UUID? = nil) -> [Occurrence] {
        guard from < to else { return [] }
        var result: [Occurrence] = []
        let selected = semesterID ?? data.activeSemesterID
        if let semester = data.semesters.first(where: { $0.id == selected }),
           let termStart = SchoolClock.parse(semester.startDate), let termEnd = SchoolClock.parse(semester.endDate) {
            for course in data.courses where course.semesterID == semester.id {
                let changes = data.changes.filter { $0.courseID == course.id }
                let start = max(SchoolClock.calendar.startOfDay(for: from), termStart)
                let end = min(SchoolClock.calendar.startOfDay(for: to), termEnd)
                for date in SchoolClock.dates(start, end) where baseMatches(course, semester, date) {
                    let key = SchoolClock.day(date)
                    guard !semester.holidays.contains(key), !changes.contains(where: { $0.originalDate == key }) else { continue }
                    if let item = make(course, semester, date, key, course.startPeriod, course.endPeriod, course.location) {
                        result.append(item)
                    }
                }
                for change in changes where !change.cancelled {
                    guard let date = SchoolClock.parse(change.newDate) else { continue }
                    if var item = make(course, semester, date, change.originalDate, change.startPeriod, change.endPeriod, change.location) {
                        item.kind = "调课"
                        result.append(item)
                    }
                }
                for extra in data.extras where extra.courseID == course.id {
                    guard let date = SchoolClock.parse(extra.date),
                          var item = make(course, semester, date, extra.date, extra.startPeriod, extra.endPeriod, extra.location) else { continue }
                    item.id = "extra-\(extra.id.uuidString)"
                    item.originalDate = nil
                    item.extraLessonID = extra.id
                    item.kind = "额外加课"
                    result.append(item)
                }
            }
        }
        if data.settings.theme.automaticColors {
            for i in result.indices {
                result[i].color = courseColor(result[i].title, palette: data.settings.theme.palette)
            }
        }
        if includePersonal {
            result += data.scheduleEvents.map {
                Occurrence(id: "event-\($0.id.uuidString)", eventID: $0.id, title: $0.title, location: $0.location,
                           start: $0.start, end: $0.end, color: $0.color, allDay: $0.allDay, done: $0.done, kind: $0.kind, notes: $0.notes)
            }
        }
        return result.filter { $0.start < to && $0.end > from }.sorted {
            $0.start == $1.start ? $0.id < $1.id : $0.start < $1.start
        }
    }
    static func make(_ c: Course, _ s: Semester, _ date: Date, _ original: String, _ p: Int, _ q: Int, _ room: String) -> Occurrence? {
        guard let a = s.periods.first(where: { $0.number == p }), let b = s.periods.first(where: { $0.number == q }),
              let start = SchoolClock.at(date, a.start), let end = SchoolClock.at(date, b.end), start < end else { return nil }
        return Occurrence(id: "\(c.id.uuidString)-\(original)", courseID: c.id, title: c.name, teacher: c.teacher,
                          location: room, start: start, end: end, color: c.color, originalDate: original,
                          firstPeriod: p, lastPeriod: q, notes: c.notes)
    }
    /// First course meeting of a semester at or after `date` (used by "jump to the next class").
    static func nextCourseDate(_ data: NLData, semester: Semester, onOrAfter date: Date) -> Date? {
        guard let end = SchoolClock.parse(semester.endDate) else { return nil }
        let from = SchoolClock.calendar.startOfDay(for: date)
        let all = occurrences(data, from: from, to: SchoolClock.add(1, end), includePersonal: false, semesterID: semester.id)
        return all.first?.start
    }
    static func day(_ data: NLData, _ date: Date) -> [Occurrence] {
        let start = SchoolClock.calendar.startOfDay(for: date)
        return occurrences(data, from: start, to: SchoolClock.add(1, start))
    }
    static func conflicts(_ data: NLData, semester: Semester) -> [(Occurrence, Occurrence)] {
        guard let a = SchoolClock.parse(semester.startDate), let b = SchoolClock.parse(semester.endDate) else { return [] }
        let all = occurrences(data, from: a, to: SchoolClock.add(1,b), includePersonal: false, semesterID: semester.id)
        var result: [(Occurrence, Occurrence)] = []
        for (i, x) in all.enumerated() {
            for y in all.dropFirst(i+1) {
                if y.start >= x.end { break }
                result.append((x,y))
                if result.count >= 100 { return result }
            }
        }
        return result
    }
}
enum NLValidate {
    static func check(_ condition: Bool, _ message: String) throws {
        if !condition { throw NLFailure(message) }
    }
    static func color(_ c: String) -> Bool {
        c.count == 7 && c.hasPrefix("#") && c.dropFirst().allSatisfy { "0123456789abcdefABCDEF".contains($0) }
    }
    static func semester(_ s: Semester) throws {
        try check(!s.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "学期名称不能为空")
        guard let a = SchoolClock.parse(s.startDate), let b = SchoolClock.parse(s.endDate) else { throw NLFailure("学期日期必须为 yyyy-MM-dd") }
        try check(a <= b && !SchoolClock.dates(a,b).isEmpty && s.weekCount <= 54, "学期日期范围无效（最长 54 教学周）")
        try check((1...24).contains(s.periods.count), "每日节数必须在 1–24 节之间")
        var last = -1
        for (i,p) in s.periods.enumerated() {
            guard let a = SchoolClock.minutes(p.start), let b = SchoolClock.minutes(p.end) else { throw NLFailure("第 \(p.number) 节时间须为 HH:mm") }
            try check(p.number == i+1 && a >= last && b > a, "节次须连续，时间不能重叠或倒序（第 \(i+1) 节）")
            last = b
        }
        try check(Set(s.holidays).count == s.holidays.count && s.holidays.allSatisfy { d in
            SchoolClock.parse(d).map(s.contains) ?? false
        }, "停课日期重复或不在学期内")
    }
    static func course(_ c: Course, _ s: Semester) throws {
        try check(!c.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "课程名称不能为空")
        try check((1...7).contains(c.weekday), "\(c.name)：weekday 须为 1–7（周一至周日）")
        try check(c.startPeriod >= 1 && c.endPeriod >= c.startPeriod && c.endPeriod <= s.periods.count, "\(c.name)：节次越界")
        if c.extraOnly == true {
            try check(c.weeks.isEmpty, "\(c.name)：仅加课课程不得设置重复周次")
        } else {
            try check(!c.weeks.isEmpty && Set(c.weeks).count == c.weeks.count && c.weeks.allSatisfy { $0 >= 1 && $0 <= s.weekCount }, "\(c.name)：周次为空、重复或越界")
        }
        try check(color(c.color), "\(c.name)：颜色须为 #RRGGBB")
    }
    static func unique<T: Hashable>(_ items: [T], _ label: String) throws {
        try check(Set(items).count == items.count, "\(label) ID 重复")
    }
    static func data(_ d: NLData) throws {
        try unique(d.semesters.map(\.id), "学期")
        try unique(d.courses.map(\.id), "课程")
        try unique(d.events.map(\.id), "日程")
        try unique(d.changes.map(\.id), "调课")
        try unique(d.extras.map(\.id), "额外加课")
        try unique(d.notes.map(\.id), "笔记")
        try unique(d.folders.map(\.id), "文件夹")
        if let id = d.activeSemesterID { try check(d.semesters.contains { $0.id == id }, "当前学期不存在") }
        for s in d.semesters { try semester(s) }
        for c in d.courses {
            guard let s = d.semesters.first(where: { $0.id == c.semesterID }) else { throw NLFailure("课程所属学期不存在") }
            try course(c,s)
        }
        try unique(d.changes.map { "\($0.courseID)-\($0.originalDate)" }, "调课日期")
        for x in d.changes {
            guard let c = d.courses.first(where: { $0.id == x.courseID }),
                  let s = d.semesters.first(where: { $0.id == c.semesterID }),
                  let date = SchoolClock.parse(x.originalDate), ScheduleEngine.baseMatches(c,s,date) else { throw NLFailure("调课原始课程或日期无效") }
            if !x.cancelled {
                try check(SchoolClock.parse(x.newDate).map(s.contains) ?? false, "调课目标日期必须在学期内")
                try check(x.startPeriod >= 1 && x.endPeriod >= x.startPeriod && x.endPeriod <= s.periods.count, "调课节次无效")
            }
        }
        for x in d.extras {
            guard let c = d.courses.first(where: { $0.id == x.courseID }),
                  let s = d.semesters.first(where: { $0.id == c.semesterID }) else { throw NLFailure("加课关联课程不存在") }
            try check(SchoolClock.parse(x.date).map(s.contains) ?? false, "加课日期必须在学期内")
            try check(x.startPeriod >= 1 && x.endPeriod >= x.startPeriod && x.endPeriod <= s.periods.count, "加课节次无效")
        }
        if let timer=d.timerSession {
            try check(timer.end > timer.start && timer.end.timeIntervalSince(timer.start) <= 8*3600 && !timer.title.isEmpty, "计时器时间无效")
        }
        for e in d.events {
            if let id=e.courseID {try check(d.courses.contains{$0.id==id},"学习事项关联课程不存在")}
            try check(!e.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && e.start < e.end && color(e.color), "个人日程名称、颜色或起止时间无效")
        }
        for f in d.folders { try check(!f.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "文件夹名称不能为空") }
        for n in d.notes {
            if let id = n.folderID { try check(d.folders.contains { $0.id == id }, "笔记所属文件夹不存在") }
            if let id = n.courseID { try check(d.courses.contains { $0.id == id }, "笔记关联课程不存在") }
            try unique(n.attachments.map(\.id), "附件")
            try unique(n.history.map(\.id), "笔记历史")
            try check(n.history.count <= 30, "每条笔记最多保留 30 个历史版本")
            try check(n.attachments.allSatisfy { !$0.name.isEmpty && $0.byteCount >= 0 && $0.byteCount <= AttachmentDisk.limit }, "单个附件不能为空或超过 100 MB")
        }
        try check((0...120).contains(d.settings.reminderMinutes) && (1...60).contains(d.settings.liveLead), "提醒时间设置无效")
        try check(["system","light","dark"].contains(d.settings.appearance) && color(d.settings.accent), "外观设置无效")
        let theme = d.settings.theme
        try check(["auto","five","seven"].contains(theme.days) && ["auto","compact","comfortable"].contains(theme.density)
            && ["system","rounded","serif","monospaced"].contains(theme.font)
            && (8...18).contains(theme.fontSize) && ["soft","outline","solid"].contains(theme.card)
            && (theme.background == "system" || color(theme.background))
            && (1...12).contains(theme.palette.count) && theme.palette.allSatisfy(color), "课表主题设置无效")
        try ExtendedDomain.validate(d)
        try unique(d.settings.methods, "应用锁方式")
        try check(d.settings.appLock == !d.settings.methods.isEmpty, "应用锁设置不一致")
    }
}

struct ScheduleFile: Codable {
    var schemaVersion: Int
    var semester: Term
    var periods: [Period]
    var courses: [Entry]
    var changes: [Change]?
    var extraLessons: [Extra]? = nil
    struct Term: Codable { var name: String; var startDate: String; var endDate: String; var holidays: [String]? }
    struct Entry: Codable {
        var id: String
        var name: String
        var teacher: String?
        var location: String?
        var weekday: Int
        var startPeriod: Int
        var endPeriod: Int
        var weeks: [Int]
        var color: String?
        var notes: String?
        var extraOnly: Bool? = nil
    }
    struct Extra: Codable {
        var courseId: String
        var date: String
        var startPeriod: Int
        var endPeriod: Int
        var location: String?
    }
    struct Change: Codable {
        var courseId: String
        var originalDate: String
        var cancelled: Bool
        var newDate: String?
        var startPeriod: Int?
        var endPeriod: Int?
        var location: String?
    }
    func materialize() throws -> NLData {
        try NLValidate.check(schemaVersion == 1, "不支持的课表 schemaVersion")
        try NLValidate.check(courses.count <= 1000 && (changes?.count ?? 0) <= 2000 && (extraLessons?.count ?? 0) <= 2000, "课表记录过多")
        try NLValidate.unique(courses.map(\.id), "JSON 课程")
        let s = Semester(name: semester.name, startDate: semester.startDate, endDate: semester.endDate, periods: periods, holidays: semester.holidays ?? [])
        var d = NLData(semesters: [s], activeSemesterID: s.id)
        var map: [String: Course] = [:]
        for e in courses {
            try NLValidate.check(!e.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "课程 id 不能为空")
            let c = Course(semesterID: s.id, name: e.name, teacher: e.teacher ?? "", location: e.location ?? "",
                           weekday: e.weekday, startPeriod: e.startPeriod, endPeriod: e.endPeriod, weeks: e.weeks,
                           color: e.color ?? "#6F83BC", notes: e.notes ?? "", extraOnly:e.extraOnly)
            d.courses.append(c)
            map[e.id] = c
        }
        for x in changes ?? [] {
            guard let c = map[x.courseId] else { throw NLFailure("调课引用未知课程 \(x.courseId)") }
            d.changes.append(CourseChange(courseID: c.id, originalDate: x.originalDate, cancelled: x.cancelled,
                                          newDate: x.newDate ?? x.originalDate, startPeriod: x.startPeriod ?? c.startPeriod,
                                          endPeriod: x.endPeriod ?? c.endPeriod, location: x.location ?? c.location))
        }
        for x in extraLessons ?? [] {
            guard let c = map[x.courseId] else { throw NLFailure("加课引用未知课程 \(x.courseId)") }
            d.extras.append(ExtraLesson(courseID: c.id, date: x.date, startPeriod: x.startPeriod, endPeriod: x.endPeriod, location: x.location ?? c.location))
        }
        try NLValidate.data(d)
        return d
    }
    static func make(_ d: NLData, _ s: Semester) -> ScheduleFile {
        let cc = d.courses.filter { $0.semesterID == s.id }
        let ids = Set(cc.map(\.id))
        return ScheduleFile(schemaVersion: 1, semester: Term(name: s.name, startDate: s.startDate, endDate: s.endDate, holidays: s.holidays),
                            periods: s.periods, courses: cc.map {
            Entry(id: $0.id.uuidString, name: $0.name, teacher: $0.teacher, location: $0.location,
                  weekday: $0.weekday, startPeriod: $0.startPeriod, endPeriod: $0.endPeriod, weeks: $0.weeks, color: $0.color, notes: $0.notes, extraOnly:$0.extraOnly)
        }, changes: d.changes.filter { ids.contains($0.courseID) }.map {
            Change(courseId: $0.courseID.uuidString, originalDate: $0.originalDate, cancelled: $0.cancelled, newDate: $0.newDate,
                   startPeriod: $0.startPeriod, endPeriod: $0.endPeriod, location: $0.location)
        }, extraLessons: d.extras.filter { ids.contains($0.courseID) }.map {
            Extra(courseId: $0.courseID.uuidString, date: $0.date, startPeriod: $0.startPeriod, endPeriod: $0.endPeriod, location: $0.location)
        })
    }
}
struct BackupFile: Codable {
    var schemaVersion = 1
    var exportedAt = Date()
    var data: NLData
    func checked() throws -> NLData {
        try NLValidate.check(schemaVersion == 1, "不支持的备份版本")
        try NLValidate.data(data)
        return data
    }
}
enum NLJSON {
    static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(value)
    }
    static func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do { return try decoder.decode(type, from: data) }
        catch let DecodingError.keyNotFound(key, ctx) { throw NLFailure("JSON 缺少字段：\((ctx.codingPath + [key]).map(\.stringValue).joined(separator: "."))") }
        catch let DecodingError.typeMismatch(_, ctx) { throw NLFailure("JSON 字段类型错误：\(ctx.codingPath.map(\.stringValue).joined(separator: "."))") }
        catch let DecodingError.valueNotFound(_, ctx) { throw NLFailure("JSON 字段不能为空：\(ctx.codingPath.map(\.stringValue).joined(separator: "."))") }
        catch { throw NLFailure("JSON 无法解析：\(error.localizedDescription)") }
    }
}

/// A single entry point for JSON imported from Files or copied from an AI answer.
enum ScheduleImportDecoder {
    static let maxBytes = 5_000_000

    static func decode(_ data: Data) throws -> NLData {
        try NLValidate.check(data.count <= maxBytes, "课表文件不能超过 5 MB")
        try NLValidate.check(!data.isEmpty, "文件为空")
        // First try standard JSON, preserving JSONDecoder's supported encodings.
        if let file = try? NLJSON.decode(ScheduleFile.self, data) {
            return try file.materialize()
        }
        // Also accept a single Markdown JSON fence, including a UTF-8/UTF-16 BOM.
        let text: String?
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            text = String(data: data, encoding: .utf16)
        } else {
            text = String(data: data, encoding: .utf8)
        }
        if let text {
            return try decode(text)
        }
        // Preserve JSONDecoder's support for other standard JSON encodings.
        return try NLJSON.decode(ScheduleFile.self, data).materialize()
    }

    static func decode(_ input: String) throws -> NLData {
        try NLValidate.check(input.utf8.count <= maxBytes, "JSON 文本不能超过 5 MB")
        let trim = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}"))
        var text = input.trimmingCharacters(in: trim)
        try NLValidate.check(!text.isEmpty, "请先选择文件或粘贴 JSON 文本")
        if text.hasPrefix("```") {
            let lines = text.components(separatedBy: .newlines)
            let first = lines.first?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
            let last = lines.last?.trimmingCharacters(in: .whitespaces) ?? ""
            try NLValidate.check(lines.count >= 3 &&
                (first == "```json" || first == "```") && last == "```",
                "请粘贴完整的 JSON，或包含在一组 ```json 代码围栏中的内容")
            text = lines.dropFirst().dropLast().joined(separator: "\n")
                .trimmingCharacters(in: trim)
        }
        try NLValidate.check(text.hasPrefix("{") && text.hasSuffix("}"),
            "课表必须是完整的 JSON 对象（以 { 开始、以 } 结束），请勿粘贴额外说明")
        let file = try NLJSON.decode(ScheduleFile.self, Data(text.utf8))
        return try file.materialize()
    }
}

struct WidgetSnapshot: Codable {
    var generatedAt: Date
    var semester: String
    var semesterStart: String?
    var semesterEnd: String?
    var items: [Occurrence]
    var privacy: Bool
    var schoolTimeZone: String? = nil
    var dailyPlan: [Occurrence]? = nil
    var timer: TimerSession? = nil
    static let group = "group.app.nailong.personal"
    static let fileName = "nailong-widget.json"
    static func container() -> URL? {
        #if os(iOS)
        let groupID = Bundle.main.object(forInfoDictionaryKey: "NailongAppGroup") as? String ?? group
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)
        #else
        return nil
        #endif
    }
    static func load() -> WidgetSnapshot? {
        guard let url = container()?.appendingPathComponent(fileName),
              let data = try? Data(contentsOf: url) else { return nil }
        guard let value=try? NLJSON.decode(Self.self, data) else{return nil}
        if let zone=value.schoolTimeZone{UserDefaults.standard.set(zone,forKey:"nailong.school.timezone")}
        return value
    }
    static func build(_ d: NLData, now: Date = Date()) -> Self {
        let start = SchoolClock.calendar.startOfDay(for: now)
        let privateMode = d.settings.widgetPrivate || d.settings.appLock
        let items = ScheduleEngine.occurrences(d, from: start, to: SchoolClock.add(15,start), includePersonal: false).map { item -> Occurrence in
            var safe = item
            safe.notes = ""
            safe.teacher = ""
            if privateMode { safe.title = "课程"; safe.location = "" }
            return safe
        }
        return Self(generatedAt: now, semester: privateMode ? "学期" : (d.activeSemester?.name ?? "未设置学期"),
                    semesterStart: d.activeSemester?.startDate, semesterEnd: d.activeSemester?.endDate,
                    items: items, privacy: privateMode, schoolTimeZone:d.settings.schoolTimeZone,
                    dailyPlan:ScheduleEngine.occurrences(d,from:start,to:SchoolClock.add(7,start)).map { item in
                        var safe=item;safe.notes="";safe.teacher=""
                        if privateMode{safe.title=item.courseID != nil ? "课程":"安排";safe.location=""}
                        return safe
                    },timer:d.timerSession.map{ session in
                        var safe=session;if privateMode{safe.title="学习计时";safe.subjectID=nil};return safe
                    })
    }
}
