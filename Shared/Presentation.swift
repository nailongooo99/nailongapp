import SwiftUI

extension Color {
    init(hex: String) {
        let v = UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0x6F83BC
        self.init(red: Double((v >> 16) & 255)/255, green: Double((v >> 8) & 255)/255, blue: Double(v & 255)/255)
    }
}
enum NLFormat {
    static let weekdays = ["周一","周二","周三","周四","周五","周六","周日"]
    static func time(_ date: Date) -> String {
        let c = SchoolClock.calendar.dateComponents([.hour,.minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
    static func range(_ item: Occurrence) -> String { item.allDay ? "全天" : "\(time(item.start))–\(time(item.end))" }
}
struct CourseTimer: View {
    let start: Date
    let end: Date
    let now: Date
    var body: some View {
        if now >= end { Text("已结束") }
        else {
            Text(timerInterval: now ... (now < start ? start : end), countsDown: true, showsHours: true)
                .monospacedDigit()
        }
    }
}
