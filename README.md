# nailong 1.0.0 · Native iOS

个人课程、日程、任务、笔记和专注工作空间。基于原项目重构，保留原有课表 JSON 导入格式和原生界面基础。

**交付状态：源码候选版（build 5），尚未完成 Apple SDK 编译及真机验收。**
本次在 Linux 上执行 Swift 领域测试；Xcode 编译、Core Data 集成测试、签名和安装需在 macOS / GitHub Actions 执行。不要将源码候选版直接视为已经通过发行验收的版本。

## 技术规格

- Xcode 27.2 / iPhoneOS SDK 27.2，最低 iOS 16.0；目标兼容 iOS 16 至 27。
- SwiftUI、UIKit、Core Data、EventKit、App Intents、WidgetKit、ActivityKit、Core Spotlight、Vision、PDFKit、PencilKit、AVFoundation。
- Swift 6.4 工具链、Swift 5 语言兼容模式，保留旧项目的并发兼容设置。
- iOS 27 SDK 构建不意味着所有新 API 都可在 iOS 16 运行：使用可用性条件与回退路径。
- XcodeGen 只用于生成工程，应用不依赖第三方运行时 SDK。
- 默认 Bundle ID：`app.nailong.personal`；App Group：`group.app.nailong.personal`。自签名时必须换成自己有权使用的标识（或沿用自己的已注册旧标识）。

## 快速构建：GitHub Actions

1. 解压源码，将 `nailong-v1.0.0` 文件夹内的所有文件放在 GitHub 仓库根目录。**不要漏掉 `.github` 隐藏目录**。
2. 推送至 `main` 或 `master`，或进入 Actions 手动运行 `nailong · Build iOS IPA`。
3. 工作流选择 `xcode-27` runner，严格检查 Xcode 27.2 / SDK 27.2；执行领域测试和 macOS Core Data 集成测试，再构建 Full 和 Lite。
4. 在成功运行的 Artifacts 中下载 IPA 和 SHA-256 校验文件。
5. 无签名 IPA 不可以直接安装到正常 iPhone，需要合法签名。Full 需要主应用、Widget、Share Extension 及一致的 App Group 授权。Lite 不含两个扩展，适用于无法配置 App Group 的签名方式。
6. 如果需要自动发布无签名 IPA 到 GitHub Releases，请在测试通过后推送 `v1.0.0` 标签。

### 自动构建已签名 Ad Hoc IPA

在 GitHub 仓库 Settings → Secrets and variables → Actions 设置：

| 类型 | 名称 | 内容 |
| --- | --- | --- |
| Secret | `APPLE_TEAM_ID` | Apple Developer Team ID |
| Secret | `APPLE_CERTIFICATE_BASE64` | Apple Distribution 证书与私钥的 `.p12` 文件 Base64 |
| Secret | `APPLE_CERTIFICATE_PASSWORD` | `.p12` 的导出密码 |
| Secret | `APPLE_APP_PROFILE_BASE64` | 主应用 Ad Hoc provisioning profile 的 Base64 |
| Secret | `APPLE_WIDGET_PROFILE_BASE64` | Widget 扩展 Ad Hoc profile（Full 必需） |
| Secret | `APPLE_SHARE_PROFILE_BASE64` | Share 扩展 Ad Hoc profile（Full 必需） |
| Variable | `NAILONG_BUNDLE_ID` | 自己注册的主应用 Bundle ID |
| Variable | `NAILONG_APP_GROUP` | 自己注册的 App Group ID（Lite 可填占位值） |

在 macOS 上，可用 `base64 -i 文件路径 | pbcopy` 获取单行 Base64。不要将证书、私钥或描述文件提交至 Git 仓库。

先在 Apple Developer 后台注册待安装设备的 UDID，创建对应 Bundle ID、证书及描述文件；Full 的扩展标识分别为主标识加 `.widgets` 和 `.share`。三个 profile 应允许同一个 App Group，且都包含目标设备。然后手动运行 `nailong · Signed IPA (Ad Hoc)`，选择 Full/Lite 并确认已设置证书。

签名工作流生成的 IPA 仅适用于描述文件允许的设备，并不是不限设备的安装包。Full 与 Lite 默认使用相同主应用标识，不能同时安装。升级旧版本时需保持原签名身份和 Bundle ID；如不确定，请先导出备份。签名流程尚未以真实证书执行验证。

### 在自己的 Mac 本地构建

```bash
brew install xcodegen
xcodebuild -version
xcrun --sdk iphoneos --show-sdk-version
bash Scripts/test-domain.sh
bash Scripts/test-persistence.sh
bash Scripts/build-ipa.sh full
bash Scripts/build-ipa.sh lite
```

也可以 `xcodegen generate --spec project.yml` 后打开生成的 `nailong.xcodeproj`。Lite 工程使用 `project-lite.yml`。生成的 Xcode 工程不必提交；YAML 工程定义、源文件及构建脚本即为完整构建输入。

## 本次重构内容与边界

