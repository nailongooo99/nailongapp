import Foundation
import UserNotifications
import EventKit
import ActivityKit
import LocalAuthentication

@MainActor
final class NotificationService {
    private let center = UNUserNotificationCenter.current()
    private let prefix = "nailong.reminder."
    func timer(_ session: TimerSession?,enabled: Bool) async {
        let id="nailong.timer.completed"
        center.removePendingNotificationRequests(withIdentifiers:[id])
        guard enabled,let session,session.end>Date() else{return}
        let content=UNMutableNotificationContent()
        content.title="nailong · 计时结束"
        content.body="你的计时已完成。"
        content.sound = .default
        try? await center.add(UNNotificationRequest(identifier:id,content:content,
            trigger:UNTimeIntervalNotificationTrigger(timeInterval:max(1,session.end.timeIntervalSinceNow),repeats:false)))
    }
    func request() async throws -> Bool { try await center.requestAuthorization(options: [.alert, .sound, .badge]) }
    func refresh(_ data: NLData) async -> String {
        let settings = await center.notificationSettings()
        let pending = await center.pendingNotificationRequests()
        let old = pending.filter { $0.identifier.hasPrefix(prefix) }
        guard !Task.isCancelled else { return "已取消刷新" }
        center.removePendingNotificationRequests(withIdentifiers: old.map(\.identifier))
        guard data.settings.reminders else { return "未启用" }
        guard [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus) else { return "系统通知权限未授权" }
        let now = Date()
        let horizon = SchoolClock.add(365, now)
        let items = ScheduleEngine.occurrences(data, from: now, to: horizon).filter {
            !$0.done && $0.start.addingTimeInterval(-Double(data.settings.reminderMinutes * 60)) > now
        }.prefix(data.tasks.contains{!$0.status.closed && $0.reminders.contains(where:{$0>now})} ? 40 : 60)
        var total = 0
        do {
            for item in items {
                if Task.isCancelled { break }
                let triggerDate = item.start.addingTimeInterval(-Double(data.settings.reminderMinutes * 60))
                let content = UNMutableNotificationContent()
                let privacy=data.settings.appLock || data.settings.widgetPrivate
                content.title = privacy ? "nailong · 日程提醒" : item.title
                content.body = "\(item.start.formatted(date: .omitted, time: .shortened)) 开始" + (privacy || item.location.isEmpty ? "" : " · \(item.location)")
                content.sound = .default
                content.threadIdentifier = "nailong.schedule"
                content.userInfo = ["occurrence": item.id]
                var parts = SchoolClock.calendar.dateComponents([.year,.month,.day,.hour,.minute,.second], from: triggerDate)
                parts.timeZone = SchoolClock.calendar.timeZone
                let request = UNNotificationRequest(identifier: prefix + item.id, content: content,
                    trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
                try await center.add(request)
                total += 1
            }
            return "已安排 \(total) 条（最多 60 条；打开 App 自动续排）"
        } catch { return "已安排 \(total) 条，部分失败：\(error.localizedDescription)" }
    }
}
@MainActor
final class CalendarService {
    private let store = EKEventStore()
    private let defaults = UserDefaults.standard
    private let idKey = "nailong.calendar.identifier"
    private let minKey = "nailong.calendar.range.start"
    private let maxKey = "nailong.calendar.range.end"
    var authorized: Bool {
        let status = EKEventStore.authorizationStatus(for: .event)
        if #available(iOS 17.0, *) { return status == .fullAccess }
        return status == .authorized
    }
    func requestAccess() async throws {
        let granted: Bool
        if #available(iOS 17.0, *) { granted = try await store.requestFullAccessToEvents() }
        else {
            granted = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Bool, Error>) in
                store.requestAccess(to: .event) { ok, error in
                    if let error { continuation.resume(throwing: error) } else { continuation.resume(returning: ok) }
                }
            }
        }
        guard granted && authorized else { throw NLFailure("需要完整日历权限才能更新和删除 nailong 创建的事件") }
    }
    private func managedCalendar(create: Bool) throws -> EKCalendar? {
        guard authorized else { throw NLFailure("系统日历未授权") }
        if let id = defaults.string(forKey: idKey), let c = store.calendar(withIdentifier: id) {
            guard c.allowsContentModifications else { throw NLFailure("nailong 日历不可写") }
            return c
        }
        guard create else { return nil }
        let sources = store.sources
        let preferred = store.defaultCalendarForNewEvents?.source
        let candidates = ([preferred].compactMap { $0 } + sources.filter { $0.sourceType == .local || $0.sourceType == .calDAV })
        var last: Error = NLFailure("找不到可写日历账户")
        for source in candidates {
            let c = EKCalendar(for: .event, eventStore: store)
            c.title = "nailong 课程与日程"; c.source = source
            do {
                try store.saveCalendar(c, commit: true)
                defaults.set(c.calendarIdentifier, forKey: idKey)
                return c
            } catch { last = error }
        }
        throw last
    }
    private func fetch(_ c: EKCalendar, start: Date, end: Date) -> [EKEvent] {
        var cursor = start
        var results: [EKEvent] = []
        while cursor < end {
            let next = min(SchoolClock.add(365, cursor), end)
            guard next > cursor else { break }
            results += store.events(matching: store.predicateForEvents(withStart: cursor, end: next, calendars: [c]))
            cursor = next
        }
        var seen = Set<String>()
        return results.filter { e in
            guard let id = e.eventIdentifier else { return false }
            return seen.insert(id).inserted
        }
    }
    private func marker(_ event: EKEvent) -> String? {
        guard let url = event.url, url.scheme == "nailong", url.host == "calendar" else { return nil }
        return url.lastPathComponent
    }
    func sync(_ d: NLData) throws -> Int {
        guard authorized, let c = try managedCalendar(create: true) else { throw NLFailure("无法获取日历") }
        let now = Date()
        var from = SchoolClock.calendar.startOfDay(for: now)
        var to = SchoolClock.add(365, from)
        if let s = d.activeSemester, let a = SchoolClock.parse(s.startDate), let b = SchoolClock.parse(s.endDate) {
            from = min(from, a); to = max(to, SchoolClock.add(1,b))
        }
        for e in d.scheduleEvents { from = min(from, e.start); to = max(to, e.end) }
        try NLValidate.check(to.timeIntervalSince(from) < 10 * 366 * 86400, "同步日期跨度超过 10 年，请缩小日程范围")
        let desired = ScheduleEngine.occurrences(d, from: from, to: to)
        // Personal events may lie far from the active term; the engine enumerates only the term dates.
        let a = min(from, defaults.object(forKey: minKey) as? Date ?? from)
        let b = max(to, defaults.object(forKey: maxKey) as? Date ?? to)
        let previous = fetch(c, start: a, end: b)
        var byKey: [String: EKEvent] = [:]
        do {
            for e in previous {
                guard let key = marker(e) else { continue }
                if byKey[key] == nil { byKey[key] = e } else { try store.remove(e, span: .thisEvent, commit: false) }
            }
            for item in desired {
                let event = byKey.removeValue(forKey: item.id) ?? EKEvent(eventStore: store)
                event.calendar = c; event.title = item.title; event.startDate = item.start; event.endDate = item.end
                event.isAllDay = item.allDay
                event.location = item.location
                event.notes = [item.teacher, item.notes].filter { !$0.isEmpty }.joined(separator: "\n")
                event.url = URL(string: "nailong://calendar/\(item.id)")
                try store.save(event, span: .thisEvent, commit: false)
            }
            for event in byKey.values { try store.remove(event, span: .thisEvent, commit: false) }
            try store.commit()
            defaults.set(from, forKey: minKey); defaults.set(to, forKey: maxKey)
            return desired.count
        } catch { store.reset(); throw error }
    }
    func removeManaged() throws {
        guard let c = try managedCalendar(create: false) else { return }
        let start = defaults.object(forKey: minKey) as? Date ?? SchoolClock.add(-366,Date())
        let end = defaults.object(forKey: maxKey) as? Date ?? SchoolClock.add(366,Date())
        do {
            for e in fetch(c,start:start,end:end) where marker(e) != nil { try store.remove(e, span: .thisEvent, commit: false) }
            try store.commit()
        } catch { store.reset(); throw error }
    }
}

