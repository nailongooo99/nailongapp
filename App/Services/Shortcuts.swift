import AppIntents
import Foundation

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
struct NailongShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent:OpenCoursesIntent(),phrases:["查看 \(.applicationName) 课程","打开 \(.applicationName) 课表"],shortTitle:"查看课程",systemImageName:"calendar")
        AppShortcut(intent:OpenScheduleIntent(),phrases:["查看 \(.applicationName) 日程","打开 \(.applicationName) 日历"],shortTitle:"查看日程",systemImageName:"calendar.badge.clock")
        AppShortcut(intent:OpenNotesIntent(),phrases:["打开 \(.applicationName) 笔记"],shortTitle:"打开笔记",systemImageName:"note.text")
    }
}
