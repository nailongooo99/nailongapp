import Foundation
import CoreData

func check(_ condition:Bool,_ text:String)throws{
    if !condition{throw NLFailure("Core Data test: "+text)}
}
do{
    let path=FileManager.default.temporaryDirectory.appendingPathComponent("nailong-db-test-"+UUID().uuidString,isDirectory:true)
    defer{try? FileManager.default.removeItem(at:path)}
    let persistence=try EntityPersistence(directory:path)
    try check(try persistence.load()==nil,"empty database")
    let a=Attachment(name:"unique-test.txt",data:Data("immutable attachment".utf8))
    let original=Note(title:"First",body:"searchable",attachments:[a])
    var n=original
    n.history=[NoteRevision(original)]
    var d=NLData(notes:[n,Note(title:"Second",body:"untouched")])
    d=try persistence.save(d,previous:nil)
    try check(d.notes[0].attachments[0].file != nil,"external attachment index")
    let key=d.notes[0].attachments[0].file!.key
    defer{if let file=try? AttachmentDisk.url(key){try? FileManager.default.removeItem(at:file)}}
    var changed=d;changed.notes[0].body="changed";changed.notes[0].attachments=[]
    changed=try persistence.save(changed,previous:d)
    let reopened=try EntityPersistence(directory:path)
    guard let loaded=try reopened.load()else{throw NLFailure("reopen failed")}
    try check(loaded.notes.count==2 && loaded.notes[1].body=="untouched","independent note write")
    try check(loaded.notes[0].attachments.isEmpty && loaded.notes[0].history[0].attachments?.first?.data==a.data,"history keeps immutable file")
    var empty=loaded;empty.notes=[]
    _=try reopened.save(empty,previous:loaded)
    try check(try reopened.load()?.notes.isEmpty==true,"deleted rows removed")
    print("PASS: Core Data SQLite reopen, independent rows, attachment references and delete")
}catch{fputs("FAIL: \(error)\n",stderr);exit(1)}
