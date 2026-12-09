# nailong 课表 JSON v1

- `schemaVersion`：整数 1。
- `semester`：`name`、`startDate`、`endDate` 必需，`holidays` 可选。
- `periods`：必需，1–24 项，连续编号、时段有序且不重叠。格式 HH:mm。
- `courses`：必需数组，允许空；每个 `id` 为文件内唯一非空字符串。`name`, `weekday`, `startPeriod`, `endPeriod`, `weeks` 必需。`teacher`, `location`, `color`, `notes` 可省略。
- `changes`：可选数组；`courseId`, `originalDate`, `cancelled` 必需。未取消时 `newDate`、节次、地点省略即沿用原值。调课目标须在学期内；`originalDate` 必须匹配原课程重复规则。
- `extraLessons`：可选数组，每项包含 `courseId`、`date`、`startPeriod`、`endPeriod`；`location` 可省略。额外加课不会取消或替换任何普通课次，无须原始日期。
- 课程可设置 `extraOnly: true`，此时 `weeks` 必须为空，通过 `extraLessons` 定义实际课次。`extraOnly` 缺省为 false。
- 课程星期 1–7（周一到周日），周次从 1 开始；最大 54 教学周。
- 日期必须为真实的公历 YYYY-MM-DD。第一周以开始日期所在的周一为基准，学期范围包含开始和结束日期；学期之外不生成课程。
- 上下课时间按设备当前时区的学校墙钟时间计算。切换时区后重新打开 App，会刷新提醒、日历和小组件；课程计划本身不改变时分。
- 停课日期抑制普通课程；显式调课及独立加课可安排在学期内的停课日。
- 同日时间重叠的课程会提示，不阻止导入。课程冲突报告最多 100 项。
- 课程 ID 在导入时转换为本地 UUID；重复导入同一学期默认拒绝，除非主动选择替换。
- 文件上限 5 MB、1000 条课程、2000 条调整。未知额外字段不会被 Swift 解码器使用；建议严格依照提供的 JSON Schema。
- 课表 JSON 与完整备份 JSON 是两种格式：课表只含学期、节次、课程、调整、额外加课；笔记和个人日程需使用完整备份。

## 示例与校验

- `course-template.json`：3 条虚构示例课程，包含单周、双周、调课、停课。
- `course-template-with-extras.json`：包含关联已有课程的额外加课，以及独立一次性课程示例。
- `course-template-empty.json`：空白课程数组，可作为新课表骨架。
- `course-schema.json`：JSON Schema Draft 2020-12。跨字段关系由 Swift `NLValidate` 校验。
- `AI-CONVERSION-PROMPT.md`：可直接交给 AI 的转换规则。

在工程根目录运行 `bash Scripts/test-domain.sh` 会用真实 Swift 解码和课程计算逻辑验证模板。
