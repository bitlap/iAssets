# iAssets 产品官网

[自动选择](https://bitlap.org/iAssets/) · [English](https://bitlap.org/iAssets/?lang=en) · [简体中文](https://bitlap.org/iAssets/zh-hans/) · [繁體中文](https://bitlap.org/iAssets/zh-hant/)

## 语言选择

首页优先使用访客上次手动选择的语言。没有保存的偏好时，按浏览器首选语言显示。中文优先按 `Hans` 或 `Hant` 区分，未指定时台湾、香港、澳门使用繁体，其余中文使用简体。其他语言显示英文。

右上角的语言切换会把选择保存在当前浏览器的 `localStorage` 中。直接打开上方三种语言的链接会显示指定语言，不会改写偏好。浏览器禁用存储时仍可切换，禁用 JavaScript 时首页显示英文，语言链接照常可用。

## 隐私政策

[英文](privacy/en.html)、[简体中文](privacy/zh.html)和[繁体中文](privacy/zh-hant.html)正文直接维护在本目录。每个文件保留标题、更新日期、正文与联系方式。章节标题使用三语一致的 `<h2 id="...">`，桌面版目录根据标题生成。正文无需 JavaScript 即可阅读。

官网和隐私政策共用页头、语言偏好、字体及明暗主题。隐私政策的默认入口为 `https://bitlap.org/iAssets/privacy/`，指定语言使用 `privacy/?lang=en`、`privacy/zh-hans/` 和 `privacy/zh-hant/`。从官网页脚进入后切换语言会留在隐私政策页，点左上角图标返回同语言的首页。

[官网隐私政策](https://bitlap.org/iAssets/privacy/)已上线，详见[迁移记录](../docs/release-checks/website-20261216.md)。已发布的 App 仍使用[旧入口](https://bitlap.org/iAssets-privacy/)，由独立仓库 `bitlap/iAssets-privacy` 的 GitHub Pages 提供。保留该仓库及其 Pages 配置。仅在本仓库新增同名目录无法接管旧网址。

修改政策时同步核对新旧入口的三语正文和联系方式。旧页独立部署，官网更新不会自动同步到旧页。后续发布前检查旧入口及其 [index.html](https://bitlap.org/iAssets-privacy/index.html) 均可访问。App Store Connect 隐私网址和商店文案单独维护。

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

三种语言分别构建产品首页和隐私政策，共六个静态页面。构建时将 `language.js` 内嵌到页面头部。功能文案在 `copy.tsv` 中维护，页面使用原生折叠面板和商店图中的真实手机界面。首尾下载入口和 [Safari 智能横幅](https://developer.apple.com/documentation/webkit/promoting-apps-with-smart-app-banners) 指向同一 App。横幅展示取决于系统和商店可用性。

[官网 CI](../.github/workflows/website.yml) 使用同一命令，自动构建、启动本地服务器并在检查结束后关闭。仅改 `site/` 或官网工作流时，推送和 PR 跳过 Flutter、iOS 及发布草稿任务。修改共享截图、图片清单或 App 图标也会检查官网，应用改动仍执行对应的应用检查。此工作流只读，不发布网站。

检查脚本逐一切换三语产品页的八项功能，验证语言链接、canonical、hreflang、站点地图、隐私与下载地址、首屏[查看源代码](https://github.com/bitlap/iAssets)入口、图片加载、大图链接与横向溢出。另核对隐私政策的目录锚点、语言切换、联系方式和返回首页链接。预览在 `output/site-preview/`。商店图排版调整后须重新核对截图裁切，尤其是「资产总览」中银行、钱包和证券公司的图标与名称。

## 部署与核对

GitHub Pages 从 `gh-pages` 分支根目录提供网站，使用组织域名并强制 HTTPS。合并到 `master` 不会自动更新网站。

1. 从目标提交在干净的工作目录构建，运行上述检查。记录源码提交和目标网址。
2. 发布时仅将 `output/site/` 的内容同步到独立的 `gh-pages` 工作目录，保留 `.nojekyll`。确认差异只包含网站文件后提交并推送。不要将仓库根目录或整个 `output/` 发布到网上。
3. 在 [Pages 部署记录](https://github.com/bitlap/iAssets/actions?query=branch%3Agh-pages)中确认该提交部署成功。逐页检查语言切换、功能面板、截图、下载入口和隐私链接，核对 canonical、hreflang 和[站点地图](https://bitlap.org/iAssets/sitemap.xml)。

[首次部署](https://github.com/bitlap/iAssets/actions/runs/49515041154)使用 [PR #141](https://github.com/bitlap/iAssets/pull/141) 的源码。官网地址已写入仓库主页，App Store 营销网址单独维护，见[商店优化](../docs/app-store-optimization.md)。
