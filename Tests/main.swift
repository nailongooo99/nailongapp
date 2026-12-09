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

    // Additive v1 migration: old snapshots omit the new optional keys.
    var legacy = try JSONSerialization.jsonObject(with:NLJSON.encode(BackupFile(data:withNotes))) as! [String:Any]
    var oldData = legacy["data"] as! [String:Any]
    oldData.removeValue(forKey:"extraLessons");oldData.removeValue(forKey:"timerSession")
    var oldSettings = oldData["settings"] as! [String:Any]
    oldSettings.removeValue(forKey:"timetable");oldSettings.removeValue(forKey:"lockMethods")
    oldSettings["appLock"]=true
    oldData["settings"]=oldSettings
    var oldNotes=oldData["notes"] as! [[String:Any]]
    oldNotes[0].removeValue(forKey:"revisions")
    oldData["notes"]=oldNotes;legacy["data"]=oldData
    let migrated=try NLJSON.decode(BackupFile.self,JSONSerialization.data(withJSONObject:legacy)).checked()
    expect(migrated.extras.isEmpty && migrated.timerSession==nil,"old backup missing optional fields")
    expect(migrated.settings.methods==[.device] && migrated.settings.theme.automaticColors,"legacy app lock and default theme migration")
    expect(migrated.notes[0].history.isEmpty,"legacy notes history migration")

    // Extra lessons are independent occurrences, not changes to original dates.
    var upgraded=d
    let course=upgraded.courses.first!
    let extra=ExtraLesson(courseID:course.id,date:"2027-03-06",startPeriod:1,endPeriod:2,location:"B201")
    upgraded.extras=[extra]
    try NLValidate.data(upgraded)
    let sat=ScheduleEngine.day(upgraded,date("2027-03-06"))
    expect(sat.count==1 && sat[0].extraLessonID==extra.id && sat[0].originalDate==nil,"independent extra class")
    expect(count(upgraded,"2027-03-02")==count(d,"2027-03-02"),"extra doesn't move original")
    expect(sat[0].id=="extra-"+extra.id.uuidString && sat[0].kind=="额外加课","stable extra identity")
    expect(ScheduleEngine.day(upgraded,date("2027-03-02")).first?.kind=="调课","reschedule kind distinct")
    expect(ScheduleEngine.visibleDays(monday:date("2027-03-01"),items:sat,theme:upgraded.settings.theme).count==7,"weekend class shown")
    expect(ScheduleEngine.visibleDays(monday:date("2027-03-01"),items:[],theme:upgraded.settings.theme).count==5,"no weekend class compact")
    upgraded.settings.theme.days="seven"
    expect(ScheduleEngine.visibleDays(monday:date("2027-03-01"),items:[],theme:upgraded.settings.theme).count==7,"force seven days")
    expect(ScheduleEngine.courseColor("数学",palette:upgraded.settings.theme.palette)==ScheduleEngine.courseColor(" 数学 ",palette:upgraded.settings.theme.palette),"normalized deterministic color")
    expect(ScheduleEngine.day(upgraded,date("2027-03-02")).first?.color==sat[0].color,"same course same color")
    let encodedExtra=try NLJSON.encode(ScheduleFile.make(upgraded,term))
    let roundExtra=try ScheduleImportDecoder.decode(encodedExtra)
    expect(roundExtra.extras.count==1 && count(roundExtra,"2027-03-06")==1,"extra lesson survives schedule round-trip")
    let backupExtra=try NLJSON.decode(BackupFile.self,NLJSON.encode(BackupFile(data:upgraded))).checked()
    expect(backupExtra.extras==upgraded.extras,"extra stable IDs preserved in backup")
    var invalidExtra=upgraded;invalidExtra.extras[0].date="2028-01-01"
    rejects("extra outside term"){try NLValidate.data(invalidExtra)}
    invalidExtra=upgraded;invalidExtra.extras[0].courseID=UUID()
    rejects("extra without course"){try NLValidate.data(invalidExtra)}
    invalidExtra=upgraded;invalidExtra.extras[0].endPeriod=99
    rejects("extra outside period range"){try NLValidate.data(invalidExtra)}
    invalidExtra=upgraded;invalidExtra.extras.append(extra)
    rejects("duplicate extra identity"){try NLValidate.data(invalidExtra)}
    let standalone=Course(semesterID:term.id,name:"专题讲座",weeks:[],extraOnly:true)
    upgraded.courses.append(standalone)
    upgraded.extras.append(ExtraLesson(courseID:standalone.id,date:"2027-03-07",startPeriod:3,endPeriod:3,location:"礼堂"))
    try NLValidate.data(upgraded)
    expect(!ScheduleEngine.baseMatches(standalone,term,date("2027-03-01")),"extra-only course does not repeat")
    expect(count(upgraded,"2027-03-07")==1,"standalone class on Sunday")
    let standaloneRoundtrip=try ScheduleImportDecoder.decode(NLJSON.encode(ScheduleFile.make(upgraded,term)))
    expect(standaloneRoundtrip.courses.contains{$0.extraOnly==true && $0.weeks.isEmpty} && count(standaloneRoundtrip,"2027-03-07")==1,"standalone roundtrip")
    var invalidStandalone=upgraded
    invalidStandalone.courses[invalidStandalone.courses.count-1].weeks=[1]
    rejects("extra-only repeating weeks"){try NLValidate.data(invalidStandalone)}
    var duplicateLesson=extra;duplicateLesson.id=UUID()
    upgraded.extras.append(duplicateLesson)
    expect(ScheduleEngine.conflicts(upgraded,semester:term).contains{$0.0.extraLessonID != nil && $0.1.extraLessonID != nil},"extra-extra conflict")
    var manual=upgraded;manual.settings.theme.automaticColors=false
    expect(ScheduleEngine.day(manual,date("2027-03-06")).first?.color==course.color,"manual course color retained")
    var badTheme=upgraded;badTheme.settings.theme.palette=[]
    rejects("empty theme palette"){try NLValidate.data(badTheme)}
    let next=ScheduleEngine.next(upgraded,now:date("2027-03-06"))
    expect(next?.extraLessonID==extra.id || next?.extraLessonID==duplicateLesson.id,"next course includes extras")
    var linked=upgraded
    let target=Note(title:"目标")
    var source=Note(title:"来源",body:"[目标](nailong-note://\(target.id.uuidString))")
    source.history=[NoteRevision(source)]
    linked.notes=[source,target]
    expect(source.linkedNoteIDs==[target.id],"stable note link UUID")
    expect(NoteLinks.backlinks(to:target.id,in:linked.notes).map(\.id)==[source.id],"computed backlinks")
    var deletedSource=source;deletedSource.deleted=Date()
    expect(NoteLinks.backlinks(to:target.id,in:[deletedSource,target]).isEmpty,"trash excluded from backlinks")
    let formatted=NoteFormatting.insert("甲😀乙",range:NSRange(location:1,length:2),prefix:"**",suffix:"**")
    expect(formatted.text=="甲**😀**乙" && formatted.range==NSRange(location:3,length:2),"UTF16 selection preserves emoji")
    let inserted=NoteFormatting.insert("甲乙",range:NSRange(location:1,length:0),prefix:"*",suffix:"*",placeholder:"中")
    expect(inserted.text=="甲*中*乙","insert formatting at cursor")
    let timerStart=date("2027-03-06")
    linked.timerSession=TimerSession(mode:.focus,title:"专注",start:timerStart,end:timerStart.addingTimeInterval(1500))
    linked.settings.methods=[.face,.touch,.password]
    let restored=try NLJSON.decode(BackupFile.self,NLJSON.encode(BackupFile(data:linked))).checked()
    expect(restored.notes[0].history.count==1 && restored.notes[0].linkedNoteIDs==[target.id],"note history and links backup")
    expect(restored.settings.appLock && restored.settings.methods==[.face,.touch,.password],"lock methods backup metadata")
    expect(restored.timerSession?.occurrence.kind=="专注","timer persistence and mode")
    expect(WidgetSnapshot.build(linked,now:date("2027-03-01")).privacy,"app lock masks widgets")
    var invalidTimer=linked;invalidTimer.timerSession?.end=timerStart.addingTimeInterval(9*3600)
    rejects("timer exceeds eight hours"){try NLValidate.data(invalidTimer)}
    var tooMany=linked;tooMany.notes[0].history=(0..<31).map{_ in NoteRevision(source)}
    rejects("history limit"){try NLValidate.data(tooMany)}
    var taskData=linked
    taskData.events=[PersonalEvent(title:"作业",kind:"作业",courseID:course.id)]
    try NLValidate.data(taskData)
    taskData.events[0].courseID=UUID()
    rejects("task references missing course"){try NLValidate.data(taskData)}
    var v2data=NLData(semesters:[term],activeSemesterID:term.id)
    var monday=course; monday.semesterID=term.id
    var wednesday=monday; wednesday.id=UUID(); wednesday.weekday=3
    v2data.courses=[monday,wednesday]
    v2data.notes=[Note(title:"高数资料",courseID:monday.id)]
    v2data.events=[PersonalEvent(title:"期末",kind:"考试",courseID:monday.id),
                     PersonalEvent(title:"习题",kind:"作业",courseID:wednesday.id)]
    v2data.normalizeSubjects();v2data.migrateLegacyEvents()
    expect(v2data.subjects.count==1,"same-name rules have one stable subject")
    expect(v2data.courses[0].subjectID==v2data.courses[1].subjectID,"shared subject identity")
    let master=v2data.subjects[0].id
    expect(v2data.notes[0].subjectID==master,"legacy note attaches to master")
    expect(v2data.tasks.count==1 && v2data.exams.count==1 && v2data.events.isEmpty,"legacy events split")
    expect(v2data.tasks[0].subjectID==master && v2data.exams[0].subjectID==master,"migrated associations")
    var unscheduled=StudyTask(title:"阅读",due:timerStart,repetition:.weekly,subjectID:master)
    v2data.tasks.append(unscheduled)
    expect(!v2data.scheduleEvents.contains{$0.id==unscheduled.id},"unscheduled tasks do not occupy time")
    v2data.setCompleted(unscheduled.id)
    let child=v2data.tasks.last!
    expect(child.due==SchoolClock.add(7,timerStart) && child.status == .pending,"weekly recurrence")
    let count=v2data.tasks.count
    v2data.setCompleted(unscheduled.id);v2data.setCompleted(unscheduled.id)
    expect(v2data.tasks.count==count,"reopening does not duplicate recurrence")
    unscheduled.plannedStart=timerStart
    expect(unscheduled.projectedEvent?.start==timerStart,"scheduled task projection")
    let file=Attachment(name:"a.txt",data:Data("hello".utf8))
    var attachmentNote=Note(title:"版本",attachments:[file])
    attachmentNote.history=[NoteRevision(attachmentNote)]
    attachmentNote.attachments=[]
    expect(attachmentNote.history[0].attachments?.first?.data==file.data,"revision preserves deleted attachment")
    let portable=try NLJSON.decode(Note.self,NLJSON.encode(attachmentNote))
    expect(portable.history[0].attachments?.first?.data==file.data,"portable revision roundtrip")
    let rootFolder=NoteFolder(name:"课程")
    let subFolder=NoteFolder(name:"资料",parentID:rootFolder.id)
    v2data.folders=[rootFolder,subFolder]
    expect(ExtendedDomain.folderPath(subFolder,folders:v2data.folders)=="课程 / 资料","nested folder path")
    var cyclic=v2data;cyclic.folders[0].parentID=subFolder.id
    rejects("folder cycle"){try NLValidate.data(cyclic)}
    var incomingTerm=term;incomingTerm.id=UUID()
    var incomingRule=monday;incomingRule.id=UUID();incomingRule.semesterID=incomingTerm.id;incomingRule.subjectID=nil
    let incoming=NLData(semesters:[incomingTerm],activeSemesterID:incomingTerm.id,courses:[incomingRule])
    try ScheduleMerge.replace(&v2data,with:incoming,oldTerm:term)
    expect(v2data.activeSemesterID==term.id && v2data.courses.first?.id==monday.id,"reimport preserves semester and matched rule")
    expect(v2data.notes.first?.subjectID==master && v2data.tasks.first?.subjectID==master,"reimport preserves business links")
    let focus=FocusRecord(session:linked.timerSession!,at:timerStart.addingTimeInterval(90),subjectID:master)
    expect(focus.seconds==90 && focus.subjectID==master,"actual study duration")
    v2data.focusHistory=[focus]
    let encoded=try NLJSON.encode(BackupFile(data:v2data))
    let decoded=try NLJSON.decode(BackupFile.self,encoded).checked()
    expect(decoded.tasks.count==v2data.tasks.count && decoded.exams.count==1 && decoded.focusHistory.count==1,"new entities portable backup")
    print("PASS: \(assertions) domain assertions (legacy + v1.0 refactor).")
} catch {
    fputs("FAIL: \(error)\n",stderr);exit(1)
}
