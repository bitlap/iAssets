# Android CI 测试包公开下载

用户授权将 CI 构建的 Android 测试包放入 Release note 供所有人下载，并安排后续 master 构建自动同步。

- 目标：`3.3.0-internal`（100010），Android CI #50783404525，归档完整 SHA `96930f5aee7592d195ca2e8f2b919017f0622f8d`。实际 APK 核验见[内测出包记录](android-internal-20261221.md)。
- 使用独立附注标签 `android-test-3.3.0-100010` 和公开 Pre-release，附件为原 CI APK、`SHA256SUMS`、`evidence.json`、`README.txt`。不更改正式 `v3.2.0` Latest 或 `v3.3.0` iOS 草稿。
- 本次先本地检查及提交，再通过新发布工作流处理已通过的原 Android run，不重新编译或替换 APK。后续 Android workflow_run 自动触发，同源 Flutter CI 未通过时不公开。
- 失败保护：只接受本仓库 master 成功的 Android 构建；实际文件／签名证据／完整源码及构建号必须相符。先上传草稿，完整核对附件摘要后公开；冲突不移动标签、不覆盖附件。部分成功先回读后补缺失步骤。
- 标签流程审查：归档 SHA 的 Flutter tag 工作流仅做校验，无二进制上传；TestFlight 上传仍需手动任务。发布使用 GitHub Actions 令牌，不新增私钥或支付配置。
- 本地：6 项发布验证测试、actionlint 及 Python 编译检查通过；覆盖来源拒绝、篡改附件、冲突标签、失败 Flutter CI、草稿断点续传、公开后重复执行不再写入。
- 官网核对：现有官网以 iOS App Store 为主下载入口，未声称 Android 已上架 Google Play；本轮更新仓库 README 及 Android 测试指南的公开预发布入口，不改变官网。
- 公开发布和下载回读：已完成，见下方实际结果。

## 首次执行与修复

PR #209 已合入 master（`c4a66d0df2b32e74d41a792d6d92a9163c226abe`）。[发布任务 #1](https://github.com/bitlap/iAssets/actions/runs/50786739230)已验证原构建及 ZIP 摘要，并创建独立附注标签和草稿 #491079274，尚无附件、尚未公开。失败原因是 GitHub 按标签查询不返回未公开草稿，创建后回读得到空值。修复为分页列出草稿、严格匹配唯一标签，之后通过 Release ID 回读；重复草稿停止。7 项本地测试覆盖该边界及既有保护。

## 实际公开结果

2026-12-21，PR #210 修复合入 master（`d2c221f4fc7ef532402f145f16fd2d30bfae291a`）后，仅重跑原发布任务。第二次执行成功，恢复原草稿并上传 4 个附件后公开；没有新建重复 Release 或重新编译 APK。

| 核对项 | 结果 |
| --- | --- |
| 公开页面 | [Android Test Pro 3.3.0-internal（100010）](https://github.com/bitlap/iAssets/releases/tag/android-test-3.3.0-100010)，Release ID `491079274`，`draft=false`、`prerelease=true`。 |
| 实际归档 | `96930f5aee7592d195ca2e8f2b919017f0622f8d`，`3.3.0-internal`（100010）。附注标签已独立解析到同一提交，没有移动既有标签。 |
| 附件 | 原 CI APK、`SHA256SUMS`、`evidence.json`、`README.txt`，4 个附件均为 `uploaded`；GitHub 自动源码 ZIP／tar.gz 另行展示。 |
| 匿名下载 | [公开 APK](https://github.com/bitlap/iAssets/releases/download/android-test-3.3.0-100010/iAssets-3.3.0-internal-100010-96930f5aee75.apk)无需令牌或登录即可完整下载，HTTP 200，185365907 字节。实际 SHA-256 为 `4b3b72edf4b86420bb0cf66534007c47896581e8cbd79fd49db10e721b7a0071`，与原 CI 产物、Release 摘要及校验文件一致。 |
| 正文与源码 | 浏览器回读公开页面，简中／繁中／英文说明、重要功能及备份提醒加粗，顶部直接 APK 链接及源码／CI／Evidence 链接均存在。 |
| 正式版本 | Latest 回读仍为 `v3.2.0`（Release ID `480339311`）。`v3.3.0` iOS 草稿 ID `486328156` 保持草稿、无附件，正文与发布前一致。 |
| 官网 | 本轮独立回读简中官网 HTTP 200，App Store 链接正常，没有宣称 Google Play 已上架；无需修改官网。 |

匿名实际下载的 APK 及校验结果保存在忽略目录 `output/android-public-release/`。未上传商店或付款。后续 master Android CI 构建成功后会自动执行相同发布流程，仍须同一源码的 Flutter CI 成功。

## 用户要求精简公开附件

用户随后要求 Release 只保留源码与 APK。发布脚本调整为只上传 APK，三份校验／安装材料仍留在原 Actions 产物。现有 Release 的 `evidence.json`（asset #915435665）、`SHA256SUMS`（#915435581）和 `README.txt`（#915435485）将核对原 CI 摘要后移除；保留 APK #915435737、原标签与源码归档。旧正文仅自动移除指向这些文件的链接；其他内容或附件若不匹配则停止，不盲删。

本地 7 项发布测试通过，覆盖新发布仅含 APK、重复运行不写入、旧附件一致时删除、内容冲突时不执行任何修改以及草稿重试。

2026-12-21，PR #213 已合入 master（`9abc243af605fc179b424de3cab48e2b477c52a3`）。原发布任务再次执行后，独立回读确认 Release #491079274 仅有 APK 附件 #915435737，三份额外文件已移除，正文不再链接校验和证据文件；GitHub 自动源码 ZIP／tar.gz 继续提供。APK 附件 ID 与 SHA-256 `4b3b72edf4b86420bb0cf66534007c47896581e8cbd79fd49db10e721b7a0071` 未变，实际归档 SHA 仍为 `96930f5aee7592d195ca2e8f2b919017f0622f8d`。原始 CI 四文件产物保留，未重新构建 APK 或移动标签。正式 Latest 回读仍为 `v3.2.0`。
