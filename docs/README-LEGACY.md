# 历史说明（重构前版本，仅供参考）

以下内容描述旧版本，不代表当前功能、数据库结构或测试结果。以根目录 README 为准。

# nailong · 1.0.0

**让学习与生活，井然有序。**

开发者：@nailong

个人原生 iOS 课表、日程与笔记管理应用。五个主页面：主页、课程、日程、笔记、设置。采用 SwiftUI、UIKit 原生编辑器、Core Data、EventKit、UserNotifications、ActivityKit、WidgetKit、App Intents、LocalAuthentication、Keychain；无第三方运行时 SDK、登录、广告、服务器或网络请求。首次启动为空白数据，不会将模板示例课程自动写入用户数据。

## 技术基线

| 项目 | 配置 |
| --- | --- |
| 版本 | 1.0.0 (build 4) |
| Xcode / iPhoneOS SDK | 27.2 / 27.2 |
| Deployment Target | iOS 16.0 |
| Swift | 使用 Xcode 27.2 编译器，Swift 5 语言兼容模式 |
| UI | 原生 SwiftUI；iOS 26+ 系统自动提供新导航材质，不在旧系统伪造 Liquid Glass |
| 数据库 | Core Data SQLite，版本化 Codable 快照，事务提交 |
| 工程生成 | XcodeGen（project.yml / project-lite.yml） |
| 默认 Bundle ID | app.nailong.personal（可修改） |
| App Group | group.app.nailong.personal（可修改、签名工具必须匹配） |

**验证范围**：源码已在 Linux Swift 环境完成域模型测试及 Swift 语法解析；当前没有 Apple SDK / macOS / 真机，不能声明 Xcode 构建、IPA 安装、所有 Apple 框架行为已验证。GitHub Actions 是实际 Apple SDK 编译与打包验收环节。请按 `docs/DEVICE-TEST-CHECKLIST.md` 完成真机测试后再把它当作稳定正式版本使用。

## 1. 不需要 Mac：GitHub Actions 构建

1. 将 ZIP 解压。创建一个空 GitHub 仓库，把 `nailong-v1.0.0` 内部**所有文件和目录（含隐藏的 `.github`、`.gitignore`）**上传到仓库根目录。根目录应当直接包含 `project.yml` 和 `.github/workflows/build-ipa.yml`，不要把整个项目目录再套一层。
2. 在仓库 Actions 标签页启用工作流 `nailong · Build iOS IPA`；点击 `Run workflow`。推送 main/master 或 PR 也会自动触发。
3. 工作流指定官方 `xcode-27` Runner、`/Applications/Xcode_27.2.app`、iOS 27.2 SDK。先安装 XcodeGen、运行域模型测试，再分别生成 Full 和 Lite 两种工程并编译设备架构。
4. 成功后在该次 Run 的 Artifacts 下载对应的 ZIP，解压得到：
   - `nailong-v1.0.0-full-unsigned.ipa`：主 App + Widget Extension（小组件、实时活动）+ Share Extension（系统分享接收）。
   - `nailong-v1.0.0-lite-unsigned.ipa`：只有主 App，不需要 App Groups，无小组件、实时活动及独立分享扩展；支持应用内导入和系统文档打开。
   - 对应 `.sha256` 校验文件。
5. 使用本人 Apple ID 和支持自签的工具进行签名安装。下载的 IPA **尚未签名，不能直接安装**。不要把 Apple ID 密码、证书私钥或设备资料上传到公开仓库。
6. 推送 `v1.0.0` 标签可自动将两种 IPA 及校验值发布到 GitHub Release。GitHub 账户额度与 Runner 可用性由平台决定。镜像更新后若 Xcode 27.2 被移除，CI 会明确失败而不是默默改用另一个 SDK。

### 本地 Mac 开发（可选）

```bash
brew install xcodegen
sudo xcode-select -s /Applications/Xcode_27.2.app/Contents/Developer
bash Scripts/test-domain.sh
xcodegen generate --spec project.yml
open nailong.xcodeproj
```

为真机签名：在 Xcode 中选中主 App、Widget 和 Share target，在 Signing & Capabilities 中配置本人 Team、唯一 Bundle ID 与同一个可用的 App Group。Lite：`xcodegen generate --spec project-lite.yml`。本地无签名 IPA：`bash Scripts/build-ipa.sh full` 或 `bash Scripts/build-ipa.sh lite`。

