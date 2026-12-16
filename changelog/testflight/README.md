# TestFlight 测试说明

[3.2.0（69）](../../docs/release-checks/3.2.0-69-testflight.md) 已在内部测试群可用。请用测试数据检查今日曲线未选中时的删除提示、股票卡片右上角的金额和资产操作记录中的时间。32 个地区的测试说明已回读，真机安装待验证。

[3.2.0（68）](../../docs/release-checks/3.2.0-68-testflight.md) 已在内部测试群可用。请用测试数据检查股票页今日曲线的「删除选中数据」与「重置今日曲线」。导入测试备份后，核对每日历史是否保留，今日曲线是否从首次有效刷新开始。32 个地区的说明已回读，真机安装待验证。

[3.2.0（67）](../../docs/release-checks/3.2.0-67-testflight.md) 已在内部测试群可用。请按地区和名称搜索银行、钱包或证券，检查资产名旁的图标和机构名称，切换语言检查主标题、地区和英文副标题。32 个地区的测试说明已回读，真机安装仍待验证。

[3.2.0（66）](../../docs/release-checks/3.2.0-66-testflight.md) 已在内部测试群可用。请在各类资产中搜索、更换或移除银行与钱包标识，核对操作记录、资产名称和金额。32 个地区的测试说明已回读，真机安装仍待验证。

[3.2.0（65）](../../docs/release-checks/3.2.0-65-testflight.md) 已在内部测试群可用。重点检查金额显示与输入、全部持仓的排序和占比。32 个地区的测试说明已回读，真机安装仍待验证。

[3.1.0（63）](../../docs/release-checks/3.1.0-63-testflight.md) 已在内部测试群可用，32 个地区的测试说明及 Beta 描述已回读。实际安装仍待验证。[构建 64](../../docs/release-checks/3.1.0-64-app-store.md) 用于 App Store 送审。`builds.json` 中的 64 仅配置说明生成方式，不代表向内测群分发。

`<版本>/<App 语言代码>.txt` 保存两条测试重点、必要限制及反馈链接，覆盖语言注册表全部语言。What to Test 面向本次测试，不重复完整版本日志；产品描述另见 `changelog/app_store/`。

```bash
python3 scripts/testflight_release_notes.py --version <版本> --build <构建号> --language zh
python3 scripts/test_testflight_release_notes.py
```

`builds.json` 可用 `includeChangelog: false` 仅输出版本、构建号及测试说明；需要更新条目时可指定 `entryStart` / `entryEnd`，未配置的整数构建沿用完整日志，CI 等含点号的构建默认只输出测试重点和限制。例如 `1000.0.1` 直接使用实际编号，无需逐个登记。其他语言的更新条目需以 `--translations-dir` 提供对应译文，缺失时不回退英文。生成器检查两条测试重点、反馈链接及 4000 字符上限。

日志整理后，旧范围标为 `historical`，当前源码拒绝重建历史说明；须在对应发布记录的原始源码提交中生成。不得用新文案覆盖旧构建。实际上传时逐构建、逐平台 locale 保存并回读；平台不支持的语言保留本地译文，记录拒绝结果和回退限制。

流程见 [发布指南](../../scripts/README.md)，逐次结果见 [发布记录](../../docs/release-checks/index.md)。本地译文、后台保存、母语者审校与真机验证分别记录。
