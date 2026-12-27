part of 'explore_page.dart';

class _StockLine extends StatelessWidget {
  const _StockLine(this.stock, this.isHeld, this.action, {this.market});
  final String? market;
  final ResearchStock stock;
  final bool Function(ResearchStock)? isHeld;
  final Widget action;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Column(
          spacing: AppLayout.listItemGap,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: AppLayout.sectionGap,
              children: [
                Text(stock.code, style: _ExploreText.title),
                if (market != null) Text(market!, style: _ExploreText.detail),
                if (isHeld?.call(stock) == true)
                  SensitiveText(
                    L10n.t('heldScope'),
                    style: TextStyles.body13Bold.copyWith(
                      color: AppColors.accent,
                    ),
                  ),
              ],
            ),
            Text(stock.name, style: _ExploreText.detail),
          ],
        ),
      ),
      action,
    ],
  );
}

class _ResearchPicker extends StatefulWidget {
  const _ResearchPicker(this.initial, this.isHeld);
  final List<ResearchStock> initial;
  final bool Function(ResearchStock)? isHeld;
  @override
  State<_ResearchPicker> createState() => _ResearchPickerState();
}

class _ResearchPickerState extends State<_ResearchPicker> {
  late final chosen = {for (final s in widget.initial) s.id: s};
  List<ResearchStock> results = [];
  final markets = <String, String>{};
  Timer? delay;
  int generation = 0;
  bool loading = false, searching = false;
  String? errorText;
  String last = '';

  void search(String value) {
    delay?.cancel();
    final q = value.trim(), ticket = ++generation;
    last = q;
    setState(() {
      loading = searching = q.isNotEmpty;
      errorText = null;
      results = [];
    });
    if (q.isEmpty) return;
    delay = Timer(const Duration(milliseconds: 350), () async {
      try {
        final hits = await StockSearchService().searchStocks(
          q,
          reportErrors: true,
        );
        if (!mounted || ticket != generation) return;
        setState(() {
          loading = false;
          for (final h in hits) {
            markets[h.secid] = MarketUtil.marketLabel(h.market);
          }
          results = [
            for (final h in hits)
              ResearchStock(
                h.secid,
                h.code,
                h.name,
                h.name == h.originalName ? h.englishName ?? '' : h.originalName,
              ),
          ];
        });
      } catch (e) {
        if (mounted && ticket == generation) {
          setState(() {
            loading = false;
            errorText = e is StockLookupFailure
                ? (e.status == 429
                      ? L10n.t('searchRateLimitShort')
                      : L10n.t('searchFailed'))
                : _problem(e);
          });
        }
      }
    });
  }

  @override
  void dispose() {
    delay?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final list = searching ? results : chosen.values.toList();
    return _frame(
      context,
      L10n.t('researchStocks'),
      Padding(
        padding: _pagePadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SearchInput(L10n.t('searchHint'), search, autofocus: true),
            _gap,
            if (loading)
              const LinearProgressIndicator()
            else if (errorText != null)
              Row(
                children: [
                  Expanded(child: Text(errorText!, style: _ExploreText.detail)),
                  TextButton(
                    onPressed: () => search(last),
                    child: Text(L10n.t('analysisRetry')),
                  ),
                ],
              )
            else if (searching && results.isEmpty)
              Text(L10n.t('searchNotFound'), style: _ExploreText.detail),
            Expanded(
              child: ListView.builder(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                itemCount: list.length,
                itemBuilder: (_, index) {
                  final s = list[index];
                  void toggle() => setState(() {
                    if (chosen.remove(s.id) == null) chosen[s.id] = s;
                  });
                  return InkWell(
                    onTap: toggle,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppLayout.sectionGap,
                      ),
                      child: _StockLine(
                        s,
                        widget.isHeld,
                        market: markets[s.id],
                        Checkbox(
                          activeColor: AppColors.primaryButton,
                          checkColor: AppColors.onAccent,
                          value: chosen.containsKey(s.id),
                          onChanged: (_) => toggle(),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            AppActionButton(
              text: '${L10n.t("btnSave")} · ${chosen.length}',
              onTap: () => Navigator.pop(context, chosen.values.toList()),
            ),
          ],
        ),
      ),
    );
  }
}
