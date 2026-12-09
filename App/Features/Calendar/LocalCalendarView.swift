import SwiftUI

struct LocalCalendarView: View {
    @EnvironmentObject private var store:AppStore
    @State private var date=Date()
    @State private var edit:PersonalEvent?
    @State private var selected:Occurrence?
    var body:some View {
        List {
            Section {
                DatePicker("选择日期",selection:$date,displayedComponents:.date).datePickerStyle(.graphical)
            }
            Section("nailong · 本地安排") {
                let items=ScheduleEngine.day(store.data,date)
                if items.isEmpty{EmptyState(icon:"calendar",title:"当天没有安排",subtitle:"无需 Apple 日历权限即可创建本地日程。")}
                ForEach(items){item in
                    Button{selected=item}label:{OccurrenceRow(item:item,now:Date())}.buttonStyle(.plain)
                }
            }
            Section("快速入口"){
                NavigationLink{TasksView()}label:{Label("任务（包括未排期）",systemImage:"checklist")}
                NavigationLink{ExamsView()}label:{Label("考试",systemImage:"doc.text")}
            }
        }.toolbar{ToolbarItem(placement:.navigationBarTrailing){
            Button{newEvent()}label:{Image(systemName:"plus.circle")}.accessibilityLabel("新建本地日程")
        }}
        .sheet(item:$edit){event in NavigationStack{EventEditor(event:event)}}
        .sheet(item:$selected){item in NavigationStack{OccurrenceDetail(item:item)}}
        .onAppear{checkPending()}
        .onReceive(NotificationCenter.default.publisher(for:.nailongNewScheduleEvent)){_ in newEvent()}
        .storeAlert()
    }
    private func checkPending(){
        if SystemCalendarModel.shared.wantsNewEvent{SystemCalendarModel.shared.wantsNewEvent=false;newEvent()}
    }
    private func newEvent(){
        let start=Calendar.current.date(bySettingHour:9,minute:0,second:0,of:date) ?? date
        edit=PersonalEvent(start:start,end:start.addingTimeInterval(3600))
    }
}
struct ScheduleHubView: View {
    @State private var mode="本地"
    var body:some View{
        VStack(spacing:0){
            Picker("日历来源",selection:$mode){Text("nailong").tag("本地");Text("Apple 日历").tag("Apple")}.pickerStyle(.segmented).padding()
            if mode=="本地"{LocalCalendarView()}else{CalendarTabView()}
        }.navigationTitle("日程")
    }
}
