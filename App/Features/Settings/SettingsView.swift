import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct SettingsView:View {
    @EnvironmentObject private var store:AppStore
    var body:some View{
        List{
            Section{
                HStack(spacing:14){
                    ZStack{RoundedRectangle(cornerRadius:15).fill(Color.accentColor.gradient).frame(width:60,height:60)
                        Image(systemName:"graduationcap.fill").font(.system(size:28)).foregroundStyle(.white)}
                    VStack(alignment:.leading,spacing:5){Text("nailong").font(.title2.bold());Text("让学习与生活，井然有序。").font(.caption).foregroundStyle(.secondary)}
                }.padding(.vertical,6)
            }
            Section("教学管理"){
                NavigationLink{SemesterManager()}label:{Label("学期管理",systemImage:"calendar")}
                NavigationLink{ActivePeriodSettings()}label:{Label("课表设置",systemImage:"clock")}
                NavigationLink{ChangesList()}label:{Label("调课、停课与加课",systemImage:"calendar.badge.clock")}
                NavigationLink{TimetableSettings()}label:{Label("课表主题与密度",systemImage:"paintbrush")}
                NavigationLink{SchoolTimeZoneView()}label:{Label("学校固定时区",systemImage:"globe")}
            }
            Section("系统集成"){
                NavigationLink{CalendarSettings()}label:{Label("Apple 日历同步",systemImage:"calendar.badge.checkmark")}
                NavigationLink{ReminderSettings()}label:{Label("课程与日程提醒",systemImage:"bell")}
                NavigationLink{LiveSettings()}label:{Label("实时活动",systemImage:"timer")}
                NavigationLink{WidgetSettings()}label:{Label("桌面与锁屏小组件",systemImage:"square.grid.2x2")}
            }
            Section("个性化与隐私"){
                NavigationLink{AppearanceSettings()}label:{Label("外观与主题",systemImage:"paintpalette")}
                NavigationLink{TabSettingsView()}label:{Label("底部导航",systemImage:"rectangle.bottomthird.inset.filled")}
                NavigationLink{PrivacySettings()}label:{Label("隐私与安全",systemImage:"lock.shield")}
                Toggle("Spotlight 系统搜索",isOn:Binding(get:{store.data.settings.spotlightEnabled ?? true},set:{value in store.updateSettings{$0.spotlightEnabled=value}}))
            }
            Section("数据管理"){
                NavigationLink{BackupSettings()}label:{Label("导入、导出与备份恢复",systemImage:"externaldrive")}
                NavigationLink{FolderBackupView()}label:{Label("文件夹 / iCloud Drive 备份",systemImage:"icloud")}
                NavigationLink{AttachmentLibraryView()}label:{Label("全局附件管理",systemImage:"paperclip")}
                NavigationLink{InboxList()}label:{Label("待处理分享文件",systemImage:"tray.and.arrow.down")}
                NavigationLink{StorageSettings()}label:{Label("存储空间",systemImage:"internaldrive")}
            }
            Section("关于"){
                NavigationLink{AboutView()}label:{Label("关于 nailong",systemImage:"info.circle")}
                NavigationLink{HelpCenterView()}label:{Label("帮助文档与 Siri 指令",systemImage:"questionmark.circle")}
            }
        }.navigationTitle("设置")
    }
}
struct SemesterManager:View {
    @EnvironmentObject private var store:AppStore
    @State private var editing:Semester?
    @State private var deleting:Semester?
    var body:some View{
        List{
            Section("当前学期"){
                if store.data.semesters.isEmpty{
                    EmptyState(icon:"calendar",title:"未创建学期",subtitle:"可以创建学期或从课程页面导入 JSON。")
                }
                ForEach(store.data.semesters){s in
                    HStack{
                        Button{
                            store.perform{$0.activeSemesterID=s.id}
                        }label:{
                            Image(systemName:store.data.activeSemesterID==s.id ? "checkmark.circle.fill" : "circle")
                                .font(.title3).foregroundStyle(Color.accentColor)
                        }.buttonStyle(.plain).accessibilityLabel("设为当前学期")
                        VStack(alignment:.leading,spacing:4){
                            Text(s.name).font(.headline)
                            Text("\(s.startDate) — \(s.endDate)").font(.caption).foregroundStyle(.secondary)
                            Text("\(s.weekCount) 周 · \(s.periods.count) 节/日").font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button{editing=s}label:{Image(systemName:"square.and.pencil")}.buttonStyle(.borderless)
                    }.swipeActions{
                        Button(role:.destructive){deleting=s}label:{Label("删除",systemImage:"trash")}
                    }
                }
            }
            Section{Button("新建学期", icon: "plus"){editing = .draft()}}
        }.navigationTitle("学期管理")
            .sheet(item:$editing){s in NavigationStack{SemesterEditor(term:s)}}
            .confirmationDialog("删除学期？",isPresented:Binding(get:{deleting != nil},set:{if !$0{deleting=nil}}),titleVisibility:.visible){
                Button("删除学期",role:.destructive){if let s=deleting{store.deleteTerm(s.id)};deleting=nil}
                Button("取消", icon: "xmark", role:.cancel){deleting=nil}
            }message:{Text("将删除该学期的课程和调课记录，笔记正文仍保留。")}
    }
}
struct ActivePeriodSettings:View {
    @EnvironmentObject private var store:AppStore
    @State private var term:Semester?
    var body:some View{
        Group{
            if let term{
                PeriodEditor(periods:Binding(get:{self.term?.periods ?? term.periods},set:{self.term?.periods=$0}))
            }else{EmptyState(icon:"clock",title:"尚未设置学期",subtitle:"先在学期管理中创建或选择学期。")}
        }.navigationTitle("课表设置")
            .toolbar{ToolbarItem(placement:.confirmationAction){
                Button("保存", icon: "checkmark"){if let term,store.saveTerm(term){store.message="课表时间已保存"}}.disabled(term==nil)
            }}
            .onAppear{term=store.data.activeSemester}.storeAlert()
    }
}
struct ReminderSettings:View {
    @EnvironmentObject private var store:AppStore
    var body:some View{
        Form{
            Section("本地提醒"){
                Toggle("启用课程及日程提醒",isOn:Binding(get:{store.data.settings.reminders},set:{store.requestNotifications($0)}))
                Stepper("提前 \(store.data.settings.reminderMinutes) 分钟",value:Binding(get:{store.data.settings.reminderMinutes},set:{v in store.updateSettings{$0.reminderMinutes=v}}),in:0...120,step:5)
                LabeledContent("状态",value:store.reminderStatus)
                Button("重新安排提醒", icon: "arrow.clockwise"){store.refresh()}
            }
            Section{
                Text("使用 iOS 本地通知。提前注册后，无需软件挂后台；每次打开软件或修改课表会滚动安排最近 60 条。未安排的远期事项需要之后打开软件续排。专注模式及通知权限可能影响展示。").font(.footnote).foregroundStyle(.secondary)
                Button("打开系统通知设置", icon: "bell.badge"){openAppSettings()}
            }
        }.navigationTitle("课程提醒")
    }
}
struct CalendarSettings:View{
    @EnvironmentObject private var store:AppStore
    @State private var disable=false
    var body:some View{
        Form{
            Section("单向同步"){
                Toggle("同步到 Apple 日历",isOn:Binding(get:{store.data.settings.calendarSync},set:{enabled in if enabled{store.setCalendar(true)}else{disable=true}}))
                LabeledContent("状态",value:store.calendarStatus)
                Button("立即同步", icon: "arrow.triangle.2.circlepath"){if store.data.settings.calendarSync{store.syncCalendar()}else{store.setCalendar(true)}}
                Button("打开系统设置", icon: "gearshape"){openAppSettings()}
            }
            Section("同步规则"){
                Text("nailong 是唯一主数据源。将当前学期和个人事项同步到独立的 nailong 课程与日程日历，使用系统默认可写日历账户；不可用时尝试本地或 CalDAV 账户。")
                Text("应用修改和打开时自动同步。仅更新或删除带 nailong 标记的事件；不会写入其他日历。修改 Apple 日历不会反向改写 nailong。")
                Text("开启需要完整日历权限。若系统日历账户支持 iCloud 等同步，可由系统跨设备同步。")
            }.font(.footnote).foregroundStyle(.secondary)
        }.navigationTitle("Apple 日历")
            .confirmationDialog("关闭日历同步",isPresented:$disable,titleVisibility:.visible){
                Button("关闭并保留已同步事件"){store.setCalendar(false)}
                Button("关闭并删除 nailong 事件",role:.destructive){store.setCalendar(false,remove:true)}
                Button("取消", icon: "xmark", role:.cancel){}
            }.storeAlert()
    }
}
struct LiveSettings:View{
    @EnvironmentObject private var store:AppStore
    var body:some View{
        Form{
            #if NAILONG_LITE
            Section{Text("当前为精简版，未安装 Widget Extension；请使用完整版本。").foregroundStyle(.secondary)}
            #else
            if #available(iOS 16.1,*){
                Section("实时活动"){
                    Toggle("启用锁屏与灵动岛",isOn:Binding(get:{store.data.settings.liveActivities},set:{v in store.updateSettings{$0.liveActivities=v}}))
                    Toggle("自动安排下一节课",isOn:Binding(get:{store.data.settings.autoLive},set:{v in store.updateSettings{$0.autoLive=v}}))
                        .disabled(!store.data.settings.liveActivities)
                    Stepper("提前 \(store.data.settings.liveLead) 分钟",value:Binding(get:{store.data.settings.liveLead},set:{v in store.updateSettings{$0.liveLead=v}}),in:1...60)
                    LabeledContent("状态",value:store.liveStatus)
                    Button("结束全部实时活动", icon: "stop.circle"){store.endLive()}
                    Text("在主页的学习计时器中可启动课间、专注、考试和自习实时活动。").font(.footnote).foregroundStyle(.secondary)
                }
                Section{
                    if #available(iOS 26.0,*){Text("当前系统支持预定下一节课程的实时活动。打开软件时安排，系统到时启动，即使 App 已进入后台。")}
                    else{Text("当前系统支持手动启动实时活动；自动模式仅在打开软件、且进入提醒时间窗时启动。请配合本地通知。")}
                    Text("倒计时由系统绘制，不需要每秒运行 App。实时活动限时 8 小时；服务器不能在免费签名下通过 APNs 更新它。课程结束后界面显示已结束，应用下次打开时清理。灵动岛需要支持该功能的机型。")
                    Button("打开系统设置", icon: "gearshape"){openAppSettings()}
                }.font(.footnote).foregroundStyle(.secondary)
            }else{EmptyState(icon:"timer",title:"需要 iOS 16.1+",subtitle:"iOS 16.0 可继续使用本地提醒。")}
            #endif
        }.navigationTitle("实时活动")
    }
}
struct WidgetSettings:View{
    @EnvironmentObject private var store:AppStore
    var body:some View{
        Form{
            Section("数据展示"){
                Toggle("隐私模式（隐藏课程名与地点）",isOn:Binding(get:{store.data.settings.widgetPrivate},set:{v in store.updateSettings{$0.widgetPrivate=v}}))
                Text(store.widgetStatus).font(.footnote).foregroundStyle(.secondary)
                Button("刷新小组件数据", icon: "arrow.clockwise"){store.publishWidget()}
            }
            Section("如何添加"){
                Text("长按主屏幕 → 编辑 / 添加小组件 → 搜索 nailong → 选择尺寸。锁屏小组件请在锁屏自定义页面添加。")
                Text("支持下一节课、今日课程、学期进度和锁屏课程提示。数据由 App Groups 共享快照提供，WidgetKit 使用时间线刷新。实时倒计时由系统绘制，刷新频率由系统控制。")
                Text("若提示共享容器不可用，请检查完整 IPA 内扩展签名及 App Groups 是否一致。精简版无小组件。")
            }.font(.footnote).foregroundStyle(.secondary)
        }.navigationTitle("小组件")
    }
}
struct AppearanceSettings:View{
    @EnvironmentObject private var store:AppStore
    @State private var draftHex="#6F83BC"
    var body:some View{
        Form{
            Section("系统外观"){
                Picker("外观",selection:Binding(get:{store.data.settings.appearance},set:{v in store.updateSettings{$0.appearance=v}})){
                    Text("跟随系统").tag("system");Text("浅色").tag("light");Text("深色").tag("dark")
                }.pickerStyle(.inline)
            }
            Section("课表") { NavigationLink("课表主题与密度") { TimetableSettings() } }
            Section("主题颜色"){
                HexPicker(hex:$draftHex)
                Button("应用主题色", icon: "paintbrush"){store.updateSettings{$0.accent=draftHex}}.disabled(!NLValidate.color(draftHex))
                Text("新系统自动使用原生系统导航材质；旧系统沿用原生 SwiftUI 外观。").font(.footnote).foregroundStyle(.secondary)
            }
        }.navigationTitle("外观设置").onAppear{draftHex=store.data.settings.accent}.storeAlert()
    }
}

