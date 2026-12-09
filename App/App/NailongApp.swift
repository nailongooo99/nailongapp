import SwiftUI
import UserNotifications
import UIKit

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
    @StateObject private var store = AppStore()
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .tint(Color(hex: store.data.settings.accent))
                .preferredColorScheme(store.data.settings.appearance == "dark" ? .dark : store.data.settings.appearance == "light" ? .light : nil)
        }
    }
}
enum RootTab: Hashable { case home, courses, calendar, notes, settings }
struct RootView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.scenePhase) private var phase
    @State private var tab: RootTab = .home
    @State private var locked = true
    @State private var authenticating = false
    @State private var unlockError = ""
    @State private var requestedItem: Occurrence?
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
                    NavigationStack { HomeView() }.tabItem { Label("主页", systemImage: "house") }.tag(RootTab.home)
                    NavigationStack { CoursesView() }.tabItem { Label("课程", systemImage: "graduationcap") }.tag(RootTab.courses)
                    NavigationStack { CalendarTabView() }.tabItem { Label("日程", systemImage: "calendar") }.tag(RootTab.calendar)
                    NavigationStack { NotesView() }.tabItem { Label("笔记", systemImage: "note.text") }.tag(RootTab.notes)
                    NavigationStack { SettingsView() }.tabItem { Label("设置", systemImage: "gearshape") }.tag(RootTab.settings)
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
                    Button { unlock() } label: { Label("解锁", systemImage: "faceid").frame(minWidth: 120) }
                        .buttonStyle(.borderedProminent).disabled(authenticating || phase != .active)
                    if !unlockError.isEmpty { Text(unlockError).font(.footnote).foregroundStyle(.secondary) }
                }.padding()
            }
        }
        .onAppear { if !store.data.settings.appLock { locked = false }; applyShortcut(); store.refresh() }
        .onChange(of: phase) { newPhase in
            if newPhase == .background, store.data.settings.appLock, !authenticating { locked = true; requestedItem = nil }
            if newPhase == .active { applyShortcut(); store.refresh() }
        }
        .onChange(of: store.data.settings.appLock) { _ in locked = false }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in store.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in store.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .nailongOpenOccurrence)) { event in
            if let id = event.object as? String { open(id) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .nailongShortcut)) { _ in applyShortcut() }
        .onReceive(NotificationCenter.default.publisher(for: .nailongNewScheduleEvent)) { _ in
            tab = .calendar
            SystemCalendarModel.shared.wantsNewEvent = true
        }
        .onOpenURL { url in
            guard url.scheme == "nailong" else { return }
            if url.host == "notes" { tab = .notes }
            else if url.host == "courses" { tab = .courses }
            else if url.host == "schedule" { tab = .calendar }
            else if url.host == "calendar" || url.host == "occurrence" { open(url.lastPathComponent) }
            else { tab = .home }
        }
        .storeAlert()
    }
    func open(_ id: String) {
        tab = .courses
        guard !store.data.settings.appLock || !locked else { return }
        let now = Date()
        let d = store.data
        var from = SchoolClock.add(-365,now), to = SchoolClock.add(365,now)
        if let s = d.activeSemester, let a = SchoolClock.parse(s.startDate), let b = SchoolClock.parse(s.endDate) { from = min(from,a); to = max(to,SchoolClock.add(1,b)) }
        requestedItem = ScheduleEngine.occurrences(d,from:from,to:to).first { $0.id == id }
    }
    func applyShortcut() {
        guard let route = UserDefaults.standard.string(forKey: "nailong.shortcut.route") else { return }
        UserDefaults.standard.removeObject(forKey: "nailong.shortcut.route")
        tab = route == "notes" ? .notes : route == "courses" ? .courses : route == "calendar" ? .calendar : .home
    }
    func unlock() {
        authenticating = true
        Task {
            defer { authenticating = false }
            do { try await AppAuthentication.authorize(); locked = false; unlockError = "" }
            catch { unlockError = error.localizedDescription }
        }
    }
}
