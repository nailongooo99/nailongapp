import SwiftUI
import UIKit
import Vision
import PDFKit
import PencilKit
import AVFoundation
import UniformTypeIdentifiers
import QuickLook

struct VersionCompareView: View {
    let title:String
    let leftTitle:String
    let left:String
    let rightTitle:String
    let right:String
    let leftAttachments:Int
    let rightAttachments:Int?
    let acceptTitle:String
    let onAccept:()->Void
    let onCancel:()->Void
    var body:some View{
        let a=left.components(separatedBy:"\n"), b=right.components(separatedBy:"\n")
        let old=Set(a), new=Set(b)
        VStack(alignment:.leading,spacing:10){
            Text("红色：仅在左侧出现；绿色：仅在右侧出现。").font(.caption).foregroundStyle(.secondary)
            HStack(alignment:.top,spacing:8){
                column(leftTitle,lines:a,other:new,accent:.red,attachments:String(leftAttachments))
                column(rightTitle,lines:b,other:old,accent:.green,attachments:rightAttachments.map { String($0) } ?? "旧版本未知")
            }
            Button(acceptTitle,action:onAccept).buttonStyle(.borderedProminent).frame(maxWidth:.infinity)
            Button("保留当前 / 取消",action:onCancel).frame(maxWidth:.infinity)
        }.padding().navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
    private func column(_ heading:String,lines:[String],other:Set<String>,accent:Color,attachments:String)->some View{
        VStack(alignment:.leading,spacing:6){
            Text(heading).font(.headline)
            Text("附件 "+attachments).font(.caption).foregroundStyle(.secondary)
            ScrollView{
                VStack(alignment:.leading,spacing:3){
                    ForEach(Array(lines.enumerated()),id:\.offset){_,line in
                        Text(line.isEmpty ? " " : line).font(.caption).textSelection(.enabled)
                            .frame(maxWidth:.infinity,alignment:.leading)
                            .background(other.contains(line) ? Color.clear : accent.opacity(0.15))
                    }
                }
            }.padding(6).background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:8))
        }.frame(maxWidth:.infinity)
    }
}
struct OutlineView:View{
    let bodyText:String
    let onJump:(NSRange)->Void
    @Environment(\.dismiss) private var dismiss
    struct Heading:Identifiable{
        var id:Int{range.location}
        let title:String
        let level:Int
        let range:NSRange
    }
    var headings:[Heading]{
        var position=0, result:[Heading]=[]
        for line in bodyText.components(separatedBy:"\n"){
            let level=line.prefix(while:{$0=="#"}).count
            if (1...6).contains(level),line.dropFirst(level).first==" " {
                result.append(Heading(title:String(line.dropFirst(level+1)),level:level,range:NSRange(location:position,length:(line as NSString).length)))
            }
            position += (line as NSString).length+1
        }
        return result
    }
    var body:some View{
        List{
            if headings.isEmpty{Text("用 #、##、### 等 Markdown 标题生成大纲。").foregroundStyle(.secondary)}
            ForEach(headings){h in Button{onJump(h.range)}label:{
                Text(h.title).padding(.leading,CGFloat(h.level-1)*12)
            }}
        }.navigationTitle("文档大纲").toolbar{ToolbarItem(placement:.cancellationAction){Button("关闭"){dismiss()}}}
    }
}
struct FindReplaceView:View{
    @Binding var text:String
    @Binding var selection:NSRange
    let onJump:()->Void
    @State private var query=""
    @State private var replacement=""
    @State private var count=0
    @Environment(\.dismiss) private var dismiss
    var matches:[NSRange]{
        guard !query.isEmpty else{return []}
        let source=text as NSString
        var offset=0,result:[NSRange]=[]
        while offset<source.length{
            let range=source.range(of:query,options:.caseInsensitive,range:NSRange(location:offset,length:source.length-offset))
            guard range.location != NSNotFound,range.length>0 else{break}
            result.append(range);offset=range.location+range.length
        }
        return result
    }
    var body:some View{
        Form{
            TextField("查找",text:$query)
            TextField("替换为",text:$replacement)
            LabeledContent("匹配数",value:"\(matches.count)")
            Button("跳转到下一个",icon:"arrow.down.circle"){
                if let found=matches.first(where:{$0.location>selection.location}) ?? matches.first{selection=found;onJump()}
            }.disabled(matches.isEmpty)
            Button("全部替换",icon:"arrow.triangle.2.circlepath"){
                let old=matches
                let value=NSMutableString(string:text)
                for range in old.reversed(){value.replaceCharacters(in:range,with:replacement)}
                text=value as String;count=old.count
            }.disabled(matches.isEmpty)
            if count>0{Text("已替换 \(count) 处").foregroundStyle(.secondary)}
        }.navigationTitle("查找与替换").toolbar{ToolbarItem(placement:.cancellationAction){Button("关闭"){dismiss()}}}
    }
}
enum NativeOCR {
    static func recognize(_ attachment:Attachment) async throws -> String {
        try await Task.detached(priority:.userInitiated){
            let request=VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages=["zh-Hans","en-US"]
            request.usesLanguageCorrection=true
            try VNImageRequestHandler(data:attachment.readData(),options:[:]).perform([request])
            return (request.results ?? []).compactMap{$0.topCandidates(1).first?.string}.joined(separator:"\n")
        }.value
    }
}
struct BookmarkEditor:View{
    @Environment(\.dismiss) private var dismiss
    @State private var title=""
    @State private var url=""
    let onSave:(String,String)->Void
    var valid:Bool{
        guard let parsed=URL(string:url),let scheme=parsed.scheme,["http","https"].contains(scheme),parsed.host != nil else{return false}
        return true
    }
    var body:some View{
        Form{
            TextField("网页名称",text:$title)
            TextField("https://",text:$url).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            Text("收藏网页地址，不自动下载网页全文。").font(.footnote).foregroundStyle(.secondary)
        }.navigationTitle("网页收藏").toolbar{
            ToolbarItem(placement:.cancellationAction){Button("取消"){dismiss()}}
            ToolbarItem(placement:.confirmationAction){Button("收藏"){onSave(title.isEmpty ? url:title,url);dismiss()}.disabled(!valid)}
        }
    }
}
@MainActor
final class PDFEditorModel:ObservableObject{
    let view=PDFView()
    @Published var error:String?
    func load(_ attachment:Attachment){
        do{
            guard let document=PDFDocument(data:try attachment.readData()) else{throw NLFailure("无法读取 PDF")}
            view.document=document;view.autoScales=true;view.displayMode = .singlePageContinuous
        }catch{self.error=error.localizedDescription}
    }
    func highlight(){
        guard let selection=view.currentSelection, !selection.pages.isEmpty else{error="请先长按并选中 PDF 文字。";return}
        for line in selection.selectionsByLine(){
            for page in line.pages{
                let rect=line.bounds(for:page)
                guard !rect.isEmpty else{continue}
                let a=PDFAnnotation(bounds:rect,forType:.highlight,withProperties:nil)
                a.color=UIColor.systemYellow.withAlphaComponent(0.42);page.addAnnotation(a)
            }
        }
        view.clearSelection();error=nil
    }
}
struct NativePDFEditor:View{
    let attachment:Attachment
    let onSave:(Data)->Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model=PDFEditorModel()
    var body:some View{
        VStack(spacing:0){
            if let error=model.error{Text(error).font(.caption).foregroundStyle(.red).padding()}
            PDFHost(view:model.view)
            Button("高亮所选文字",icon:"highlighter"){model.highlight()}.buttonStyle(.bordered).padding(8)
        }.navigationTitle(attachment.name).navigationBarTitleDisplayMode(.inline)
            .onAppear{model.load(attachment)}
            .toolbar{
                ToolbarItem(placement:.cancellationAction){Button("取消"){dismiss()}}
                ToolbarItem(placement:.confirmationAction){Button("保存副本"){
                    if let data=model.view.document?.dataRepresentation(){onSave(data);dismiss()}
                    else{model.error="无法生成批注 PDF"}
                }}
            }
    }
}
struct PDFHost:UIViewRepresentable{
    let view:PDFView
    func makeUIView(context:Context)->PDFView{view}
    func updateUIView(_ uiView:PDFView,context:Context){}
}
struct NativeDrawingEditor:View{
    let initial:Data?
    let onSave:(Data)->Void
    @Environment(\.dismiss) private var dismiss
    @State private var drawing=PKDrawing()
    @State private var eraser=false
    @State private var color=Color.primary
    var body:some View{
        VStack{
            HStack{
                ColorPicker("画笔",selection:$color)
                Button{eraser.toggle()}label:{Label(eraser ? "画笔":"橡皮擦",systemImage:eraser ? "pencil.tip":"eraser")}
                Button("清空",role:.destructive){drawing=PKDrawing()}
            }.padding(12)
            DrawingCanvas(drawing:$drawing,eraser:eraser,color:UIColor(color)).background(Color(uiColor:.systemBackground))
        }.navigationTitle("手写笔记")
            .onAppear{if let initial,let saved=try? PKDrawing(data:initial){drawing=saved}}
            .toolbar{
                ToolbarItem(placement:.cancellationAction){Button("取消"){dismiss()}}
                ToolbarItem(placement:.confirmationAction){Button("保存"){onSave(drawing.dataRepresentation());dismiss()}}
            }
    }
}
struct DrawingCanvas:UIViewRepresentable{
    @Binding var drawing:PKDrawing
    let eraser:Bool
    let color:UIColor
    func makeCoordinator()->Coordinator{Coordinator(self)}
    func makeUIView(context:Context)->PKCanvasView{
        let canvas=PKCanvasView()
        canvas.drawingPolicy = .anyInput
        canvas.backgroundColor = .systemBackground
        canvas.drawing=drawing;canvas.delegate=context.coordinator
        return canvas
    }
    func updateUIView(_ view:PKCanvasView,context:Context){
        context.coordinator.parent=self
        if view.drawing != drawing{view.drawing=drawing}
        if eraser{view.tool=PKEraserTool(.vector)}else{view.tool=PKInkingTool(.pen,color:color,width:4)}
    }
    final class Coordinator:NSObject,PKCanvasViewDelegate{
        var parent:DrawingCanvas
        init(_ parent:DrawingCanvas){self.parent=parent}
        func canvasViewDrawingDidChange(_ canvasView:PKCanvasView){if parent.drawing != canvasView.drawing{parent.drawing=canvasView.drawing}}
    }
}
@MainActor
final class AudioCapture:ObservableObject{
    @Published var recording=false
    @Published var ready=false
    @Published var error:String?
    private var recorder:AVAudioRecorder?
    private var player:AVAudioPlayer?
    let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".m4a")
    func start() async {
        do{
            let permission=await withCheckedContinuation{(c:CheckedContinuation<Bool,Never>) in
                AVAudioSession.sharedInstance().requestRecordPermission{c.resume(returning:$0)}
            }
            guard permission else{throw NLFailure("麦克风未授权")}
            let session=AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord,mode:.default,options:[.defaultToSpeaker])
            try session.setActive(true)
            player?.stop()
            recorder=try AVAudioRecorder(url:url,settings:[AVFormatIDKey:kAudioFormatMPEG4AAC,AVSampleRateKey:44100,AVNumberOfChannelsKey:1,AVEncoderAudioQualityKey:AVAudioQuality.high.rawValue])
            guard recorder?.record()==true else{throw NLFailure("无法启动录音")}
            recording=true;ready=false;error=nil
        }catch{self.error=error.localizedDescription}
    }
    func stop(){
        recorder?.stop();recording=false
        ready=FileManager.default.fileExists(atPath:url.path)
    }
    func play(){
        do{player=try AVAudioPlayer(contentsOf:url);player?.play()}catch{self.error=error.localizedDescription}
    }
    func cleanup(){recorder?.stop();player?.stop();try? AVAudioSession.sharedInstance().setActive(false);try? FileManager.default.removeItem(at:url)}
}
struct NativeAudioEditor:View{
    let onSave:(Attachment)->Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var audio=AudioCapture()
    var body:some View{
        VStack(spacing:20){
            Image(systemName:"waveform.circle.fill").font(.system(size:72)).foregroundStyle(Color.accentColor)
            Text(audio.recording ? "录音中…" : audio.ready ? "录音已完成":"开始录音").font(.title2)
            if let error=audio.error{Text(error).foregroundStyle(.red).font(.caption)}
            Button(audio.recording ? "停止录音":"开始录音",icon:audio.recording ? "stop.fill":"mic.fill"){
                if audio.recording{audio.stop()}else{Task{await audio.start()}}
            }.buttonStyle(.borderedProminent)
            if audio.ready && !audio.recording{
                Button("试听",icon:"play.fill"){audio.play()}
                Button("保存为附件",icon:"checkmark"){
                    do{let bytes=try Data(contentsOf:audio.url);guard bytes.count<=AttachmentDisk.limit else{throw NLFailure("录音文件超过 100 MB")}
                        onSave(Attachment(name:"录音-\(UUID().uuidString.prefix(8)).m4a",data:bytes));dismiss()
                    }catch{audio.error=error.localizedDescription}
                }.buttonStyle(.bordered)
            }
        }.padding().navigationTitle("录音笔记").toolbar{ToolbarItem(placement:.cancellationAction){Button("取消"){dismiss()}}}.onDisappear{audio.cleanup()}
    }
}
struct AttachmentLibraryView:View{
    @EnvironmentObject private var store:AppStore
    @State private var search=""
    @State private var preview:URL?
    @State private var export:ExportItem?
    struct Item:Identifiable{
        let owner:String
        let attachment:Attachment
        var id:String{owner+attachment.id.uuidString}
    }
    var items:[Item]{
        let notes=store.data.notes.filter{$0.deleted==nil}.flatMap{n in n.attachments.map{Item(owner:n.title.isEmpty ? "无标题笔记":n.title,attachment:$0)}}
        let tasks=store.data.tasks.flatMap{t in t.attachments.map{Item(owner:t.title,attachment:$0)}}
        return (notes+tasks).filter{search.isEmpty || ($0.owner+$0.attachment.name).localizedCaseInsensitiveContains(search)}
    }
    var body:some View{
        List{
            if items.isEmpty{Text("没有匹配附件").foregroundStyle(.secondary)}
            ForEach(items){item in
                HStack{
                    Image(systemName:"doc")
                    VStack(alignment:.leading){Text(item.attachment.name);Text(item.owner+" · "+ByteCountFormatter.string(fromByteCount:Int64(item.attachment.byteCount),countStyle:.file)).font(.caption).foregroundStyle(.secondary)}
                    Spacer()
                    Menu{
                        Button("预览",icon:"eye"){open(item.attachment)}
                        Button("导出",icon:"square.and.arrow.up"){
                            do{let a=item.attachment;export=ExportItem(name:FileAccess.safeName(a.name),type:UTType(filenameExtension:(a.name as NSString).pathExtension) ?? .data,data:try a.readData())}catch{store.report(error)}
                        }
                    }label:{Image(systemName:"ellipsis.circle")}
                }
            }
        }.navigationTitle("附件管理").searchable(text:$search).quickLookPreview($preview).sheet(item:$export){ExportSheet(item:$0)}.storeAlert()
    }
    func open(_ a:Attachment){
        do{
            let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            let url=dir.appendingPathComponent(FileAccess.safeName(a.name))
            try a.readData().write(to:url,options:.atomic);preview=url
        }catch{store.report(error)}
    }
}
enum CodeHighlight {
    /// Lightweight native tokenizer, deliberately not a full compiler parser.
    static func text(_ source:String)->AttributedString{
        let pattern=#"(?m)//[^\n]*|#[^\n]*|\"(?:\\.|[^\"\\])*\"|'(?:\\.|[^'\\])*'|\b(?:let|var|func|struct|class|enum|import|return|if|else|for|while|guard|switch|case|async|await|try|throw|public|private|def|from|in|True|False|None|true|false|null|const|function|new)\b|\b\d+(?:\.\d+)?\b"#
        guard let re=try? NSRegularExpression(pattern:pattern) else{return AttributedString(source)}
        var result=AttributedString(), last=source.startIndex
        for m in re.matches(in:source,range:NSRange(source.startIndex...,in:source)){
            guard let range=Range(m.range,in:source)else{continue}
            result+=AttributedString(String(source[last..<range.lowerBound]))
            let token=String(source[range]);var styled=AttributedString(token)
            if token.hasPrefix("//") || token.hasPrefix("#"){styled.foregroundColor = .secondary}
            else if token.hasPrefix("\"") || token.hasPrefix("'"){styled.foregroundColor = .green}
            else if token.first?.isNumber==true{styled.foregroundColor = .orange}
            else{styled.foregroundColor = .purple}
            result+=styled;last=range.upperBound
        }
        result+=AttributedString(String(source[last...]));return result
    }
}
