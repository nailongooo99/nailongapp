import Foundation

var assertions = 0
func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else { fputs("FAIL: \(message)\n", stderr); exit(1) }
    assertions += 1
}
func rejects(_ message: String, _ block: () throws -> Void) {
    do { try block(); fputs("FAIL: accepted \(message)\n", stderr); exit(1) }
    catch { assertions += 1 }
}
func date(_ s: String) -> Date { SchoolClock.parse(s)! }
func count(_ d: NLData, _ day: String) -> Int { ScheduleEngine.day(d, date(day)).filter { $0.courseID != nil }.count }
do {
    let templateURL = URL(fileURLWithPath: CommandLine.arguments[1])
    let raw = try Data(contentsOf: templateURL)
    let template = try NLJSON.decode(ScheduleFile.self, raw)
    let d = try template.materialize()
    let term = d.activeSemester!
    expect(d.semesters.count == 1 && d.courses.count == 3 && d.changes.count == 2, "template records")
    expect(term.weekCount == 17, "term week count")
    expect(SchoolClock.week(date("2027-03-01"), start: date("2027-03-01")) == 1, "first week")
    expect(SchoolClock.week(date("2027-03-08"), start: date("2027-03-01")) == 2, "second week")
    expect(SchoolClock.weekday(date("2027-03-01")) == 1, "Monday")
    expect(SchoolClock.weekday(date("2027-03-07")) == 7, "Sunday")
    expect(SchoolClock.parse("2027-02-29") == nil, "non-leap February rejected")
    expect(SchoolClock.parse("2028-02-29") != nil, "leap February")
    expect(SchoolClock.parse("2027-3-01") == nil, "strict date format")
    expect(SchoolClock.minutes("24:00") == nil && SchoolClock.minutes("12:60") == nil, "invalid time")
    expect(count(d,"2027-03-01") == 0, "moved class removed from original day")
    expect(count(d,"2027-03-02") == 1, "moved class added on replacement day")
    expect(ScheduleEngine.day(d,date("2027-03-02")).first?.location == "A305", "moved room")
    expect(count(d,"2027-03-03") == 1, "odd-week English")
    expect(count(d,"2027-03-10") == 0, "even-week English absent")
    expect(count(d,"2027-03-17") == 0, "single-date cancellation")
    expect(count(d,"2027-03-12") == 1, "even-week lab")
    expect(count(d,"2027-03-05") == 0, "odd-week lab absent")
    expect(count(d,"2027-04-05") == 0, "holiday suppression")
    expect(count(d,"2027-02-22") == 0, "before semester")
    expect(count(d,"2027-06-28") == 0, "after semester")
    let moved = ScheduleEngine.day(d,date("2027-03-02")).first!
    expect(moved.originalDate == "2027-03-01", "stable occurrence identity")
    expect(Int(moved.end.timeIntervalSince(moved.start)/60) == 100, "continuous periods including break")
    let full = ScheduleEngine.occurrences(d,from:date(term.startDate),to:SchoolClock.add(1,date(term.endDate)))
    let exported = try NLJSON.encode(ScheduleFile.make(d,term))
    let roundtrip = try NLJSON.decode(ScheduleFile.self,exported).materialize()
    let full2 = ScheduleEngine.occurrences(roundtrip,from:date(term.startDate),to:SchoolClock.add(1,date(term.endDate)))
    expect(full.map { "\($0.title)@\($0.start)" } == full2.map { "\($0.title)@\($0.start)" }, "JSON roundtrip")
    var withNotes=d
    let folder=NoteFolder(name:"课程笔记")
    withNotes.folders=[folder]
    withNotes.notes=[Note(title:"测试",body:"## Markdown",folderID:folder.id,courseID:d.courses.first!.id,tags:["数学"],
                         attachments:[Attachment(name:"sample.txt",data:Data("example".utf8))])]
    let backup=try NLJSON.decode(BackupFile.self,NLJSON.encode(BackupFile(data:withNotes))).checked()
    expect(backup.notes.first?.attachments.first?.data == Data("example".utf8), "backup preserves attachment bytes")
    expect(backup.notes.first?.courseID == d.courses.first?.id, "backup preserves relations")
    let e=PersonalEvent(title:"个人日程",start:date("2027-03-01"),end:SchoolClock.add(2,date("2027-03-01")),allDay:true)
    withNotes.events=[e]
    expect(ScheduleEngine.day(withNotes,date("2027-03-02")).contains{$0.eventID==e.id}, "multi-day personal event overlap")
    var conflict=d
    var duplicate=conflict.courses[0];duplicate.id=UUID();duplicate.name="重叠课程"
    conflict.courses.append(duplicate)
    expect(!ScheduleEngine.conflicts(conflict,semester:term).isEmpty, "conflict detection")
    var invalid=template;invalid.schemaVersion=2
    rejects("unknown schema") { _ = try invalid.materialize() }
    invalid=template;invalid.courses[0].weekday=8
    rejects("invalid weekday") { _ = try invalid.materialize() }
    invalid=template;invalid.courses[0].weeks=[0,18]
    rejects("out-of-range weeks") { _ = try invalid.materialize() }
    invalid=template;invalid.courses[0].weeks=[1,1]
    rejects("duplicate weeks") { _ = try invalid.materialize() }
    invalid=template;invalid.courses[0].endPeriod=99
    rejects("invalid period") { _ = try invalid.materialize() }
    invalid=template;invalid.courses[1].id=invalid.courses[0].id
    rejects("duplicate course IDs") { _ = try invalid.materialize() }
    invalid=template;invalid.courses[0].color="#xyzxyz"
    rejects("invalid hex") { _ = try invalid.materialize() }
    invalid=template;invalid.periods[1].start="08:10"
    rejects("overlapping time slots") { _ = try invalid.materialize() }
    invalid=template;invalid.semester.startDate="2027-02-29"
    rejects("invalid semester date") { _ = try invalid.materialize() }
    invalid=template;invalid.changes?[0].courseId="absent"
    rejects("dangling exception reference") { _ = try invalid.materialize() }
    invalid=template;invalid.changes?[0].originalDate="2027-03-02"
    rejects("invalid original occurrence date") { _ = try invalid.materialize() }
    invalid=template;invalid.changes?[0].newDate="2028-01-01"
    rejects("move outside term") { _ = try invalid.materialize() }
    var broken=withNotes;broken.notes[0].folderID=UUID()
    rejects("backup broken relation"){try NLValidate.data(broken)}
    var privateData=d;privateData.settings.widgetPrivate=true
    let snap=WidgetSnapshot.build(privateData,now:date("2027-03-01"))
    expect(!snap.items.isEmpty && snap.items.allSatisfy{$0.title=="课程" && $0.location.isEmpty && $0.notes.isEmpty}, "widget privacy")
    let emptyRaw=try Data(contentsOf:templateURL.deletingLastPathComponent().appendingPathComponent("course-template-empty.json"))
    let emptyTerm=try NLJSON.decode(ScheduleFile.self,emptyRaw).materialize()
    expect(emptyTerm.courses.isEmpty && emptyTerm.activeSemester != nil, "empty template is valid")

    // Both file selection and direct paste use this same decoder.
    let plainText = String(decoding: raw, as: UTF8.self)
    let fileImport = try ScheduleImportDecoder.decode(raw)
    expect(fileImport.courses.count == d.courses.count, "file import decoder")
    let pasteImport = try ScheduleImportDecoder.decode(plainText)
    expect(pasteImport.courses.count == d.courses.count, "paste import decoder")
    expect(pasteImport.activeSemester?.name == term.name, "paste preserves semester")
    let fenced = " \n```JSON\r\n" + plainText + "\r\n```\n "
    let fencedImport = try ScheduleImportDecoder.decode(fenced)
    expect(fencedImport.courses.count == d.courses.count, "Markdown JSON fence")
    let noLanguage = try ScheduleImportDecoder.decode("```\n" + plainText + "\n```")
    expect(noLanguage.changes.count == d.changes.count, "unlabeled code fence")
    let fencedFile = try ScheduleImportDecoder.decode(Data(fenced.utf8))
    expect(fencedFile.courses.count == d.courses.count, "text file with fence")
    let utf8BOM = Data([0xEF, 0xBB, 0xBF]) + raw
    let bomImport = try ScheduleImportDecoder.decode(utf8BOM)
    expect(bomImport.courses.count == d.courses.count, "UTF-8 BOM")
    let utf16Import = try ScheduleImportDecoder.decode(plainText.data(using: .utf16)!)
    expect(utf16Import.courses.count == d.courses.count, "UTF-16 JSON")
    let fencedUTF16 = try ScheduleImportDecoder.decode(fenced.data(using: .utf16)!)
    expect(fencedUTF16.courses.count == d.courses.count, "UTF-16 fenced text")
    let trimmed = try ScheduleImportDecoder.decode("\u{FEFF}\n " + plainText + " \n")
    expect(trimmed.courses.count == d.courses.count, "paste BOM and whitespace")
    rejects("empty clipboard") { _ = try ScheduleImportDecoder.decode(" \n ") }
    rejects("empty file") { _ = try ScheduleImportDecoder.decode(Data()) }
    rejects("incomplete fence") { _ = try ScheduleImportDecoder.decode("```json\n" + plainText) }
    rejects("additional prose") { _ = try ScheduleImportDecoder.decode("Here is your schedule:\n" + plainText) }
    rejects("truncated JSON") { _ = try ScheduleImportDecoder.decode(String(plainText.dropLast(5))) }
    rejects("wrong schema via paste") {
        var wrong = template
        wrong.schemaVersion = 99
        let text = String(decoding: try NLJSON.encode(wrong), as: UTF8.self)
        _ = try ScheduleImportDecoder.decode(text)
    }
    rejects("invalid course via file") {
        var wrong = template
        wrong.courses[0].weekday = 8
        _ = try ScheduleImportDecoder.decode(NLJSON.encode(wrong))
    }
    rejects("oversized input") {
        _ = try ScheduleImportDecoder.decode(Data(repeating: 0x20, count: ScheduleImportDecoder.maxBytes + 1))
    }
    rejects("oversized paste") {
        _ = try ScheduleImportDecoder.decode(String(repeating: " ", count: ScheduleImportDecoder.maxBytes + 1))
    }
    // An optional local path permits testing a real timetable without distributing it.
    if CommandLine.arguments.count > 2 {
        let real = try ScheduleImportDecoder.decode(Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2])))
        print("External timetable validated: \(real.courses.count) course records, \(real.activeSemester?.periods.count ?? 0) periods.")
    }
    // Imported semesters outside "today" must still open on visible courses.
    expect(SchoolClock.day(term.focusDate(today: date("2030-01-01"))) == term.startDate, "focus date after term")
    expect(SchoolClock.day(term.focusDate(today: date("2020-01-01"))) == term.startDate, "focus date before term")
    expect(SchoolClock.day(term.focusDate(today: date("2027-04-14"))) == "2027-04-14", "focus date inside term")
    let firstClass = ScheduleEngine.nextCourseDate(d, semester: term, onOrAfter: date("2027-02-01"))
    expect(firstClass != nil && SchoolClock.day(firstClass!) >= term.startDate, "next course date found")
    expect(ScheduleEngine.nextCourseDate(d, semester: term, onOrAfter: date("2030-01-01")) == nil, "no course after term")
    print("PASS: \(assertions) schedule, import, backup and privacy assertions.")
} catch {
    fputs("FAIL: \(error)\n",stderr);exit(1)
}
