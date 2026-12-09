import SwiftUI
import WidgetKit
struct DailyPlanWidget:Widget{
    var body:some WidgetConfiguration{
        StaticConfiguration(kind:"NailongDailyPlan",provider:ScheduleProvider()){entry in
            DailyPlanWidgetContent(entry:entry)
        }.configurationDisplayName("nailong · 今日安排").description("适用于桌面和 StandBy：课程、计划及专注倒计时。")
            .supportedFamilies([.systemSmall,.systemMedium])
    }
}
struct DailyPlanWidgetContent:View{
    let entry:ScheduleEntry
    var body:some View{
        VStack(alignment:.leading,spacing:5){
            Label("今日安排",systemImage:"sun.max").font(.caption.weight(.medium))
            if let timer=entry.snapshot?.timer,timer.end>entry.date{
                Text(timer.title).font(.caption).lineLimit(1)
                Text(timerInterval:timer.start...timer.end,countsDown:true).font(.title2.monospacedDigit().bold()).widgetAccentable()
            }
            let end=SchoolClock.add(1,SchoolClock.calendar.startOfDay(for:entry.date))
            let upcoming=(entry.snapshot?.dailyPlan ?? []).filter{$0.end>entry.date && $0.start<end}
            ForEach(upcoming.prefix(3)){item in
                HStack{
                    Text(item.start,style:.time).font(.caption2).monospacedDigit()
                    Text(item.title).font(.caption).lineLimit(1)
                }
            }
            if upcoming.isEmpty{Text(entry.snapshot == nil ? "打开 nailong 更新":"今日暂无后续安排").font(.caption).foregroundStyle(.secondary)}
            Spacer(minLength:0)
            if let next=entry.next{Text("下一课 · "+next.title).font(.caption2).lineLimit(1)}
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading).modifier(WidgetBackground()).widgetURL(URL(string:"nailong://home"))
    }
}