### 免费自签与扩展

Full 版仅在签名工具保留并正确签名 `.appex`、且实际 App Group entitlement 有效并与 `NailongAppGroup` Info.plist 配置一致时，小组件和分享扩展才能读写各自所需的共享数据。不同工具会重写 Bundle ID 或 App Group；必要时在 `project.yml` 和 `project-lite.yml` 的 `NAILONG_BUNDLE_ID` / `NAILONG_APP_GROUP` 中配置实际值并重新生成工程。不要认为 GitHub 编译成功就等于扩展成功安装。若系统扩展无法签名，先安装 Lite 验证课程、笔记、备份、通知及日历。Lite 不会显示假的组件数据。

免费 Personal Team 通常需要每 7 天续签，并存在 App ID / 设备限制。具体取决于 Apple 政策及安装工具。续签、切换 Full/Lite 或修改 Bundle ID 前先导出备份。两个 IPA 默认使用相同 Bundle ID，作为同一个 App 的两个版本，不是用于同时安装的两个 App。

## 2. 功能

### 主页
当前日期、教学周、下一节课、上下课倒计时、今日课程、已结束进度、个人日程/作业/考试/待办、快捷新增课程、日程和笔记。

### 课程
周课表、月历、课程列表。周课表根据周末是否有课自动显示五天或七天，也可固定七天；支持自适应节次高度、当前时间线、同名课程稳定配色、左右滑动换周、横屏紧凑布局和长按快捷菜单。主题可自定义字体、字号、密度、背景、课程配色和卡片样式。课程支持名称、教师、教室、颜色、备注、星期、跨节次、任意周次、单双周、学期与节假日、调课、停课、额外加课和冲突检查。调课修改已有课次；独立加课使用 ExtraLesson，可关联已有课程，也可创建仅有一次性课次的课程，不要求存在原始课次。个人事项支持起止时间、全天、多日、完成状态。导出当前学期课表 JSON、CSV、ICS、周课表 PNG。

JSON 导入在课程页左上角菜单；同一导入页支持原生文件选择和直接粘贴纯 JSON / 单个 Markdown JSON 代码块，校验与预览均在页面内完成。内置可下载的 `course-template.json`，提供验证预览、默认新建学期、可选确认替换同名同日期学期。替换会解除旧课程与笔记的关联，不删除笔记。完整备份请在替换前导出。`docs/course-schema.json` 与 `docs/AI-CONVERSION-PROMPT.md` 可用于 AI 将截图/表格转为 JSON。

### 日程（Apple 日历）
位于「课程」与「笔记」之间。通过 EventKit 读取并管理 iPhone 系统日历中的个人日程：月历 / 列表两种视图、按日查看、新建、编辑、删除；支持全天、多日、地点、网址、备注、提醒、重复（每天 / 每周 / 每两周 / 每月 / 每年）、切换所属日历；重复日程可选择“仅此日程”或“此日程及以后”。可在左上角筛选要显示的日历（支持逐个隐藏、全选及全不选，保存筛选偏好），并可一键在系统「日历」App 中打开。系统日历的改动（包括在其他设备或 App 中的改动）会实时刷新。

- 需要「完全访问」日历权限（iOS 17+ 为 Full Access，iOS 16 为传统授权）；未授权、被拒绝、仅添加、受限制分别显示对应的引导。
- 订阅日历、他人共享的只读日历，以及 nailong 自己单向同步出去的课程事件，在日程页是只读的，并说明原因，避免改动被下一次同步覆盖。
- 主页会在已授权时显示「今日日程（Apple 日历）」，不会在未授权时主动弹出权限请求。
- 「课程」页中的作业 / 考试 / 待办仍保存在 nailong 内，称为「学习事项」；系统日程与学习事项互不混淆。

### 笔记
原生 UITextView Markdown 编辑器，支持编辑、实时预览与阅读模式；格式按钮在光标位置插入或包裹所选文本。支持标题、强调、列表、可勾选任务、表格、围栏代码块、引用、常用数学公式（分数、根式、上下标、常见符号），以及正文内嵌图片和本地附件链接。数学渲染为原生轻量子集，并非完整 TeX 引擎；实时预览不是完整所见即所得排版器。

