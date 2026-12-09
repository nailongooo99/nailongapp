import SwiftUI
struct TimerPanel:View {
    @EnvironmentObject private var store:AppStore
    let now:Date
    let onCreate:()->Void
    var body:some View {
        InfoCard {
            HStack {
                Label("学习计时器",systemImage:"timer").font(.headline)
                Spacer()
                Button("新建",icon:"plus.circle",action:onCreate)
            }
            if let timer=store.data.timerSession {
                Label(timer.title,systemImage:timer.mode.icon).font(.headline)
                CourseTimer(start:timer.start,end:timer.end,now:now).font(.largeTitle.bold())
                    .foregroundStyle(Color.accentColor)
                HStack {
                    if timer.end>now && store.data.settings.liveActivities {
                        Button("显示实时活动",icon:"timer"){store.startLive(timer.occurrence)}.buttonStyle(.bordered)
                    }
                    Button(timer.end>now ? "停止" : "完成",icon:"stop.circle",role:.destructive){store.stopTimer()}
                        .buttonStyle(.bordered)
                }
            } else {
                let day=ScheduleEngine.day(store.data,now).filter{$0.courseID != nil}
                let previous=day.last(where:{$0.end<=now})
                let next=day.first(where:{$0.start>now})
                if previous != nil,let next,next.start.timeIntervalSince(now)<=3*3600 {
                    Button("课间 · 至下一节课",icon:"cup.and.saucer"){
                        do {try store.startTimer(.breakTime,title:"课间 · 下一节 "+next.title,minutes:1,until:next.start)}
                        catch {store.report(error)}
                    }.buttonStyle(.bordered)
                }
                Text("专注、课间、考试和自习 · 支持后台系统倒计时。").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}
struct TimerEditor:View {
    @EnvironmentObject private var store:AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var mode=TimerMode.focus
    @State private var minutes=25
    @State private var title=""
    @State private var examID:UUID?
    @State private var subjectID: UUID?
    private var exams:[PersonalEvent] {
        store.data.scheduleEvents.filter{$0.kind=="考试" && !$0.allDay && !$0.done && $0.end>Date()}.sorted{$0.start<$1.start}
    }
    var body:some View {
        Form {
            Picker("类型",selection:$mode) {
                ForEach(TimerMode.allCases){Label($0.rawValue,systemImage:$0.icon).tag($0)}
            }.onChange(of:mode){v in minutes=v.defaultMinutes;examID=nil}
            if mode == .exam && !exams.isEmpty {
                Picker("关联考试",selection:$examID) {
                    Text("自定义计时").tag(Optional<UUID>.none)
                    ForEach(exams){e in Text(e.title).tag(Optional(e.id))}
                }
            }
            Picker("关联课程",selection:$subjectID) {
                Text("不关联").tag(Optional<UUID>.none)
                ForEach(store.data.subjects){Text($0.name).tag(Optional($0.id))}
            }
            if examID == nil {
                TextField("自定义名称（可选）",text:$title)
                Stepper("\(minutes) 分钟",value:$minutes,in:1...480)
            } else if let e=exams.first(where:{$0.id==examID}) {
                LabeledContent("考试结束",value:e.end.formatted())
                Text("计时至该考试结束时间，最多 8 小时。").font(.caption).foregroundStyle(.secondary)
            }
            if let timer=store.data.timerSession,timer.end>Date(){Text("启动会替换当前计时。").foregroundStyle(.orange)}
            Text("即使实时活动不可用，应用内计时仍会继续按结束时间计算。完成提醒依赖通知权限。").font(.footnote).foregroundStyle(.secondary)
        }.navigationTitle("新建计时")
            .toolbar {
                ToolbarItem(placement:.cancellationAction){Button("取消",icon:"xmark"){dismiss()}}
                ToolbarItem(placement:.confirmationAction){
                    Button("开始",icon:"play.fill"){
                        do{
                            if let id=examID,let e=exams.first(where:{$0.id==id}) {
                                try store.startTimer(.exam,title:e.title,minutes:minutes,until:e.end,subjectID:subjectID)
                            } else {try store.startTimer(mode,title:title.isEmpty ? nil : title,minutes:minutes,subjectID:subjectID)}
                            dismiss()
                        }catch{store.report(error)}
                    }
                }
            }.storeAlert()
    }
}
