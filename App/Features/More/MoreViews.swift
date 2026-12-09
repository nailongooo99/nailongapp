import SwiftUI

enum RootTab: String, Hashable, CaseIterable, Identifiable {
    case home, courses, calendar, notes, tasks, focus, settings, more
    var id:String{rawValue}
    var title:String{
        switch self{
        case .home:return "今天"
        case .courses:return "课程"
        case .calendar:return "日程"
        case .notes:return "笔记"
        case .tasks:return "任务"
        case .focus:return "专注"
        case .settings:return "设置"
        case .more:return "更多"
        }
    }
    var icon:String{
        switch self{
        case .home:return "sun.max"
        case .courses:return "graduationcap"
        case .calendar:return "calendar"
        case .notes:return "note.text"
        case .tasks:return "checklist"
        case .focus:return "timer"
        case .settings:return "gearshape"
        case .more:return "ellipsis.circle"
        }
    }
    static let defaults:[RootTab]=[.home,.courses,.calendar,.notes]
    static func visible(_ prefs:Preferences)->[RootTab]{
        let selection=(prefs.customTabs ?? []).compactMap(RootTab.init(rawValue:)).filter{$0 != .more}
        var chosen:[RootTab]=[.home]
        for item in selection+defaults where !chosen.contains(item){if chosen.count<4{chosen.append(item)}}
        return chosen+[.more]
    }
}
struct MoreView:View{
    var body:some View{
        List{
            Section("快捷入口"){
                NavigationLink{CoursesView()}label:{Label("课程",systemImage:"graduationcap")}
                NavigationLink{ScheduleHubView()}label:{Label("日程",systemImage:"calendar")}
                NavigationLink{NotesView()}label:{Label("笔记",systemImage:"note.text")}
            }
            Section("学习空间"){
                NavigationLink{TasksView()}label:{Label("任务",systemImage:"checklist")}
                NavigationLink{ExamsView()}label:{Label("考试",systemImage:"doc.text")}
                NavigationLink{FocusCenterView()}label:{Label("专注",systemImage:"timer")}
                NavigationLink{CourseCentersView()}label:{Label("课程管理中心",systemImage:"graduationcap")}
                NavigationLink{AttachmentLibraryView()}label:{Label("全局附件",systemImage:"paperclip")}
            }
            Section("管理"){
                NavigationLink{SettingsView()}label:{Label("设置",systemImage:"gearshape")}
                NavigationLink{TabSettingsView()}label:{Label("自定义底部导航",systemImage:"rectangle.bottomthird.inset.filled")}
                NavigationLink{HelpCenterView()}label:{Label("使用帮助",systemImage:"questionmark.circle")}
            }
        }.navigationTitle("更多")
    }
}
struct TabSettingsView:View{
    @EnvironmentObject private var store:AppStore
    var body:some View{
        Form{
            let tabs=RootTab.visible(store.data.settings)
            Section("固定入口"){
                Label("今天",systemImage:"sun.max")
                Label("更多",systemImage:"ellipsis.circle")
            }
            Section("可自定义的三个位置"){
                ForEach(1...3,id:\.self){index in
                    Picker("位置 \(index+1)",selection:Binding(get:{tabs[index]},set:{value in
                        var list=Array(tabs.dropLast())
                        if let existing=list.firstIndex(of:value){list.swapAt(index,existing)}else{list[index]=value}
                        store.updateSettings{$0.customTabs=list.map(\.rawValue)}
                    })){
                        ForEach(RootTab.allCases.filter{$0 != .home && $0 != .more}){t in Label(t.title,systemImage:t.icon).tag(t)}
                    }
                }
            }
            Button("恢复默认",icon:"arrow.counterclockwise"){store.updateSettings{$0.customTabs=nil}}
            Text("被替换的入口仍可通过“更多”访问。").font(.footnote).foregroundStyle(.secondary)
        }.navigationTitle("底部导航")
    }
}
struct SchoolTimeZoneView:View{
    @EnvironmentObject private var store:AppStore
    @State private var search=""
    var body:some View{
        List{
            Section{
                LabeledContent("当前学校时区",value:store.data.settings.schoolTimeZone ?? TimeZone.current.identifier)
                Text("课程日期、节次和周次固定按学校时区计算；系统日期选择器与个人事项仍按设备显示。").font(.footnote).foregroundStyle(.secondary)
            }
            Section("选择时区"){
                ForEach(TimeZone.knownTimeZoneIdentifiers.filter{search.isEmpty || $0.localizedCaseInsensitiveContains(search)},id:\.self){zone in
                    Button{
                        store.updateSettings{$0.schoolTimeZone=zone}
                    }label:{HStack{Text(zone);Spacer();if zone==store.data.settings.schoolTimeZone{Image(systemName:"checkmark")}}}
                }
            }
        }.searchable(text:$search).navigationTitle("学校时区").storeAlert()
    }
}
struct HelpCenterView:View{
    var body:some View{
        List{
            Section("开始使用"){
                NavigationLink("课表与课程主页"){HelpArticle(title:"课表与课程主页",bodyText:"在课程页创建学期和节次，或导入 JSON 课表。管理中心按学期与课程名称归并课次。课程主页可查看课次、笔记、任务、考试、成绩和学习时长。导入同一学期时会尽量保留课次 ID；无法匹配的旧课次保留课程主档及资料。")}
                NavigationLink("日程与任务"){HelpArticle(title:"日程与任务",bodyText:"日程表示确定的时间段；任务可不设置时间，仅填标题。任务支持截止、计划时间、优先级、状态、子任务、重复及提醒。Apple 日历与提醒事项均可选；拒绝权限不影响本地数据。")}
                NavigationLink("笔记与附件"){HelpArticle(title:"笔记与附件",bodyText:"笔记支持 Markdown、多级文件夹、文档大纲、查找替换、历史版本、附件、OCR、PDF 高亮、手写、录音及网页链接。附件保存在应用沙盒中，历史版本保留引用。旧版本没有保存的附件无法恢复。")}
                NavigationLink("备份与跨设备"){HelpArticle(title:"备份与跨设备",bodyText:"设置中可选择文件 App 可访问的目录（包括 iCloud Drive），创建独立备份文件夹，并在另一设备手动合并或恢复。不要把正在使用的 SQLite 直接放进云盘。合并冲突默认保留本机同 ID 记录；这不是实时双向同步。")}
            }
            Section("Siri 与快捷指令"){
                ForEach(["查看 nailong 课程","打开 nailong 日程","打开 nailong 笔记","查询 nailong 下一节课","查询 nailong 今日课表","用 nailong 添加作业","用 nailong 创建笔记","用 nailong 启动专注","查询 nailong 近期考试","打开 nailong 任务"],id:\.self){phrase in Text(phrase).textSelection(.enabled)}
                Text("在快捷指令 App 搜索 nailong。额外操作可打开任务、专注与快速新建笔记。应用锁开启时，读取或写入私人内容前须解锁。").font(.caption).foregroundStyle(.secondary)
            }
            Section("系统功能"){
                Text("iOS 16：原生应用、App Intents、基础 Widget；iOS 16.1 起可使用实时活动。")
                Text("iOS 17：支持 StandBy 的小组件；支持操作按钮的机型可通过设置绑定快捷指令。")
                Text("iOS 18 及以上：完整版增加控制中心入口；iOS 26+ 保留系统预约实时活动能力。")
                Text("Widget、控制、分享扩展需要正确签名及 App Groups。系统决定后台刷新、提醒投递和实时活动持续时间。")
            }.font(.footnote)
        }.navigationTitle("帮助与 Siri 指令")
    }
}
struct HelpArticle:View{
    let title:String
    let bodyText:String
    var body:some View{
        ScrollView{Text(bodyText).frame(maxWidth:.infinity,alignment:.leading).padding()}.navigationTitle(title)
    }
}
