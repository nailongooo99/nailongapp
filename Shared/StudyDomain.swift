import Foundation

/// The subject is stable across changes to weekday, room and period rules.
struct CourseSubject: Codable, Hashable, Identifiable {
    var id = UUID()
    var semesterID: UUID
    var name: String
    var teacher = ""
    var notes = ""
    var color = "#6F83BC"
    var grade: String? = nil
}
typealias LessonRule = Course

enum StudyPriority: String, Codable, CaseIterable, Identifiable {
    case none = "无", low = "低", medium = "中", high = "高"
    var id: String { rawValue }
}
enum StudyStatus: String, Codable, CaseIterable, Identifiable {
    case pending = "待处理", doing = "进行中", completed = "已完成", cancelled = "已取消"
    var id: String { rawValue }
    var closed: Bool { self == .completed || self == .cancelled }
}
enum StudyRepeat: String, Codable, CaseIterable, Identifiable {
    case never = "不重复", daily = "每天", weekly = "每周", monthly = "每月"
    var id: String { rawValue }
    func next(after date: Date) -> Date? {
        switch self {
        case .never: return nil
        case .daily: return SchoolClock.calendar.date(byAdding: .day, value: 1, to: date)
        case .weekly: return SchoolClock.calendar.date(byAdding: .weekOfYear, value: 1, to: date)
        case .monthly: return SchoolClock.calendar.date(byAdding: .month, value: 1, to: date)
        }
    }
}
struct StudySubtask: Codable, Hashable, Identifiable {
    var id = UUID()
    var title: String
    var done = false
}
struct StudyTask: Codable, Hashable, Identifiable {
    var id = UUID()
    var title = ""
    var details = ""
    var due: Date? = nil
    var plannedStart: Date? = nil
    var plannedMinutes = 30
    var priority: StudyPriority = .none
    var status: StudyStatus = .pending
    var subtasks: [StudySubtask] = []
    var repetition: StudyRepeat = .never
    var subjectID: UUID? = nil
    var noteID: UUID? = nil
    var examID: UUID? = nil
    var project = ""
    var reminders: [Date] = []
    var attachments: [Attachment] = []
    var links: [String] = []
    var modified = Date()
    var reminderIdentifier: String? = nil
    var spawnedNextID: UUID? = nil
    var projectedEvent: PersonalEvent? {
        guard let start = plannedStart else { return nil }
        return PersonalEvent(id: id, title: title, start: start, end: start.addingTimeInterval(Double(plannedMinutes)*60),
            notes: details, kind: "任务", done: status.closed)
    }
    /// Completing a repeated task advances a new occurrence; the completed record remains.
    func nextOccurrence() -> StudyTask? {
        guard repetition != .never, let anchor = due ?? plannedStart, let next = repetition.next(after: anchor) else { return nil }
        var t = self
        t.id = UUID(); t.status = .pending; t.reminderIdentifier = nil; t.spawnedNextID=nil; t.modified = Date()
        // Preserve relative offsets; advance each actual calendar date to respect DST.
        t.due = due.flatMap { repetition.next(after: $0) }
        t.plannedStart = plannedStart.flatMap { repetition.next(after: $0) }
        t.reminders = reminders.map { $0.addingTimeInterval(next.timeIntervalSince(anchor)) }
        t.subtasks = subtasks.map { StudySubtask(title: $0.title) }
        return t
    }
}
struct ExamRecord: Codable, Hashable, Identifiable {
    var id = UUID()
    var title = ""
    var start = Date()
    var end = Date().addingTimeInterval(3600)
    var location = ""
    var notes = ""
    var subjectID: UUID? = nil
    var completed = false
    var grade = ""
    var allDay: Bool? = nil
    var projectedEvent: PersonalEvent {
        PersonalEvent(id: id, title: title, start: start, end: end, allDay:allDay ?? false, location: location, notes: notes,
                      color: "#A56B38", kind: "考试", done: completed)
    }
}
struct FocusRecord: Codable, Hashable, Identifiable {
    var id: UUID
    var mode: TimerMode
    var title: String
    var start: Date
    var end: Date
    var plannedEnd: Date
    var subjectID: UUID? = nil
    var seconds: Int { max(0, Int(end.timeIntervalSince(start))) }
    init(session: TimerSession, at date: Date, subjectID: UUID? = nil) {
        id = session.id; mode = session.mode; title = session.title; start = session.start
        end = max(start, min(date, session.end)); plannedEnd = session.end; self.subjectID = subjectID ?? session.subjectID
    }
}
extension NLData {
    var subjects: [CourseSubject] { get { courseSubjects ?? [] } set { courseSubjects = newValue } }
    var tasks: [StudyTask] { get { studyTasks ?? [] } set { studyTasks = newValue } }
    var exams: [ExamRecord] { get { examRecords ?? [] } set { examRecords = newValue } }
    var focusHistory: [FocusRecord] { get { focusRecords ?? [] } set { focusRecords = newValue } }
    var scheduleEvents: [PersonalEvent] {
        events + exams.map(\.projectedEvent) + tasks.filter { $0.status != .cancelled }.compactMap(\.projectedEvent)
    }
    func subjectForRule(_ id: UUID?) -> UUID? {
        guard let id else { return nil }; return courses.first { $0.id == id }?.subjectID
    }
    func notes(for subject: UUID) -> [Note] {
        notes.filter { $0.deleted == nil && ($0.subjectID == subject || subjectForRule($0.courseID) == subject) }
    }
    mutating func normalizeSubjects() {
        // Only infer groups for legacy/unassigned rules; never silently merge explicit master IDs.
        for i in courses.indices {
            let c = courses[i]
            if let id = c.subjectID, subjects.contains(where: { $0.id == id && $0.semesterID == c.semesterID }) { continue }
            let name = ExtendedDomain.key(c.name)
            let matches = subjects.filter { $0.semesterID == c.semesterID && ExtendedDomain.key($0.name) == name }
            if matches.count == 1 {
                courses[i].subjectID = matches[0].id
            } else {
                let master = CourseSubject(semesterID: c.semesterID, name: c.name, teacher: c.teacher, notes: c.notes, color: c.color)
                subjects.append(master); courses[i].subjectID = master.id
            }
        }
        for i in notes.indices {
            if let master = subjectForRule(notes[i].courseID) { notes[i].subjectID = master }
        }
    }
    mutating func migrateLegacyEvents() {
        let legacy = events
        events = []
        for e in legacy {
            let subject = subjectForRule(e.courseID)
            if e.kind == "考试" {
                if !exams.contains(where: {$0.id == e.id}) {
                    exams.append(ExamRecord(id: e.id, title: e.title, start: e.start, end: e.end,
                        location: e.location, notes: e.notes, subjectID: subject, completed: e.done, allDay:e.allDay))
                }
            } else if ["作业", "待办", "任务"].contains(e.kind) {
                if !tasks.contains(where: {$0.id == e.id}) {
                    tasks.append(StudyTask(id: e.id, title: e.title, details: e.notes, due: e.end,
                        plannedStart: e.allDay ? nil : e.start, plannedMinutes: max(1,min(1440,Int(e.end.timeIntervalSince(e.start)/60))),
                        status: e.done ? .completed : .pending, subjectID: subject))
                }
            } else { events.append(e) }
        }
    }
    mutating func setCompleted(_ id: UUID) {
        if let i = tasks.firstIndex(where: {$0.id == id}) {
            let completed = tasks[i].status == .completed
            tasks[i].status = completed ? .pending : .completed
            tasks[i].modified = Date()
            if !completed, tasks[i].spawnedNextID == nil, let next = tasks[i].nextOccurrence() { tasks[i].spawnedNextID=next.id;tasks.append(next) }
        } else if let i = exams.firstIndex(where: {$0.id == id}) { exams[i].completed.toggle() }
        else if let i = events.firstIndex(where: {$0.id == id}) { events[i].done.toggle() }
    }
    mutating func removeScheduleItem(_ id: UUID) {
        events.removeAll {$0.id == id}; tasks.removeAll {$0.id == id}; exams.removeAll {$0.id == id}
        for i in tasks.indices where tasks[i].examID == id { tasks[i].examID = nil }
    }
}
enum ExtendedDomain {
    static func key(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping.lowercased()
    }
    static func folderPath(_ folder: NoteFolder, folders: [NoteFolder]) -> String {
        var names = [folder.name], parent = folder.parentID, visited: Set<UUID> = [folder.id]
        while let id = parent, visited.insert(id).inserted, let f = folders.first(where: {$0.id == id}) {
            names.insert(f.name, at: 0); parent = f.parentID
        }
        return names.joined(separator: " / ")
    }
    static func validate(_ d: NLData) throws {
        try NLValidate.unique(d.subjects.map(\.id), "课程主档")
        try NLValidate.unique(d.tasks.map(\.id) + d.exams.map(\.id) + d.events.map(\.id), "学习事项")
        try NLValidate.unique(d.focusHistory.map(\.id), "专注历史")
        let subjects = Set(d.subjects.map(\.id))
        let folders = Set(d.folders.map(\.id))
        for s in d.subjects {
            try NLValidate.check(!key(s.name).isEmpty && NLValidate.color(s.color), "课程主档无效")
        }
        for c in d.courses {
            if let id = c.subjectID { try NLValidate.check(subjects.contains(id), "课次关联主档不存在") }
        }
        for n in d.notes {
            if let id = n.subjectID { try NLValidate.check(subjects.contains(id), "笔记关联主档不存在") }
            for rev in n.history {
                try NLValidate.unique((rev.attachments ?? []).map(\.id), "历史附件")
            }
        }
        for f in d.folders {
            var seen: Set<UUID> = [f.id]; var parent = f.parentID
            while let id = parent {
                try NLValidate.check(folders.contains(id) && seen.insert(id).inserted, "文件夹父级不存在或循环")
                parent = d.folders.first(where: {$0.id == id})?.parentID
            }
        }
        for t in d.tasks {
            try NLValidate.check(!key(t.title).isEmpty && (1...1440).contains(t.plannedMinutes), "任务标题或计划时长无效")
            try NLValidate.check(t.reminders.count <= 16 && Set(t.reminders).count == t.reminders.count, "任务提醒重复或超过 16 个")
            try NLValidate.unique(t.subtasks.map(\.id), "子任务")
            try NLValidate.unique(t.attachments.map(\.id), "任务附件")
            try NLValidate.check(t.attachments.allSatisfy {$0.byteCount >= 0 && $0.byteCount <= AttachmentDisk.limit}, "任务附件大小无效")
            if let id = t.subjectID { try NLValidate.check(subjects.contains(id), "任务关联主档不存在") }
        }
        for e in d.exams {
            try NLValidate.check(!key(e.title).isEmpty && e.start < e.end, "考试标题或起止时间无效")
            if let id = e.subjectID { try NLValidate.check(subjects.contains(id), "考试关联主档不存在") }
        }
        if let zone = d.settings.schoolTimeZone { try NLValidate.check(TimeZone(identifier: zone) != nil, "学校时区无效") }
    }
}