自动保存前写入独立的原子恢复草稿，成功提交后清理；写入失败保留草稿及原有数据库记录。重新打开可恢复未保存内容。版本历史最多保留 30 条标题、正文与标签快照，附件文件不在每个版本中复制。可建立稳定 UUID 笔记链接，自动计算反向链接并跳转。支持文件夹、标签、搜索、置顶、收藏、课程关联、回收站、Quick Look 和附件导出；单个附件最大 15 MB。PDF 导出保留原有文本版，不等同于富排版 PDF；完整备份包括附件。

### 设置
学期管理、节数与时间、课表主题、停课/调课/独立加课、Apple 日历同步、课程提醒、实时活动、小组件隐私、外观、Face ID / Touch ID / 独立密码多方式应用锁、备份与恢复、分享收件箱、存储管理、关于软件（开发者 @nailong）。

### 系统集成
- **本地通知**：UserNotifications；用户授权后安排最近 60 条未来提醒，打开 App 或修改日程时重新安排。没有 Apple 日历权限也能工作。后台无常驻计时或无限续排；长期不打开 App，远期未注册通知不会自己生成。勿同时依赖系统日历提醒导致重复提醒。
- **Apple 日历**：EventKit 单向同步当前学期及个人事项；iOS16 旧授权，iOS17+ full access。创建独立 `nailong 课程与日程` 日历（默认可写源，或本地/CalDAV 源）；使用稳定 occurrence ID 和 URL 标记更新/删除。只处理本机已关联的专用日历中带标记的事件。首次同步不扫描或接管旧安装的日历。关闭时可保留事件或删除受管理事件。无双向同步。
- **实时活动**：Full，iOS16.1+；使用系统计时视图，支持锁屏和支持硬件的灵动岛。iOS26+ 可预约下一节课，在前台请求后由系统按时启动；旧系统打开 App 后手动或进入提醒时间窗时启动。iOS17+ 结束活动按钮。支持上下课、课间、专注、考试、自习倒计时；手动计时可在主页新建，已有关联考试可启动剩余时间计时。计时起止时间持久化，恢复前台时重新核算。只保留适用活动，换课/修改时清理失效活动。系统限制活动数量及 8 小时生命周期；没有 APNs，课程结束时若 App 未运行不能保证立即结束或切换状态，系统计时归零，重新打开 App 清理。不能保证长期自动链式启动全天各节活动。
- **小组件**：Full，WidgetKit 预生成时间线，主屏小/中/大、锁屏 circular/rectangular/inline，学期进度。共享课程快照覆盖约 15 天并在 App 打开/修改时发布；系统刷新不等于每秒读取数据库。iOS17+ 中、大号小组件可互动切换地点显示。隐私开关优先于互动展示。点击课程或笔记按钮进入主 App。
- **快捷指令**：App Intents 提供查询下一节课、今日课表、添加作业、创建笔记、启动专注、查询近期考试六个操作，保留原有三个页面跳转。启用应用锁后，受保护数据操作须在 App 已解锁且处于前台时执行，防止绕过应用锁。iOS17+ Widget Button 和 Live Activity Intent 按版本门控。

- **分享接收**：Full 支持系统分享菜单中的 nailong 扩展，将外部文件或文本暂存到共享收件箱；返回主 App 后用户选择校验并恢复备份、导入课表、保存笔记/附件或删除。不会自动覆盖数据。Lite 支持系统文档打开与应用内文件导入。分享扩展不能保证自动启动主 App，需手动返回主 App。

- **应用锁**：可任选一项或多项作为可替代的解锁方式，独立密码验证器存储在本机 Keychain，采用 PBKDF2-HMAC-SHA256、随机盐和失败重试限制。Face ID 与 Touch ID 是否可用取决于设备硬件及系统设置，组合设置并不意味着手机同时具有两种传感器。忘记独立密码时，仅能使用仍可用的已配置方式；请提前备份。旧版系统设备解锁设置可迁移。应用锁不额外加密数据库和导出的备份。

## 3. 兼容与范围

