import SwiftUI
import WidgetKit
import ActivityKit
import AppIntents

struct ScheduleEntry:TimelineEntry{
    let date:Date
    let snapshot:WidgetSnapshot?
    var today:[Occurrence]{
        let start=SchoolClock.calendar.startOfDay(for:date)
        return snapshot?.items.filter{$0.start<SchoolClock.add(1,start) && $0.end>start} ?? []
    }
    var next:Occurrence?{snapshot?.items.first{$0.end>date}}
    var stale:Bool{
        guard let s=snapshot else{return true}
        return date.timeIntervalSince(s.generatedAt)>14*86400
    }
}
struct ScheduleProvider:TimelineProvider{
    func placeholder(in context:Context)->ScheduleEntry{
        // Placeholder intentionally contains no fictitious user data.
        ScheduleEntry(date:Date(),snapshot:nil)
    }
    func getSnapshot(in context:Context,completion:@escaping(ScheduleEntry)->Void){
        completion(ScheduleEntry(date:Date(),snapshot:WidgetSnapshot.load()))
    }
    func getTimeline(in context:Context,completion:@escaping(Timeline<ScheduleEntry>)->Void){
        let now=Date()
        let snapshot=WidgetSnapshot.load()
        let limit=SchoolClock.add(7,now)
        var dates:Set<Date>=[now]
        for i in 1...7{dates.insert(SchoolClock.calendar.startOfDay(for:SchoolClock.add(i,now)))}
        if let timer=snapshot?.timer,timer.end>now{dates.insert(timer.end)}
        for item in (snapshot?.items ?? [])+(snapshot?.dailyPlan ?? []){
            for date in [item.start,item.end] where date>now && date<limit{dates.insert(date)}
        }
        let entries=dates.sorted().prefix(150).map{ScheduleEntry(date:$0,snapshot:snapshot)}
        let reload=min(now.addingTimeInterval(3600*3),entries.last?.date ?? limit)
        completion(Timeline(entries:Array(entries),policy:.after(max(now.addingTimeInterval(900),reload))))
    }
}
struct ScheduleWidgetView:View{
    @Environment(\.widgetFamily) private var family
    var entry:ScheduleEntry
    var body:some View{
        widgetContent
            .widgetURL(URL(string:"nailong://home"))
            .modifier(WidgetBackground())
    }
    @ViewBuilder var widgetContent:some View{
        switch family{
        case .accessoryCircular:
            VStack(spacing:2){
                Image(systemName:"graduationcap.fill")
                if let next=entry.next{Text(next.start,style:.time).font(.system(size:10,weight:.semibold)).minimumScaleFactor(0.7)}
                else{Text("无课").font(.caption2)}
            }.widgetAccentable()
        case .accessoryRectangular:
            VStack(alignment:.leading,spacing:2){
                if let next=entry.next{
                    Text(next.title).font(.headline).lineLimit(1)
                    Text("\(NLFormat.range(next)) \(next.location)").font(.caption2).lineLimit(1)
                    CourseTimer(start:next.start,end:next.end,now:entry.date).font(.caption2)
                }else{Text(entry.snapshot == nil ? "打开 nailong 同步" : "暂无课程").font(.caption)}
            }.frame(maxWidth:.infinity,alignment:.leading)
        case .accessoryInline:
            if let next=entry.next{Label("\(NLFormat.time(next.start)) \(next.title)",systemImage:"graduationcap")}
            else{Label("暂无课程",systemImage:"calendar")}
        case .systemSmall:
            VStack(alignment:.leading,spacing:6){
                Label("下一节课",systemImage:"graduationcap.fill").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                Spacer(minLength:3)
                if let next=entry.next{
                    Text(next.title).font(.headline).lineLimit(2)
                    Text(NLFormat.range(next)).font(.subheadline.bold()).monospacedDigit()
                    if !next.location.isEmpty{Text(next.location).font(.caption2).lineLimit(1).foregroundStyle(.secondary)}
                    Spacer(minLength:2)
                    CourseTimer(start:next.start,end:next.end,now:entry.date).font(.caption.weight(.semibold)).foregroundStyle(Color(hex:next.color))
                }else{
                    Text(entry.snapshot==nil ? "打开 App 发布数据" : "暂无课程").font(.subheadline.bold())
                    Text(entry.snapshot==nil ? "检查 App Groups 授权" : "享受空闲时间").font(.caption2).foregroundStyle(.secondary)
                }
                if entry.stale{Text("数据待更新").font(.caption2).foregroundStyle(.secondary)}
            }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading)
        default:
            VStack(alignment:.leading,spacing:6){
                HStack{
                    Text("今日课程").font(.headline)
                    Spacer()
                    Text(entry.date,format:.dateTime.month().day()).font(.caption).foregroundStyle(.secondary)
                }
                if entry.today.isEmpty{
                    Spacer()
                    Text(entry.snapshot==nil ? "打开 nailong 同步课程" : "今日无课").font(.subheadline).foregroundStyle(.secondary)
                    if entry.snapshot==nil{Text("检查共享容器及签名").font(.caption2).foregroundStyle(.secondary)}
                }
                ForEach(entry.today.prefix(family == .systemLarge ? 8 : 3)){item in
                    Link(destination:URL(string:"nailong://occurrence/\(item.id)")!){
                        HStack(spacing:6){
                            RoundedRectangle(cornerRadius:2).fill(Color(hex:item.color)).frame(width:3,height:16)
                            Text(NLFormat.time(item.start)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                            Text(item.title).font(.caption.weight(.medium)).lineLimit(1)
                            Spacer(minLength:2)
                            if !WidgetDisplayOptions.hideRoom && !item.location.isEmpty{Text(item.location).font(.caption2).lineLimit(1).foregroundStyle(.secondary)}
                        }
                    }
                }
                Spacer(minLength:1)
                HStack{
                    Text(entry.stale ? "数据待更新" : "\(entry.today.count) 节安排").font(.caption2).foregroundStyle(.secondary)
                    Spacer()
                    if #available(iOS 17.0,*), entry.snapshot?.privacy == false {
                        Button(intent:ToggleWidgetRoomIntent()){Image(systemName:WidgetDisplayOptions.hideRoom ? "eye.slash" : "eye").font(.caption)}
                            .buttonStyle(.plain).accessibilityLabel("切换教室显示")
                    }
                    Link(destination:URL(string:"nailong://notes")!){Image(systemName:"square.and.pencil").font(.caption)}
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        }
    }
}
struct WidgetBackground:ViewModifier{
    @Environment(\.widgetFamily) private var family
    func body(content:Content)->some View{
        if #available(iOS 17.0,*){
            content.containerBackground(for:.widget){Color(uiColor:.systemBackground)}
        }else{
            if family == .accessoryCircular || family == .accessoryInline || family == .accessoryRectangular {content}
            else{content.padding(12).background(Color(uiColor:.systemBackground))}
        }
    }
}
struct TodayScheduleWidget:Widget{
    let kind="NailongToday"
    var body:some WidgetConfiguration{
        StaticConfiguration(kind:kind,provider:ScheduleProvider()){entry in ScheduleWidgetView(entry:entry)}
            .configurationDisplayName("nailong · 课程")
            .description("下一节课、今日课程与锁屏提示。")
            .supportedFamilies([.systemSmall,.systemMedium,.systemLarge,.accessoryCircular,.accessoryRectangular,.accessoryInline])
    }
}
struct SemesterWidgetView:View{
    var entry:ScheduleEntry
    var body:some View{
        VStack(alignment:.leading,spacing:10){
            Label("学期进度",systemImage:"calendar").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            if let snapshot=entry.snapshot,let a=snapshot.semesterStart.flatMap(SchoolClock.parse),let b=snapshot.semesterEnd.flatMap(SchoolClock.parse){
                let count=max(1,SchoolClock.week(b,start:a))
                let passed=max(0,min(count,SchoolClock.week(entry.date,start:a)))
                let progress=max(0,min(1,entry.date.timeIntervalSince(a)/max(1,SchoolClock.add(1,b).timeIntervalSince(a))))
                Text(snapshot.semester).font(.subheadline.weight(.medium)).lineLimit(2)
                Text("\(Int(progress*100))%").font(.title.bold()).monospacedDigit()
                ProgressView(value:progress).tint(Color(hex:"#6F83BC"))
                Text("第 \(passed) / \(count) 周").font(.caption2).foregroundStyle(.secondary)
            }else{Spacer();Text("尚无学期").font(.headline);Text("打开 nailong").font(.caption2).foregroundStyle(.secondary)}
            Spacer(minLength:0)
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading)
            .modifier(WidgetBackground()).widgetURL(URL(string:"nailong://courses"))
    }
}
struct SemesterProgressWidget:Widget{
    var body:some WidgetConfiguration{
        StaticConfiguration(kind:"NailongSemester",provider:ScheduleProvider()){entry in SemesterWidgetView(entry:entry)}
            .configurationDisplayName("nailong · 学期进度").description("当前学期与教学周。").supportedFamilies([.systemSmall,.systemMedium])
    }
}
@available(iOS 16.1,*)
struct CourseLiveWidget:Widget{
    var body:some WidgetConfiguration{
        ActivityConfiguration(for:CourseActivityAttributes.self){context in
            TimelineView(.periodic(from:.now,by:60)){timeline in
                VStack(alignment:.leading,spacing:9){
                    HStack{
                        Label("nailong",systemImage:"graduationcap.fill").font(.caption.weight(.semibold))
                        Spacer()
                        Text(timeline.date >= context.state.end ? "已结束" :
                            context.attributes.mode == nil || context.attributes.mode == "课程" ?
                            (timeline.date < context.state.start ? "即将上课" : "上课中") :
                            (timeline.date < context.state.start ? "即将开始" : (context.attributes.mode ?? "计时")+"中")).font(.caption)
                    }.foregroundStyle(.secondary)
                    HStack{
                        VStack(alignment:.leading,spacing:4){
                            Text(context.attributes.title).font(.headline)
                            Text("\(NLFormat.time(context.state.start))–\(NLFormat.time(context.state.end))").font(.caption)
                            if !context.attributes.location.isEmpty{Text(context.attributes.location).font(.caption).foregroundStyle(.secondary)}
                        }
                        Spacer()
                        CourseTimer(start:context.state.start,end:context.state.end,now:timeline.date).font(.title2.bold()).foregroundStyle(Color(hex:"#91CDB4"))
                    }
                    if #available(iOS 17.0,*) {
                        Button(intent:EndCourseActivityIntent(occurrenceID:context.attributes.occurrenceID)){
                            Label("结束实时活动",systemImage:"xmark.circle")
                        }.buttonStyle(.bordered).font(.caption)
                    }
                }.padding(14)
            }.activityBackgroundTint(Color(uiColor:.secondarySystemBackground))
                .activitySystemActionForegroundColor(.primary)
                .widgetURL(URL(string:context.attributes.occurrenceID.hasPrefix("timer-") ? "nailong://home" : "nailong://occurrence/\(context.attributes.occurrenceID)"))
        }dynamicIsland:{context in
            DynamicIsland{
                DynamicIslandExpandedRegion(.leading){
                    Image(systemName:"graduationcap.fill").foregroundStyle(Color(hex:"#91CDB4"))
                }
                DynamicIslandExpandedRegion(.trailing){
                    CourseTimer(start:context.state.start,end:context.state.end,now:Date()).font(.headline).foregroundStyle(Color(hex:"#91CDB4"))
                }
                DynamicIslandExpandedRegion(.bottom){
                    HStack{
                        VStack(alignment:.leading,spacing:4){
                            Text(context.attributes.title).font(.headline).lineLimit(1)
                            Text("\(NLFormat.time(context.state.start))–\(NLFormat.time(context.state.end)) · \(context.attributes.location)")
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }.frame(maxWidth:.infinity,alignment:.leading)
                        if #available(iOS 17.0,*) {
                            Button(intent:EndCourseActivityIntent(occurrenceID:context.attributes.occurrenceID)){
                                Image(systemName:"xmark.circle.fill")
                            }.buttonStyle(.plain).accessibilityLabel("结束实时活动")
                        }
                    }
                }
            }compactLeading:{
                Image(systemName:"graduationcap.fill").foregroundStyle(Color(hex:"#91CDB4"))
            }compactTrailing:{
                CourseTimer(start:context.state.start,end:context.state.end,now:Date()).font(.caption2.monospacedDigit()).frame(maxWidth:58)
            }minimal:{
                Image(systemName:"graduationcap.fill").foregroundStyle(Color(hex:"#91CDB4"))
            }.widgetURL(URL(string:context.attributes.occurrenceID.hasPrefix("timer-") ? "nailong://home" : "nailong://occurrence/\(context.attributes.occurrenceID)"))
                .keylineTint(Color(hex:"#91CDB4"))
        }
    }
}
@main
struct NailongWidgetBundle:WidgetBundle{
    var body:some Widget{
        TodayScheduleWidget()
        SemesterProgressWidget()
        if #available(iOS 16.1,*){CourseLiveWidget()}
        if #available(iOS 18.0,*){NewNoteControl();FocusControl();TodayControl()}
        DailyPlanWidget()
    }
}
