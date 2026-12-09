import SwiftUI
import UIKit
import UniformTypeIdentifiers

@MainActor
enum ExportService {
    static func csv(_ d: NLData, _ term: Semester) -> Data {
        func quote(_ s: String) -> String {
            // Prevent CSV formula execution when opened in spreadsheets.
            let safe = ["=", "+", "-", "@", "\t", "\r"].contains(where: { s.hasPrefix($0) }) ? "'" + s : s
            return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        var lines = [["课程","教师","教室","日期","开始","结束","节次","备注"].map(quote).joined(separator:",")]
        if let a=SchoolClock.parse(term.startDate),let b=SchoolClock.parse(term.endDate) {
            for item in ScheduleEngine.occurrences(d,from:a,to:SchoolClock.add(1,b),includePersonal:false,semesterID:term.id) {
                lines.append([item.title,item.teacher,item.location,SchoolClock.day(item.start),NLFormat.time(item.start),
                              NLFormat.time(item.end),"\(item.firstPeriod ?? 0)-\(item.lastPeriod ?? 0)",item.notes].map(quote).joined(separator:","))
            }
        }
        return Data(("\u{FEFF}"+lines.joined(separator:"\r\n")+"\r\n").utf8)
    }
    static func ics(_ d: NLData, _ term: Semester) -> Data {
        func escape(_ s: String) -> String {
            s.replacingOccurrences(of:"\\",with:"\\\\").replacingOccurrences(of:"\r\n",with:"\\n")
                .replacingOccurrences(of:"\n",with:"\\n").replacingOccurrences(of:"\r",with:"\\n")
                .replacingOccurrences(of:";",with:"\\;").replacingOccurrences(of:",",with:"\\,")
        }
        func fold(_ s: String) -> String {
            var lines: [String] = []; var line = ""
            for scalar in s.unicodeScalars {
                let next=String(scalar)
                if line.utf8.count+next.utf8.count>75 { lines.append(line); line=" " }
                line += next
            }
            lines.append(line)
            return lines.joined(separator:"\r\n")
        }
        let formatter=DateFormatter()
        formatter.locale=Locale(identifier:"en_US_POSIX"); formatter.timeZone=TimeZone(secondsFromGMT:0)
        formatter.dateFormat="yyyyMMdd'T'HHmmss'Z'"
        var rows=["BEGIN:VCALENDAR","VERSION:2.0","PRODID:-//nailong//Schedule 1.0//CN","CALSCALE:GREGORIAN","METHOD:PUBLISH"]
        if let a=SchoolClock.parse(term.startDate),let b=SchoolClock.parse(term.endDate) {
            for i in ScheduleEngine.occurrences(d,from:a,to:SchoolClock.add(1,b),includePersonal:false,semesterID:term.id) {
                rows += ["BEGIN:VEVENT","UID:\(i.id)@nailong.local","DTSTAMP:\(formatter.string(from:Date()))",
                         "DTSTART:\(formatter.string(from:i.start))","DTEND:\(formatter.string(from:i.end))","SUMMARY:\(escape(i.title))",
                         "LOCATION:\(escape(i.location))","DESCRIPTION:\(escape([i.teacher,i.notes].joined(separator:"\n")))","END:VEVENT"]
            }
        }
        rows.append("END:VCALENDAR")
        return Data((rows.map(fold).joined(separator:"\r\n")+"\r\n").utf8)
    }
    static func weekImage(term:Semester,days:[Date],items:[Occurrence],theme:TimetableTheme = TimetableTheme()) throws -> Data {
        let view=VStack(alignment:.leading,spacing:12) {
            Text("nailong · \(term.name)").font(.title2.bold())
            Text("周课表  \(days.first.map(SchoolClock.day) ?? "")").font(.subheadline).foregroundStyle(.secondary)
            WeekGrid(term:term,dates:days,items:items,theme:theme)
                .background(theme.background == "system" ? Color.white : Color(hex:theme.background))
        }.padding(24).background(Color.white).environment(\.colorScheme,.light)
        let renderer=ImageRenderer(content:view)
        renderer.scale=2
        guard let image=renderer.uiImage,let raw=image.pngData() else { throw NLFailure("课表图片生成失败") }
        return raw
    }
    static func plain(_ note: Note) -> String {
        let title=note.title.isEmpty ? "无标题" : note.title
        return "\(title)\n\n\(note.body)"
    }
    static func notePDF(_ note: Note) -> Data {
        let renderer=NotePrintRenderer()
        let printFormatter=UISimpleTextPrintFormatter(text:plain(note))
        printFormatter.font=UIFont.systemFont(ofSize:12)
        renderer.addPrintFormatter(printFormatter,startingAtPageAt:0)
        let count=max(1,renderer.numberOfPages)
        renderer.prepare(forDrawingPages:NSRange(location:0,length:count))
        return UIGraphicsPDFRenderer(bounds:renderer.paperRect).pdfData { ctx in
            for page in 0..<count {
                ctx.beginPage()
                renderer.drawPage(at:page,in:renderer.paperRect)
            }
        }
    }
}
final class NotePrintRenderer: UIPrintPageRenderer {
    override var paperRect:CGRect { CGRect(x:0,y:0,width:595,height:842) }
    override var printableRect:CGRect { paperRect.insetBy(dx:42,dy:48) }
}
