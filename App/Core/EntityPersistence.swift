import Foundation
import CoreData

/// Local coding is separate from the portable backup codec. Dates retain full precision.
enum LocalCodec {
    static func encode<T: Encodable>(_ value: T) throws -> Data { try JSONEncoder().encode(value) }
    static func decode<T: Decodable>(_ type: T.Type, _ bytes: Data) throws -> T { try JSONDecoder().decode(type, from: bytes) }
}
/// Used for recovery drafts as well as the database. Files are immutable and may be
/// referenced by any number of versions; a crash cannot overwrite an older version.
struct LocalNoteEnvelope: Codable {
    var note: Note
    var attachments: [FileAttachment]
    var revisions: [LocalRevision]
    init(_ original: Note) throws {
        attachments = try original.attachments.map(AttachmentDisk.externalize)
        revisions = try original.history.map(LocalRevision.init)
        note = original; note.attachments = []; note.revisions = nil
    }
    var materialized: Note {
        var n = note
        n.attachments = attachments.map(Attachment.init(file:))
        n.history = revisions.map(\.materialized)
        return n
    }
}
struct LocalRevision: Codable {
    var revision: NoteRevision
    var attachments: [FileAttachment]?
    init(_ source: NoteRevision) throws {
        revision = source
        attachments = try source.attachments?.map(AttachmentDisk.externalize)
        revision.attachments = nil
    }
    var materialized: NoteRevision {
        var r = revision
        r.attachments = attachments?.map(Attachment.init(file:))
        return r
    }
}
struct LocalTaskEnvelope: Codable {
    var task: StudyTask
    var attachments: [FileAttachment]
    init(_ original: StudyTask) throws {
        attachments = try original.attachments.map(AttachmentDisk.externalize)
        task = original; task.attachments = []
    }
    var materialized: StudyTask {
        var t = task; t.attachments = attachments.map(Attachment.init(file:)); return t
    }
}

