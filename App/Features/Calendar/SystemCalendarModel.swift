import SwiftUI
import EventKit
import Combine
import UIKit

// MARK: - Value types

/// A read-only snapshot of one occurrence of a system calendar event.
/// SwiftUI works with these values; the live `EKEvent` is looked up again right before an edit.
struct SystemEvent: Identifiable {
    let id: String
    let eventIdentifier: String
    let calendarID: String
    let calendarTitle: String
    let color: Color
    let title: String
    let location: String
    let notes: String
    let url: URL?
    let start: Date
    let end: Date
    let allDay: Bool
    let recurring: Bool
    /// Created by nailong's one-way sync (课程 / 学习事项); edit those inside nailong instead.
    let managed: Bool
    let readOnly: Bool

    init(_ e: EKEvent) {
        let begin = e.startDate ?? Date()
        let identifier = e.eventIdentifier ?? UUID().uuidString
        let isManaged = e.url?.scheme == "nailong"
        let writable = e.calendar?.allowsContentModifications ?? false
        let cgColor = e.calendar?.cgColor ?? UIColor.systemBlue.cgColor
        id = identifier + "-" + String(Int(begin.timeIntervalSince1970))
        eventIdentifier = identifier
        calendarID = e.calendar?.calendarIdentifier ?? ""
        calendarTitle = e.calendar?.title ?? ""
        color = Color(uiColor: UIColor(cgColor: cgColor))
        title = (e.title ?? "").isEmpty ? "（无标题）" : (e.title ?? "")
        location = e.location ?? ""
        notes = e.notes ?? ""
        url = e.url
        start = begin
        end = e.endDate ?? begin
        allDay = e.isAllDay
        recurring = e.hasRecurrenceRules
        managed = isManaged
        readOnly = !writable || isManaged
    }
}

enum EventAlertChoice: Int, CaseIterable, Identifiable {
    case none = -1, atStart = 0, min5 = 5, min15 = 15, min30 = 30, hour1 = 60, hour2 = 120, day1 = 1440, day2 = 2880
    case custom = -2
    var id: Int { rawValue }
    static var selectable: [EventAlertChoice] { allCases.filter { $0 != .custom } }
    var title: String {
        switch self {
        case .none: return "无"
        case .atStart: return "事件发生时"
        case .min5: return "提前 5 分钟"
        case .min15: return "提前 15 分钟"
        case .min30: return "提前 30 分钟"
        case .hour1: return "提前 1 小时"
        case .hour2: return "提前 2 小时"
        case .day1: return "提前 1 天"
        case .day2: return "提前 2 天"
        case .custom: return "自定义（保持不变）"
        }
    }
    var alarms: [EKAlarm]? {
        guard rawValue >= 0 else { return nil }
        return [EKAlarm(relativeOffset: -TimeInterval(rawValue * 60))]
    }
}

enum EventRepeatChoice: Int, CaseIterable, Identifiable {
    case none, daily, weekly, biweekly, monthly, yearly, custom
    var id: Int { rawValue }
    static var selectable: [EventRepeatChoice] { allCases.filter { $0 != .custom } }
    var title: String {
        switch self {
        case .none: return "不重复"
        case .daily: return "每天"
        case .weekly: return "每周"
        case .biweekly: return "每两周"
        case .monthly: return "每月"
        case .yearly: return "每年"
        case .custom: return "自定义（保持不变）"
        }
    }
    var rules: [EKRecurrenceRule]? {
        switch self {
        case .none, .custom: return nil
        case .daily: return [EKRecurrenceRule(recurrenceWith: .daily, interval: 1, end: nil)]
        case .weekly: return [EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, end: nil)]
        case .biweekly: return [EKRecurrenceRule(recurrenceWith: .weekly, interval: 2, end: nil)]
        case .monthly: return [EKRecurrenceRule(recurrenceWith: .monthly, interval: 1, end: nil)]
        case .yearly: return [EKRecurrenceRule(recurrenceWith: .yearly, interval: 1, end: nil)]
        }
    }
}

/// Editable copy of an event. `source == nil` means a new event.
struct EventDraft {
    var source: SystemEvent?
    var title = ""
    var calendarID = ""
    var allDay = false
    var start: Date
    var end: Date
    var location = ""
    var notes = ""
    var urlText = ""
    var alert: EventAlertChoice = .none
    var repeatChoice: EventRepeatChoice = .none
    var originalAlert: EventAlertChoice = .none
    var originalRepeat: EventRepeatChoice = .none
}

// MARK: - Model

@MainActor
final class SystemCalendarModel: ObservableObject {
    static let shared = SystemCalendarModel()

    enum Access { case notDetermined, granted, writeOnly, denied, restricted }

    @Published private(set) var access: Access = .notDetermined
    @Published private(set) var calendars: [EKCalendar] = []
    @Published private(set) var events: [SystemEvent] = []
    @Published private(set) var hidden: Set<String> = []
    /// Set by other tabs (home quick action, URL, shortcut) to open the new-event editor.
    @Published var wantsNewEvent = false

