import SwiftUI
import WidgetKit
import AppIntents

@available(iOS 18.0,*)
struct NewNoteControl:ControlWidget{
    var body:some ControlWidgetConfiguration{
        StaticControlConfiguration(kind:"Nailong.NewNote"){
            ControlWidgetButton(action:NailongControlIntent(.note)){
                Label("新建笔记",systemImage:"square.and.pencil")
            }
        }.displayName("新建笔记").description("打开 nailong 的新笔记编辑器。")
    }
}
@available(iOS 18.0,*)
struct FocusControl:ControlWidget{
    var body:some ControlWidgetConfiguration{
        StaticControlConfiguration(kind:"Nailong.Focus"){
            ControlWidgetButton(action:NailongControlIntent(.focus)){
                Label("专注",systemImage:"timer")
            }
        }.displayName("打开专注").description("打开 nailong 专注计时与历史。")
    }
}
@available(iOS 18.0,*)
struct TodayControl:ControlWidget{
    var body:some ControlWidgetConfiguration{
        StaticControlConfiguration(kind:"Nailong.TodayControl"){
            ControlWidgetButton(action:NailongControlIntent(.today)){
                Label("今日课表",systemImage:"calendar")
            }
        }.displayName("今日课表").description("打开 nailong 今天页面。")
    }
}
