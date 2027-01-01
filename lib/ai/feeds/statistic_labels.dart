/// Device-independent labels for our own generated observations. Preserve the
/// canonical English facts for citations, translation toggles and cache keys.
abstract final class StatisticLabels {
  static const _market = {
    'US PCE price index': ('美国 PCE 物价指数', '美國 PCE 物價指數'),
    'US core PCE price index': ('美国核心 PCE 物价指数', '美國核心 PCE 物價指數'),
    'US real GDP': ('美国实际 GDP', '美國實質 GDP'),
    'US goods and services trade balance · USD billions': (
      '美国商品与服务贸易差额（十亿美元）',
      '美國商品與服務貿易差額（十億美元）',
    ),
    'US retail and food services sales': ('美国零售与餐饮销售额', '美國零售與餐飲銷售額'),
    'US commercial crude excluding SPR · thousand barrels': (
      '美国商业原油库存（不含战略储备，千桶）',
      '美國商業原油庫存（不含戰略儲備，千桶）',
    ),
    'Lower 48 working gas · Bcf': (
      '美国本土 48 州天然气工作气量（十亿立方英尺）',
      '美國本土 48 州天然氣工作氣量（十億立方英尺）',
    ),
    'Henry Hub · USD/MMBtu': ('亨利港天然气（美元/百万英热单位）', '亨利港天然氣（美元/百萬英熱單位）'),
    'WTI Cushing · USD/barrel': ('库欣 WTI 原油（美元/桶）', '庫欣 WTI 原油（美元/桶）'),
    'Fed broad US dollar index': ('广义美元指数', '廣義美元指數'),
    'Fed assets ': ('美联储资产 ', '聯準會資產 '),
    'US industrial production ': ('美国工业生产指数 ', '美國工業生產指數 '),
    'US bank credit': ('美国银行信贷', '美國銀行信貸'),
    'US consumer credit': ('美国消费信贷', '美國消費信貸'),
    'TGA closing balance': ('TGA 日终余额', 'TGA 日終餘額'),
    'NY Fed · ': ('纽约联储 · ', '紐約聯準銀行 · '),
  };
  static const _terms = {
    'weekly change ': ('较上周变化 ', '較上週變化 '),
    'annualized change ': ('折年增速 ', '年化增幅 '),
    'QoQ annualized': ('环比折年率', '季增年率'),
    'YoY': ('同比', '年增率'),
    'MoM': ('环比', '月增率'),
    'reserve balances': ('准备金余额', '準備金餘額'),
    'USD millions': ('单位为百万美元', '單位為百萬美元'),
    'Overnight Reverse Repo': ('隔夜逆回购', '隔夜逆回購'),
    'Overnight Repo': ('隔夜回购', '隔夜附買回'),
    'accepted USD': ('成交额（美元）', '成交額（美元）'),
    'Jan 2006': ('2006 年 1 月', '2006 年 1 月'),
  };
  static final _month = RegExp(
    r'\b(January|February|March|April|May|June|July|August|September|October|November|December) (\d{4})',
  );
  static const _names = {
    'US unemployment rate': ('美国失业率', '美國失業率'),
    'US labor force participation rate': ('美国劳动参与率', '美國勞動參與率'),
    'US private hourly earnings': ('美国私营非农平均时薪', '美國民間非農平均時薪'),
    'US JOLTS job openings': ('美国职位空缺', '美國職缺'),
    'US nonfarm payrolls': ('美国非农就业', '美國非農就業'),
    'US Treasury real yields': ('美债实际收益率', '美債實質殖利率'),
    'US Treasury par yields': ('美债名义收益率', '美債名目殖利率'),
    'US PPI final demand': ('美国最终需求 PPI', '美國最終需求 PPI'),
    'US CPI-U': ('美国 CPI-U', '美國 CPI-U'),
  };
  static const _labels = {
    ' (NSA)': ('（未季调）', '（未季調）'),
    ' (SA)': ('（季调）', '（季調）'),
    'Core ': ('核心', '核心'),
    'YoY': ('同比', '年增率'),
    'MoM': ('环比', '月增率'),
    'Index': ('指数', '指數'),
    'preliminary': ('初值', '初值'),
    ' pp': (' 个百分点', ' 個百分點'),
    ' bp': (' 个基点', ' 個基點'),
    ' jobs': (' 个岗位', ' 個工作機會'),
    ' openings': (' 个职位', ' 個職缺'),
    'Quarter ended ': ('季度截至 ', '季度截至 '),
    'Year ended ': ('财年截至 ', '會計年度截至 '),
    'Revenue ': ('营收 ', '營收 '),
    'Net income ': ('净利润 ', '淨利 '),
    'Diluted EPS ': ('稀释每股收益 ', '稀釋每股盈餘 '),
    'Assets ': ('资产 ', '資產 '),
    'Liabilities ': ('负债 ', '負債 '),
    'Equity ': ('股东权益 ', '股東權益 '),
    'Cash ': ('现金 ', '現金 '),
    'Operating cash flow ': ('经营现金流 ', '營業現金流 '),
    'Capex ': ('资本开支 ', '資本支出 '),
    ' USD/share': (' 美元/股', ' 美元/股'),
    ' USD': (' 美元', ' 美元'),
  };
  static const _sources = {
    'BEA · PCE inflation': ('BEA · PCE 物价指数', 'BEA · PCE 物價指數'),
    'BEA · Core PCE inflation': ('BEA · 核心 PCE 物价指数', 'BEA · 核心 PCE 物價指數'),
    'BEA · Real GDP': ('BEA · 实际 GDP', 'BEA · 實質 GDP'),
    'BEA · Goods and services trade balance': ('BEA · 贸易差额', 'BEA · 貿易差額'),
    'Fed · Industrial production G.17': ('Fed · 工业生产 G.17', 'Fed · 工業生產 G.17'),
    'Fed · Assets and reserves H.4.1': (
      'Fed · 资产与准备金 H.4.1',
      'Fed · 資產與準備金 H.4.1',
    ),
    'Fed · Broad US dollar index H.10': (
      'Fed · 广义美元指数 H.10',
      'Fed · 廣義美元指數 H.10',
    ),
    'Fed · Consumer credit G.19': ('Fed · 消费信贷 G.19', 'Fed · 消費信貸 G.19'),
    'Fed · Bank credit H.8': ('Fed · 银行信贷 H.8', 'Fed · 銀行信貸 H.8'),
    'NY Fed · SOFR': ('NY Fed · 担保隔夜融资利率 SOFR', 'NY Fed · 擔保隔夜融資利率 SOFR'),
    'NY Fed · EFFR': ('NY Fed · 有效联邦基金利率 EFFR', 'NY Fed · 有效聯邦基金利率 EFFR'),
    'NY Fed · Overnight repo': ('NY Fed · 隔夜回购', 'NY Fed · 隔夜附買回'),
    'NY Fed · Overnight reverse repo': ('NY Fed · 隔夜逆回购', 'NY Fed · 隔夜逆回購'),
    'Treasury · TGA closing balance': (
      'Treasury · TGA 收盘余额',
      'Treasury · TGA 收盤餘額',
    ),
    'TreasuryDirect · Auction results': (
      'TreasuryDirect · 美债拍卖结果',
      'TreasuryDirect · 美債標售結果',
    ),
    'EIA · US commercial crude stocks': ('EIA · 美国商业原油库存', 'EIA · 美國商業原油庫存'),
    'EIA · Natural gas storage': ('EIA · 天然气库存', 'EIA · 天然氣庫存'),
    'EIA · Henry Hub spot price': ('EIA · 亨利港天然气现货', 'EIA · 亨利港天然氣現貨'),
    'EIA · WTI spot price': ('EIA · WTI 原油现货', 'EIA · WTI 原油現貨'),
    'SEC · Form 13F-HR': ('SEC · 机构持仓 13F-HR', 'SEC · 機構持股 13F-HR'),
    'SEC · Schedule 13D': ('SEC · 大股东披露 13D', 'SEC · 大股東揭露 13D'),
    'SEC · Schedule 13G': ('SEC · 大股东披露 13G', 'SEC · 大股東揭露 13G'),
    'SEC · Form 4': ('SEC · 内部人持股变动 Form 4', 'SEC · 內部人持股變動 Form 4'),
    'SEC · Form N-PORT': ('SEC · 基金持仓 N-PORT', 'SEC · 基金持股 N-PORT'),
    'SEC · Form 497K': ('SEC · 基金简明招募说明书 497K', 'SEC · 基金公開說明書摘要 497K'),

    'BLS · US CPI & Core CPI': ('BLS · 美国 CPI 与核心 CPI', 'BLS · 美國 CPI 與核心 CPI'),
    'BLS · US PPI & Core PPI': ('BLS · 美国 PPI 与核心 PPI', 'BLS · 美國 PPI 與核心 PPI'),
    'BLS · US Nonfarm Payrolls': ('BLS · 美国非农就业', 'BLS · 美國非農就業'),
    'BLS · US Unemployment Rate': ('BLS · 美国失业率', 'BLS · 美國失業率'),
    'BLS · US Labor Force Participation Rate': (
      'BLS · 美国劳动参与率',
      'BLS · 美國勞動參與率',
    ),
    'BLS · US Average Hourly Earnings': ('BLS · 美国平均时薪', 'BLS · 美國平均時薪'),
    'BLS · US JOLTS Job Openings': ('BLS · 美国职位空缺', 'BLS · 美國職缺'),
    'US Treasury · Daily Par Yield Curve': ('美债名义收益率曲线', '美債名目殖利率曲線'),
    'US Treasury · Real Yield Curve (TIPS)': (
      '美债实际收益率曲线（TIPS）',
      '美債實質殖利率曲線（TIPS）',
    ),
  };
  static String source(String text, String lang) {
    if (!lang.startsWith('zh')) return text;
    final pair = _sources[text];
    final hant = lang.contains('Hant');
    if (pair != null) return hant ? pair.$2 : pair.$1;
    return text.replaceFirst(
      RegExp(r'^SEC Company Facts · '),
      hant ? 'SEC 結構化財報 · ' : 'SEC 结构化财报 · ',
    );
  }

