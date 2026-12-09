# Changelog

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
