# iAssets 产品官网

用 Python 3.9+ 在仓库根目录运行。构建只写入已忽略的 `output/site/`，没有部署步骤。

```bash
python3 site/build.py --base https://bitlap.org/iAssets/
python3 -m http.server 8765 --bind 127.0.0.1 --directory output/site
```

浏览器打开 http://127.0.0.1:8765/zh-hans/ 。另开终端运行页面检查。默认使用 macOS 的 Chrome，也可通过环境变量 `CHROME_PATH` 指向其他本机 Chromium。

```bash
npm install --prefix output/site-check playwright --no-audit --no-fund
node site/check.mjs output/site-check
```

每种语言一页，默认英文，另有 `zh-hans/` 和 `zh-hant/`。功能文案在 `copy.tsv` 中维护，页面使用原生折叠面板和商店图中的真实手机界面。首尾下载入口和 [Safari 智能横幅](https://developer.apple.com/documentation/webkit/promoting-apps-with-smart-app-banners) 指向同一 App。横幅展示取决于系统和商店可用性。

检查脚本逐一切换三语页面的七项功能，验证语言链接、下载地址、图片加载与横向溢出。预览在 `output/site-preview/`。商店图排版调整后须重新核对截图裁切。

默认域名为候选值。托管前用最终 HTTPS 地址重新构建，检查 canonical、hreflang、sitemap.xml 和下载链接。仅托管 `output/site/` 的内容。确认网页可访问后再配置 App Store 营销网址。详见[商店优化](../docs/app-store-optimization.md)。
