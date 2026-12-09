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
