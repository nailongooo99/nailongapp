# 构建与验证记录

版本：1.0.0 (build 5) 源码候选版

| 检查 | 本次结果 |
| --- | --- |
| Swift 领域测试 | 122 项断言全部通过 |
| Swift 逐文件语法解析 | 45 个 Swift 文件通过（不等同于 Apple SDK 类型检查） |
| Shell 脚本语法 | 4 个脚本通过 `bash -n` |
| macOS Core Data SQLite 集成测试 | 已新增 `Scripts/test-persistence.sh` 并接入两个 CI 工作流；本机未执行 |
| iOS SDK 27.2 完整编译、链接 | 未执行 |
| Full/Lite IPA 实际打包 | 未执行 |
| Apple 证书签名与设备安装 | 未执行 |
| iOS 16、27 真机功能、性能与迁移 | 未执行 |

本次运行环境为 Linux，可用 Swift，但不含 macOS、Xcode、Apple SDK、实体 iPhone 和 Apple 签名证书。不能把语法通过或领域测试通过当成成功的 iOS 编译。使用 GitHub Actions 运行 `build-ipa.yml` 或 `build-signed-ipa.yml` 进行 Apple 环境检查。两条流程均严格要求 SDK 27.2。

旧数据迁移、附件引用保留及保存语义的进一步验证由 macOS 集成测试和真机测试承担。运行失败时应以 GitHub Actions 的具体编译/测试日志进行修正，不应跳过失败步骤或降低 SDK 检查来伪造成功。
