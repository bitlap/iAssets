# iAssets 产品官网

[自动选择](https://bitlap.org/iAssets/) · [English](https://bitlap.org/iAssets/?lang=en) · [简体中文](https://bitlap.org/iAssets/zh-hans/) · [繁體中文](https://bitlap.org/iAssets/zh-hant/)

## 语言选择

首页优先使用访客上次手动选择的语言。没有保存的偏好时，按浏览器首选语言显示。中文优先按 `Hans` 或 `Hant` 区分，未指定时台湾、香港、澳门使用繁体，其余中文使用简体。其他语言显示英文。

右上角的语言切换会把选择保存在当前浏览器的 `localStorage` 中。直接打开上方三种语言的链接会显示指定语言，不会改写偏好。浏览器禁用存储时仍可切换，禁用 JavaScript 时首页显示英文，语言链接照常可用。

## 隐私政策

[英文](privacy/en.html)、[简体中文](privacy/zh.html)和[繁体中文](privacy/zh-hant.html)正文直接维护在本目录。每个文件保留标题、更新日期、正文与联系方式。章节标题使用三语一致的 `<h2 id="...">`，桌面版目录根据标题生成。正文无需 JavaScript 即可阅读。

官网和隐私政策共用页头、语言偏好、字体及明暗主题。隐私政策的默认入口为 `https://bitlap.org/iAssets/privacy/`，指定语言使用 `privacy/?lang=en`、`privacy/zh-hans/` 和 `privacy/zh-hant/`。从官网页脚进入后切换语言会留在隐私政策页，点左上角图标返回同语言的首页。

[官网隐私政策](https://bitlap.org/iAssets/privacy/)是唯一维护和发布的入口。自 3.2.0 起，App 与 App Store Connect 使用这个地址。3.1.0 及更早版本内置的旧地址停用后，用户需通过官网页脚访问政策。详见[迁移记录](../docs/release-checks/website-20261216.md)。

修改政策时核对三语正文、联系方式、目录和语言切换。发布前同时核对 App Store Connect 的隐私网址、产品描述和 TestFlight 共享简介。

## Android 截图复核

正式送审、上架核对和官网部署前，同时核对两端的手机和平板截图。检查三语各六个场景，特别留意股票列表、分析页、图标是否加载、平板分栏和 Android 内测标识。对照 README 对应语言的手机预览、平板链接及官网平台和设备切换。

1. 运行 `python3 site/check_docs.py --release`。共享界面、演示数据、三语文案、采集脚本、iOS 图片清单或 Android 采集记录变化后，旧的复核记录失效。摘要用于提示复核，不能代替目视检查。
2. 图片过期时，在干净工作区对专用手机和平板模拟器分别运行 `python3 scripts/capture_android.py --device <模拟器编号> --output <新目录> --language all --flavor internal --seed <同一演示种子>`。核对采集记录和实际界面，用原始 PNG 更新 `docs/images/android-beta/` 下的图片和清单，记录真实采集提交、种子、尺寸、路径和 SHA-256。
3. 确认画面后运行 `python3 site/check_docs.py --review-android "实际重拍范围或画面未受影响的理由"`。复用图片时保留原始采集 SHA。此命令只写入清单中的复核记录，不重拍或更改图片。将清单与相应改动一同提交。
4. 正式发布运行 `bash scripts/check_release_tools.sh --official`，官网运行 `bash site/check.sh`。两者都检查 Android 手机和平板共 36 张 PNG 的路径、尺寸、摘要与复核记录。部署后由 `site/check_live.py` 对照线上资源。

## 本地预览

在仓库根目录用 Python 3.9+ 构建。以下命令只生成本地文件并启动预览。

```bash
python3 site/build.py --base https://bitlap.org/iAssets/
python3 -m http.server 8765 --bind 127.0.0.1 --directory output/site
```

浏览器打开 http://127.0.0.1:8765/zh-hans/ 。停止预览服务器后运行自动检查。默认使用 macOS 的 Chrome，也可通过环境变量 `CHROME_PATH` 指向其他本机 Chromium。

```bash
npm install --prefix output/site-check --ignore-scripts --no-audit --no-fund playwright@1.66.0
bash site/check.sh
```

三种语言分别构建产品首页和隐私政策，共六个静态页面。构建时将 `language.js` 内嵌到页面头部。功能文案在 `copy.tsv` 中维护，页面使用原生折叠面板，展示 iOS 和 Android 的手机与平板原始截图。首尾下载入口和 [Safari 智能横幅](https://developer.apple.com/documentation/webkit/promoting-apps-with-smart-app-banners) 指向同一 App。横幅展示取决于系统和商店可用性。

官网封面并排展示股票和资产总览，分享预览使用总览。中英文 README 和三语官网依次展示股票、资产总览、收益日历、资产预测、加密货币和 AI 投研。四类设备共 72 张原始界面图，App Store 素材模板沿用此顺序。README 功能列表按底栏顺序排列，分析下列出资产总览、收益日历和资产预测，钱包后列出加密货币。

### 更新展示图

1. 在同一干净提交上用相同演示种子采集三语六场景。按 [iOS 发布指南](../scripts/README.md)生成商店排版图和展示原图。只提交展示原图与清单，排版图保留在 `output/`。
2. Android 按上文采集并复核手机、平板原图。更新 [Android 清单](../docs/images/android-beta/manifest.json)。
3. 运行 `bash site/check.sh`，核对四类设备的原图摘要、展示顺序和大图链接。

[官网工作流](../.github/workflows/website.yml) 使用相同命令检查 PR 和推送。触发范围包括 `site/`、官网工作流、iPhone 与 Android 展示图及其清单、官网使用的 App 图标。仅改 App 代码时跳过官网流程。仅改官网或官网工作流时跳过 Flutter、iOS 和发布草稿任务。

[文档检查](check_docs.py) 核对版本库内 Markdown 引用的本地文件和图片，以及三语、四类设备的全部展示图摘要。文档与截图随功能提交维护。仅改普通文档时走轻量检查，不会把仓库文档目录发布到官网。

检查脚本逐一切换三语产品页的六项功能，验证语言链接、canonical、hreflang、站点地图、隐私与下载地址、首屏[查看源代码](https://github.com/bitlap/iAssets)入口、图片加载、大图链接与横向溢出。另核对隐私政策的目录锚点、语言切换、联系方式和返回首页链接。预览在 `output/site-preview/`。复核 AI 投研页的示例标记、报告内容和语言。

响应式检查覆盖 320、390、820 和 1280 像素宽度，共 60 个页面布局和 288 次功能切换，同时核对三步说明的手机纵排、平板及电脑横排。390 像素使用深色主题，其余使用浅色主题；生成预览后仍需人工查看文字换行、留白和图片裁切。

## 双平台下载与预览

首屏和页尾按平台分组。iOS 提供 App Store 和 [TestFlight](https://testflight.apple.com/join/ZwARcf86)，仅在 TestFlight 入口说明可免费体验 Pro。Android 内测 APK 入口指向 [Releases](https://github.com/bitlap/iAssets/releases)，注明尚未上架 Google Play。公开访客只能看到已发布的版本。

预览先选平台，再选手机或平板。六个场景随设备和语言切换。支持方向键、Home 和 End，分别记住各平台的设备选择。iPad 专区可直接切换到 iPad 展示图。

## 部署与核对

GitHub Pages 使用 [GitHub Actions](https://docs.github.com/en/pages/getting-started-with-github-pages/using-custom-workflows-with-github-pages) 发布。仓库 Settings → Pages 的来源设为 GitHub Actions，`github-pages` 环境仅允许 `master` 分支。保留原 `gh-pages` 分支作迁移前的快照。

1. PR 和 `develop` 只检查。与官网相关的变更推送到 `master` 后先构建并检查，本地页面、截图和资源的统一 SHA-256 与线上 `site.sha256` 一致时跳过部署。摘要不含时间和提交号。
2. 内容变化时仅打包 `output/site/`。独立的部署任务使用 Pages 和 OIDC 权限，不需要个人令牌。主分支工作流串行运行。重新运行旧任务时，如官网源码已被更新，旧任务会停止。
3. 在[工作流记录](https://github.com/bitlap/iAssets/actions/workflows/website.yml)查看 `deploy` 和 `verify`。自动回读三语官网、隐私政策、样式、站点地图、图标及截图。部署跳过时也会回读。内容不一致或链接失效时检查失败，先核对 Pages 与缓存状态。
4. 需要重试时，在 Actions 手动选择最新 `master` 运行。回退时通过 PR 还原官网源文件和截图清单。不要推送整个仓库或整个 `output/`。

可从目标提交执行 `python3 site/build.py` 后用 `python3 site/check_live.py --compare` 查看是否需部署，用 `python3 site/check_live.py` 核对实际线上内容。两条命令都不会上传文件。

[首次部署](https://github.com/bitlap/iAssets/actions/runs/49515041154)使用 [PR #141](https://github.com/bitlap/iAssets/pull/141) 的源码。官网地址已写入仓库主页，App Store 营销网址单独维护，见[商店优化](../docs/app-store-optimization.md)。