    let store = EKEventStore()
    private var range: (start: Date, end: Date)?
    private var observer: AnyCancellable?
    private let hiddenKey = "nailong.systemcalendar.hidden"

    private init() {
        hidden = Set(UserDefaults.standard.stringArray(forKey: hiddenKey) ?? [])
        refreshAccess()
        reloadCalendars()
        observer = NotificationCenter.default.publisher(for: .EKEventStoreChanged)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                Task { @MainActor in self?.storeChanged() }
            }
    }

    // MARK: Authorization

    func refreshAccess() {
        let status = EKEventStore.authorizationStatus(for: .event)
        var result: Access = .denied
        if status == .notDetermined {
            result = .notDetermined
        } else if status == .restricted {
            result = .restricted
        } else if status == .denied {
            result = .denied
        } else if #available(iOS 17.0, *) {
            if status == .fullAccess { result = .granted }
            else if status == .writeOnly { result = .writeOnly }
        } else if status == .authorized {
            result = .granted
        }
        if access != result { access = result }
    }

    func requestAccess() async throws {
        let granted: Bool
        if #available(iOS 17.0, *) {
            granted = try await store.requestFullAccessToEvents()
        } else {
            granted = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Bool, Error>) in
                store.requestAccess(to: .event) { ok, error in
                    if let error { continuation.resume(throwing: error) } else { continuation.resume(returning: ok) }
                }
            }
        }
        refreshAccess()
        reloadCalendars()
        reload()
        if !granted || access != .granted { throw NLFailure("需要完整的日历访问权限，才能查看和编辑系统日程。") }
    }

    private func storeChanged() {
        refreshAccess()
        reloadCalendars()
        reload()
    }

    // MARK: Calendars

    var managedCalendarID: String? { UserDefaults.standard.string(forKey: "nailong.calendar.identifier") }

    var writableCalendars: [EKCalendar] {
        calendars.filter { $0.allowsContentModifications && $0.calendarIdentifier != managedCalendarID }
    }

    func reloadCalendars() {
        guard access == .granted else { calendars = []; return }
        calendars = store.calendars(for: .event).sorted { lhs, rhs in
            let a = lhs.source?.title ?? ""
            let b = rhs.source?.title ?? ""
            return a == b ? lhs.title < rhs.title : a < b
        }
    }

    func setHidden(_ id: String, _ isHidden: Bool) {
        if isHidden { hidden.insert(id) } else { hidden.remove(id) }
        UserDefaults.standard.set(Array(hidden), forKey: hiddenKey)
        reload()
    }

    func setAllHidden(_ isHidden: Bool) {
        hidden = isHidden ? Set(calendars.map(\.calendarIdentifier)) : []
        UserDefaults.standard.set(Array(hidden), forKey: hiddenKey)
        reload()
    }

    // MARK: Reading

    func setRange(_ start: Date, _ end: Date) {
        range = (start, end)
        reload()
    }

    func reload() {
        guard access == .granted, let r = range else { events = []; return }
        events = fetch(r.start, r.end)
    }

    func fetch(_ start: Date, _ end: Date) -> [SystemEvent] {
        guard access == .granted, end > start else { return [] }
        let visible = store.calendars(for: .event).filter { !hidden.contains($0.calendarIdentifier) }
        guard !visible.isEmpty else { return [] }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: visible)
        let list = store.events(matching: predicate).map { SystemEvent($0) }
        return list.sorted { lhs, rhs in
            if lhs.allDay != rhs.allDay { return lhs.allDay }
            if lhs.start != rhs.start { return lhs.start < rhs.start }
            return lhs.title < rhs.title
        }
    }

    /// Events of one day, optionally without nailong's own synchronized copies.
    func events(on day: Date, excludingManaged: Bool = false) -> [SystemEvent] {
        let start = SchoolClock.calendar.startOfDay(for: day)
        let list = fetch(start, SchoolClock.add(1, start))
        return excludingManaged ? list.filter { !$0.managed } : list
    }

    nonisolated static func overlaps(_ e: SystemEvent, day: Date) -> Bool {
        let start = SchoolClock.calendar.startOfDay(for: day)
        let end = SchoolClock.add(1, start)
        return e.start < end && (e.end > start || e.start >= start)
    }

    // MARK: Editing

    private func eventObject(for item: SystemEvent) -> EKEvent? {
        if let cal = store.calendar(withIdentifier: item.calendarID) {
            let from = item.start.addingTimeInterval(-1)
            let to = max(item.end, item.start).addingTimeInterval(1)
            let predicate = store.predicateForEvents(withStart: from, end: to, calendars: [cal])
            let match = store.events(matching: predicate).first { candidate in
                candidate.eventIdentifier == item.eventIdentifier &&
                abs((candidate.startDate ?? from).timeIntervalSince(item.start)) < 1
            }
            if let match { return match }
        }
        return store.event(withIdentifier: item.eventIdentifier)
    }

    func newDraft(on day: Date) -> EventDraft? {
        let calendars = writableCalendars
        guard !calendars.isEmpty else { return nil }
        let preferred = store.defaultCalendarForNewEvents
        let chosen = calendars.first { $0.calendarIdentifier == preferred?.calendarIdentifier } ?? calendars[0]
        let cal = SchoolClock.calendar
        var start = SchoolClock.at(day, "09:00") ?? day
        if cal.isDateInToday(day) {
            let now = Date()
            let hour = cal.component(.hour, from: now) + 1
            start = cal.date(bySettingHour: min(hour, 23), minute: 0, second: 0, of: now) ?? now
        }
        return EventDraft(source: nil, calendarID: chosen.calendarIdentifier, start: start, end: start.addingTimeInterval(3600))
    }

    func draft(for item: SystemEvent) -> EventDraft? {
        guard let ev = eventObject(for: item) else { return nil }
        let alert = Self.alertChoice(ev)
        let repeatChoice = Self.repeatChoice(ev)
        let begin = ev.startDate ?? item.start
        let finish = ev.endDate ?? item.end
        return EventDraft(source: item, title: ev.title ?? "", calendarID: item.calendarID, allDay: ev.isAllDay,
                          start: begin, end: finish, location: ev.location ?? "", notes: ev.notes ?? "",
                          urlText: ev.url?.absoluteString ?? "", alert: alert, repeatChoice: repeatChoice,
                          originalAlert: alert, originalRepeat: repeatChoice)
    }

    func summary(for item: SystemEvent) -> (alert: EventAlertChoice, repeatChoice: EventRepeatChoice) {
        guard let ev = eventObject(for: item) else { return (.none, .none) }
        return (Self.alertChoice(ev), Self.repeatChoice(ev))
    }

    private static func alertChoice(_ e: EKEvent) -> EventAlertChoice {
        guard let alarms = e.alarms, !alarms.isEmpty else { return .none }
        guard alarms.count == 1, alarms[0].absoluteDate == nil else { return .custom }
        let minutes = Int((-alarms[0].relativeOffset / 60).rounded())
        guard minutes >= 0 else { return .custom }
        return EventAlertChoice(rawValue: minutes) ?? .custom
    }

    private static func repeatChoice(_ e: EKEvent) -> EventRepeatChoice {
        guard let rules = e.recurrenceRules, !rules.isEmpty else { return .none }
        guard rules.count == 1, let r = rules.first, r.recurrenceEnd == nil, r.daysOfTheWeek == nil,
              r.daysOfTheMonth == nil, r.monthsOfTheYear == nil, r.weeksOfTheYear == nil,
              r.daysOfTheYear == nil, r.setPositions == nil else { return .custom }
        if r.frequency == .daily && r.interval == 1 { return .daily }
        if r.frequency == .weekly && r.interval == 1 { return .weekly }
        if r.frequency == .weekly && r.interval == 2 { return .biweekly }
        if r.frequency == .monthly && r.interval == 1 { return .monthly }
        if r.frequency == .yearly && r.interval == 1 { return .yearly }
        return .custom
    }

    func save(_ d: EventDraft, span: EKSpan) throws {
        guard access == .granted else { throw NLFailure("没有完整的日历权限，无法保存。") }
        let title = d.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw NLFailure("请填写日程标题。") }
        guard let target = store.calendar(withIdentifier: d.calendarID), target.allowsContentModifications else {
            throw NLFailure("所选日历不可写，请换一个日历。")
        }
        let cal = SchoolClock.calendar
        var start = d.start
        var end = d.end
        if d.allDay {
            start = cal.startOfDay(for: d.start)
            let lastDay = cal.startOfDay(for: d.end)
            guard lastDay >= start else { throw NLFailure("结束日期不能早于开始日期。") }
            end = cal.date(bySettingHour: 23, minute: 59, second: 59, of: lastDay) ?? lastDay
        } else {
            guard end > start else { throw NLFailure("结束时间必须晚于开始时间。") }
        }
        var link: URL?
        let linkText = d.urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !linkText.isEmpty {
            guard let parsed = URL(string: linkText), parsed.scheme != nil else { throw NLFailure("网址格式不正确，例如 https://example.com") }
            link = parsed
        }
        let ev: EKEvent
        if let source = d.source {
            guard let found = eventObject(for: source) else {
                throw NLFailure("该日程已在系统日历中被修改或删除，请返回刷新后重试。")
            }
            ev = found
        } else {
            ev = EKEvent(eventStore: store)
        }
        ev.calendar = target
        ev.title = title
        ev.isAllDay = d.allDay
        ev.startDate = start
        ev.endDate = end
        ev.location = d.location.isEmpty ? nil : d.location
        ev.notes = d.notes.isEmpty ? nil : d.notes
        ev.url = link
        if d.alert != d.originalAlert { ev.alarms = d.alert.alarms }
        if d.repeatChoice != d.originalRepeat { ev.recurrenceRules = d.repeatChoice.rules }
        try store.save(ev, span: span, commit: true)
        reload()
    }

    func delete(_ item: SystemEvent, span: EKSpan) throws {
        guard !item.readOnly else { throw NLFailure("该日程为只读，无法删除。") }
        guard let ev = eventObject(for: item) else { throw NLFailure("该日程已不存在，请返回刷新。") }
        try store.remove(ev, span: span, commit: true)
        reload()
    }
}
