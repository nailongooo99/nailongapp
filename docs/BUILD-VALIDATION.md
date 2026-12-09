# 本次交付验证记录

- Swift 语法解析：17 个 .swift 文件全部成功（Linux `swiftc -frontend -parse`）。
- 可跨平台的课程/JSON/备份/隐私模型：PASS: 43 schedule, import, backup and privacy assertions.
- 示例与空白模板通过 JSON Schema 校验。
- XcodeGen 两种工程定义、GitHub Actions YAML 和 Info.plist 已进行解析验证。
- **未执行**：XcodeGen 实际生成 Xcode 工程、iPhoneOS SDK 类型检查、完整 Xcode 构建、IPA 自签、真机测试。Linux 不提供这些 Apple 平台工具。CI 配置为 Xcode 27.2，须由 GitHub Actions 实际运行后确认。
- 所有系统权限、扩展签名与刷新行为均需真机验收。参见 DEVICE-TEST-CHECKLIST.md。

## 2026-12-09 · buildfix1

Both original GitHub Actions jobs reached Xcode 27.2 / iPhoneOS 27.2
and failed at `App/Features/Courses/CoursesView.swift:288:65`:
`the compiler is unable to type-check this expression in reasonable time`.

The original WeekGrid is now split into smaller SwiftUI views. Course placement,
overlap calculations and fixed CGFloat dimensions are calculated outside the
ViewBuilder. The deeply nested overlay chain has been replaced with a simple
card ZStack. WeekGrid's public initializer, course selection, grid dimensions
and PNG exporter remain compatible.

No version, deployment target, signing configuration, storage format or
GitHub Actions workflow was changed. The domain test suite and syntax parsing
were rerun successfully. Apple SDK type checking, full/lite IPA creation and
device acceptance are still pending a new GitHub Actions run.


## JSON import repair — 1.0.0 (build 2)

Inspected the previous course view: its fileImporter callback immediately assigned the state for another modal sheet. This is a likely presentation race, but its exact role on the user's device is not independently confirmed.

Replaced it with a dedicated SwiftUI import form, UIKit UIDocumentPickerViewController in copy mode, an inline preview and inline errors. Added native PasteButton and a TextEditor. Both sources call ScheduleImportDecoder and the existing validated transactional persistence API. The previous WeekGrid build repair is retained.

Verification:
- 62 cross-platform Swift domain assertions passed (including file vs paste, fenced JSON, Unicode BOM, malformed/oversized input and invalid schema).
- 18 Swift source files passed syntax parsing.
- The user's previously generated timetable was separately parsed: 19 course records, 8 periods. The private timetable is not bundled with the project.
- Not verified: actual Xcode 27.2 Apple SDK build, device document-picker presentation, clipboard interaction and IPA re-signing. Use a fresh GitHub Actions run and device acceptance tests.
