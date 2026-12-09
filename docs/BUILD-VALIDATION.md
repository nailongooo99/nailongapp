# 构建与验证记录

- 版本：1.0.0 (build 4)
- 编译目标：Xcode 27.2 / iPhoneOS SDK 27.2，iOS 16.0 deployment target，Swift 5 语言兼容模式。
- 已执行：Linux Swift 领域测试，105 项断言通过；新额外加课模板已通过实际 Swift 导入验证。
- 当前环境没有 macOS、Xcode、Apple SDK、签名证书和实体 iPhone。不能在此完成 Apple API 类型检查、链接、IPA 签名、安装或真实系统行为验证。
- 实际 Apple SDK 编译入口：`.github/workflows/build-ipa.yml`。该工作流先确认 Xcode/SDK 27.2，再执行测试、生成工程、编译 Full/Lite、检查目标扩展和部署版本，最后打包无签名 IPA 并上传校验值。
- 无签名 IPA 须以本人的证书和适当描述文件重新签名。Full 的 App、Widget、Share 三个目标需各自有效签名且 App Group 一致。
- 发布前请完成 `DEVICE-TEST-CHECKLIST.md`。

## 最终静态检查

- Swift 语法解析：27/27 通过（不等于 Apple SDK 类型检查）。
- Shell 脚本 `bash -n` 通过。
- 10 份 plist、entitlements、隐私清单可解析；3 份 YAML 可解析。
- 全部课表示例通过 JSON Schema 校验。
