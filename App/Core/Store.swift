import SwiftUI
import CoreData
import WidgetKit

@MainActor
final class AppStore: ObservableObject {
    static let shared = AppStore()
    @Published private(set) var data = NLData()
    var isAppUnlocked = false
    @Published var message: String?
    @Published private(set) var storageError: String?
    @Published private(set) var widgetStatus = "尚未发布"
    @Published private(set) var reminderStatus = "未启用"
    @Published private(set) var calendarStatus = "尚未同步"
    @Published private(set) var liveStatus = "未启用"
    let calendar = CalendarService()
    let live = LiveService()
    private let notifications = NotificationService()
    private var db: EntityPersistence?
    private var pendingNoteWrite = false
    private var refreshTask: Task<Void, Never>?
    private var syncTask: Task<Void, Never>?
    private var lastFingerprint: ScheduleFingerprint?
    init() { load() }
    struct ScheduleFingerprint: Equatable {
        var terms: [Semester]; var active: UUID?; var courses: [Course]; var changes: [CourseChange]; var extras: [ExtraLesson]
        var events: [PersonalEvent]; var timer: TimerSession?; var prefs: Preferences; var tasks: [StudyTask]
    }
    var fingerprint: ScheduleFingerprint {
        .init(terms: data.semesters, active: data.activeSemesterID, courses: data.courses,
              changes: data.changes, extras: data.extras, events: data.scheduleEvents, timer: data.timerSession, prefs: data.settings, tasks: data.tasks)
    }
    func load() {
        do {
            let p = try EntityPersistence()
            var loaded: NLData
            if let existing = try p.load() {
                loaded = existing
            } else {
                if FileManager.default.fileExists(atPath: p.directory.appendingPathComponent("nailong.sqlite").path) {
                    loaded = try LegacySnapshotReader().load()
                } else { loaded = NLData() }
                if loaded.settings.schoolTimeZone == nil { loaded.settings.schoolTimeZone = TimeZone.current.identifier }
                UserDefaults.standard.set(loaded.settings.schoolTimeZone, forKey: "nailong.school.timezone")
                loaded.normalizeSubjects(); loaded.migrateLegacyEvents()
                try NLValidate.data(loaded)
                loaded = try p.save(loaded, previous: nil)
            }
            UserDefaults.standard.set(loaded.settings.schoolTimeZone ?? TimeZone.current.identifier, forKey: "nailong.school.timezone")
            try NLValidate.data(loaded)
            data = loaded
            db = p; storageError = nil
            finishExpiredTimer()
        } catch { db = nil; storageError = error.localizedDescription }
    }
    func commit(_ change: (inout NLData) throws -> Void) throws {
        guard let db else { throw NLFailure("本地数据库未打开，禁止写入以保护原数据") }
        guard !pendingNoteWrite else { throw NLFailure("笔记正在后台保存，请稍后重试") }
        var next = data
        try change(&next)
        next.normalizeSubjects()
        next.migrateLegacyEvents()
        // Clean stale optional associations when the related item is deleted.
        for i in next.tasks.indices {
            if let id = next.tasks[i].noteID, !next.notes.contains(where: {$0.id == id}) { next.tasks[i].noteID = nil }
            if let id = next.tasks[i].examID, !next.exams.contains(where: {$0.id == id}) { next.tasks[i].examID = nil }
        }
        let previousZone = UserDefaults.standard.string(forKey: "nailong.school.timezone")
        UserDefaults.standard.set(next.settings.schoolTimeZone ?? TimeZone.current.identifier, forKey: "nailong.school.timezone")
        do {
            try NLValidate.data(next)
            data = try db.save(next, previous: data)
        } catch {
            UserDefaults.standard.set(previousZone, forKey: "nailong.school.timezone")
            throw error
        }
        publishSearch()
        if lastFingerprint != fingerprint {
            refresh()
        }
    }
    /// The automatic editor path writes a single note without blocking the UI.
    /// Other writes are briefly rejected while this transaction is pending, preventing stale overwrite.
    func saveNoteInBackground(_ note: Note, expected: Note?) async throws -> Note {
        guard let db, !pendingNoteWrite else { throw NLFailure("数据库暂时忙碌，请重试") }
        guard data.notes.first(where: {$0.id == note.id}) == expected else { throw NLFailure("笔记在另一编辑器中发生修改") }
        var next = data
        if let index = next.notes.firstIndex(where: {$0.id == note.id}) { next.notes[index] = note }
        else { next.notes.append(note) }
        next.normalizeSubjects()
        try NLValidate.data(next)
        guard let index = next.notes.firstIndex(where: {$0.id == note.id}) else { throw NLFailure("找不到笔记") }
        pendingNoteWrite = true
        defer { pendingNoteWrite = false }
        let stored = try await db.saveNote(next.notes[index], position: index)
        if let i = data.notes.firstIndex(where: {$0.id == note.id}) { data.notes[i] = stored }
        else { data.notes.append(stored) }
        publishSearch()
        return stored
    }
    func notePage(search:String,folder:UUID?,filter:String,limit:Int) async throws -> (ids:[UUID],total:Int) {
        guard let db else{throw NLFailure("数据库不可用")}
        return try await db.notePage(search:search,folder:folder,filter:filter,limit:limit)
    }
    func publishSearch(){let snapshot=data;Task{await SpotlightService.shared.update(snapshot)}}
    @discardableResult func perform(_ change: (inout NLData) throws -> Void) -> Bool {
        do { try commit(change); return true }
        catch { message = error.localizedDescription; return false }
    }
    func updateSettings(_ change: (inout Preferences) -> Void) {
        perform { change(&$0.settings) }
    }
    func report(_ error: Error) { message = error.localizedDescription }
    func refresh() {
        guard storageError == nil else { return }
        lastFingerprint = fingerprint
        publishWidget()
        publishSearch()
        let previousTask = refreshTask
        previousTask?.cancel()
        let snapshot = data
        refreshTask = Task { [weak self] in
            guard let self else { return }
            await previousTask?.value
            guard !Task.isCancelled else { return }
            let status = await notifications.refresh(snapshot)
            guard !Task.isCancelled else { return }
            reminderStatus = status
            await notifications.timer(snapshot.timerSession,enabled:snapshot.settings.reminders)
            await TaskReminderService.refresh(snapshot.tasks, enabled: snapshot.settings.reminders)
            guard !Task.isCancelled else{return}
            liveStatus = await live.reconcile(snapshot)
        }
        if snapshot.settings.calendarSync { syncCalendar(ask: false) }
    }
    func publishWidget() {
        #if NAILONG_LITE
        widgetStatus = "精简版不包含 Widget Extension"
        #else
        guard let url = WidgetSnapshot.container()?.appendingPathComponent(WidgetSnapshot.fileName) else {
            widgetStatus = "共享容器不可用：请检查自签 App Groups 授权"
            return
        }
        do {
            try NLJSON.encode(WidgetSnapshot.build(data)).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            WidgetCenter.shared.reloadAllTimelines()
            widgetStatus = "已发布 \(Date().formatted(date: .omitted, time: .shortened))（刷新由系统决定）"
        } catch { widgetStatus = error.localizedDescription }
        #endif
    }
    func requestNotifications(_ enabled: Bool) {
        Task {
            do {
                if enabled, !(try await notifications.request()) { throw NLFailure("通知权限未授权，请前往系统设置开启") }
                updateSettings { $0.reminders = enabled }
            } catch { report(error) }
        }
    }
    func syncCalendar(ask: Bool = true) {
        syncTask?.cancel()
        let snapshot = data
        syncTask = Task { [weak self] in
            guard let self else { return }
            do {
                if ask { try await calendar.requestAccess() }
                guard !Task.isCancelled else { return }
                let count = try calendar.sync(snapshot)
                calendarStatus = "已同步 \(count) 项 · \(Date().formatted(date: .omitted, time: .shortened))"
            } catch {
                calendarStatus = error.localizedDescription
                if ask { report(error) }
            }
        }
    }
    func setCalendar(_ enabled: Bool, remove: Bool = false) {
        syncTask?.cancel()
        if !enabled {
            if remove {
                do { try calendar.removeManaged() }
                catch { report(error); return }
            }
            updateSettings { $0.calendarSync = false }
            calendarStatus = remove ? "已移除 nailong 创建的日历事件" : "已关闭同步（保留原事件）"
            return
        }
        Task {
            do {
                try await calendar.requestAccess()
                if perform({ $0.settings.calendarSync = true }) { syncCalendar(ask: false) }
            } catch { report(error) }
        }
    }
    func startLive(_ item: Occurrence, scheduled: Bool = false) {
        Task {
            do {
                if !data.settings.liveActivities { throw NLFailure("请先在设置中开启实时活动") }
                try await live.start(item, preferences: data.settings, scheduled: scheduled)
                liveStatus = scheduled ? "已预约：\(item.title)" : "进行中：\(item.title)"
            } catch { report(error) }
        }
    }
    func startTimer(_ mode: TimerMode, title: String? = nil, minutes: Int, until: Date? = nil, subjectID: UUID? = nil) throws {
        let now=Date()
        let end=until ?? now.addingTimeInterval(Double(minutes)*60)
        let session=TimerSession(mode:mode,title:title ?? mode.rawValue+"计时",start:now,end:end,subjectID:subjectID)
        try commit { d in
            if let prior = d.timerSession, !d.focusHistory.contains(where: {$0.id == prior.id}) { d.focusHistory.append(FocusRecord(session: prior, at: now)) }
            d.timerSession=session
        }
        Task {
            await refreshTask?.value
            guard data.timerSession?.id == session.id else{return}
            if data.settings.liveActivities {
                do { try await live.start(session.occurrence,preferences:data.settings);liveStatus="进行中："+session.title }
                catch { liveStatus=error.localizedDescription }
            }
        }
    }
    func stopTimer() {
        guard let session = data.timerSession else { return }
        guard perform({ d in
            if !d.focusHistory.contains(where: {$0.id == session.id}) { d.focusHistory.append(FocusRecord(session: session, at: Date())) }
            d.timerSession = nil
        }) else {return}
        Task {await refreshTask?.value;await live.end(occurrenceID: session.occurrence.id);liveStatus="计时已结束"}
    }
    func finishExpiredTimer() {
        if let timer = data.timerSession, timer.end <= Date() { stopTimer() }
    }
    func endLive() {
        Task { await live.endAll(); liveStatus = "已结束" }
    }
    func saveTerm(_ term: Semester) -> Bool {
        perform { d in
            if let index = d.semesters.firstIndex(where: { $0.id == term.id }) { d.semesters[index] = term }
            else { d.semesters.append(term); d.activeSemesterID = term.id }
        }
    }
    func deleteTerm(_ id: UUID) {
        perform { d in
            let ids = Set(d.courses.filter { $0.semesterID == id }.map(\.id))
            d.semesters.removeAll { $0.id == id }
            d.courses.removeAll { ids.contains($0.id) }
            d.changes.removeAll { ids.contains($0.courseID) }
            d.extras.removeAll { ids.contains($0.courseID) }
            for i in d.notes.indices where d.notes[i].courseID.map(ids.contains) == true { d.notes[i].courseID = nil }
            for i in d.events.indices where d.events[i].courseID.map(ids.contains) == true {d.events[i].courseID=nil}
            if d.activeSemesterID == id { d.activeSemesterID = d.semesters.first?.id }
        }
    }
    func deleteCourse(_ id: UUID) {
        perform { d in
            d.courses.removeAll { $0.id == id }
            d.changes.removeAll { $0.courseID == id }
            d.extras.removeAll { $0.courseID == id }
            for i in d.notes.indices where d.notes[i].courseID == id { d.notes[i].courseID = nil }
            for i in d.events.indices where d.events[i].courseID == id {d.events[i].courseID=nil}
        }
    }
    func saveCourse(_ course: Course) -> Bool {
        perform { d in
            if let index = d.courses.firstIndex(where: { $0.id == course.id }) { d.courses[index] = course }
            else { d.courses.append(course) }
        }
    }
    func saveEvent(_ event: PersonalEvent) -> Bool {
        perform { d in
            try NLValidate.check(!ExtendedDomain.key(event.title).isEmpty && event.start<event.end,"日程名称与起止时间无效")
            if let index = d.tasks.firstIndex(where: {$0.id == event.id}) {
                d.tasks[index].title = event.title
                d.tasks[index].details = event.notes
                d.tasks[index].plannedStart = event.allDay ? nil : event.start
                d.tasks[index].plannedMinutes = max(1,min(1440,Int(event.end.timeIntervalSince(event.start)/60)))
                d.tasks[index].modified = Date()
            } else if let index = d.exams.firstIndex(where: {$0.id == event.id}) {
                d.exams[index].title = event.title; d.exams[index].start = event.start; d.exams[index].end = event.end
                d.exams[index].notes = event.notes; d.exams[index].location = event.location; d.exams[index].completed = event.done;d.exams[index].allDay=event.allDay
            } else if let index = d.events.firstIndex(where: { $0.id == event.id }) { d.events[index] = event }
            else { d.events.append(event) }
        }
    }
    func saveNote(_ note: Note) -> Bool {
        perform { d in
            if let index = d.notes.firstIndex(where: { $0.id == note.id }) { d.notes[index] = note }
            else { d.notes.append(note) }
        }
    }
    func importSchedule(_ incoming: NLData, replaceSameTerm: Bool) throws {
        guard let imported = incoming.activeSemester else { throw NLFailure("导入数据缺少学期") }
        try commit { d in
            if let oldTerm = d.semesters.first(where: {$0.name == imported.name && $0.startDate == imported.startDate && $0.endDate == imported.endDate}) {
                guard replaceSameTerm else { throw NLFailure("同名、同起止日期学期已经存在；请选择替换模式") }
                try ScheduleMerge.replace(&d, with: incoming, oldTerm: oldTerm)
            } else {
                d.semesters += incoming.semesters; d.courses += incoming.courses
                d.subjects += incoming.subjects; d.changes += incoming.changes; d.extras += incoming.extras
                d.activeSemesterID = imported.id
            }
        }
    }
    func restore(_ backup: NLData, merge: Bool) -> Bool {
        do {
            let directory = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            let recovery = directory.appendingPathComponent("nailong-recovery",isDirectory:true)
            try FileManager.default.createDirectory(at:recovery,withIntermediateDirectories:true)
            _ = try FolderBackupService.create(data,at:recovery)
            try commit { current in
                if merge {
                    func union<T: Identifiable>(_ old: [T], _ new: [T]) -> [T] where T.ID: Hashable {
                        let keys = Set(old.map(\.id))
                        return old + new.filter { !keys.contains($0.id) }
                    }
                    current.semesters = union(current.semesters, backup.semesters)
                    current.courses = union(current.courses, backup.courses)
                    current.changes = union(current.changes, backup.changes)
                    current.extras = union(current.extras, backup.extras)
                    current.events = union(current.events, backup.events)
                    current.folders = union(current.folders, backup.folders)
                    current.notes = union(current.notes, backup.notes)
                    current.subjects = union(current.subjects, backup.subjects)
                    current.tasks = union(current.tasks, backup.tasks)
                    current.exams = union(current.exams, backup.exams)
                    current.focusHistory = union(current.focusHistory, backup.focusHistory)
                    if current.activeSemesterID == nil { current.activeSemesterID = backup.activeSemesterID }
                } else {
                    let oldLock = current.settings.appLock
                    let oldMethods = current.settings.lockMethods
                    current = backup
                    current.settings.appLock = oldLock
                    current.settings.lockMethods = oldMethods
                    current.settings.calendarSync = false
                    current.timerSession = nil
                }
            }
            message = "恢复完成。恢复前的安全备份已保存到“文件”中的 nailong/nailong-recovery 目录。"
            return true
        } catch { report(error); return false }
    }
}
