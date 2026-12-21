# Android 独立内测 Pro 与 master 出包

本轮按用户要求补齐仓库 Android 说明，并为 master CI 增加直接安装的测试 APK。内测免购买 Pro，不创建商店交易；Google Play 付款仍暂停。下载入口见 [测试指南](../android-testing.md)。

## 源码与分发

使用独立 `internalDebug` 配置，包名 `org.bitlap.assets.internal`，应用名称 `iAssets Test Pro`，界面标明「内测 Pro」。正式 `store` 配置不授予这份权益，Release 仍需要正式签名。仅 master 的推送／手动工作流在检查后上传 Actions 产物，不上传商店，不发布正式 GitHub Release。

实际 master 完整 SHA、构建号、APK 校验值与任务网址由产物中的 `evidence.json` 和 `SHA256SUMS` 记录；合并和 CI 分发回读结果另行补充，不将本机包当成 CI 产物。调试签名使用 CI 缓存，缓存丢失后的升级限制已写入测试指南。

## 合并前检查

| 项目 | 结果与证据 |
| --- | --- |
| 权益隔离 | 63 项相关 Flutter 测试通过，覆盖原有购买页、免费额度、失败路径及新增测试后端。原生校验拒绝非内测包、Release 或错误包名，不按本地备份、安装时间或真实商店交易伪造权益。见 `output/android-bootstrap/internal-unit-tests.log`。 |
| Android 原生 | 内测包实际启动、无需商店获得测试 Pro、禁止购买及显示 Banner 通过；商店配置的两项原生回归通过，确认不能获得测试 Pro。见 `internal-native-tests-retry.log`、`store-flavor-native-tests.log`。 |
| iOS 回归 | 模拟器 Debug 构建通过，命令不带 Android flavor，iOS 商店验证保持原有入口。见 `internal-ios-regression.log`。 |
| 文档与官网 | README 中英文主介绍、下载入口、平台区别及 docs 索引／同步／数字币／Pro／首次使用／发布测试说明已补齐，三语隐私页说明独立内测权益。官网本地 6 页、24 布局、96 次功能切换通过。见 `internal-website-check.log`。 |
| 仓库简介 | 已在 GitHub 网页保存 iPhone／iPad／Android 手机和平板说明，新增 android 与 android-app 主题，保留官网和原有主题。 |
| 构建问题 | AGP 默认关闭 flavor 的自定义资源生成，首次内测打包失败；显式启用 `resValues` 后重新编译并完成原生测试。保留首轮失败日志。 |
| 首轮 master | PR #204 已合并为 `42c619179e2459594a9dd925843695cd0f027ecb`。[Android CI](https://github.com/bitlap/iAssets/actions/runs/50775370241)通过并生成 `iAssets-Android-internal-Pro-4`；官网通过。全量 Flutter CI 为 1252 项通过、1 项失败：原有翻译键扫描仅检查共享目录，漏计 Android 平台专用键 `internalPro`。 |
| 翻译检查修复 | 导出 Android 平台文案注册表，静态键检查合并共享和平台英文键；新增平台三语键、动态参数及其他语言英文回退检查。保持原有共享 31 种语言的严格校验，未通过跳过断言掩盖缺失。14 项翻译测试本地通过，见 `internal-l10n-fix.log`。 |
| 待完成 | 修复提交的 master CI、最终 APK 下载与独立核验待完成；Google Drive 云端配置及真实 Google Play 购买仍待接通，测试 APK 禁用云同步开关。 |