| 模块 | 当前源码实现 |
| --- | --- |
| 数据库 | 旧 `NailongSnapshot` 只读迁移，新的 SQLite 独立实体/记录，附件外置，笔记后台增量保存、数据库分页查询 |
| 课程 | 独立课程主档、课次规则、课程工作空间，按学期与课程名归组，重导入保留匹配身份 |
| 任务 | 标题、截止时间、计划、优先级、状态、一级子任务、重复、关联课程/笔记/考试、项目名称、多提醒、文件/网页 |
| 考试 | 独立考试记录，关联课程、成绩、时间 |
| 日程 | 本地日程不依赖 Apple Calendar 授权，保留系统日历入口 |
| 专注 | 保存停止、完成和替换的历史时长；精确结束当前计时对应的实时活动 |
| 笔记 | 多级文件夹、大纲、标题跳转、查找替换、正文撤销重做、历史与草稿比较、附件恢复 |
| 多媒体 | Vision OCR、PDFKit 阅读/文字高亮、PencilKit 手写、前台录音、基础语法高亮和网页链接收藏 |
| 附件 | 沙盒独立文件，单文件上限 100 MB；全局浏览、预览、导出；历史引用保留 |
| 导航 | 今天、课程、日程、笔记、更多；中间三个 Tab 可自定义；已结束课程默认折叠 |
| 系统入口 | Spotlight 记录及附件名称索引、Siri/App Intents、操作按钮快捷指令、iOS 18+ 控制中心 |
| 小组件 | 下一节课程、今日安排、学习计时；Full 的小组件可用于支持 StandBy 的系统 |
| 文件分享 | Full 分享扩展接收多个文件/URL，暂存后确认导入 |
| 云盘 | 手动选择 Files/iCloud Drive 目录，生成独立清单与附件备份，其他设备合并或恢复 |

### 必须了解的限制

- 新数据库不是将每个标量字段和全部关系都转换成 Core Data 属性：复杂对象仍以**每条实体记录**的 Codable 载荷存储；应用仍保留兼容的内存数据集合，不是完全按需加载架构。笔记列表支持数据库条件、分页与排序。
- 旧 SQLite 保留以便诊断；未被引用的外置附件暂不自动垃圾回收，因此存储可能增长。历史中此前未保存的附件无法凭空恢复。
- Apple 提醒事项为手动单向导出/更新，不是双向实时同步。重复任务在前一任务完成后创建下次记录；项目关联为文本字段。
- 课程重导入采用自动匹配，不提供完整人工逐项差异解决器。对于名称相同但实际不同的课程，请检查分组和关联。
- 笔记撤销重做针对正文；版本比较为基础文本比较，不是完整的协同编辑差异合并。PDF 支持文字高亮而非全部批注类型；录音为前台录音；网页收藏是 URL 而非离线网页归档。
- Spotlight 搜索附件会定位其所属笔记或任务。锁定或关闭搜索时会请求移除索引；系统索引更新是异步的。
- iCloud Drive 采用手动备份与导入，不是跨设备实时双向同步。合并时同 ID 冲突保留本机记录；不直接同步 SQLite，以避免文件级写入冲突。云盘备份请自行保护隐私。
- 新功能的 Apple API 类型检查、运行时行为、签名、iOS 16/27 真机兼容性尚待验证。

## 升级与数据安全

1. 升级前使用旧版导出 JSON 备份，妥善保存；不要先卸载旧版。
2. 使用与原版相同的应用标识和兼容签名安装。
3. 首次启动会读取旧数据库并尝试迁移到 `nailong-v2.sqlite`；不应删除旧数据库。迁移完成后检查课程分组、笔记、附件、任务、考试。
4. 打开 设置 → 学校时区，选择学校所在地。默认初始化为设备所在时区。
5. 在设置中使用文件夹备份，选中 iCloud Drive 中的目录并创建备份。另一台设备选择同一备份进行合并或恢复；覆盖前注意备份提示。

## 系统版本说明

- iOS 16：基础应用、Core Data、笔记编辑、任务、App Intents、普通小组件等。
- iOS 16.1+：在设备及权限支持时使用实时活动。
- iOS 17+：支持 StandBy 的系统可选择小组件；操作按钮需支持该硬件并在系统设置中绑定快捷指令。
- iOS 18+：Full 提供快速新建笔记、打开专注、今日课表控制入口。
- iOS 26+ / 27：在 API 可用时使用原项目新系统能力；仍保留旧系统兼容路径。

## 目录与文档

- `App/`：应用、功能界面、数据持久化及系统服务。
- `Shared/`：共享模型、课程规则、任务、附件、App Intents 等。
- `Widgets/`、`ShareExtension/`：Full 原生系统扩展。
- `Config/`：Info.plist、entitlements、隐私声明。
- `Tests/`：Swift 领域测试、macOS Core Data 集成测试。
- `Scripts/`、`.github/workflows/`：测试、打包与签名。
- `docs/BUILD-VALIDATION.md`：本次真实验证情况。
- `docs/DEVICE-TEST-CHECKLIST.md`：发行前设备验收清单。
- `docs/JSON-FORMAT.md`：原有课表导入格式。
- `docs/README-LEGACY.md`：重构前的历史说明。

**发布建议：先成功运行 Full/Lite Actions，再按清单在最低系统及最新系统上进行真机验收，特别是旧库迁移、签名和 App Group 功能。**
