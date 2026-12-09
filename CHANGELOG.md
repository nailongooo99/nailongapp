# Changelog

## 1.0.0 (build 3) — 日程页、课程显示修复与界面优化
- 新增「日程」页（课程与笔记之间）：EventKit 读取、新建、编辑、删除 Apple 日历日程；月历/列表、日历筛选、重复日程范围选择、提醒、重复、全天/多日、网址与备注；权限未授权/拒绝/仅添加/受限的完整引导；监听系统日历变化自动刷新。
- 修复导入课表后课程不显示：周课表/月历首次进入、导入成功、切换学期时自动定位到学期内；日期在学期外时显示提示与“回到学期”；空白周提供“跳到下一次有课的一周”。
- 周课表网格改为自适应屏幕宽度（不再需要横向滚动），重写日期头、今天高亮、课程卡片；PNG 导出沿用固定列宽。
- 所有按钮（含导航栏、菜单、表单、对话框）补充 SF Symbols 图标。
- 主页新增“今日日程（Apple 日历）”卡片与“新建日程”快捷入口；快捷指令新增“查看日程”；URL `nailong://schedule` 打开日程页。
- 统一卡片、分组背景与圆角风格；CI 在缺少 Xcode 27.2 时回退到最新的 Xcode 27.x。
- 新增 `Semester.focusDate` / `ScheduleEngine.nextCourseDate` 及对应域模型断言。
- 构建号 3。Apple SDK 编译与真机验证仍需通过 GitHub Actions 与 `docs/DEVICE-TEST-CHECKLIST.md` 完成。

## 1.0.0 — initial source release
- Four-tab native app, offline Core Data snapshot store.
- Semester/course/timetable and personal schedule management, JSON imports with schema and templates.
- Markdown notes, attachments, folders, tags, trash, text/PDF export.
- Optional EventKit sync, local notifications, ActivityKit and WidgetKit integrations.
- Backup/restore, appearance, application lock.
- Xcode 27.2 Actions pipeline: unsigned full and lite IPAs.
- Domain test harness and device acceptance checklist.

Source delivery; GitHub macOS build and on-device acceptance still required.

### 1.0.0 — buildfix1
- Split WeekGrid into small typed subviews to address the Swift compiler type-check timeout reported in both CI jobs.
- No changes to app version or features. Apple SDK build must be rerun.


### 1.0.0 (build 2) — JSON import repair
- Replace the course page's fileImporter-to-sheet transition with a dedicated import form and UIKit document picker.
- Add direct JSON paste, Markdown fence normalization, shared file/text validation, readable in-page errors and confirmation.
- Show success feedback and navigate to the imported semester after transactional save.
- Preserve the v1 JSON schema, existing data model, previous WeekGrid compiler repair, bundle identifiers, minimum iOS 16.0 and Xcode 27.2 CI.
- 62 portable domain assertions and 18 Swift syntax checks passed. Apple SDK compilation and on-device picker/paste verification remain pending.
