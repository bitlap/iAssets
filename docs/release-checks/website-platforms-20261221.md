# 双平台官网与三语截图核对

2026-12-21。本轮仅修改官网、文档与截图采集入口，不上传新 App 构建，不发布 App Store 或 GitHub 正式版本。

Android 原始截图来自干净归档提交 `345cc6579c24b294996be0121aee5b7eb63aa679`，Flutter 3.50.3 / Dart 3.14.3，`internal` 配置，演示种子 `20261221`。专用手机 `emulator-5580`、平板 `emulator-5582` 顺序执行三语截图，两次返回 0，各得到 24 张 PNG。清单记录 48 张原图及 SHA-256，不声明为既有 APK 构建 100010 的实拍。

README 分别展示英文、简中手机图，平板改为链接。官网增加双平台下载卡片、三语手机预览切换及对应平板链接，Android 始终标测试版。匿名公开 Release 查询仅接受主版本中版本匹配的 internal APK；无公开 APK、超时或服务失败时保留 CI 和发布说明入口。

同日追加：已核对用户提供的 `https://testflight.apple.com/join/ZwARcf86`，公开邀请页显示 iAssets。官网首尾及双语 README 增加 iOS TestFlight 入口，与 App Store 正式版并列；Android 仍只有测试版。此链接核对不代表新增上传或更改测试群组配置。

GitHub 回读：`v3.2.0` 已公开但没有 APK；3.3.0 仍为草稿，含 `iAssets-3.3.0-internal-100010-96930f5aee75.apk`。官网不公开草稿附件，也不提前发布 3.3.0。未来同版本 Release 公开且附带有效 APK 后，按钮自动更新至该 APK，Android 测试标识保持不变。

本地检查：

- `bash site/check.sh`：Markdown 本地引用、96 张截图摘要、部署回读单元检查、公开 APK 筛选检查通过。
- 浏览器验证三语六页、36 个布局、192 次功能切换、大图链接、无横向溢出、隐私导航；另验证下载成功、无 APK、503、禁用存储、跨语言缓存及平台偏好。
- 320／390／820／1280 像素，390 为深色，其余浅色。已人工查看简中桌面与手机、英文窄屏预览。
- `actionlint .github/workflows/website.yml`、Python 编译检查与 `git diff --check` 通过。
- 网站生成清单含 58 个文件，包含 Android PNG 与平台模块，已加入官网变更触发和线上回读范围。

采集证据在独立截图工作区的 `output/localized-capture/{phone,tablet}/`，官网预览在当前工作区 `output/site-preview/`。这些目录不提交。未进行 Google Play 操作，未修改用户原工作区或 iOS 调试任务；线上部署及远程 CI 结果另行回读，不将本地验证记作已上线。
