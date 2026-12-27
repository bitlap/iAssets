part of 'explore_page.dart';

class _GoogleLookup extends StatefulWidget {
  const _GoogleLookup(this.agent, this.desk, this.item);
  final ResearchAgent agent;
  final ResearchDesk desk;
  final PublicEvidence item;
  @override
  State<_GoogleLookup> createState() => _GoogleLookupState();
}

class _GoogleLookupState extends State<_GoogleLookup> {
  bool busy = false;
  Future<void> search() async {
    if (busy) return;
    setState(() => busy = true);
    final agent = widget.agent;
    final key = ResearchCredential(agent);
    final calls = ModelCalls(
      widget.desk.archive.db,
      agent.id,
      budget: key.budget,
    );
    bool active() =>
        mounted &&
        widget.agent == agent &&
        ModalRoute.of(context)?.isCurrent == true;
    try {
      final token = await key.forReport(calls.db);
      if (!active()) return;
      if (token == null) throw const ResearchFailure('selectTestedModel');
      final provider = BriefProvider(
        agent.profile.service,
        token: token,
        onTokens: calls.recordTokens,
        onCapabilities: (features) async {
          if (active()) await key.recordCapabilities(calls.db, features);
        },
      );
      final result = await calls.googleSearch(
        () => provider.googleSearch(agent.profile, widget.item),
      );
      if (!mounted || !active()) return;
      await Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => _GoogleSearchPage(result)),
      );
    } catch (e) {
      if (mounted && active()) {
        CenterToast.error(context, _problem(e, model: true));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: appOptionTile(
      key: ValueKey('google-search-${widget.item.id}'),
      contentPadding: EdgeInsets.zero,
      leading: busy
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(Icons.travel_explore, color: AppColors.accent),
      title: Text('Google Search', style: TextStyles.bodyMedium),
      subtitle: _tileDetail(
        Text(L10n.t('googleSearchNotice'), style: TextStyles.body13Grey),
      ),
      onTap: busy ? null : search,
    ),
  );
}

class _GoogleSearchPage extends StatefulWidget {
  const _GoogleSearchPage(this.result);
  final GoogleResult result;
  @override
  State<_GoogleSearchPage> createState() => _GoogleSearchPageState();
}

class _GoogleSearchPageState extends State<_GoogleSearchPage> {
  WebViewController? controller;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    prepare();
  }

  Future<void> prepare() async {
    try {
      final web = WebViewController();
      await web.setJavaScriptMode(JavaScriptMode.disabled);
      await web.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) async {
            final url = Uri.tryParse(request.url);
            if (request.url == 'about:blank' || url?.scheme == 'data') {
              return NavigationDecision.navigate;
            }
            if (url != null &&
                url.scheme == 'https' &&
                url.host.isNotEmpty &&
                url.userInfo.isEmpty) {
              await open(url);
            }
            return NavigationDecision.prevent;
          },
        ),
      );
      // Only Google's supplied markup is HTML. Neither the answer nor feed
      // fields are interpolated here. Disable scripts and remote subresources.
      await web.loadHtmlString(
        '''<!doctype html><meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none';style-src 'unsafe-inline';img-src data:;base-uri 'none';form-action 'none'">
${widget.result.suggestions}''',
      );
      if (mounted) setState(() => controller = web);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  Future<void> open(Uri url) async {
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    if (mounted) CenterToast.error(context, L10n.t('proLinkError'));
  }

  @override
  Widget build(BuildContext context) {
    final web = controller;
    return _frame(
      context,
      'Google Search',
      web == null
          ? Center(
              child: failed
                  ? Text(L10n.t('exploreFailure'))
                  : const CircularProgressIndicator(),
            )
          : SafeArea(
              child: Column(
                children: [
                  Expanded(
                    child: ListView(
                      padding: _pagePadding,
                      children: [
                        Text(
                          widget.result.answer,
                          style: TextStyles.bodyRegular,
                        ),
                        _gap,
                        for (final link in widget.result.links)
                          TextButton(
                            onPressed: () => open(link.url),
                            child: Text(link.title),
                          ),
                      ],
                    ),
                  ),
                  SizedBox(height: 144, child: WebViewWidget(controller: web)),
                ],
              ),
            ),
    );
  }
}
