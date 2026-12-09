import Foundation
import AppIntents

@available(iOS 18.0,*)
enum NailongControlRoute: String, AppEnum {
    case note, focus, today
    static var typeDisplayRepresentation=TypeDisplayRepresentation(name:"nailong 操作")
    static var caseDisplayRepresentations:[Self:DisplayRepresentation]=[
        .note:"新建笔记",.focus:"打开专注",.today:"今日课表"
    ]
}
@available(iOS 18.0,*)
struct NailongControlIntent:AppIntent {
    static var title:LocalizedStringResource="打开 nailong 操作"
    static var openAppWhenRun=true
    @Parameter(title:"操作") var route:NailongControlRoute
    init(){}
    init(_ route:NailongControlRoute){self.route=route}
    @MainActor func perform() async throws -> some IntentResult{
        let value=route == .note ? "new-note" : route == .focus ? "focus" : "home"
        UserDefaults.standard.set(value,forKey:"nailong.shortcut.route")
        NotificationCenter.default.post(name:Notification.Name("nailongShortcut"),object:nil)
        return .result()
    }
}
