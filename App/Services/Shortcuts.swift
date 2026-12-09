import AppIntents
import Foundation
import UIKit

extension Notification.Name {
    static let nailongShortcut = Notification.Name("nailongShortcut")
}
struct OpenCoursesIntent: AppIntent {
    static var title: LocalizedStringResource = "查看课程"
    static var description = IntentDescription("打开 nailong 的课程页面。")
    static var openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        UserDefaults.standard.set("courses",forKey:"nailong.shortcut.route")
        NotificationCenter.default.post(name:.nailongShortcut,object:nil)
        return .result()
    }
}
struct OpenScheduleIntent: AppIntent {
    static var title: LocalizedStringResource = "查看日程"
    static var description = IntentDescription("打开 nailong 的日程页面（Apple 日历）。")
    static var openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        UserDefaults.standard.set("calendar",forKey:"nailong.shortcut.route")
        NotificationCenter.default.post(name:.nailongShortcut,object:nil)
        return .result()
    }
}
struct OpenNotesIntent: AppIntent {
    static var title: LocalizedStringResource = "打开笔记"
    static var description = IntentDescription("打开 nailong 的笔记页面。")
    static var openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        UserDefaults.standard.set("notes",forKey:"nailong.shortcut.route")
        NotificationCenter.default.post(name:.nailongShortcut,object:nil)
        return .result()
    }
}

