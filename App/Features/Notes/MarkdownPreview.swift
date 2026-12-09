import SwiftUI
import UIKit

/// Lightweight local-only block parser. No HTML execution or network resources.
private struct MarkdownBlock: Identifiable {
    enum Kind {
        case line(String, Int)
        case code(String, String)
        case quote(String)
        case table([[String]], [String])
        case math(String)
    }
    let id: Int
    let kind: Kind
    static func cells(_ line: String) -> [String] {
        var parts: [String] = [], value = "", escaped = false, inCode = false
        for c in line {
            if escaped {
                if c != "|" { value.append("\\") }
                value.append(c); escaped = false
            } else if c == "\\" { escaped = true }
            else if c == "`" { inCode.toggle(); value.append(c) }
            else if c == "|" && !inCode { parts.append(value.trimmingCharacters(in:.whitespaces)); value = "" }
            else { value.append(c) }
        }
        if escaped { value.append("\\") }
        parts.append(value.trimmingCharacters(in:.whitespaces))
        if line.trimmingCharacters(in:.whitespaces).hasPrefix("|") && !parts.isEmpty { parts.removeFirst() }
        if line.trimmingCharacters(in:.whitespaces).hasSuffix("|") && !parts.isEmpty { parts.removeLast() }
        return parts
    }
    static func parse(_ text: String) -> [Self] {
        let lines = text.components(separatedBy:"\n")
        var blocks: [Self] = [], i = 0
        while i < lines.count {
            let id = i, line = lines[i], trimmed = line.trimmingCharacters(in:.whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                let fence = String(trimmed.prefix(3)), language = String(trimmed.dropFirst(3))
                i += 1
                var code:[String] = []
                while i < lines.count && !lines[i].trimmingCharacters(in:.whitespaces).hasPrefix(fence) {
                    code.append(lines[i]); i += 1
                }
                if i < lines.count { i += 1 }
                blocks.append(.init(id:id,kind:.code(language,code.joined(separator:"\n"))))
            } else if trimmed == "$$" || trimmed == "\\[" {
                let end = trimmed == "$$" ? "$$" : "\\]"
                i += 1
                var math:[String] = []
                while i < lines.count && lines[i].trimmingCharacters(in:.whitespaces) != end {
                    math.append(lines[i]); i += 1
                }
                if i < lines.count { i += 1 }
                blocks.append(.init(id:id,kind:.math(math.joined(separator:" "))))
            } else if trimmed.hasPrefix("$$") && trimmed.hasSuffix("$$") && trimmed.count > 4 {
                blocks.append(.init(id:id,kind:.math(String(trimmed.dropFirst(2).dropLast(2)))))
                i += 1
            } else if trimmed.hasPrefix(">") {
                var quote:[String] = []
                while i < lines.count && lines[i].trimmingCharacters(in:.whitespaces).hasPrefix(">") {
                    let v=String(lines[i].trimmingCharacters(in:.whitespaces).dropFirst())
                    quote.append(v.hasPrefix(" ") ? String(v.dropFirst()) : v); i += 1
                }
                blocks.append(.init(id:id,kind:.quote(quote.joined(separator:"\n"))))
            } else if line.contains("|"), i+1 < lines.count {
                let header = cells(line), divider = cells(lines[i+1])
                let valid = !header.isEmpty && header.count == divider.count && divider.allSatisfy {
                    $0.range(of:"^:?-{3,}:?$",options:.regularExpression) != nil
                }
                if valid {
                    var rows=[header]
                    i += 2
                    while i < lines.count && lines[i].contains("|") && !lines[i].trimmingCharacters(in:.whitespaces).isEmpty {
                        let values = cells(lines[i])
                        if values.count != header.count { break }
                        rows.append(values); i += 1
                    }
                    blocks.append(.init(id:id,kind:.table(rows,divider)))
                } else { blocks.append(.init(id:id,kind:.line(line,i))); i += 1 }
            } else {
                blocks.append(.init(id:id,kind:.line(line,i))); i += 1
            }
        }
        return blocks
    }
}
struct MarkdownPreview: View {
    let text: String
    let attachments: [Attachment]
    var onToggle: (Int)->Void
    var onNote: (UUID)->Void
    var onAttachment: (UUID)->Void
    private func inline(_ string:String)->Text {
        let attr = (try? AttributedString(markdown:string,options:.init(interpretedSyntax:.inlineOnlyPreservingWhitespace))) ?? AttributedString(string)
        return Text(attr)
    }
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            ForEach(MarkdownBlock.parse(text)) { block in
                switch block.kind {
                case .line(let line,let index):
                    lineView(line,index)
                case .code(let language,let code):
                    VStack(alignment:.leading,spacing:7) {
                        HStack {
                            Text(language.isEmpty ? "CODE" : language.uppercased()).font(.caption.monospaced()).foregroundStyle(.secondary)
                            Spacer()
                            Button { UIPasteboard.general.string=code } label:{ Image(systemName:"doc.on.doc") }
                                .accessibilityLabel("复制代码")
                        }
                        ScrollView(.horizontal) {
                            Text(CodeHighlight.text(code.isEmpty ? " " : code)).font(.system(.footnote,design:.monospaced))
                                .textSelection(.enabled).fixedSize(horizontal:true,vertical:false)
                        }
                    }.padding(12).background(Color.secondary.opacity(0.09),in:RoundedRectangle(cornerRadius:9))
                case .quote(let quote):
                    HStack(alignment:.top,spacing:9) {
                        Rectangle().fill(Color.accentColor.opacity(0.7)).frame(width:3)
                        inline(quote).foregroundStyle(.secondary).frame(maxWidth:.infinity,alignment:.leading)
                    }.padding(8).background(Color.secondary.opacity(0.07),in:RoundedRectangle(cornerRadius:7))
                case .table(let rows,let alignment):
                    table(rows,alignment:alignment)
                case .math(let formula):
                    ScrollView(.horizontal) { NativeFormula(formula:formula, size:20).padding(10) }
                        .frame(maxWidth:.infinity,alignment:.center)
                        .background(Color.secondary.opacity(0.06),in:RoundedRectangle(cornerRadius:8))
                }
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
            .environment(\.openURL,OpenURLAction { url in
                guard let host=url.host,let id=UUID(uuidString:host) else { return .discarded }
                if url.scheme == "nailong-note" { onNote(id) }
                else if url.scheme == "nailong-attachment" { onAttachment(id) }
                return .handled // all external links are intentionally local-only
            })
    }
    @ViewBuilder private func lineView(_ line:String,_ index:Int)->some View {
        let trimmed = line.trimmingCharacters(in:.whitespaces)
        if trimmed.hasPrefix("!["), let id=NoteLinks.ids(trimmed,scheme:"nailong-attachment").first,
           trimmed.hasSuffix(")") {
            if let a=attachments.first(where:{$0.id==id}),let image=UIImage(data:a.data) {
                Button { onAttachment(id) } label: {
                    Image(uiImage:image).resizable().scaledToFit().frame(maxWidth:650,maxHeight:420)
                        .clipShape(RoundedRectangle(cornerRadius:9))
                }.buttonStyle(.plain).accessibilityLabel(a.name)
            } else { Button("图片不可用 · 查看附件"){onAttachment(id)} }
        } else if trimmed.hasPrefix("- [ ] ") || trimmed.hasPrefix("- [x] ") || trimmed.hasPrefix("- [X] ") {
            let done = !trimmed.hasPrefix("- [ ] ")
            Button { onToggle(index) } label: {
                HStack(alignment:.top) {
                    Image(systemName:done ? "checkmark.circle.fill" : "circle").foregroundStyle(Color.accentColor)
                    inline(String(trimmed.dropFirst(6))).strikethrough(done).foregroundStyle(.primary)
                }
            }.buttonStyle(.plain)
        } else if trimmed.hasPrefix("### ") { inline(String(trimmed.dropFirst(4))).font(.headline) }
        else if trimmed.hasPrefix("## ") { inline(String(trimmed.dropFirst(3))).font(.title3.bold()) }
        else if trimmed.hasPrefix("# ") { inline(String(trimmed.dropFirst(2))).font(.title2.bold()) }
        else if trimmed == "---" || trimmed == "***" { Divider() }
        else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
            HStack(alignment:.top){Text("•");inline(String(trimmed.dropFirst(2)))}
        } else if trimmed.hasPrefix("["), let id=NoteLinks.ids(trimmed,scheme:"nailong-attachment").first,
                  let a=attachments.first(where:{$0.id==id}),trimmed.hasSuffix(")") {
            Button { onAttachment(id) } label: {
                HStack {
                    Image(systemName:"paperclip")
                    Text(a.name).lineLimit(2)
                    Spacer()
                    Text(ByteCountFormatter.string(fromByteCount:Int64(a.data.count),countStyle:.file)).font(.caption)
                }.padding(8).background(Color.accentColor.opacity(0.08),in:RoundedRectangle(cornerRadius:8))
            }.buttonStyle(.plain)
        } else if line.contains("$"), let formula = inlineFormula(line) {
            // A line containing inline math is rendered as local native spans.
            ScrollView(.horizontal,showsIndicators:false) {
                HStack(alignment:.center,spacing:3) {
                    ForEach(Array(formula.enumerated()),id:\.offset) { _,part in
                        if part.isMath { NativeFormula(formula:part.value,size:16) }
                        else { inline(part.value) }
                    }
                }
            }
        } else { inline(line.isEmpty ? " " : line).textSelection(.enabled) }
    }
    private struct FormulaSpan { let value:String; let isMath:Bool }
    private func inlineFormula(_ line:String)->[FormulaSpan]? {
        let pieces=line.components(separatedBy:"$")
        guard pieces.count >= 3,pieces.count % 2 == 1,!line.contains("\\$") else{return nil}
        return pieces.enumerated().filter{!$0.element.isEmpty}.map{FormulaSpan(value:$0.element,isMath:$0.offset % 2 == 1)}
    }
    private func table(_ rows:[[String]],alignment:[String])->some View {
        ScrollView(.horizontal) {
            VStack(spacing:1) {
                ForEach(Array(rows.enumerated()),id:\.offset) { rowIndex,row in
                    HStack(spacing:1) {
                        ForEach(Array(row.enumerated()),id:\.offset) { column,cell in
                            let marker=alignment[column]
                            let align:Alignment = marker.hasSuffix(":") ? (marker.hasPrefix(":") ? .center : .trailing) : .leading
                            inline(cell.isEmpty ? " " : cell)
                                .font(rowIndex == 0 ? .subheadline.weight(.semibold) : .subheadline)
                                .multilineTextAlignment(marker.hasSuffix(":") ? (marker.hasPrefix(":") ? .center : .trailing) : .leading)
                                .padding(8).frame(width:132,alignment:align).frame(minHeight:40,alignment:align)
                                .background(rowIndex == 0 ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.07))
                        }
                    }
                }
            }.background(Color.secondary.opacity(0.22)).clipShape(RoundedRectangle(cornerRadius:8))
        }
    }
}
private indirect enum FormulaNode {
    case text(String), row([FormulaNode]), fraction(FormulaNode,FormulaNode), root(FormulaNode)
    case script(FormulaNode,FormulaNode?,FormulaNode?)
}
/// Bounded native math parser: fractions, square roots, super/subscripts and standard symbols.
/// Unsupported commands remain visible, rather than silently deleting mathematical content.
private struct FormulaParser {
    let chars:[Character]
    var index=0
    init(_ string:String){chars=Array(string.prefix(4000))}
    mutating func parse(depth:Int=0, group:Bool=false)->FormulaNode {
        guard depth < 32 else {return .text("…")}
        var nodes:[FormulaNode]=[]
        while index < chars.count {
            if chars[index] == "}" && group {index+=1;break}
            if chars[index] == "^" || chars[index] == "_" {
                let isSup=chars[index]=="^";index+=1
                let argument=atom(depth:depth+1)
                let base=nodes.popLast() ?? .text("")
                if case let .script(original,sup,sub)=base {
                    nodes.append(.script(original,isSup ? argument : sup,isSup ? sub : argument))
                } else {nodes.append(.script(base,isSup ? argument : nil,isSup ? nil : argument))}
            } else {nodes.append(atom(depth:depth+1))}
        }
        return .row(nodes)
    }
    mutating func atom(depth:Int)->FormulaNode {
        guard index < chars.count else{return .text("")}
        let c=chars[index];index+=1
        guard depth < 32 else{return .text(String(c))}
        if c=="{" {return parse(depth:depth,group:true)}
        if c != "\\" {return .text(String(c))}
        let start=index
        while index<chars.count && chars[index].isLetter {index+=1}
        let name=String(chars[start..<index])
        if name.isEmpty {
            if index<chars.count {let value=chars[index];index+=1;return .text(String(value))}
            return .text("\\")
        }
        if name=="frac" || name=="dfrac" || name=="tfrac" {
            let top=atom(depth:depth+1),bottom=atom(depth:depth+1)
            return .fraction(top,bottom)
        }
        if name=="sqrt" {return .root(atom(depth:depth+1))}
        if name=="text" || name=="mathrm" || name=="mathbf" || name=="mathit" {return atom(depth:depth+1)}
        let symbols:[String:String]=[
            "alpha":"α","beta":"β","gamma":"γ","delta":"δ","epsilon":"ε","theta":"θ","lambda":"λ","mu":"μ","pi":"π","rho":"ρ","sigma":"σ","phi":"φ","omega":"ω",
            "Gamma":"Γ","Delta":"Δ","Theta":"Θ","Lambda":"Λ","Pi":"Π","Sigma":"Σ","Phi":"Φ","Omega":"Ω",
            "times":"×","cdot":"·","div":"÷","pm":"±","mp":"∓","neq":"≠","leq":"≤","geq":"≥","approx":"≈","infty":"∞",
            "sum":"∑","prod":"∏","int":"∫","iint":"∬","partial":"∂","nabla":"∇","rightarrow":"→","leftarrow":"←","Rightarrow":"⇒",
            "in":"∈","notin":"∉","subset":"⊂","cup":"∪","cap":"∩","forall":"∀","exists":"∃","ldots":"…","cdots":"⋯",
            "quad":"　","qquad":"　　","sin":"sin","cos":"cos","tan":"tan","log":"log","ln":"ln","lim":"lim","left":"","right":""
        ]
        return .text(symbols[name] ?? "\\"+name)
    }
}
struct NativeFormula:View {
    let formula:String
    var size:CGFloat=18
    var body:some View {
        var parser=FormulaParser(formula)
        let node=parser.parse()
        return render(node,size:size).accessibilityLabel(formula)
    }
    private func render(_ node:FormulaNode,size:CGFloat)->AnyView {
        switch node {
        case .text(let s):
            return AnyView(Text(s).font(.system(size:size,design:.serif)).fixedSize())
        case .row(let nodes):
            return AnyView(HStack(alignment:.center,spacing:1) {
                ForEach(Array(nodes.enumerated()),id:\.offset) { _,child in render(child,size:size) }
            }.fixedSize())
        case .fraction(let top,let bottom):
            return AnyView(VStack(spacing:2) {
                render(top,size:size*0.82)
                Rectangle().frame(height:1)
                render(bottom,size:size*0.82)
            }.fixedSize(horizontal:true,vertical:false).padding(.horizontal,2))
        case .root(let value):
            return AnyView(HStack(alignment:.center,spacing:0) {
                Text("√").font(.system(size:size*1.18,design:.serif))
                render(value,size:size).overlay(alignment:.top){Rectangle().frame(height:1)}
            }.fixedSize())
        case .script(let base,let sup,let sub):
            return AnyView(HStack(alignment:.center,spacing:1) {
                render(base,size:size)
                VStack(alignment:.leading,spacing:0) {
                    if let sup {render(sup,size:size*0.65)} else {Color.clear.frame(height:size*0.5)}
                    if let sub {render(sub,size:size*0.65)} else {Color.clear.frame(height:size*0.5)}
                }.fixedSize()
            }.fixedSize())
        }
    }
}
