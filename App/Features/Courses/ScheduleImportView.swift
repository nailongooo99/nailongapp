import SwiftUI
import UIKit
import UniformTypeIdentifiers

private struct PickedScheduleDocument {
    let name: String
    let data: Data
}

private struct ValidatedSchedule {
    let data: NLData
    let semester: Semester
    let source: String
    let conflicts: Int
}

struct ScheduleImportView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let onImported: (Semester, Int) -> Void

    @State private var jsonText = ""
    @State private var choosingFile = false
    @State private var preview: ValidatedSchedule?
    @State private var errorMessage: String?
    @State private var information: String?
    @State private var replace = false
    @State private var confirmReplacement = false
    @FocusState private var editorFocused: Bool

    var body: some View {
        Form {
            if let message = errorMessage {
                errorSection(message)
            }
            if let preview {
                previewSummary(preview)
                replacementOptions()
                previewCourses(preview)
            } else {
                fileSection
                pasteSection
            }
            if let information {
                Section {
                    Text(information)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(preview == nil ? "导入 JSON 课表" : "导入预览")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("关闭", icon: "xmark") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                if preview != nil {
                    Button("确认导入", icon: "checkmark.circle") { confirmImport() }
                        .disabled(needsReplacement && !replace)
                } else if editorFocused {
                    Button("完成", icon: "checkmark") { editorFocused = false }
                }
            }
        }
        .sheet(isPresented: $choosingFile) {
            ScheduleDocumentPicker { result in
                handleFileResult(result)
            }
            .ignoresSafeArea()
        }
        .confirmationDialog("确认替换现有学期？", isPresented: $confirmReplacement, titleVisibility: .visible) {
            Button("替换并导入", role: .destructive) { runImport() }
            Button("取消", icon: "xmark", role: .cancel) {}
        } message: {
            Text("旧课程及调课记录将被替换。关联笔记会保留正文，但解除旧课程关联。其他学期与个人日程不受影响。")
        }
    }

    private var fileSection: some View {
        Section {
            Button {
                editorFocused = false
                errorMessage = nil
                information = nil
                choosingFile = true
            } label: {
                Label("选择 JSON 文件", systemImage: "folder")
            }
        } header: {
            Text("从文件导入")
        } footer: {
            Text("支持“文件”App 中的 .json 和包含 JSON 的文本文件；选择文件后会在这里显示校验结果，不会直接写入数据库。")
        }
    }

    private var pasteSection: some View {
        Section {
            HStack {
                PasteButton(payloadType: String.self) { strings in
                    guard let text = strings.first else { return }
                    guard text.utf8.count <= ScheduleImportDecoder.maxBytes else {
                        errorMessage = "剪贴板中的 JSON 文本超过 5 MB"
                        information = nil
                        return
                    }
                    jsonText = text
                    errorMessage = nil
                    information = "已粘贴。点击下方“验证并预览”继续。"
                }
                Spacer()
                Button("清空", icon: "eraser") {
                    jsonText = ""
                    errorMessage = nil
                    information = nil
                }
                .buttonStyle(.borderless)
                .disabled(jsonText.isEmpty)
            }
            ZStack(alignment: .topLeading) {
                if jsonText.isEmpty {
                    Text("将 AI 生成的完整 JSON 粘贴到这里…")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.top, 8)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $jsonText)
                    .font(.system(.footnote, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .scrollContentBackground(.hidden)
                    .focused($editorFocused)
                    .frame(minHeight: 220)
                    .accessibilityLabel("JSON 文本")
            }
            Button {
                editorFocused = false
                validateText()
            } label: {
                Label("验证并预览", systemImage: "checkmark.shield")
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
            }
            .disabled(jsonText.isEmpty)
        } header: {
            Text("复制粘贴 JSON")
        } footer: {
            Text("可以使用系统粘贴按钮，也可以长按文本框选择粘贴。支持纯 JSON，以及 AI 返回的单个 Markdown JSON 代码块。最大 5 MB。")
        }
    }

    private func previewSummary(_ preview: ValidatedSchedule) -> some View {
        Section("校验通过") {
            Label("JSON 格式与课表内容有效", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
            LabeledContent("来源", value: preview.source)
            LabeledContent("学期", value: preview.semester.name)
            LabeledContent("开始", value: preview.semester.startDate)
            LabeledContent("结束", value: preview.semester.endDate)
            LabeledContent("节次 / 周数", value: "\(preview.semester.periods.count) / \(preview.semester.weekCount)")
            LabeledContent("课程安排", value: "\(preview.data.courses.count)")
            LabeledContent("调课 / 停课", value: "\(preview.data.changes.count)")
            LabeledContent("独立加课", value: "\(preview.data.extras.count)")
            if preview.conflicts > 0 {
                Label("发现 \(preview.conflicts) 处课程重叠，请核对", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
        }
    }

    private func previewCourses(_ preview: ValidatedSchedule) -> some View {
        Section("课程预览") {
            if preview.data.courses.isEmpty {
                Text("该 JSON 只包含学期和节次设置，没有课程。")
                    .foregroundStyle(.secondary)
            }
            ForEach(preview.data.courses) { course in
                ScheduleImportCourseRow(course: course)
            }
        }
    }

    private func replacementOptions() -> some View {
        Section {
            if needsReplacement {
                Label("已存在同名且起止日期一致的学期", systemImage: "exclamationmark.circle")
                    .foregroundStyle(.orange)
                Toggle("替换原学期课程", isOn: $replace)
                Text("替换会删除该学期原有课程和调课记录。请确认已备份，关联笔记正文仍会保留。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Text("将新建学期，并将其设为当前学期。其他学期保持不变。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Button("返回重新选择或编辑", icon: "arrow.uturn.backward") {
                self.preview = nil
                replace = false
                errorMessage = nil
                information = nil
            }
        } header: {
            Text("导入方式")
        }
    }

    private func errorSection(_ message: String) -> some View {
        Section("导入未完成") {
            Label("请检查以下问题", systemImage: "exclamationmark.circle.fill")
                .foregroundStyle(.red)
            Text(message)
                .font(.footnote)
                .textSelection(.enabled)
        }
    }

    private var needsReplacement: Bool {
        guard let term = preview?.semester else { return false }
        return store.data.semesters.contains {
            $0.name == term.name && $0.startDate == term.startDate && $0.endDate == term.endDate
        }
    }

    private func handleFileResult(_ result: Result<PickedScheduleDocument, Error>?) {
        // Always close only the picker. The import form stays mounted.
        choosingFile = false
        guard let result else {
            information = "已取消文件选择，可重新选择或直接粘贴 JSON。"
            return
        }
        do {
            let document = try result.get()
            let incoming = try ScheduleImportDecoder.decode(document.data)
            try showPreview(incoming, source: document.name)
        } catch {
            showError(error)
        }
    }

    private func validateText() {
        do {
            let incoming = try ScheduleImportDecoder.decode(jsonText)
            try showPreview(incoming, source: "粘贴的 JSON")
        } catch {
            showError(error)
        }
    }

    private func showPreview(_ data: NLData, source: String) throws {
        guard let term = data.activeSemester else {
            throw NLFailure("课表缺少有效学期")
        }
        let conflicts = ScheduleEngine.conflicts(data, semester: term).count
        preview = ValidatedSchedule(data: data, semester: term, source: source, conflicts: conflicts)
        replace = false
        errorMessage = nil
        information = nil
    }

    private func showError(_ error: Error) {
        errorMessage = error.localizedDescription
        information = nil
    }

    private func confirmImport() {
        if needsReplacement {
            if replace { confirmReplacement = true }
        } else {
            runImport()
        }
    }

    private func runImport() {
        guard let preview else { return }
        do {
            try store.importSchedule(preview.data, replaceSameTerm: replace)
            onImported(preview.semester, preview.data.courses.count)
            dismiss()
        } catch {
            // Report transaction errors in the same form, not in an alert
            // attached to the underlying tab or another presentation.
            showError(error)
        }
    }
}

private struct ScheduleImportCourseRow: View {
    let course: Course

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 3)
                .fill(Color(hex: course.color))
                .frame(width: 4, height: 38)
            VStack(alignment: .leading, spacing: 5) {
                Text(course.name).font(.headline)
                Text("\(NLFormat.weekdays[course.weekday - 1]) · 第 \(course.startPeriod)–\(course.endPeriod) 节 · \(course.weeks.count) 周")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                let detail = [course.teacher, course.location].filter { !$0.isEmpty }.joined(separator: " · ")
                if !detail.isEmpty {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 3)
    }
}

/// A native document picker in copy mode. Reading occurs in the delegate callback
/// while the selected URL is still valid. A single result is delivered to the form.
private struct ScheduleDocumentPicker: UIViewControllerRepresentable {
    let onResult: (Result<PickedScheduleDocument, Error>?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onResult: onResult)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        // .data includes providers that label JSON with a generic file type.
        // Content is validated by ScheduleImportDecoder, not by the extension.
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: [.json, .plainText, .data],
            asCopy: true
        )
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let onResult: (Result<PickedScheduleDocument, Error>?) -> Void
        private var completed = false

        init(onResult: @escaping (Result<PickedScheduleDocument, Error>?) -> Void) {
            self.onResult = onResult
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else {
                finish(.failure(NLFailure("文件选择器未返回文件，请重新选择")))
                return
            }
            do {
                let data = try FileAccess.read(url, limit: ScheduleImportDecoder.maxBytes)
                finish(.success(PickedScheduleDocument(name: url.lastPathComponent, data: data)))
            } catch {
                finish(.failure(NLFailure("读取文件失败：\(error.localizedDescription)")))
            }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            finish(nil)
        }

        private func finish(_ result: Result<PickedScheduleDocument, Error>?) {
            guard !completed else { return }
            completed = true
            onResult(result)
        }
    }
}