/// Direct queries and mutations execute against the same Core Data store as the UI.
/// A custom app lock cannot be bypassed by Siri or a remote shortcut.
@MainActor
private enum ShortcutData {
    static func store() throws -> AppStore {
        let s=AppStore.shared
        guard s.storageError == nil else{throw NLFailure("本地数据库不可用")}
        guard !s.data.settings.appLock || (s.isAppUnlocked && UIApplication.shared.applicationState == .active) else {
            throw NLFailure("nailong 已锁定，请先打开软件并解锁，再运行快捷指令。")
        }
        return s
    }
    static func line(_ item:Occurrence,includeDate:Bool=false)->String {
        let time=(includeDate ? SchoolClock.day(item.start)+" " : "")+NLFormat.range(item)
        return [time,item.title,item.location].filter{!$0.isEmpty}.joined(separator:" · ")
    }
}
struct NextCourseIntent:AppIntent {
    static var title:LocalizedStringResource="查询下一节课"
    static var description=IntentDescription("查询下一节尚未开始的课程，包括调课与额外加课。")
    static var authenticationPolicy:IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let d=try ShortcutData.store().data
        let value=ScheduleEngine.next(d).map{ShortcutData.line($0,includeDate:true)} ?? "当前学期没有即将开始的课程。"
        return .result(value:value,dialog:IntentDialog(stringLiteral:value))
    }
}
struct TodayCoursesIntent:AppIntent {
    static var title:LocalizedStringResource="查询今日课表"
    static var description=IntentDescription("查询今天所有课程，包括独立加课。")
    static var authenticationPolicy:IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let d=try ShortcutData.store().data
        let items=ScheduleEngine.day(d,Date()).filter{$0.courseID != nil}
        let value=items.isEmpty ? "今天没有课程。" : items.map{ShortcutData.line($0)}.joined(separator:"\n")
        return .result(value:value,dialog:IntentDialog(stringLiteral:value))
    }
}
struct AddHomeworkIntent:AppIntent {
    static var title:LocalizedStringResource="添加作业"
    static var description=IntentDescription("新建带截止时间的学习事项。")
    static var authenticationPolicy:IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    @Parameter(title:"作业名称") var name:String
    @Parameter(title:"截止时间") var due:Date
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let store=try ShortcutData.store()
        let title=name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !title.isEmpty,due>Date() else{throw NLFailure("请输入作业名称和未来的截止时间")}
        let item=StudyTask(title:title,due:due)
        try store.commit{$0.tasks.append(item)}
        return .result(dialog:"已添加作业 \(title)")
    }
}
struct CreateNoteIntent:AppIntent {
    static var title:LocalizedStringResource="创建笔记"
    static var description=IntentDescription("将标题和正文直接保存至本地笔记。")
    static var authenticationPolicy:IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    @Parameter(title:"笔记标题") var name:String
    @Parameter(title:"笔记正文",default:"") var content:String
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let store=try ShortcutData.store()
        guard !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || !content.isEmpty else {
            throw NLFailure("笔记标题与正文不能同时为空")
        }
        let note=Note(title:name,body:content)
        try store.commit{$0.notes.append(note)}
        return .result(dialog:"已创建笔记 \(name)")
    }
}
struct StartFocusIntent:AppIntent {
    static var title:LocalizedStringResource="启动专注"
    static var description=IntentDescription("启动本地专注计时，并在可用时创建实时活动。")
    static var authenticationPolicy:IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    static var openAppWhenRun=true
    @Parameter(title:"分钟数",default:25) var minutes:Int
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let store=try ShortcutData.store()
        guard (1...480).contains(minutes) else{throw NLFailure("专注时间须为 1–480 分钟")}
        try store.startTimer(.focus,minutes:minutes)
        UserDefaults.standard.set("home",forKey:"nailong.shortcut.route")
        NotificationCenter.default.post(name:.nailongShortcut,object:nil)
        return .result(dialog:"已启动 \(minutes) 分钟专注计时")
    }
}
struct UpcomingExamsIntent:AppIntent {
    static var title:LocalizedStringResource="查询近期考试"
    static var description=IntentDescription("查询未来指定天数内尚未完成的考试事项。")
    static var authenticationPolicy:IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    @Parameter(title:"未来天数",default:14) var days:Int
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let d=try ShortcutData.store().data
        guard (1...90).contains(days) else{throw NLFailure("查询范围须为 1–90 天")}
        let now=Date(),end=SchoolClock.add(days,now)
        let exams=d.scheduleEvents.filter{$0.kind=="考试" && !$0.done && $0.end>now && $0.start<end}.sorted{$0.start<$1.start}
        let value=exams.isEmpty ? "近期没有考试。" : exams.map {
            [SchoolClock.day($0.start),$0.allDay ? "全天" : NLFormat.time($0.start),$0.title,$0.location].filter{!$0.isEmpty}.joined(separator:" · ")
        }.joined(separator:"\n")
        return .result(value:value,dialog:IntentDialog(stringLiteral:value))
    }
}
struct OpenTasksIntent: AppIntent {
    static var title:LocalizedStringResource="打开任务"
    static var openAppWhenRun=true
    @MainActor func perform() async throws -> some IntentResult{
        UserDefaults.standard.set("tasks",forKey:"nailong.shortcut.route")
        NotificationCenter.default.post(name:.nailongShortcut,object:nil)
        return .result()
    }
}
struct NailongShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent:OpenCoursesIntent(),phrases:["查看 \(.applicationName) 课程","打开 \(.applicationName) 课表"],shortTitle:"查看课程",systemImageName:"calendar")
        AppShortcut(intent:OpenScheduleIntent(),phrases:["查看 \(.applicationName) 日程","打开 \(.applicationName) 日历"],shortTitle:"查看日程",systemImageName:"calendar.badge.clock")
        AppShortcut(intent:OpenNotesIntent(),phrases:["打开 \(.applicationName) 笔记"],shortTitle:"打开笔记",systemImageName:"note.text")
        AppShortcut(intent:NextCourseIntent(),phrases:["查询 \(.applicationName) 下一节课"],shortTitle:"下一节课",systemImageName:"forward.end")
        AppShortcut(intent:TodayCoursesIntent(),phrases:["查询 \(.applicationName) 今日课表"],shortTitle:"今日课表",systemImageName:"calendar")
        AppShortcut(intent:AddHomeworkIntent(),phrases:["用 \(.applicationName) 添加作业"],shortTitle:"添加作业",systemImageName:"checklist")
        AppShortcut(intent:CreateNoteIntent(),phrases:["用 \(.applicationName) 创建笔记"],shortTitle:"创建笔记",systemImageName:"square.and.pencil")
        AppShortcut(intent:StartFocusIntent(),phrases:["用 \(.applicationName) 启动专注"],shortTitle:"启动专注",systemImageName:"timer")
        AppShortcut(intent:OpenTasksIntent(),phrases:["打开 \(.applicationName) 任务"],shortTitle:"打开任务",systemImageName:"checklist")
        AppShortcut(intent:UpcomingExamsIntent(),phrases:["查询 \(.applicationName) 近期考试"],shortTitle:"近期考试",systemImageName:"doc.text")
    }
}
