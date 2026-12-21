# Android CI 测试包公开下载

用户授权将 CI 构建的 Android 测试包放入 Release note 供所有人下载，并安排后续 master 构建自动同步。

- 目标：`3.3.0-internal`（100010），Android CI #50783404525，归档完整 SHA `96930f5aee7592d195ca2e8f2b919017f0622f8d`。实际 APK 核验见[内测出包记录](android-internal-20261221.md)。
- 使用独立附注标签 `android-test-3.3.0-100010` 和公开 Pre-release，附件为原 CI APK、`SHA256SUMS`、`evidence.json`、`README.txt`。不更改正式 `v3.2.0` Latest 或 `v3.3.0` iOS 草稿。
- 本次先本地检查及提交，再通过新发布工作流处理已通过的原 Android run，不重新编译或替换 APK。后续 Android workflow_run 自动触发，同源 Flutter CI 未通过时不公开。
- 失败保护：只接受本仓库 master 成功的 Android 构建；实际文件／签名证据／完整源码及构建号必须相符。先上传草稿，完整核对附件摘要后公开；冲突不移动标签、不覆盖附件。部分成功先回读后补缺失步骤。
- 标签流程审查：归档 SHA 的 Flutter tag 工作流仅做校验，无二进制上传；TestFlight 上传仍需手动任务。发布使用 GitHub Actions 令牌，不新增私钥或支付配置。
- 本地：6 项发布验证测试、actionlint 及 Python 编译检查通过；覆盖来源拒绝、篡改附件、冲突标签、失败 Flutter CI、草稿断点续传、公开后重复执行不再写入。
- 官网核对：现有官网以 iOS App Store 为主下载入口，未声称 Android 已上架 Google Play；本轮更新仓库 README 及 Android 测试指南的公开预发布入口，不改变官网。
- 公开发布和下载回读：待工作流合入后执行，完成后补充 URL、附件及 Latest／iOS 草稿核对。

## 首次执行与修复

PR #209 已合入 master（`c4a66d0df2b32e74d41a792d6d92a9163c226abe`）。[发布任务 #1](https://github.com/bitlap/iAssets/actions/runs/50786739230)已验证原构建及 ZIP 摘要，并创建独立附注标签和草稿 #491079274，尚无附件、尚未公开。失败原因是 GitHub 按标签查询不返回未公开草稿，创建后回读得到空值。修复为分页列出草稿、严格匹配唯一标签，之后通过 Release ID 回读；重复草稿停止。7 项本地测试覆盖该边界及既有保护。
