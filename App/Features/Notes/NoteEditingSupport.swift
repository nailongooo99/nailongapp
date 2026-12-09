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
        if view.selectedRange != range { view.selectedRange = range; view.scrollRangeToVisible(range) }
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

enum NoteDraftVault {
    private static let queue = DispatchQueue(label: "nailong.note-drafts")
    static func directory() throws -> URL {
        let dir = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true).appendingPathComponent("nailong/note-drafts", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        return dir
    }
    static func url(_ id: UUID) throws -> URL { try directory().appendingPathComponent(id.uuidString + ".json") }
    static func save(_ note: Note) throws {
        try queue.sync {
            try LocalCodec.encode(LocalNoteEnvelope(note)).write(to: url(note.id), options: [.atomic,.completeFileProtectionUntilFirstUserAuthentication])
        }
    }
    static func saveAsync(_ note: Note) async throws {
        try await Task.detached(priority: .utility) { try save(note) }.value
    }
    static func read(_ file: URL) throws -> Note {
        let bytes = try Data(contentsOf: file)
        if let envelope = try? LocalCodec.decode(LocalNoteEnvelope.self, bytes) { return envelope.materialized }
        return try NLJSON.decode(Note.self, bytes) // previous inline draft format
    }
    static func remove(_ id: UUID, matching modified: Date? = nil) {
        queue.sync {
            guard let file = try? url(id) else { return }
            if let modified, (try? read(file).modified) != modified { return }
            try? FileManager.default.removeItem(at: file)
        }
    }
    static func all() -> [Note] {
        guard let dir = try? directory(), let files = try? FileManager.default.contentsOfDirectory(at: dir,
            includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]) else { return [] }
        return files.filter { $0.pathExtension == "json" }.compactMap { file in
            guard let size = try? file.resourceValues(forKeys:[.fileSizeKey]).fileSize, size <= 150_000_000,
                  let n = try? read(file),
                  file.deletingPathExtension().lastPathComponent == n.id.uuidString else { return nil }
            return n
        }.sorted { $0.modified > $1.modified }
    }
}
