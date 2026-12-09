# nailong 1.0.0 Build 2 · JSON 导入修复

## 更新方式

完整版：解压 `nailong-v1.0.0-source-importfix.zip`，把其中 `nailong-v1.0.0` 文件夹内部内容覆盖现有仓库根目录，保留仓库 `.git`。

增量包：解压 `nailong-v1.0.0-importfix-patch.zip` 到已有项目根目录，按相同路径覆盖，并加入新文件 `App/Features/Courses/ScheduleImportView.swift`。应以此前包含 WeekGrid 编译修复的 buildfix1 为基线。不要把 ZIP 作为单个文件上传到仓库；必须提交解压后的源文件。

从新的提交触发 GitHub Actions。不要重跑旧提交的失败构建。下载安装新生成的 IPA，使用原 Apple ID 和相同的应用标识重新签名。更新前建议导出完整备份，不要先卸载旧 App。

版本仍为 1.0.0，构建号调整为 2，Bundle ID、App Group、数据格式、iOS 16.0 最低版本与 Xcode 27.2 构建环境不变。

## 新版导入方式

1. 课程 → 左上角菜单 → 导入 JSON 课表。
2. “选择 JSON 文件”，或者复制 AI 生成的 JSON 并在“复制粘贴 JSON”区域粘贴。
3. 文件选取成功后自动校验；文本方式点击“验证并预览”。
4. 检查学期、节次、课程数和教师。选择“确认导入”保存。
5. 若已存在同名、同起止日期的学期，须打开替换选项并再次确认。
6. 成功后回到周课表，并显示成功提示。

允许标准 JSON、包含 JSON 的文本文件以及完整单组 Markdown JSON 代码围栏。拒绝额外说明、非法格式、数据关系错误和超过 5 MB 的课表。课程数据仍使用 schemaVersion 1，旧模板继续可用。

## 已验证范围

62 项跨平台 Swift 域模型断言和 18 个 Swift 文件语法检查通过。用户原课表单独通过解析验证。尚无 macOS/Apple SDK 或 iPhone 真机，不能确认新的 UIKit 文件选择器在实际设备上已通过测试。需重新执行 CI 和真机验收清单。