/// Core Data store v2. Each business record has its own entity and row, with
/// typed lookup/sort columns. Only changed records are serialized and upserted.
/// Complex value fields use local Codable payloads, not one global JSON blob.
/// The old SQLite is read only, retained on disk for recovery.
final class EntityPersistence {
    static let names = ["State", "Semester", "CourseSubject", "LessonRule", "CourseChange",
        "ExtraLesson", "PersonalEvent", "NoteFolder", "Note", "NoteRevision", "Attachment",
        "StudyTask", "Exam", "FocusRecord"]
    private let context: NSManagedObjectContext
    private let coordinator: NSPersistentStoreCoordinator
    let directory: URL
    struct State: Codable {
        var version = 2
        var activeSemesterID: UUID?
        var settings: Preferences
        var timer: TimerSession?
    }
    init(directory customDirectory: URL? = nil, inMemory: Bool = false) throws {
        let model = NSManagedObjectModel()
        func attr(_ name: String, _ type: NSAttributeType, optional: Bool = false) -> NSAttributeDescription {
            let a = NSAttributeDescription(); a.name = name; a.attributeType = type; a.isOptional = optional
            return a
        }
        model.entities = Self.names.map { name in
            let e = NSEntityDescription()
            e.name = name; e.managedObjectClassName = NSStringFromClass(NSManagedObject.self)
            let key = attr("key", .stringAttributeType)
            let payload = attr("payload", .binaryDataAttributeType); payload.allowsExternalBinaryDataStorage = true
            let order = attr("position", .integer64AttributeType); order.defaultValue = 0
            let title = attr("title", .stringAttributeType, optional: true)
            let modified = attr("modified", .dateAttributeType, optional: true)
            let owner = attr("owner", .stringAttributeType, optional: true)
            let search = attr("searchText", .stringAttributeType, optional:true)
            let pinned = attr("pinned", .booleanAttributeType);pinned.defaultValue=false
            let favorite = attr("favorite", .booleanAttributeType);favorite.defaultValue=false
            let deleted = attr("deletedAt", .dateAttributeType, optional:true)
            e.properties = [key, payload, order, title, modified, owner, search, pinned, favorite, deleted]
            e.uniquenessConstraints = [["key"]]
            e.indexes = [NSFetchIndexDescription(name: "\(name)ByOwner", elements: [
                NSFetchIndexElementDescription(property: owner, collationType: .binary)]),
                NSFetchIndexDescription(name: "\(name)ByModified", elements: [
                NSFetchIndexElementDescription(property: modified, collationType: .binary)])]
            return e
        }
        directory = try customDirectory ?? FileManager.default.url(for: .applicationSupportDirectory,
            in: .userDomainMask, appropriateFor: nil, create: true).appendingPathComponent("nailong", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        var options:[AnyHashable:Any]=[NSMigratePersistentStoresAutomaticallyOption: true, NSInferMappingModelAutomaticallyOption: true]
        #if os(iOS)
        options[NSPersistentStoreFileProtectionKey]=FileProtectionType.completeUntilFirstUserAuthentication
        #endif
        try coordinator.addPersistentStore(ofType: inMemory ? NSInMemoryStoreType : NSSQLiteStoreType,
            configurationName: nil, at: inMemory ? nil : directory.appendingPathComponent("nailong-v2.sqlite"),options:options)
        context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        context.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
        context.undoManager = nil
    }
    private func request(_ name: String, predicate: NSPredicate? = nil) -> NSFetchRequest<NSManagedObject> {
        let req = NSFetchRequest<NSManagedObject>(entityName: name)
        req.predicate = predicate
        req.sortDescriptors = [NSSortDescriptor(key: "position", ascending: true), NSSortDescriptor(key: "key", ascending: true)]
        req.fetchBatchSize = 100
        return req
    }
    private func record(_ name: String, _ key: String) throws -> NSManagedObject? {
        let req = request(name, predicate: NSPredicate(format: "key == %@", key)); req.fetchLimit = 1
        return try context.fetch(req).first
    }
    private func payload<T: Decodable>(_ type: T.Type, _ row: NSManagedObject) throws -> T {
        guard let bytes = row.value(forKey: "payload") as? Data else { throw NLFailure("本地记录损坏：\(row.entity.name ?? "")") }
        return try LocalCodec.decode(type, bytes)
    }
    private func all<T: Decodable>(_ name: String, _ type: T.Type) throws -> [T] {
        try context.fetch(request(name)).map { try payload(type, $0) }
    }
    private func upsert<T: Encodable>(_ name: String, key: String, value: T, order: Int = 0,
                                      title: String? = nil, modified: Date? = nil, owner: String? = nil) throws {
        let row = try record(name, key) ?? NSEntityDescription.insertNewObject(forEntityName: name, into: context)
        row.setValue(key, forKey: "key"); row.setValue(try LocalCodec.encode(value), forKey: "payload")
        row.setValue(Int64(order), forKey: "position"); row.setValue(title, forKey: "title")
        row.setValue(modified, forKey: "modified"); row.setValue(owner, forKey: "owner")
    }
    private func remove(_ name: String, _ key: String) throws {
        if let row = try record(name, key) { context.delete(row) }
    }
    private func removeOwned(_ name: String, _ owner: String) throws {
        for row in try context.fetch(request(name, predicate: NSPredicate(format: "owner == %@", owner))) { context.delete(row) }
    }
    private func sync<T: Codable & Identifiable & Equatable>(_ name: String, old: [T], new: [T],
                title: (T) -> String? = { _ in nil }) throws where T.ID == UUID {
        let previous = Dictionary(uniqueKeysWithValues: old.enumerated().map { ($0.element.id, ($0.offset,$0.element)) })
        let ids = Set(new.map(\.id))
        for x in old where !ids.contains(x.id) { try remove(name, x.id.uuidString) }
        for (index, x) in new.enumerated() {
            if let p = previous[x.id], p.0 == index && p.1 == x { continue }
            try upsert(name, key: x.id.uuidString, value: x, order: index, title: title(x))
        }
    }
    func load() throws -> NLData? {
        try context.performAndWait {
            guard let row = try record("State", "primary") else { return nil }
            let state = try payload(State.self, row)
            guard state.version == 2 else { throw NLFailure("不支持的本地数据库版本") }
            var d = NLData()
            d.activeSemesterID = state.activeSemesterID; d.settings = state.settings; d.timerSession = state.timer
            d.semesters = try all("Semester", Semester.self)
            d.subjects = try all("CourseSubject", CourseSubject.self)
            d.courses = try all("LessonRule", Course.self)
            d.changes = try all("CourseChange", CourseChange.self)
            d.extras = try all("ExtraLesson", ExtraLesson.self)
            d.events = try all("PersonalEvent", PersonalEvent.self)
            d.folders = try all("NoteFolder", NoteFolder.self)
            d.exams = try all("Exam", ExamRecord.self)
            d.focusHistory = try all("FocusRecord", FocusRecord.self)
            let attachmentRows = try context.fetch(request("Attachment"))
            var files: [String: [FileAttachment]] = [:]
            for row in attachmentRows {
                guard let owner = row.value(forKey: "owner") as? String else { throw NLFailure("附件所有者索引丢失") }
                files[owner, default: []].append(try payload(FileAttachment.self, row))
            }
            var versions: [String: [NoteRevision]] = [:]
            for row in try context.fetch(request("NoteRevision")) {
                guard let owner = row.value(forKey: "owner") as? String else { throw NLFailure("版本所有者索引丢失") }
                // Marker preserves the distinction between a legacy revision and an empty attachment list.
                var revision = try payload(NoteRevision.self, row)
                if revision.attachments != nil {
                    revision.attachments = (files[owner + "/" + revision.id.uuidString] ?? []).map(Attachment.init(file:))
                }
                versions[owner, default: []].append(revision)
            }
            d.notes = try all("Note", Note.self).map { n in
                var n = n; let owner = "note/" + n.id.uuidString
                n.attachments = (files[owner] ?? []).map(Attachment.init(file:)); n.history = versions[owner] ?? []
                return n
            }
            d.tasks = try all("StudyTask", StudyTask.self).map { t in
                var t = t; t.attachments = (files["task/" + t.id.uuidString] ?? []).map(Attachment.init(file:)); return t
            }
            return d
        }
    }
    private func writeFiles(_ files: [FileAttachment], owner: String) throws {
        try removeOwned("Attachment", owner)
        for (index, f) in files.enumerated() {
            try upsert("Attachment", key: owner + "/" + f.id.uuidString, value: f, order: index, title: f.name, owner: owner)
        }
    }
    private func eraseNote(_ id: UUID) throws {
        let owner = "note/" + id.uuidString
        for row in try context.fetch(request("NoteRevision", predicate: NSPredicate(format: "owner == %@", owner))) {
            let rev = try payload(NoteRevision.self, row)
            try removeOwned("Attachment", owner + "/" + rev.id.uuidString)
            context.delete(row)
        }
        try removeOwned("Attachment", owner)
        try remove("Note", id.uuidString)
    }
    private func writeNote(_ note: Note, position: Int) throws -> Note {
        let envelope = try LocalNoteEnvelope(note)
        let owner = "note/" + note.id.uuidString
        // Version rows are independently indexed; immutable attachment files are reused.
        for row in try context.fetch(request("NoteRevision", predicate: NSPredicate(format: "owner == %@", owner))) {
            let rev = try payload(NoteRevision.self, row)
            try removeOwned("Attachment", owner + "/" + rev.id.uuidString)
            context.delete(row)
        }
        try upsert("Note", key: note.id.uuidString, value: envelope.note, order: position, title: note.title,
                   modified: note.modified, owner: note.folderID?.uuidString)
        if let row=try record("Note",note.id.uuidString){
            row.setValue(([note.title,note.body]+note.tags).joined(separator:" "),forKey:"searchText")
            row.setValue(note.pinned,forKey:"pinned");row.setValue(note.favorite,forKey:"favorite");row.setValue(note.deleted,forKey:"deletedAt")
        }
        try writeFiles(envelope.attachments, owner: owner)
        for (i, version) in envelope.revisions.enumerated() {
            var rev = version.revision
            if version.attachments != nil { rev.attachments = [] }
            try upsert("NoteRevision", key: owner + "/" + rev.id.uuidString, value: rev, order: i,
                       title: rev.title, modified: rev.date, owner: owner)
            try writeFiles(version.attachments ?? [], owner: owner + "/" + rev.id.uuidString)
        }
        return envelope.materialized
    }
    /// Return only identifiers for the requested page. Search executes in SQLite;
    /// attachment bodies and version payloads are not touched.
    func notePage(search:String,folder:UUID?,filter:String,limit:Int) async throws -> (ids:[UUID],total:Int) {
        try await context.perform {
            var parts:[NSPredicate]=[NSPredicate(format:filter=="最近删除" ? "deletedAt != nil" : "deletedAt == nil")]
            if filter=="收藏"{parts.append(NSPredicate(format:"favorite == YES"))}
            if filter != "最近删除",let folder{parts.append(NSPredicate(format:"owner == %@",folder.uuidString))}
            if !search.isEmpty{parts.append(NSPredicate(format:"searchText CONTAINS[cd] %@",search))}
            let predicate=NSCompoundPredicate(andPredicateWithSubpredicates:parts)
            let countRequest=NSFetchRequest<NSFetchRequestResult>(entityName:"Note");countRequest.predicate=predicate
            let total=try self.context.count(for:countRequest)
            let req=self.request("Note",predicate:predicate)
            req.fetchLimit=max(1,limit)
            req.sortDescriptors=[NSSortDescriptor(key:"pinned",ascending:false),NSSortDescriptor(key:"modified",ascending:false),NSSortDescriptor(key:"key",ascending:true)]
            let ids=try self.context.fetch(req).compactMap{($0.value(forKey:"key") as? String).flatMap(UUID.init(uuidString:))}
            return (ids,total)
        }
    }
    /// Update just one note on the Core Data private queue. Used by debounced autosave.
    func saveNote(_ note: Note, position: Int) async throws -> Note {
        try await context.perform {
            do {
                let n = try self.writeNote(note, position: position)
                try self.context.save(); return n
            } catch { self.context.rollback(); throw error }
        }
    }
    func save(_ next: NLData, previous: NLData?) throws -> NLData {
        try context.performAndWait {
            do {
                var d = next
                let old = previous ?? NLData()
                let state = State(activeSemesterID: d.activeSemesterID, settings: d.settings, timer: d.timerSession)
                if previous == nil || old.activeSemesterID != d.activeSemesterID || old.settings != d.settings || old.timerSession != d.timerSession {
                    try upsert("State", key: "primary", value: state)
                }
                try sync("Semester", old: old.semesters, new: d.semesters, title: { $0.name })
                try sync("CourseSubject", old: old.subjects, new: d.subjects, title: { $0.name })
                try sync("LessonRule", old: old.courses, new: d.courses, title: { $0.name })
                try sync("CourseChange", old: old.changes, new: d.changes)
                try sync("ExtraLesson", old: old.extras, new: d.extras)
                try sync("PersonalEvent", old: old.events, new: d.events, title: { $0.title })
                try sync("NoteFolder", old: old.folders, new: d.folders, title: { $0.name })
                try sync("Exam", old: old.exams, new: d.exams, title: { $0.title })
                try sync("FocusRecord", old: old.focusHistory, new: d.focusHistory, title: { $0.title })
                let oldNotes = Dictionary(uniqueKeysWithValues: old.notes.enumerated().map { ($0.element.id, ($0.offset,$0.element)) })
                let newNoteIDs = Set(d.notes.map(\.id))
                for n in old.notes where !newNoteIDs.contains(n.id) { try eraseNote(n.id) }
                for (i,n) in next.notes.enumerated() {
                    if let p = oldNotes[n.id], p.0 == i && p.1 == n { continue }
                    d.notes[i] = try writeNote(n, position: i)
                }
                let oldTasks = Dictionary(uniqueKeysWithValues: old.tasks.enumerated().map { ($0.element.id, ($0.offset,$0.element)) })
                let taskIDs = Set(d.tasks.map(\.id))
                for t in old.tasks where !taskIDs.contains(t.id) {
                    try remove("StudyTask", t.id.uuidString)
                    try removeOwned("Attachment", "task/" + t.id.uuidString)
                }
                for (i,t) in next.tasks.enumerated() {
                    if let p = oldTasks[t.id], p.0 == i && p.1 == t { continue }
                    let envelope = try LocalTaskEnvelope(t)
                    try upsert("StudyTask", key: t.id.uuidString, value: envelope.task, order: i,
                               title: t.title, modified: t.modified, owner: t.subjectID?.uuidString)
                    try writeFiles(envelope.attachments, owner: "task/" + t.id.uuidString)
                    d.tasks[i] = envelope.materialized
                }
                if context.hasChanges { try context.save() }
                return d
            } catch { context.rollback(); throw error }
        }
    }
}