@MainActor
final class LiveService {
    func start(_ item: Occurrence, preferences: Preferences, scheduled: Bool = false) async throws {
        #if NAILONG_LITE
        throw NLFailure("精简版不包含实时活动扩展")
        #else
        guard #available(iOS 16.1, *) else { throw NLFailure("实时活动需要 iOS 16.1 或更高版本") }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { throw NLFailure("系统实时活动权限未开启") }
        let now = Date()
        guard item.end > now, item.end.timeIntervalSince(scheduled ? max(now,item.start.addingTimeInterval(-Double(preferences.liveLead * 60))) : now) <= 8 * 3600
        else { throw NLFailure("课程已结束，或超出单次实时活动 8 小时范围") }
        let mode = item.courseID != nil ? "课程" : item.kind ?? "事项"
        let privacy = preferences.widgetPrivate || preferences.appLock
        let attrs = CourseActivityAttributes(occurrenceID:item.id,title:privacy ? mode : item.title,
            location:privacy ? "" : item.location,mode:mode)
        let state = CourseActivityAttributes.ContentState(start: item.start, end: item.end)
        // Only one course activity at a time; replacing it avoids an unbounded queue.
        for activity in Activity<CourseActivityAttributes>.activities {
            if activity.attributes.occurrenceID == item.id, activity.attributes.title == attrs.title,
               activity.attributes.location == attrs.location, activity.contentState == state { return }
        }
        // Replace only the same activity class (course vs timer), never the other.
        let isTimer = item.id.hasPrefix("timer-")
        for activity in Activity<CourseActivityAttributes>.activities
            where activity.attributes.occurrenceID.hasPrefix("timer-") == isTimer {
            await end(occurrenceID: activity.attributes.occurrenceID)
        }
        if #available(iOS 26.0, *), scheduled, item.start.addingTimeInterval(-Double(preferences.liveLead * 60)) > now {
            let trigger = item.start.addingTimeInterval(-Double(preferences.liveLead * 60))
            let alert = AlertConfiguration(title: "即将开始", body: "查看实时活动与倒计时", sound: .default)
            _ = try Activity<CourseActivityAttributes>.request(attributes: attrs,
                content: ActivityContent(state: state, staleDate: item.end), pushType: nil,
                style: .standard, alertConfiguration: alert, start: trigger)
        } else if #available(iOS 16.2, *) {
            if scheduled { throw NLFailure("预约启动需要 iOS 26+ 且提醒时间尚未到达；请使用立即启动") }
            _ = try Activity<CourseActivityAttributes>.request(attributes: attrs,
                content: ActivityContent(state: state, staleDate: item.end), pushType: nil)
        } else {
            if scheduled { throw NLFailure("预约启动需要 iOS 26+") }
            _ = try Activity<CourseActivityAttributes>.request(attributes: attrs, contentState: state, pushType: nil)
        }
        #endif
    }
    func end(occurrenceID: String) async {
        if #available(iOS 16.1, *) {
            for a in Activity<CourseActivityAttributes>.activities where a.attributes.occurrenceID == occurrenceID {
                if #available(iOS 16.2, *) { await a.end(nil, dismissalPolicy: .immediate) }
                else { await a.end(using: nil, dismissalPolicy: .immediate) }
            }
        }
    }
    func endAll() async {
        if #available(iOS 16.1, *) {
            for a in Activity<CourseActivityAttributes>.activities {
                if #available(iOS 16.2, *) { await a.end(nil, dismissalPolicy: .immediate) }
                else { await a.end(using: nil, dismissalPolicy: .immediate) }
            }
        }
    }
    func reconcile(_ d: NLData) async -> String {
        #if NAILONG_LITE
        return "精简版不包含实时活动"
        #else
        guard #available(iOS 16.1, *) else { return "需要 iOS 16.1+" }
        if !d.settings.liveActivities { await endAll(); return "未启用" }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return "系统实时活动已关闭" }
        let now = Date()
        let items = ScheduleEngine.occurrences(d, from: now, to: SchoolClock.add(2, now))
        let session = d.timerSession.flatMap { $0.end > now ? $0.occurrence : nil }
        let valid = items + (session.map { [$0] } ?? [])
        var hasManualActivity=false
        for a in Activity<CourseActivityAttributes>.activities {
            let matches = valid.contains { item in
                let mode=item.courseID != nil ? "课程" : item.kind ?? "事项"
                let privacy=d.settings.widgetPrivate || d.settings.appLock
                return item.id == a.attributes.occurrenceID && item.end > now &&
                    (privacy ? mode : item.title) == a.attributes.title &&
                    (privacy ? "" : item.location) == a.attributes.location &&
                    item.start == a.contentState.start && item.end == a.contentState.end
            }
            if !matches {
                if #available(iOS 16.2, *) { await a.end(nil, dismissalPolicy: .immediate) }
                else { await a.end(using: nil, dismissalPolicy: .immediate) }
            } else if a.attributes.mode != nil && a.attributes.mode != "课程" {hasManualActivity=true}
        }
        if session != nil || hasManualActivity { return "手动计时中（可在主页结束）" }
        guard d.settings.autoLive, let next = items.first(where: { $0.courseID != nil && $0.end > now }) else { return "已启用（可在主页启动）" }
        guard !Task.isCancelled else { return "已取消" }
        // Scheduling is only requested while the app is active; iOS decides actual delivery.
        let trigger = next.start.addingTimeInterval(-Double(d.settings.liveLead * 60))
        do {
            if trigger <= now { try await start(next, preferences: d.settings); return "已启动 \(next.title)" }
            if #available(iOS 26.0, *) {
                try await start(next, preferences: d.settings, scheduled: true); return "已预约 \(next.title)"
            }
            return "iOS 16–18：到时通知，打开 App 自动启动"
        } catch { return error.localizedDescription }
        #endif
    }
}
