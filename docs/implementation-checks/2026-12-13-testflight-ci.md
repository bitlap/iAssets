# TestFlight 构建上传 CI 检查

- 日期：2026-12-13。
- 范围：新增 GitHub Actions 工作流、临时签名和验证脚本；未触发构建上传、未推送 tag、未改 App Store 后台。
- 当前应用版本：3.0.0+55，仅是源码声明；本次没有实际 CI 构建号、构建 ID 或已上传 IPA。
- 参考：Motion 当前 `ios.yml` 的分发作业，以及其独立 `ios-testflight.yml` 的版本校验与独立构建号思路；针对 iAssets 增加 App/Widget 双描述文件和生产 iCloud 权限验证。正式操作入口见 [发布指南](../../scripts/README.md#testflight-构建上传-ci)。

## 行为

版本 tag 与 pubspec 版本必须完全一致；手动运行默认内部测试专用。CI 使用独立、递增、重跑不变的构建号，固定 Pro 老用户分界，归档时分别配置 App 与 Widget 的手动分发签名；本地自动签名与 Xcode 管理构建号的默认行为保留。

上传前核对描述文件有效期、分发类型、团队、证书和权限，随后核对归档与 IPA 的 App/Widget 实际版本、Bundle ID、签名及 iCloud/App Groups。临时钥匙串、描述文件和 API 私钥结束时清理；发布证据独立打包保留 7 天。

工作流只有 tag 和手动入口，不在 PR、普通分支推送时上传。普通 CI 会执行无凭据脚本测试；上传流程自身先完成源码验证。仅上传命令返回成功时记录传输接受状态，不将其视为 Apple 已处理、合规通过或测试组可用，不自动送审或发布。

## 验证结果

| 检查 | 状态 | 证据与边界 |
| --- | --- | --- |
| CI 脚本测试 | 通过 | 8 项：tag/版本、独立构建号、错误签名配置、临时 setup/cleanup、产物版本/校验值、上传前校验顺序、内部专用标记、本地自动签名兼容；证书与系统命令均为模拟，不代表真实签名通过 |
| 工作流校验 | 通过 | actionlint 1.7.12，检查新增工作流与 Flutter CI；未安装 shellcheck，因此该外部检查未运行，Shell 单独执行 bash -n |
| Xcode Release 设置解析 | 通过 | xcodebuild -showBuildSettings 分别核对 Runner/AssetsWidget 使用各自描述文件变量；不归档或签名 |
| Xcode 工程及 Shell 语法 | 通过 | plutil -lint、bash -n、git diff --check |
| CI 范围与文案检查 | 通过 | CI 范围规则 4 项、release notes 21 项、原生语言声明 2 项；当前版本三语和 33 语言产品文案结构校验 |
| App 功能测试和模拟器重编译 | 不适用 | 此次未改 Dart 或业务逻辑；新工作流真实运行时仍执行格式、分析和全量 Flutter 测试 |
| GitHub 上传凭据 | 未验证 | 仓库 Secrets 与 Environment 查询均为空；需配置发布指南列出的 7 项 Secrets |
| 真实签名、归档、上传和 TestFlight 可用性 | 未验证 | 本轮仅新增 CI，未获得实际发布指令，也未配置远端凭据；不能用模拟测试替代 |

详细本地日志在忽略目录 `output/ios-ci-check/`；后续每次实际发布须另建完整源码 SHA、实际构建号和 Apple 回读状态的发布记录，不能复用本文件作为发布通过证明。
