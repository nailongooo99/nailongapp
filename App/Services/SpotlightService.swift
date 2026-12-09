import Foundation
import CoreSpotlight
import UniformTypeIdentifiers

actor SpotlightService {
    static let shared=SpotlightService()
    private let index=CSSearchableIndex.default()
    private let domain="app.nailong.personal.search"
    private var pending:NLData?
    private var running=false
    func update(_ data:NLData) async {
        pending=data
        if running{return}
        running=true
        defer{running=false}
        while let next=pending{
            pending=nil
            do{
                try await index.deleteSearchableItems(withDomainIdentifiers:[domain])
                guard next.settings.spotlightEnabled != false,!next.settings.appLock,!next.settings.widgetPrivate else{continue}
                let records=items(next)
                if !records.isEmpty{try await index.indexSearchableItems(records)}
            }catch{
                // Search availability never blocks local saves.
                #if DEBUG
                print("Spotlight:",error)
                #endif
            }
        }
    }
    private func item(_ id:String,title:String,description:String,keywords:[String],type:UTType)->CSSearchableItem{
        let attrs=CSSearchableItemAttributeSet(contentType:type)
        attrs.title=title;attrs.contentDescription=description;attrs.keywords=keywords
        let result=CSSearchableItem(uniqueIdentifier:id,domainIdentifier:domain,attributeSet:attrs)
        result.expirationDate = .distantFuture
        return result
    }
    private func items(_ d:NLData)->[CSSearchableItem]{
        var result:[CSSearchableItem]=[]
        for s in d.subjects{result.append(item("subject/\(s.id)",title:s.name,description:s.teacher,keywords:["课程","nailong"],type:.text))}
        for n in d.notes where n.deleted==nil{
            result.append(item("note/\(n.id)",title:n.title.isEmpty ? "无标题笔记":n.title,description:String(n.body.prefix(600)),keywords:n.tags+["笔记","nailong"],type:.text))
            for a in n.attachments{result.append(item("attachment/\(n.id)/\(a.id)",title:a.name,description:n.title,keywords:["附件","nailong"],type:.data))}
        }
        for t in d.tasks{
            result.append(item("task/\(t.id)",title:t.title,description:t.status.rawValue,keywords:["任务","nailong"],type:.text))
            for a in t.attachments{result.append(item("taskattachment/\(t.id)/\(a.id)",title:a.name,description:t.title,keywords:["任务附件","nailong"],type:.data))}
        }
        return result
    }
}
