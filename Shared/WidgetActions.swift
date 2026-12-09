import Foundation
import AppIntents
import WidgetKit
import ActivityKit

enum WidgetDisplayOptions {
    static var hideRoom: Bool {
        guard let url=WidgetSnapshot.container()?.appendingPathComponent("widget-hide-room.txt"),
              let text=try? String(contentsOf:url,encoding:.utf8) else{return false}
        return text=="1"
    }
    static func toggleRoom() throws {
        guard let url=WidgetSnapshot.container()?.appendingPathComponent("widget-hide-room.txt") else {
            throw NLFailure("共享容器不可用")
        }
        try Data((hideRoom ? "0" : "1").utf8).write(to:url,options:.atomic)
    }
}
@available(iOS 17.0,*)
struct ToggleWidgetRoomIntent:AppIntent{
    static var title:LocalizedStringResource="切换小组件地点展示"
    static var description=IntentDescription("隐藏或显示小组件中已经允许公开的教室信息。")
    static var openAppWhenRun=false
    func perform() async throws -> some IntentResult{
        try WidgetDisplayOptions.toggleRoom()
        WidgetCenter.shared.reloadTimelines(ofKind:"NailongToday")
        return .result()
    }
}
@available(iOS 17.0,*)
struct EndCourseActivityIntent:LiveActivityIntent{
    static var title:LocalizedStringResource="结束课程实时活动"
    static var openAppWhenRun=false
    @Parameter(title:"课程标识") var occurrenceID:String
    init(){}
    init(occurrenceID:String){self.occurrenceID=occurrenceID}
    func perform() async throws -> some IntentResult{
        for activity in Activity<CourseActivityAttributes>.activities where activity.attributes.occurrenceID==occurrenceID {
            await activity.end(nil,dismissalPolicy:.immediate)
        }
        return .result()
    }
}