  static final _filing = RegExp(
    r' · (?:10-[QK]|20-F)(?:/A)? · (?:Quarter|Year) ended \d{4}-\d\d-\d\d · ',
  );
  static String? local(String text, String lang) {
    if (!lang.startsWith('zh') || !text.contains(' · ')) return null;
    final hant =
        lang.contains('Hant') || lang.endsWith('-TW') || lang.endsWith('-HK');
    String choose((String, String) pair) => hant ? pair.$2 : pair.$1;
    for (final entry in _market.entries) {
      if (!text.startsWith(entry.key)) continue;
      var value = text.replaceFirst(entry.key, choose(entry.value));
      for (final term in _terms.entries) {
        value = value.replaceAll(term.key, choose(term.value));
      }
      return value
          .replaceAllMapped(_month, (m) {
            final month =
                'Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec'
                    .split(' ')
                    .indexOf(m[1]!.substring(0, 3)) +
                1;
            return '${m[2]} 年 $month 月';
          })
          .replaceFirstMapped(
            RegExp(r'USD ([\d,.]+) million\b'),
            (m) => '${m[1]} ${hant ? '百萬美元' : '百万美元'}',
          )
          .replaceFirstMapped(
            RegExp(r'USD ([\d,.]+) billion\b'),
            (m) => '${m[1]} ${hant ? '十億美元' : '十亿美元'}',
          );
    }
    if (text.startsWith('SCHEDULE 13D') ||
        text.startsWith('SCHEDULE 13G') ||
        text.startsWith('13F-HR') ||
        text.startsWith('4 - ') ||
        text.startsWith('4/A - ')) {
      final value = text
          .replaceAll('(Subject)', hant ? '（標的公司）' : '（标的公司）')
          .replaceAll('(Filed by)', '（申报方）')
          .replaceAll('(Filer)', '（申报方）')
          .replaceAll('(Issuer)', hant ? '（發行人）' : '（发行人）')
          .replaceAll('(Reporting)', '（申报方）');
      if (value != text) return hant ? value.replaceAll('申报方', '申報方') : value;
    }
    final prefix = text
        .split(' · ')
        .first
        .replaceFirst(RegExp(r' \(SA\)$'), '');
    final name = _names[prefix];
    if (name == null && !_filing.hasMatch(text)) return null;
    final issuer = name == null ? text.substring(0, text.indexOf(' · ')) : '';
    var rendered = name == null
        ? text.substring(issuer.length)
        : text.replaceFirst(prefix, choose(name));
    for (final entry in _labels.entries) {
      rendered = rendered.replaceAll(entry.key, choose(entry.value));
    }
    return issuer + rendered;
  }
}
