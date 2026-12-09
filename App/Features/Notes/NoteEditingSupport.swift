import SwiftUI
import UIKit
import Foundation

/// UTF-16 selection matches UITextView's range, including emoji and Chinese input.
struct CursorTextEditor: UIViewRepresentable {
    @Binding var text: String
    @Binding var selection: NSRange
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.backgroundColor = .clear
        view.font = .preferredFont(forTextStyle: .body)
        view.adjustsFontForContentSizeCategory = true
        view.textColor = .label
        view.textContainerInset = UIEdgeInsets(top: 8, left: 0, bottom: 8, right: 0)
        view.delegate = context.coordinator
        view.text = text
        view.isScrollEnabled = true
        view.accessibilityLabel = "笔记正文"
        return view
    }
    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        guard view.markedTextRange == nil else { return } // never interrupt IME composition
        context.coordinator.updating = true
        defer { context.coordinator.updating = false }
        if view.text != text { view.text = text }
        let length = (text as NSString).length
        let start = min(max(0, selection.location), length)
        let range = NSRange(location: start, length: min(max(0,selection.length),length-start))
        if view.selectedRange != range { view.selectedRange = range }
    }
    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: CursorTextEditor
        var updating = false
        init(_ parent: CursorTextEditor) { self.parent = parent }
        func textViewDidChange(_ textView: UITextView) {
            guard !updating, textView.markedTextRange == nil else { return }
            parent.text = textView.text
            parent.selection = textView.selectedRange
        }
        func textViewDidChangeSelection(_ textView: UITextView) {
            guard !updating, textView.markedTextRange == nil else { return }
            if parent.text != textView.text { parent.text = textView.text }
            parent.selection = textView.selectedRange
        }
    }
}

@MainActor
enum NoteDraftVault {
    static func directory() throws -> URL {
        let dir = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true).appendingPathComponent("nailong/note-drafts", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        return dir
    }
    static func url(_ id: UUID) throws -> URL { try directory().appendingPathComponent(id.uuidString + ".json") }
    static func save(_ note: Note) throws {
        try NLJSON.encode(note).write(to: url(note.id), options: [.atomic,.completeFileProtectionUntilFirstUserAuthentication])
    }
    static func remove(_ id: UUID) {
        if let file = try? url(id) { try? FileManager.default.removeItem(at: file) }
    }
    static func all() -> [Note] {
        guard let dir = try? directory(), let files = try? FileManager.default.contentsOfDirectory(at: dir,
            includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]) else { return [] }
        return files.filter { $0.pathExtension == "json" }.compactMap { file in
            guard let size = try? file.resourceValues(forKeys:[.fileSizeKey]).fileSize, size <= 150_000_000,
                  let raw = try? Data(contentsOf:file), let n = try? NLJSON.decode(Note.self,raw),
                  file.deletingPathExtension().lastPathComponent == n.id.uuidString else { return nil }
            return n
        }.sorted { $0.modified > $1.modified }
    }
}
