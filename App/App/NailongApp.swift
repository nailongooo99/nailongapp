import SwiftUI
import UserNotifications
import UIKit
import CoreSpotlight

final class NailongDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if let id = response.notification.request.content.userInfo["occurrence"] as? String {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .nailongOpenOccurrence, object: id)
            }
        }
        completionHandler()
    }
}
extension Notification.Name {
    static let nailongOpenOccurrence = Notification.Name("nailongOpenOccurrence")
    /// Ask the root view to open the "日程" tab with a new-event editor.
    static let nailongNewScheduleEvent = Notification.Name("nailongNewScheduleEvent")
}
@main
struct NailongApp: App {
    @UIApplicationDelegateAdaptor(NailongDelegate.self) var delegate
    @StateObject private var store = AppStore.shared
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .tint(Color(hex: store.data.settings.accent))
                .preferredColorScheme(store.data.settings.appearance == "dark" ? .dark : store.data.settings.appearance == "light" ? .light : nil)
        }
    }
}
struct RootView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.scenePhase) private var phase
    @State private var tab: RootTab = .home
    @State private var locked = true
    @State private var authenticating = false
    @State private var unlockError = ""
    @State private var unlockPassword = ""
    @State private var requestedItem: Occurrence?
    @State private var incoming: IncomingFile?
    @State private var routedNote: Note?
    @State private var routedTask: StudyTask?
    @State private var routedSubject: UUID?
    @State private var showRoutedSubject=false
    @State private var routedDestination: RootTab?
    var body: some View {
        ZStack {
            if let error = store.storageError {
                VStack(spacing: 16) {
                    Image(systemName: "externaldrive.badge.exclamationmark").font(.largeTitle)
                    Text("无法打开数据库").font(.headline)
                    Text(error).foregroundStyle(.secondary).font(.footnote)
                    Text("为保护现有数据，软件不会自动删除或重建数据库。").font(.footnote)
                    Button("重试", icon: "arrow.clockwise") { store.load(); store.refresh() }.buttonStyle(.borderedProminent)
                }.padding(30)
            } else if !(store.data.settings.appLock && locked) {
                TabView(selection: $tab) {
                    ForEach(RootTab.visible(store.data.settings)){item in
                        NavigationStack { tabContent(item) }
                            .tabItem{Label(item.title,systemImage:item.icon)}.tag(item)
                    }
                }
                .disabled(store.data.settings.appLock && locked)
                .accessibilityHidden(store.data.settings.appLock && locked)
                .sheet(item: $requestedItem) { item in NavigationStack { OccurrenceDetail(item: item) } }
            }
            if store.data.settings.appLock && (locked || phase != .active) {
                Rectangle().fill(Color(uiColor: .systemBackground)).ignoresSafeArea()
                VStack(spacing: 18) {
                    Image(systemName: "lock.shield").font(.system(size: 50, weight: .light)).foregroundStyle(Color.accentColor)
                    Text("nailong").font(.largeTitle.bold())
                    Text("个人学习空间已锁定").foregroundStyle(.secondary)
                    ForEach(store.data.settings.methods.filter{$0 != .password}) { method in
                        Button { unlock(method) } label: {
                            Label(method.title,systemImage:method == .face ? "faceid" : method == .touch ? "touchid" : "lock.open")
                                .frame(minWidth:140)
                        }.buttonStyle(.borderedProminent)
                            .disabled(authenticating || phase != .active || !AppAuthentication.available(method))
                    }
                    if store.data.settings.methods.contains(.password) {
                        SecureField("输入应用密码",text:$unlockPassword).textContentType(.password)
                            .textFieldStyle(.roundedBorder).frame(maxWidth:260)
                            .onSubmit{unlock(.password)}
                        Button("密码解锁",icon:"key.fill"){unlock(.password)}
                            .buttonStyle(.borderedProminent)
                            .disabled(authenticating || unlockPassword.isEmpty || phase != .active)
                    }
                    if !store.data.settings.methods.contains(where:AppAuthentication.available) {
                        Text("当前没有可用的已配置验证方式，请检查系统生物识别设置。").font(.caption).foregroundStyle(.secondary)
                    }
                    if !unlockError.isEmpty { Text(unlockError).font(.footnote).foregroundStyle(.secondary) }
                }.padding()
            }
        }
        .sheet(item:$routedNote){n in NavigationStack{NoteEditor(note:n)}}
        .sheet(item:$routedTask){t in NavigationStack{StudyTaskEditor(task:t)}}
        .sheet(isPresented:$showRoutedSubject){if let id=routedSubject{NavigationStack{CourseWorkspace(subjectID:id)}}}
        .sheet(item:$routedDestination){destination in NavigationStack{tabContent(destination)}}
        .onChange(of:store.data.settings.customTabs){_ in
            if !RootTab.visible(store.data.settings).contains(tab){tab = .home}
        }
        .onAppear { if !store.data.settings.appLock { locked = false;store.isAppUnlocked=true }; applyShortcut(); store.refresh();checkIncoming() }
        .onChange(of: phase) { newPhase in
            if newPhase == .background, store.data.settings.appLock, !authenticating {
                locked=true;requestedItem=nil;incoming=nil;routedNote=nil;routedTask=nil;showRoutedSubject=false;routedDestination=nil;unlockPassword="";store.isAppUnlocked=false
            }
            if newPhase == .active { applyShortcut(); store.finishExpiredTimer(); store.refresh();checkIncoming() }
        }
        .onChange(of: store.data.settings.appLock) { _ in locked = false;store.isAppUnlocked=true }
        .onReceive(Timer.publish(every:15,on:.main,in:.common).autoconnect()){_ in store.finishExpiredTimer()}
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in store.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in store.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .nailongOpenOccurrence)) { event in
            if let id = event.object as? String { open(id) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .nailongShortcut)) { _ in applyShortcut() }
        .onReceive(NotificationCenter.default.publisher(for: .nailongNewScheduleEvent)) { _ in
            SystemCalendarModel.shared.wantsNewEvent = true
            select(.calendar)
        }
        .sheet(item:$incoming){file in
            NavigationStack{IncomingFileReview(file:file)}
        }
        .onOpenURL { url in
            if url.isFileURL {
                do {
                    _=try IncomingFiles.stage(url,directory:IncomingFiles.localDirectory())
                    checkIncoming()
                }catch{store.report(error)}
                return
            }
            guard url.scheme == "nailong" else { return }
            guard !store.data.settings.appLock || !locked else{return}
            if url.host == "notes" { select(.notes) }
            else if url.host == "courses" { select(.courses) }
            else if url.host == "schedule" { select(.calendar) }
            else if url.host == "tasks" { select(.tasks) }
            else if url.host == "focus" { select(.focus) }
            else if url.host == "new-note" {routedNote=Note()}
            else if url.host == "calendar" || url.host == "occurrence" { open(url.lastPathComponent) }
            else { select(.home) }
        }
        .onContinueUserActivity(CSSearchableItemActionType){activity in
            guard !store.data.settings.appLock || !locked,
                  let id=activity.userInfo?[CSSearchableItemActivityIdentifier] as? String else{return}
            openSearchResult(id)
        }
        .storeAlert()
    }
    @ViewBuilder func tabContent(_ item:RootTab)->some View{
        switch item{
        case .home:HomeView()
        case .courses:CoursesView()
        case .calendar:ScheduleHubView()
        case .notes:NotesView()
        case .tasks:TasksView()
        case .focus:FocusCenterView()
        case .settings:SettingsView()
        case .more:MoreView()
        }
    }
    func select(_ destination:RootTab){
        if RootTab.visible(store.data.settings).contains(destination){tab=destination}
        else{tab = .more;routedDestination=destination}
    }
    func openSearchResult(_ value:String){
        let pieces=value.split(separator:"/")
        guard pieces.count>=2,let id=UUID(uuidString:String(pieces[1]))else{return}
        switch pieces[0]{
        case "note","attachment":
            routedNote=store.data.notes.first{$0.id==id && $0.deleted==nil}
        case "task","taskattachment":
            routedTask=store.data.tasks.first{$0.id==id}
        case "subject":
            if store.data.subjects.contains(where:{$0.id==id}){routedSubject=id;showRoutedSubject=true}
        default:break
        }
    }
    func checkIncoming() {
        guard store.storageError==nil,phase == .active,
              !store.data.settings.appLock || !locked,
              incoming==nil,requestedItem==nil else{return}
        incoming=IncomingFiles.list().first
    }
    func open(_ id: String) {
        select(.courses)
        guard !store.data.settings.appLock || !locked else { return }
        let now = Date()
        let d = store.data
        var from = SchoolClock.add(-365,now), to = SchoolClock.add(365,now)
        if let s = d.activeSemester, let a = SchoolClock.parse(s.startDate), let b = SchoolClock.parse(s.endDate) { from = min(from,a); to = max(to,SchoolClock.add(1,b)) }
        requestedItem = ScheduleEngine.occurrences(d,from:from,to:to).first { $0.id == id }
    }
    func applyShortcut() {
        guard !store.data.settings.appLock || !locked else {return}
        guard let route = UserDefaults.standard.string(forKey: "nailong.shortcut.route") else { return }
        UserDefaults.standard.removeObject(forKey: "nailong.shortcut.route")
        if route=="new-note"{routedNote=Note()}
        else{select(RootTab(rawValue:route) ?? .home)}
    }
    func unlock(_ method:LockMethod) {
        guard !authenticating, store.data.settings.methods.contains(method) else{return}
        authenticating = true
        Task {
            defer { authenticating = false }
            do {
                if method == .password {try PasswordVault.verify(unlockPassword)}
                else {try await AppAuthentication.authorize(method)}
                locked=false;unlockError="";unlockPassword=""
                store.isAppUnlocked=true
                applyShortcut()
                checkIncoming()
            }
            catch { unlockError = error.localizedDescription }
        }
    }
}
