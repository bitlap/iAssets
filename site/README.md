# iAssets 官网与免费工具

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

- 英文为默认，简中、繁中分别位于 `zh-hans/` 和 `zh-hant/`。每页都提供下载入口并配置 [Safari 智能横幅](https://developer.apple.com/documentation/webkit/promoting-apps-with-smart-app-banners)，横幅实际展示取决于系统和商店可用性。每种语言包含首页、收入日历、股票持仓、多币种资产三个功能页，以及六个独立计算器。标题和说明直接写进静态 HTML，语言切换保留当前页面。
- `copy.tsv` 维护翻译和公式说明。`build.py` 中字段排列须与 `calculator.js` 参数顺序一致。页面复用商店图中的完整手机界面，模板位置调整时同步检查 CSS。复测页面在 `output/discovery/previews/`。
- 金额按用户输入的货币计。单笔股息仅扣输入的预扣税，股息率使用全年每股股息和股价。存款按整月单利估算。均价工具仅处理两笔买入，和 App 涉及卖出的持仓成本口径有别。汇率按每单位外币兑换本币填写，月均收入按年收入除以十二。工具不写入 App 数据，不访问交易所或行情接口。
- 术语与公式依据见[证券术语](../docs/localization.md#金融术语依据)、[Investor.gov 股息定义](https://www.investor.gov/introduction-investing/investing-basics/glossary/dividend)、[Schwab 股息率说明](https://www.schwab.com/learn/story/it-may-be-time-to-consider-dividend-paying-stocks)与[单利公式](https://files.consumerfinance.gov/f/documents/cfpb_building_block_activities_borrowing-money-for-house_guide.pdf#page=4)。示例为假设数字。

## 上线前

默认域名为候选值。确认实际托管路径后用最终 HTTPS 地址重新构建，核对三语 canonical、hreflang、sitemap.xml 和下载链接。仅托管 `output/site/` 的内容，保留大小写和目录索引。新功能正式上线后移除版本预览提示。确认网页可访问后再配置 App Store 营销网址、仓库主页和搜索引擎站点地图。来源归因与评估见[App Store 优化](../docs/app-store-optimization.md)。