| 系统 | 适配 |
| --- | --- |
| iOS 16.0 | 核心业务、Core Data、通知、日历、主屏/锁屏 Widget、App Intents；不启动 ActivityKit |
| iOS 16.1–16.x | 本地实时活动；兼容 16.1 和 16.2 两种 Activity API |
| iOS 17–18 | 新 EventKit 权限、交互按钮、Widget containerBackground |
| iOS 26–27.x | 原生系统新外观及 ActivityKit 预约 API（iOS26 起） |

SDK 27.2 不要求设备系统必须是 27.2，最低部署目标 16.0；以上是按 API availability 编写的兼容设计，仍需 CI / 真机确认。低版本和不同硬件上的实际界面由系统决定。

按约定的 1.0 范围，**未包含独立 watchOS App、Bark、云端账号、服务器推送、跨设备数据库同步、TestFlight 和 APNs**。Apple 日历可借助用户的系统日历账户同步至其他设备；系统支持时也可能将 iPhone Live Activities 展示到 Apple Watch 智能叠放。这不等同于独立手表 App。

## 4. 数据与隐私

使用程序化 Core Data 模型 `NailongSnapshot`，将具有关联 ID 的版本化业务数据编码为一个 SQLite 管理快照；校验完成再原子保存。不是每个表独立的 Core Data 实体；适合个人小规模离线数据。单个快照限制 150 MB（包含 Base64 附件）；较大文档建议保存在 Files。以 `BackupFile.schemaVersion = 1` 作为数据迁移入口，未知版本拒绝恢复。启动发现数据库错误时禁止写入并允许重试，不自动抹除。

导出为版本化 JSON，包含全学期、课程、调课、独立加课、个人日程、笔记及版本历史、附件、文件夹及设置。合并按 UUID 去重并保留本地同 ID 记录；替换恢复保留本机应用锁偏好、关闭日历自动同步。两种恢复都会在本机文稿目录创建原数据安全备份，验证失败则不写入。文稿目录可在 Files 中访问。备份未额外加密；应用锁仅限制 App UI，不是数据库加密，应用锁启用时隐藏受保护的小组件内容及实时活动标题；已经发出的通知、已同步的日历和已导出文件不受应用锁控制。

无真实用户数据或密钥随源码分发。App Icon 为内置原创几何学士帽图标。项目未指定实际仓库地址，关于页不放虚假的仓库或隐私政策链接。

## 5. 项目布局

```text
.github/workflows/build-ipa.yml    GitHub Actions
project.yml                      Full 工程定义
project-lite.yml                 Lite 工程定义
App/App/                         App、路由、通知回调和应用锁
App/Core/                        Core Data、Store、UI 与导出组件
App/Features/                    Home / Courses / Calendar / Notes / Settings
App/Services/                    系统通知、EventKit、ActivityKit、导出、快捷指令
Shared/                          Codable 数据模型、课程引擎、Widget 数据及 Intent
Widgets/                         Widget Extension 与 Live Activities
ShareExtension/                  系统分享扩展
Config/                          Info.plist、App Groups entitlements
App/Resources/                   App 图标、隐私清单、内置课表模板
Scripts/                         构建 IPA 与测试
Tests/                           可跨平台运行的 Swift 域模型测试
docs/                            模板、Schema、AI 转换提示、真机清单
```

XcodeGen 会从工程定义生成 `.xcodeproj`，因此源码包不包含构建机生成的工程、DerivedData、证书或 IPA。

## 6. 测试和版本

运行 `bash Scripts/test-domain.sh`，运行 105 项断言，覆盖课表日期、单双周、跨节次、调课/停课/额外加课、冲突、JSON 解析/校验/往返、旧数据迁移、稳定配色、笔记关联/格式插入、版本历史、备份、计时器和小组件隐私。另需在 Apple 环境运行编译和 `docs/DEVICE-TEST-CHECKLIST.md` 中的验收。发现 CI 报错时先查看 `Select Xcode 27.2 SDK (strict)`、`Test schedule and JSON domain engine`、`Build unsigned IPA` 的详细日志。

Apple / GitHub 官方参考：
- https://developer.apple.com/documentation/xcode-release-notes/xcode-27_2-release-notes
- https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md
- https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities
- https://developer.apple.com/documentation/widgetkit/keeping-a-widget-up-to-date
- https://developer.apple.com/documentation/eventkit
