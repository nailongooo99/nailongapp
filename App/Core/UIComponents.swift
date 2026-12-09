import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct EmptyState: View {
    var icon: String
    var title: String
    var subtitle: String
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 38, weight: .light)).foregroundStyle(Color.accentColor)
            Text(title).font(.headline)
            Text(subtitle).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }.frame(maxWidth: .infinity).padding(.vertical, 36).padding(.horizontal, 20)
    }
}
struct InfoCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .shadow(color: Color.black.opacity(0.05), radius: 8, x: 0, y: 2)
    }
}
/// Title + SF Symbol label. Used so every button, including toolbar buttons, has an icon.
struct IconLabel: View {
    let title: String
    let icon: String
    var body: some View {
        Label(title, systemImage: icon).labelStyle(.titleAndIcon)
    }
}
extension Button where Label == IconLabel {
    /// `Button(_:systemImage:action:)` needs iOS 17; this works from iOS 16.
    init(_ title: String, icon: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.init(role: role, action: action) { IconLabel(title: title, icon: icon) }
    }
}
struct StoreAlert: ViewModifier {
    @EnvironmentObject var store: AppStore
    func body(content: Content) -> some View {
        content.alert("nailong", isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })) {
            Button("好", role: .cancel) { store.message = nil }
        } message: { Text(store.message ?? "") }
    }
}
extension View {
    func storeAlert() -> some View { modifier(StoreAlert()) }
    func keyboardSafeText() -> some View { textInputAutocapitalization(.never).autocorrectionDisabled() }
}
struct FilePayload: FileDocument {
    static var readableContentTypes: [UTType] { [.data, .json, .plainText, .pdf, .commaSeparatedText, .png] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw NLFailure("文件不是普通文件") }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
struct ExportItem: Identifiable {
    var id = UUID()
    var name: String
    var type: UTType
    var data: Data
}
struct ExportSheet: View {
    @Environment(\.dismiss) private var dismiss
    let item: ExportItem
    @State private var showFiles = false
    @State private var shareURL: URL?
    @State private var error: String?
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label(item.name, systemImage: "doc").font(.headline)
                    Text(ByteCountFormatter.string(fromByteCount: Int64(item.data.count), countStyle: .file)).foregroundStyle(.secondary)
                }
                Section {
                    Button { showFiles = true } label: { Label("保存到文件", systemImage: "folder") }
                    if let url = shareURL { ShareLink(item: url) { Label("分享文件", systemImage: "square.and.arrow.up") } }
                }
                if let error { Text(error).foregroundStyle(.red) }
            }.navigationTitle("导出")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭", icon: "xmark") { dismiss() } } }
                .fileExporter(isPresented: $showFiles, document: FilePayload(data: item.data), contentType: item.type,
                              defaultFilename: item.name) { result in
                    if case .failure(let e) = result { error = e.localizedDescription }
                }
                .task {
                    do {
                        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
                        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                        let url = dir.appendingPathComponent(item.name)
                        try item.data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                        shareURL = url
                    } catch { self.error = error.localizedDescription }
                }
        }
    }
}
enum FileAccess {
    static func read(_ url: URL, limit: Int = 160_000_000) throws -> Data {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= limit else { throw NLFailure("文件超过大小限制") }
        let data = try Data(contentsOf: url)
        guard data.count <= limit else { throw NLFailure("文件超过大小限制") }
        return data
    }
    static func safeName(_ s: String) -> String {
        let name = s.components(separatedBy: CharacterSet(charactersIn: "/\\:*?\"<>|")).joined(separator: "_")
        return String(name.prefix(80)).isEmpty ? "nailong" : String(name.prefix(80))
    }
}
struct HexPicker: View {
    @Binding var hex: String
    let choices = ["#6F83BC","#348F80","#D38357","#A477B1","#C65B6B","#5D98C6","#85954E","#8C7365"]
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                ForEach(choices, id: \.self) { c in
                    Button { hex = c } label: {
                        ZStack {
                            Circle().fill(Color(hex: c)).frame(width: 27,height:27)
                            if c == hex { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white) }
                        }
                    }.buttonStyle(.plain).accessibilityLabel(c)
                }
            }
            TextField("自定义 #RRGGBB", text: $hex).keyboardSafeText()
        }
    }
}
struct OccurrenceRow: View {
    let item: Occurrence
    var now = Date()
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .trailing, spacing: 3) {
                Text(item.allDay ? "全天" : NLFormat.time(item.start)).font(.subheadline.weight(.semibold)).monospacedDigit()
                if !item.allDay { Text(NLFormat.time(item.end)).font(.caption).foregroundStyle(.secondary).monospacedDigit() }
            }.frame(width: 48, alignment: .trailing)
            RoundedRectangle(cornerRadius: 3).fill(Color(hex: item.color)).frame(width: 4, height: 44)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title).font(.headline).strikethrough(item.done)
                let info = [item.location, item.teacher].filter { !$0.isEmpty }.joined(separator: " · ")
                if !info.isEmpty { Text(info).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 4)
            if item.done || item.end <= now {
                Image(systemName: item.done ? "checkmark.circle.fill" : "checkmark.circle").foregroundStyle(.secondary)
            } else if item.start <= now {
                Text("进行中").font(.caption2.bold()).foregroundStyle(Color(hex: item.color))
            }
        }.padding(.vertical, 5).contentShape(Rectangle())
    }
}
