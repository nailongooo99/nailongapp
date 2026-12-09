import Foundation

enum ScheduleMerge {
    /// Preserve semester identity and matched rule identities. Ambiguous matches are never
    /// guessed: their notes retain the subject link and their old lesson-rule link is cleared.
    static func replace(_ d: inout NLData, with incoming: NLData, oldTerm: Semester) throws {
        guard var term = incoming.activeSemester else { throw NLFailure("缺少导入学期") }
        let incomingTermID = term.id
        term.id = oldTerm.id
        d.normalizeSubjects()
        let old = d.courses.filter {$0.semesterID == oldTerm.id}
        let ids = Set(old.map(\.id))
        var used = Set<UUID>(), mapping: [UUID: UUID] = [:], newRules: [Course] = []
        for var c in incoming.courses where c.semesterID == incomingTermID {
            let source = c.id
            c.semesterID = oldTerm.id
            let named = old.filter { !used.contains($0.id) && ExtendedDomain.key($0.name) == ExtendedDomain.key(c.name) }
            let exact = named.filter {$0.weekday == c.weekday && $0.startPeriod == c.startPeriod && $0.endPeriod == c.endPeriod && $0.extraOnly == c.extraOnly}
            if exact.count == 1 || (exact.isEmpty && named.count == 1) {
                let match = exact.first ?? named[0]
                c.id = match.id; c.subjectID = match.subjectID; used.insert(match.id)
            } else {
                c.id = UUID()
                let subjects = d.subjects.filter {$0.semesterID == oldTerm.id && ExtendedDomain.key($0.name) == ExtendedDomain.key(c.name)}
                c.subjectID = subjects.count == 1 ? subjects[0].id : nil
            }
            mapping[source] = c.id; newRules.append(c)
        }
        if let i = d.semesters.firstIndex(where: {$0.id == oldTerm.id}) { d.semesters[i] = term }
        d.courses.removeAll {ids.contains($0.id)}; d.courses += newRules
        d.changes.removeAll {ids.contains($0.courseID)}
        d.extras.removeAll {ids.contains($0.courseID)}
        for var c in incoming.changes {
            if let id = mapping[c.courseID] { c.courseID = id; d.changes.append(c) }
        }
        for var x in incoming.extras {
            if let id = mapping[x.courseID] { x.courseID = id; d.extras.append(x) }
        }
        for i in d.notes.indices {
            if let id = d.notes[i].courseID, ids.contains(id), !used.contains(id) { d.notes[i].courseID = nil }
        }
        for i in d.events.indices {
            if let id = d.events[i].courseID, ids.contains(id), !used.contains(id) { d.events[i].courseID = nil }
        }
        d.activeSemesterID = oldTerm.id
        d.normalizeSubjects()
    }
}
