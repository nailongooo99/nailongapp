import SwiftUI
import CoreData
import WidgetKit

@MainActor
final class SnapshotPersistence {
    private let context: NSManagedObjectContext
    init() throws {
        let model = NSManagedObjectModel()
        let entity = NSEntityDescription()
        entity.name = "NailongSnapshot"
        entity.managedObjectClassName = NSStringFromClass(NSManagedObject.self)
        let key = NSAttributeDescription()
        key.name = "key"; key.attributeType = .stringAttributeType; key.isOptional = false
        let payload = NSAttributeDescription()
        payload.name = "payload"; payload.attributeType = .binaryDataAttributeType; payload.isOptional = false
        payload.allowsExternalBinaryDataStorage = true
        entity.properties = [key, payload]
        entity.uniquenessConstraints = [["key"]]
        model.entities = [entity]
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                   appropriateFor: nil, create: true).appendingPathComponent("nailong", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try coordinator.addPersistentStore(ofType: NSSQLiteStoreType, configurationName: nil,
                                          at: directory.appendingPathComponent("nailong.sqlite"), options: [
            NSMigratePersistentStoresAutomaticallyOption: true, NSInferMappingModelAutomaticallyOption: true,
            NSPersistentStoreFileProtectionKey: FileProtectionType.completeUntilFirstUserAuthentication
        ])
        context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        context.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
    }
    func record() throws -> NSManagedObject? {
        let request = NSFetchRequest<NSManagedObject>(entityName: "NailongSnapshot")
        request.predicate = NSPredicate(format: "key == %@", "primary")
        request.fetchLimit = 1
        return try context.fetch(request).first
    }
    func load() throws -> NLData {
        guard let object = try record() else { return NLData() }
        guard let raw = object.value(forKey: "payload") as? Data else { throw NLFailure("数据库记录缺失，未覆盖原数据") }
        return try NLJSON.decode(BackupFile.self, raw).checked()
    }
    func save(_ data: NLData) throws {
        let raw = try NLJSON.encode(BackupFile(data: data))
        guard raw.count <= 150_000_000 else { throw NLFailure("数据库快照达到 150 MB 上限，请导出并清理较大的附件") }
        let object = try record() ?? NSEntityDescription.insertNewObject(forEntityName: "NailongSnapshot", into: context)
        object.setValue("primary", forKey: "key")
        object.setValue(raw, forKey: "payload")
        do { try context.save() }
        catch { context.rollback(); throw error }
    }
}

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
    private var db: SnapshotPersistence?
    private var refreshTask: Task<Void, Never>?
    private var syncTask: Task<Void, Never>?
    private var lastFingerprint: ScheduleFingerprint?
    init() { load() }
    struct ScheduleFingerprint: Equatable {
        var terms: [Semester]; var active: UUID?; var courses: [Course]; var changes: [CourseChange]; var extras: [ExtraLesson]
        var events: [PersonalEvent]; var timer: TimerSession?; var prefs: Preferences
    }
    var fingerprint: ScheduleFingerprint {
        .init(terms: data.semesters, active: data.activeSemesterID, courses: data.courses,
              changes: data.changes, extras: data.extras, events: data.events, timer: data.timerSession, prefs: data.settings)
    }
    func load() {
        do {
            let p = try SnapshotPersistence()
            data = try p.load()
            db = p; storageError = nil
        } catch { db = nil; storageError = error.localizedDescription }
    }
    func commit(_ change: (inout NLData) throws -> Void) throws {
        guard let db else { throw NLFailure("本地数据库未打开，禁止写入以保护原数据") }
        var next = data
        try change(&next)
        try NLValidate.data(next)
        try db.save(next)
        data = next
        if lastFingerprint != fingerprint {
            refresh()
        }
    }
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
    func startTimer(_ mode: TimerMode, title: String? = nil, minutes: Int, until: Date? = nil) throws {
        let now=Date()
        let end=until ?? now.addingTimeInterval(Double(minutes)*60)
        let session=TimerSession(mode:mode,title:title ?? mode.rawValue+"计时",start:now,end:end)
        try commit { $0.timerSession=session }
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
        guard perform({$0.timerSession=nil}) else {return}
        Task {await refreshTask?.value;await notifications.timer(nil,enabled:false);await live.endAll();liveStatus="已结束"}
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
            if let index = d.events.firstIndex(where: { $0.id == event.id }) { d.events[index] = event }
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
        guard let s = incoming.activeSemester else { throw NLFailure("导入数据缺少学期") }
        try commit { d in
            let same = d.semesters.filter { $0.name == s.name && $0.startDate == s.startDate && $0.endDate == s.endDate }
            if !same.isEmpty {
                guard replaceSameTerm else { throw NLFailure("同名、同起止日期学期已经存在；如需替换请选择替换模式") }
                let termIDs = Set(same.map(\.id))
                let courseIDs = Set(d.courses.filter { termIDs.contains($0.semesterID) }.map(\.id))
                d.semesters.removeAll { termIDs.contains($0.id) }
                d.courses.removeAll { courseIDs.contains($0.id) }
                d.changes.removeAll { courseIDs.contains($0.courseID) }
                d.extras.removeAll { courseIDs.contains($0.courseID) }
                for i in d.notes.indices where d.notes[i].courseID.map(courseIDs.contains) == true { d.notes[i].courseID = nil }
                for i in d.events.indices where d.events[i].courseID.map(courseIDs.contains) == true {d.events[i].courseID=nil}
            }
            d.semesters += incoming.semesters; d.courses += incoming.courses; d.changes += incoming.changes; d.extras += incoming.extras
            d.activeSemesterID = s.id
        }
    }
    func restore(_ backup: NLData, merge: Bool) -> Bool {
        do {
            let directory = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            let recovery = directory.appendingPathComponent("nailong-before-restore-\(UUID().uuidString).json")
            try NLJSON.encode(BackupFile(data: data)).write(to: recovery, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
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
            message = "恢复完成。恢复前的安全备份已保存到“文件”中的 nailong 文稿目录。"
            return true
        } catch { report(error); return false }
    }
}
