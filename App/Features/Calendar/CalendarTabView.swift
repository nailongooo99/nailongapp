import SwiftUI
import EventKit
import UIKit

/// "日程" tab: the iPhone's Apple Calendar (EventKit) – browse, add, edit and delete events.
struct CalendarTabView: View {
    @ObservedObject private var model = SystemCalendarModel.shared
    @Environment(\.scenePhase) private var phase
    @State private var mode = "月历"
    @State private var date = Date()
    @State private var sheet: CalendarSheet?
    @State private var working = false
    @State private var alertText: String?

    enum CalendarSheet: Identifiable {
        case new(Date)
        case detail(SystemEvent)
        case filter
        var id: String {
            switch self {
            case .new(let day): return "new-\(day.timeIntervalSince1970)"
            case .detail(let event): return "detail-\(event.id)"
            case .filter: return "filter"
            }
        }
    }

    var body: some View {
        Group {
            if model.access == .granted {
                content
            } else {
                permissionView
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("日程")
        .toolbar { toolbarContent }
        .sheet(item: $sheet) { item in
            NavigationStack { sheetContent(item) }
        }
        .alert("nailong", isPresented: Binding(get: { alertText != nil }, set: { if !$0 { alertText = nil } })) {
            Button("好", role: .cancel) { alertText = nil }
        } message: { Text(alertText ?? "") }
        .onAppear {
            model.refreshAccess()
            model.reloadCalendars()
            updateRange()
            openPendingEditor()
        }
        .onChange(of: date) { _ in updateRange() }
        .onChange(of: phase) { newPhase in
            if newPhase == .active {
                model.refreshAccess()
                model.reloadCalendars()
                model.reload()
            }
        }
        .onChange(of: model.access) { _ in updateRange() }
        .onChange(of: model.wantsNewEvent) { wanted in if wanted { openPendingEditor() } }
    }

    // MARK: Toolbar and sheets

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if model.access == .granted {
            ToolbarItem(placement: .navigationBarLeading) {
                Button { sheet = .filter } label: {
                    Image(systemName: "line.3.horizontal.decrease.circle").font(.title3)
                }
                .accessibilityLabel("选择显示的日历")
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { startNew(on: date) } label: {
                    Image(systemName: "plus.circle").font(.title3)
                }
                .accessibilityLabel("新建日程")
            }
        }
    }

    @ViewBuilder
    private func sheetContent(_ item: CalendarSheet) -> some View {
        switch item {
        case .new(let day):
            if let draft = model.newDraft(on: day) {
                SystemEventEditor(draft: draft)
            } else {
                NoWritableCalendarView()
            }
        case .detail(let event):
            SystemEventDetail(event: event)
        case .filter:
            CalendarFilterSheet()
        }
    }

    private func startNew(on day: Date) {
        if model.writableCalendars.isEmpty {
            alertText = "没有可写入的日历。请在系统「设置 → 日历 → 账户」中添加账户，或在日历 App 中创建一个日历。"
        } else {
            sheet = .new(day)
        }
    }

    private func openPendingEditor() {
        guard model.wantsNewEvent else { return }
        model.wantsNewEvent = false
        if model.access == .granted { startNew(on: Date()) }
    }

    // MARK: Permission

    private var permissionView: some View {
        ScrollView {
            VStack(spacing: 16) {
                switch model.access {
                case .notDetermined:
                    permissionCard(icon: "calendar.badge.plus", title: "连接 Apple 日历",
                                   text: "授权后，可在这里查看、新增、编辑和删除 iPhone 日历中的个人日程，并与系统日历实时保持一致。",
                                   primary: "允许访问日历")
                case .writeOnly:
                    permissionCard(icon: "calendar.badge.exclamationmark", title: "需要完整日历权限",
                                   text: "目前只授予了「仅添加」权限，无法读取日程。请改为「完全访问」。",
                                   primary: "升级为完全访问")
                case .restricted:
                    permissionCard(icon: "lock.shield", title: "日历访问受限",
                                   text: "此设备的屏幕使用时间或描述文件限制了日历访问，请联系设备管理者。",
                                   primary: nil)
                default:
                    permissionCard(icon: "calendar.badge.minus", title: "日历访问已被拒绝",
                                   text: "请前往「设置 → nailong → 日历」选择「完全访问」，然后返回此页面。",
                                   primary: nil)
                }
            }
            .padding(16)
        }
    }

    private func permissionCard(icon: String, title: String, text: String, primary: String?) -> some View {
        InfoCard {
            EmptyState(icon: icon, title: title, subtitle: text)
            VStack(spacing: 10) {
                if let primary {
                    Button(primary, icon: "checkmark.shield") { requestAccess() }
                        .buttonStyle(.borderedProminent)
                        .disabled(working)
                }
                Button("打开系统设置", icon: "gearshape") { openAppSettings() }
                    .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func requestAccess() {
        working = true
        Task {
            defer { working = false }
            do { try await model.requestAccess() }
            catch { alertText = error.localizedDescription }
        }
    }

    // MARK: Main content

    private var content: some View {
        VStack(spacing: 0) {
            Picker("视图", selection: $mode) {
                Text("月历").tag("月历")
                Text("列表").tag("列表")
            }
            .pickerStyle(.segmented)
            .padding([.horizontal, .top])
            .padding(.bottom, 6)
            monthControls
            ScrollView {
                VStack(spacing: 14) {
                    if mode == "月历" {
                        monthGrid
                        selectedDayCard
                    } else {
                        agenda
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 24)
            }
        }
    }

    private var monthStart: Date {
        SchoolClock.calendar.dateInterval(of: .month, for: date)?.start ?? date
    }

    private var gridStart: Date { SchoolClock.monday(monthStart) }

    private func updateRange() {
        guard model.access == .granted else { return }
        model.setRange(gridStart, SchoolClock.add(42, gridStart))
    }

    private func shiftMonth(_ amount: Int) {
        date = SchoolClock.calendar.date(byAdding: .month, value: amount, to: date) ?? date
    }

    private var monthControls: some View {
        HStack(spacing: 6) {
            Button { shiftMonth(-1) } label: { Image(systemName: "chevron.left").frame(width: 36, height: 36) }
            Spacer()
            Text(date.formatted(.dateTime.year().month(.wide))).font(.headline)
            Spacer()
            Button { shiftMonth(1) } label: { Image(systemName: "chevron.right").frame(width: 36, height: 36) }
            Button("今天", icon: "scope") { date = Date() }
                .font(.footnote)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.horizontal, 12).padding(.vertical, 4)
    }

    private var monthGrid: some View {
        let cal = SchoolClock.calendar
        let days = (0..<42).map { SchoolClock.add($0, gridStart) }
        let first = monthStart
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
            ForEach(NLFormat.weekdays, id: \.self) { Text($0).font(.caption2).foregroundStyle(.secondary) }
            ForEach(days, id: \.self) { day in
                let dayEvents = model.events.filter { SystemCalendarModel.overlaps($0, day: day) }
                let selected = cal.isDate(day, inSameDayAs: date)
                let inMonth = cal.isDate(day, equalTo: first, toGranularity: .month)
                Button { date = day } label: {
                    VStack(spacing: 5) {
                        Text("\(cal.component(.day, from: day))")
                            .font(.subheadline.weight(selected ? .bold : .regular))
                        HStack(spacing: 2) {
                            ForEach(Array(dayEvents.prefix(3))) { event in
                                Circle().fill(selected ? Color.white : event.color).frame(width: 5, height: 5)
                            }
                        }
                        .frame(height: 6)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .foregroundStyle(selected ? Color.white : inMonth ? Color.primary : Color.secondary.opacity(0.5))
                    .background(selected ? Color.accentColor : Color.secondary.opacity(cal.isDateInToday(day) ? 0.16 : 0.05),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(10)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var selectedDayCard: some View {
        let items = model.events.filter { SystemCalendarModel.overlaps($0, day: date) }
        return InfoCard {
            HStack {
                Label(date.formatted(.dateTime.month().day().weekday(.wide)), systemImage: "calendar.day.timeline.leading")
                    .font(.headline)
                Spacer()
                Button { startNew(on: date) } label: { Image(systemName: "plus.circle.fill").font(.title3) }
                    .accessibilityLabel("在这一天新建日程")
            }
            if items.isEmpty {
                Text("这一天没有日程").font(.subheadline).foregroundStyle(.secondary)
                Button("新建日程", icon: "plus") { startNew(on: date) }
                    .buttonStyle(.bordered)
            }
            ForEach(items) { event in
                Button { sheet = .detail(event) } label: { SystemEventRow(event: event, day: date) }
                    .buttonStyle(.plain)
            }
        }
    }

    private var agenda: some View {
        let cal = SchoolClock.calendar
        let monthEnd = cal.date(byAdding: .month, value: 1, to: monthStart) ?? monthStart
        let count = max(1, cal.dateComponents([.day], from: monthStart, to: monthEnd).day ?? 30)
        let days = (0..<count).map { SchoolClock.add($0, monthStart) }
        var groups: [AgendaDay] = []
        for day in days {
            let list = model.events.filter { SystemCalendarModel.overlaps($0, day: day) }
            if !list.isEmpty { groups.append(AgendaDay(day: day, events: list)) }
        }
        return VStack(spacing: 14) {
            if groups.isEmpty {
                InfoCard {
                    EmptyState(icon: "calendar", title: "本月没有日程", subtitle: "点击右上角的加号，创建第一个日程。")
                    Button("新建日程", icon: "plus") { startNew(on: date) }
                        .buttonStyle(.borderedProminent)
                        .frame(maxWidth: .infinity)
                }
            }
            ForEach(groups) { group in
                InfoCard {
                    Label(group.day.formatted(.dateTime.month().day().weekday(.wide)), systemImage: "calendar")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(cal.isDateInToday(group.day) ? Color.accentColor : Color.primary)
                    ForEach(group.events) { event in
                        Button { sheet = .detail(event) } label: { SystemEventRow(event: event, day: group.day) }
                            .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

private struct AgendaDay: Identifiable {
    let day: Date
    let events: [SystemEvent]
    var id: Date { day }
}

// MARK: - Row

struct SystemEventRow: View {
    let event: SystemEvent
    var day: Date? = nil

    private var timeLines: (String, String) {
        if event.allDay { return ("全天", "") }
        let cal = SchoolClock.calendar
        if let day, !cal.isDate(event.start, inSameDayAs: day) { return ("续", NLFormat.time(event.end)) }
        return (NLFormat.time(event.start), NLFormat.time(event.end))
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .trailing, spacing: 3) {
                Text(timeLines.0).font(.subheadline.weight(.semibold)).monospacedDigit()
                if !timeLines.1.isEmpty {
                    Text(timeLines.1).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .frame(width: 48, alignment: .trailing)
            RoundedRectangle(cornerRadius: 3).fill(event.color).frame(width: 4, height: 44)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(event.title).font(.headline).lineLimit(2)
                    if event.recurring { Image(systemName: "repeat").font(.caption2).foregroundStyle(.secondary) }
                }
                let info = [event.location, event.calendarTitle].filter { !$0.isEmpty }.joined(separator: " · ")
                if !info.isEmpty { Text(info).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

// MARK: - Detail

struct SystemEventDetail: View {
    @ObservedObject private var model = SystemCalendarModel.shared
    @Environment(\.dismiss) private var dismiss
    let event: SystemEvent
    @State private var editorBox: DraftBox?
    @State private var askDelete = false
    @State private var errorText: String?

    private var whenText: String {
        let cal = SchoolClock.calendar
        if event.allDay {
            if cal.isDate(event.start, inSameDayAs: event.end) {
                return event.start.formatted(date: .complete, time: .omitted) + " · 全天"
            }
            return event.start.formatted(date: .abbreviated, time: .omitted) + " — " + event.end.formatted(date: .abbreviated, time: .omitted) + " · 全天"
        }
        if cal.isDate(event.start, inSameDayAs: event.end) {
            return event.start.formatted(date: .complete, time: .omitted) + "\n" + NLFormat.time(event.start) + " – " + NLFormat.time(event.end)
        }
        return event.start.formatted(date: .abbreviated, time: .shortened) + "\n— " + event.end.formatted(date: .abbreviated, time: .shortened)
    }

    var body: some View {
        let extra = model.summary(for: event)
        List {
            Section {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 3).fill(event.color).frame(width: 5, height: 34)
                    Text(event.title).font(.title2.bold())
                }
                Label(whenText, systemImage: "clock")
                if !event.location.isEmpty { Label(event.location, systemImage: "mappin.and.ellipse") }
                Label {
                    Text(event.calendarTitle)
                } icon: {
                    Image(systemName: "circle.fill").foregroundStyle(event.color)
                }
            }
            if event.recurring || extra.alert != .none {
                Section {
                    if event.recurring { Label("重复：\(extra.repeatChoice.title)", systemImage: "repeat") }
                    if extra.alert != .none { Label("提醒：\(extra.alert.title)", systemImage: "bell") }
                }
            }
            if let link = event.url, !event.managed {
                Section { Link(destination: link) { Label(link.absoluteString, systemImage: "link") } }
            }
            if !event.notes.isEmpty {
                Section("备注") { Text(event.notes) }
            }
            if event.managed {
                Section {
                    Label("这是 nailong 单向同步到系统日历的课程或学习事项。请在「课程」页修改，下一次同步会覆盖这里的改动。", systemImage: "arrow.triangle.2.circlepath")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else if event.readOnly {
                Section {
                    Label("该日历是只读的（例如订阅日历或他人共享的日历），不能在这里修改。", systemImage: "lock")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                if !event.readOnly {
                    Button("编辑日程", icon: "pencil") { beginEdit() }
                    Button("删除日程", icon: "trash", role: .destructive) { askDelete = true }
                }
                Button("在系统日历中打开", icon: "arrow.up.forward.app") { openInCalendarApp() }
            }
            if let errorText {
                Section { Text(errorText).font(.footnote).foregroundStyle(.red) }
            }
        }
        .navigationTitle("日程详情")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("关闭", icon: "xmark") { dismiss() } }
        }
        .sheet(item: $editorBox) { box in
            NavigationStack { SystemEventEditor(draft: box.draft, onSaved: { dismiss() }) }
        }
        .confirmationDialog("删除日程", isPresented: $askDelete, titleVisibility: .visible) {
            if event.recurring {
                Button("仅删除此日程", role: .destructive) { delete(.thisEvent) }
                Button("删除此日程及以后所有日程", role: .destructive) { delete(.futureEvents) }
            } else {
                Button("删除", icon: "trash", role: .destructive) { delete(.thisEvent) }
            }
            Button("取消", icon: "xmark", role: .cancel) {}
        } message: { Text("将同时从 Apple 日历中删除，无法撤销。") }
    }

    private func beginEdit() {
        if let draft = model.draft(for: event) { editorBox = DraftBox(draft: draft) }
        else { errorText = "该日程已在系统日历中被修改或删除，请关闭后刷新。" }
    }

    private func delete(_ span: EKSpan) {
        do {
            try model.delete(event, span: span)
            dismiss()
        } catch { errorText = error.localizedDescription }
    }

    private func openInCalendarApp() {
        let seconds = Int(event.start.timeIntervalSinceReferenceDate)
        if let url = URL(string: "calshow:\(seconds)") { UIApplication.shared.open(url) }
    }
}

fileprivate struct DraftBox: Identifiable {
    let id = UUID()
    let draft: EventDraft
}

// MARK: - Editor

struct SystemEventEditor: View {
    @ObservedObject private var model = SystemCalendarModel.shared
    @Environment(\.dismiss) private var dismiss
    @State private var draft: EventDraft
    @State private var duration: TimeInterval
    @State private var errorText: String?
    @State private var askSpan = false
    var onSaved: (() -> Void)?

    init(draft: EventDraft, onSaved: (() -> Void)? = nil) {
        _draft = State(initialValue: draft)
        _duration = State(initialValue: max(900, draft.end.timeIntervalSince(draft.start)))
        self.onSaved = onSaved
    }

    private var isNew: Bool { draft.source == nil }
    private var isRecurringSource: Bool { draft.source?.recurring ?? false }

    var body: some View {
        Form {
            Section {
                TextField("标题", text: $draft.title)
                TextField("地点", text: $draft.location)
            }
            Section("时间") {
                Toggle("全天", isOn: $draft.allDay)
                DatePicker("开始", selection: $draft.start, displayedComponents: draft.allDay ? [.date] : [.date, .hourAndMinute])
                DatePicker(draft.allDay ? "结束日期" : "结束", selection: $draft.end,
                           displayedComponents: draft.allDay ? [.date] : [.date, .hourAndMinute])
                Picker(selection: $draft.alert) {
                    ForEach(alertOptions) { Text($0.title).tag($0) }
                } label: { Label("提醒", systemImage: "bell") }
                if isRecurringSource {
                    LabeledContent("重复", value: draft.repeatChoice.title)
                    Text("重复规则请在系统「日历」App 中修改。").font(.footnote).foregroundStyle(.secondary)
                } else {
                    Picker(selection: $draft.repeatChoice) {
                        ForEach(repeatOptions) { Text($0.title).tag($0) }
                    } label: { Label("重复", systemImage: "repeat") }
                }
            }
            Section("日历") {
                Picker(selection: $draft.calendarID) {
                    ForEach(model.writableCalendars, id: \.calendarIdentifier) { cal in
                        Text(cal.title).tag(cal.calendarIdentifier)
                    }
                } label: { Label("所属日历", systemImage: "calendar") }
            }
            Section("更多") {
                TextField("网址", text: $draft.urlText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                TextField("备注", text: $draft.notes, axis: .vertical).lineLimit(3...8)
            }
            if let errorText {
                Section { Label(errorText, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.footnote) }
            }
        }
        .navigationTitle(isNew ? "新建日程" : "编辑日程")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("取消", icon: "xmark") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("保存", icon: "checkmark") { attemptSave() } }
        }
        .onChange(of: draft.start) { newStart in
            if draft.allDay {
                if draft.end < newStart { draft.end = newStart }
            } else {
                draft.end = newStart.addingTimeInterval(duration)
            }
        }
        .onChange(of: draft.end) { newEnd in
            if !draft.allDay, newEnd > draft.start { duration = newEnd.timeIntervalSince(draft.start) }
        }
        .onChange(of: draft.allDay) { isAllDay in
            let cal = SchoolClock.calendar
            if isAllDay {
                draft.start = cal.startOfDay(for: draft.start)
                draft.end = max(draft.start, cal.startOfDay(for: draft.end))
            } else {
                let day = cal.startOfDay(for: draft.start)
                draft.start = SchoolClock.at(day, "09:00") ?? draft.start
                draft.end = draft.start.addingTimeInterval(3600)
                duration = 3600
            }
        }
        .confirmationDialog("修改重复日程", isPresented: $askSpan, titleVisibility: .visible) {
            Button("仅修改此日程") { commit(.thisEvent) }
            Button("修改此日程及以后所有日程") { commit(.futureEvents) }
            Button("取消", icon: "xmark", role: .cancel) {}
        }
    }

    private var alertOptions: [EventAlertChoice] {
        draft.originalAlert == .custom ? EventAlertChoice.allCases : EventAlertChoice.selectable
    }

    private var repeatOptions: [EventRepeatChoice] {
        draft.originalRepeat == .custom ? EventRepeatChoice.allCases : EventRepeatChoice.selectable
    }

    private func attemptSave() {
        errorText = nil
        if isRecurringSource { askSpan = true } else { commit(.thisEvent) }
    }

    private func commit(_ span: EKSpan) {
        do {
            try model.save(draft, span: span)
            onSaved?()
            dismiss()
        } catch { errorText = error.localizedDescription }
    }
}

struct NoWritableCalendarView: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 16) {
            EmptyState(icon: "calendar.badge.exclamationmark", title: "没有可写入的日历",
                       subtitle: "请在系统「设置 → 日历 → 账户」中添加账户，或在「日历」App 中创建一个日历。")
            Button("打开系统设置", icon: "gearshape") { openAppSettings() }.buttonStyle(.borderedProminent)
        }
        .padding()
        .navigationTitle("新建日程")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭", icon: "xmark") { dismiss() } } }
    }
}

// MARK: - Calendar filter

struct CalendarFilterSheet: View {
    @ObservedObject private var model = SystemCalendarModel.shared
    @Environment(\.dismiss) private var dismiss

    private var sources: [String] {
        Array(Set(model.calendars.map { $0.source?.title ?? "其他" })).sorted()
    }

    var body: some View {
        List {
            Section {
                Button("显示全部日历") { model.setAllHidden(false) }
                Button("隐藏全部日历") { model.setAllHidden(true) }
            }
            ForEach(sources, id: \.self) { source in
                Section(source) {
                    ForEach(model.calendars.filter { ($0.source?.title ?? "其他") == source }, id: \.calendarIdentifier) { cal in
                        Toggle(isOn: Binding(
                            get: { !model.hidden.contains(cal.calendarIdentifier) },
                            set: { model.setHidden(cal.calendarIdentifier, !$0) }
                        )) {
                            HStack(spacing: 10) {
                                Circle().fill(Color(uiColor: UIColor(cgColor: cal.cgColor))).frame(width: 12, height: 12)
                                Text(cal.title)
                                if cal.calendarIdentifier == model.managedCalendarID {
                                    Text("nailong 同步").font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            Section {
                Text("取消勾选的日历不会显示在「日程」页。这只影响 nailong 的显示，不会修改系统日历。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("显示的日历")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成", icon: "checkmark") { dismiss() } } }
    }
}