struct PrivacySettings:View {
    @EnvironmentObject private var store:AppStore
    @State private var methods:Set<LockMethod>=[]
    @State private var password=""
    @State private var confirmation=""
    @State private var busy=false
    @State private var initialized=false
    var body:some View {
        Form {
            Section("解锁方式 · 任意一种通过即可") {
                ForEach([LockMethod.face,.touch,.password]) { method in
                    Toggle(isOn:Binding(get:{methods.contains(method)},set:{v in
                        if v {methods.insert(method)} else {methods.remove(method)}
                    })) {
                        VStack(alignment:.leading,spacing:3) {
                            Text(method.title)
                            if method != .password && !AppAuthentication.available(method) {
                                Text("当前设备不支持或尚未录入").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if methods.contains(.device) {
                    Toggle("旧版系统验证",isOn:Binding(get:{methods.contains(.device)},set:{v in if !v {methods.remove(.device)}}))
                    Text("关闭旧版方式后，不再允许通过未选中的系统锁屏密码回退解锁。").font(.caption).foregroundStyle(.secondary)
                }
                Text("可以任意组合三种方式；iPhone 通常只具有其中一种生物识别硬件。至少保留一个在本机可用的方式，或关闭全部方式。").font(.footnote).foregroundStyle(.secondary)
            }
            if methods.contains(.password) {
                Section(PasswordVault.exists ? "修改密码（留空保留旧密码）" : "创建独立应用密码") {
                    SecureField("至少 6 个字符",text:$password).textContentType(.newPassword)
                    SecureField("再次输入密码",text:$confirmation).textContentType(.newPassword)
                    Text("独立密码不同于系统锁屏密码；验证信息保存在仅本机可用的 Keychain，不写入备份。若忘记且没有其他可用方式，无法通过本软件找回。").font(.footnote).foregroundStyle(.secondary)
                }
            }
            Section {
                Button(methods.isEmpty ? "关闭应用锁" : "保存解锁方式",icon:"lock.shield"){save()}
                    .disabled(busy)
                if busy{ProgressView()}
            }
            Section("隐私") {
                Text("进入后台后锁定主界面。应用锁不是额外的数据库加密，也不会阻止已经同步的系统日历和导出的文件。启用应用锁时，快捷指令不能在锁定状态读取或修改数据。")
                Text("建议启用小组件隐私模式，并在系统设置中隐藏通知预览。")
            }.font(.footnote).foregroundStyle(.secondary)
        }.navigationTitle("隐私与安全")
            .onAppear {
                if !initialized{methods=Set(store.data.settings.methods);initialized=true}
            }.storeAlert()
    }
    private func save() {
        let chosen=LockMethod.allCases.filter{methods.contains($0)}
        let changedPassword=methods.contains(.password) && (!password.isEmpty || !PasswordVault.exists)
        if changedPassword && (password != confirmation || password.count<6) {
            store.report(NLFailure("两次密码必须相同，且至少 6 个字符"));return
        }
        if !chosen.isEmpty && !chosen.contains(where:{ $0 == .password ? changedPassword || PasswordVault.exists : AppAuthentication.available($0) }) {
            store.report(NLFailure("请至少选择一个本机可用的解锁方式"));return
        }
        busy=true
        Task {
            defer{busy=false}
            do {
                // Verify a newly selected biometric when it is the only usable method.
                if !chosen.isEmpty && !chosen.contains(.password),
                   let usable=chosen.first(where:AppAuthentication.available) {
                    try await AppAuthentication.authorize(usable)
                }
                let old=try PasswordVault.backup()
                do {
                    if changedPassword {try PasswordVault.set(password)}
                    try store.commit{$0.settings.methods=chosen}
                } catch {
                    try? PasswordVault.restore(old)
                    throw error
                }
                if !methods.contains(.password){try? PasswordVault.restore(nil)}
                password="";confirmation=""
                store.message="应用锁设置已保存"
            }catch{store.report(error)}
        }
    }
}
struct BackupPreview:Identifiable{
    var id=UUID()
    var file:BackupFile
}
struct BackupSettings:View{
    @EnvironmentObject private var store:AppStore
    @State private var exporting:ExportItem?
    @State private var importing=false
    @State private var preview:BackupPreview?
    var body:some View{
        List{
            Section("课表 JSON"){
                Button("下载课表导入模板", icon: "doc.badge.arrow.down"){template()}
                Button("导出当前学期 JSON", icon: "square.and.arrow.up"){
                    do{
                        guard let s=store.data.activeSemester else{throw NLFailure("请先设置学期")}
                        exporting=ExportItem(name:"nailong-\(FileAccess.safeName(s.name)).json",type:.json,data:try NLJSON.encode(ScheduleFile.make(store.data,s)))
                    }catch{store.report(error)}
                }
                Text("导入请前往课程页左上角菜单 → 导入 JSON 课表。可选择文件，也可直接粘贴 AI 生成的 JSON 文本；两种方式均会先显示校验预览。").font(.footnote).foregroundStyle(.secondary)
            }
            Section("完整数据备份"){
                Button{backup()}label:{Label("导出完整备份",systemImage:"square.and.arrow.up")}
                Button{importing=true}label:{Label("从备份恢复",systemImage:"square.and.arrow.down")}
                Text("包含所有学期、课程、日程、笔记、标签、文件夹、附件及偏好设置。备份为版本化 JSON，附件以 Base64 编码。未额外加密。").font(.footnote).foregroundStyle(.secondary)
            }
            Section("恢复保护"){
                Text("恢复前会先保存一份原数据快照到本机文稿目录。支持按 ID 合并（保留本地同 ID 数据）或替换。导入失败不会覆盖现有数据库。")
                Text("替换恢复保留本机应用锁设置，关闭日历自动同步，防止错误的账户或日历映射。")
            }.font(.footnote).foregroundStyle(.secondary)
        }.navigationTitle("备份与恢复")
            .fileImporter(isPresented:$importing,allowedContentTypes:[.json]){result in
                do{
                    let file=try NLJSON.decode(BackupFile.self,FileAccess.read(result.get()))
                    _=try file.checked()
                    preview=BackupPreview(file:file)
                }catch{store.report(error)}
            }
            .sheet(item:$exporting){ExportSheet(item:$0)}
            .sheet(item:$preview){p in RestoreSheet(preview:p)}
            .storeAlert()
    }
    func backup(){
        do{exporting=ExportItem(name:"nailong-backup-\(SchoolClock.day(Date())).json",type:.json,data:try NLJSON.encode(BackupFile(data:store.data)))}
        catch{store.report(error)}
    }
    func template(){
        do{
            guard let url=Bundle.main.url(forResource:"course-template",withExtension:"json")else{throw NLFailure("内置模板不存在")}
            exporting=ExportItem(name:"nailong-course-template.json",type:.json,data:try Data(contentsOf:url))
        }catch{store.report(error)}
    }
}
struct RestoreSheet:View{
    @EnvironmentObject private var store:AppStore
    @Environment(\.dismiss) private var dismiss
    let preview:BackupPreview
    var onSuccess:(()->Void)?=nil
    @State private var merge=true
    @State private var confirm=false
    var body:some View{
        NavigationStack{
            Form{
                Section("备份内容"){
                    LabeledContent("导出时间",value:preview.file.exportedAt.formatted())
                    LabeledContent("学期",value:"\(preview.file.data.semesters.count)")
                    LabeledContent("课程",value:"\(preview.file.data.courses.count)")
                    LabeledContent("额外加课",value:"\(preview.file.data.extras.count)")
                    LabeledContent("日程",value:"\(preview.file.data.events.count)")
                    LabeledContent("任务",value:"\(preview.file.data.tasks.count)")
                    LabeledContent("考试",value:"\(preview.file.data.exams.count)")
                    LabeledContent("专注历史",value:"\(preview.file.data.focusHistory.count)")
                    LabeledContent("笔记",value:"\(preview.file.data.notes.count)")
                    LabeledContent("附件",value:"\(preview.file.data.notes.reduce(0){$0+$1.attachments.count})")
                }
                Section("恢复方式"){
                    Picker("方式",selection:$merge){Text("合并（保留本地）").tag(true);Text("替换全部数据").tag(false)}.pickerStyle(.inline)
                    Text(merge ? "同 ID 记录保留本地版本；若关联冲突导致验证失败，不会写入。" : "现有内容将替换为备份中的数据。恢复前将创建安全备份。").font(.footnote).foregroundStyle(.secondary)
                }
            }.navigationTitle("恢复预览")
                .toolbar{
                    ToolbarItem(placement:.cancellationAction){Button("取消", icon: "xmark"){dismiss()}}
                    ToolbarItem(placement:.confirmationAction){Button("恢复", icon: "arrow.uturn.backward"){confirm=true}}
                }
                .confirmationDialog("确认恢复？",isPresented:$confirm,titleVisibility:.visible){
                    Button("确认恢复",role:merge ? nil : .destructive){
                        if store.restore(preview.file.data,merge:merge){onSuccess?();dismiss()}
                    }
                }.storeAlert()
        }
    }
}
struct StorageSettings:View{
    @EnvironmentObject private var store:AppStore
    @State private var purge=false
    var body:some View{
        List{
            Section("数据"){
                LabeledContent("学期",value:"\(store.data.semesters.count)")
                LabeledContent("课程",value:"\(store.data.courses.count)")
                LabeledContent("笔记",value:"\(store.data.notes.count)")
                let bytes=store.data.notes.flatMap(\.attachments).reduce(0){$0+$1.byteCount}
                LabeledContent("附件大小",value:ByteCountFormatter.string(fromByteCount:Int64(bytes),countStyle:.file))
                LabeledContent("最近删除",value:"\(store.data.notes.filter{$0.deleted != nil}.count)")
            }
            Section{Button("清空最近删除",role:.destructive){purge=true}}
        }.navigationTitle("存储空间").confirmationDialog("永久删除回收站内容？",isPresented:$purge,titleVisibility:.visible){
            Button("永久删除", icon: "trash", role:.destructive){store.perform{$0.notes.removeAll{$0.deleted != nil}}}
            Button("取消", icon: "xmark", role:.cancel){}
        }
    }
}
struct AboutView:View{
    var body:some View{
        List{
            Section{
                VStack(spacing:10){
                    Image(systemName:"graduationcap.fill").font(.system(size:52)).foregroundStyle(Color.accentColor)
                    Text("nailong").font(.largeTitle.bold())
                    Text("让学习与生活，井然有序。").foregroundStyle(.secondary)
                }.frame(maxWidth:.infinity).padding(.vertical,18)
                LabeledContent("版本",value:Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "1.0.0")
                LabeledContent("构建",value:Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "1")
                LabeledContent("最低系统",value:"iOS 16.0")
                LabeledContent("编译 SDK",value:"iOS 27.2")
                LabeledContent("开发者",value:"@nailong")
                #if NAILONG_LITE
                LabeledContent("版本类型",value:"Lite")
                #else
                LabeledContent("版本类型",value:"Full")
                #endif
            }
            Section("帮助"){
                NavigationLink{HelpCenterView()}label:{Label("使用手册 / Siri 指令大全",systemImage:"book")}
            }
            Section("说明"){
                Text("完全原生 SwiftUI · Core Data · 本地优先。")
                Text("无需登录和付费开发者账号即可进行基础功能自签测试。系统扩展及共享容器必须由安装工具正确签名。")
                Text("源码与 GitHub Actions 配置见随项目附带的 README。此软件未内置第三方统计 SDK。")
            }.font(.footnote).foregroundStyle(.secondary)
        }.navigationTitle("关于软件")
    }
}
@MainActor func openAppSettings(){
    if let url=URL(string:UIApplication.openSettingsURLString){UIApplication.shared.open(url)}
}

struct TimetableSettings: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft = TimetableTheme()
    @State private var customBackground = false
    @State private var background = "#F4F3F8"
    var body: some View {
        Form {
            Section("周课表") {
                Picker("显示天数", selection: $draft.days) {
                    Text("自动 · 无周末课隐藏").tag("auto")
                    Text("固定七天").tag("seven")
                }
                Picker("显示密度", selection: $draft.density) {
                    Text("自适应").tag("auto"); Text("紧凑").tag("compact"); Text("舒适").tag("comfortable")
                }
                Toggle("当前时间线", isOn: $draft.nowLine)
            }
            Section("样式") {
                Picker("字体", selection: $draft.font) {
                    Text("系统").tag("system"); Text("圆体").tag("rounded")
                    Text("衬线").tag("serif"); Text("等宽").tag("monospaced")
                }
                Stepper("字号 \(Int(draft.fontSize))", value: $draft.fontSize, in: 8...18, step: 1)
                Picker("课程卡片", selection: $draft.card) {
                    Text("柔和").tag("soft"); Text("描边").tag("outline"); Text("实色").tag("solid")
                }
                Toggle("自定义背景", isOn: $customBackground)
                if customBackground { HexPicker(hex:$background) }
            }
            Section("配色") {
                Toggle("同名课程自动配色", isOn: $draft.automaticColors)
                if draft.automaticColors {
                    ForEach(draft.palette.indices, id: \.self) { i in
                        HexPicker(hex: $draft.palette[i])
                    }
                    Button("添加颜色", icon:"plus") { draft.palette.append("#6F83BC") }.disabled(draft.palette.count >= 12)
                    Button("移除末尾颜色", icon:"minus") { if draft.palette.count > 1 { draft.palette.removeLast() } }.disabled(draft.palette.count <= 1)
                }
                Text("关闭自动配色后使用每门课程的手动颜色。").font(.footnote).foregroundStyle(.secondary)
            }
            Section {
                Button("恢复默认主题", role:.destructive) { draft = TimetableTheme(); customBackground = false }
            }
        }.navigationTitle("课表主题")
            .toolbar {
                ToolbarItem(placement:.confirmationAction) {
                    Button("保存", icon:"checkmark") {
                        draft.background = customBackground ? background : "system"
                        if store.perform({ $0.settings.theme = draft }) { dismiss() }
                    }.disabled((customBackground && !NLValidate.color(background)) || !draft.palette.allSatisfy(NLValidate.color))
                }
            }
            .onAppear { draft = store.data.settings.theme; if draft.days == "five" {draft.days="auto"}; customBackground = draft.background != "system"; if customBackground { background = draft.background } }
            .storeAlert()
    }
}
