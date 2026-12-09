# 给 AI 的课表转换提示词

将本目录 `course-template.json` 和 `course-schema.json`，以及你的课表图片、截图、PDF 表格或课程文字一起发给 AI。可直接复制下面的提示词。

---

请把我提供的课表转换为 nailong v1.0 的 JSON 导入格式。

1. 严格使用我附上的 course-template.json / course-schema.json 结构，schemaVersion 必须是数字 1；只输出完整的合法 UTF-8 JSON 文件，不要 Markdown 围栏、注释、尾逗号或额外解释。
2. semester 包含 name、startDate、endDate，日期采用 YYYY-MM-DD。holidays 是明确已知的停课日期；未知时填空数组。第一教学周从 startDate 所在周的周一计算，不能早于 startDate。
3. periods 按从 1 开始的连续 number 排序，start / end 格式 HH:mm，使用 24 小时制。不得交叉、重复或跨午夜。
4. courses 每条代表一个固定星期、连续节次、相同地点与教师的重复课程安排。id 为不同的非空字符串（例如 math-01）；weekday 为 1=周一，2=周二，...，7=周日。
5. startPeriod / endPeriod 均是包含的节次。weeks 必须是整数数组，列出实际开课周数，不使用字符串（例如 "1-16周"）或单/双周文字。
6. 单周仅列奇数周；双周仅列偶数周；同一课程如果不同周次、星期或时间安排不同，请拆为多条且使用唯一 id。
7. teacher、location、notes 未提供时填 ""，color 可按课程设置为 #RRGGBB。不得编造教师、教室、周次、节次、学期日期或节次时间。
8. changes 为单次调课或停课记录。courseId 引用课程 id；originalDate 必须是原始课表确实存在的日期。cancelled 为 true 表示停课；false 时用 newDate、startPeriod、endPeriod、location 指定新安排。没有调整时填 []。
9. 如果学期起止日期、实际开课周次或节次时间表不明确，先向我询问必要信息，而不是自行猜测。
10. 输出前核对同一课程的全部星期和周次，检查节次越界、课程重叠、日期有效性、ID 重复与调课引用。

请以 `nailong-course-import.json` 文件交付。

---

## 导入步骤

nailong → 课程 → 左上角菜单 → 导入 JSON 课表 → 选择文件，或将 AI 生成的 JSON 直接粘贴到文本框并点击“验证并预览” → 检查学期、课程数量及冲突 → 确认导入。

默认新建学期。如勾选替换同名且起止日期一致的学期，旧课程及调整会被替换，笔记保留但关联会解除。请先导出完整备份。


### 独立加课补充规则

如果是移动原有课次，用 `changes`；如果保留原有课次并另外增加一堂课，用 `extraLessons`，不得虚构 originalDate。额外加课没有对应普通课程时，先在 `courses` 建立 `extraOnly: true` 且 `weeks: []` 的课程记录，再在 `extraLessons` 指定日期和节次。参考 `course-template-with-extras.json`。
