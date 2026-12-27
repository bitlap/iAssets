part of 'explore_page.dart';

String _problem(Object error, {bool model = false, bool persistent = false}) {
  if (error is LimitReached) return L10n.t('callsFull');
  final failure = ResearchFailure.from(error);
  final until = failure.retryAt;
  if (until != null && until.isAfter(DateTime.now())) {
    if (persistent) {
      final retry = AppDateTime.timestamp(until.toLocal(), seconds: true);
      return '${L10n.t(failure.key)}\n${L10n.t("analysisRetry")} · $retry';
    }
    final seconds = (until.difference(DateTime.now()).inMilliseconds / 1000)
        .ceil()
        .clamp(1, 86400);
    if (failure.status == 429) {
      return L10n.t('searchRateLimit').replaceAll('{secs}', _count(seconds));
    }
  }
  return [
    L10n.t(
      model && failure.key == 'aiAccessDenied' ? 'aiModelAccess' : failure.key,
    ),
    if (failure.status != null) 'HTTP ${failure.status}',
  ].join(' · ');
}

class _SearchInput extends StatefulWidget {
  const _SearchInput(
    this.hint,
    this.changed, {
    this.fieldKey,
    this.autofocus = false,
  });
  final String hint;
  final ValueChanged<String> changed;
  final Key? fieldKey;
  final bool autofocus;
  @override
  State<_SearchInput> createState() => _SearchInputState();
}

class _SearchInputState extends State<_SearchInput> {
  final controller = TextEditingController();
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    key: widget.fieldKey,
    autofocus: widget.autofocus,
    autocorrect: false,
    enableSuggestions: false,
    textInputAction: TextInputAction.search,
    decoration: appInputDecoration().copyWith(
      prefixIcon: const Icon(Icons.search),
      hintText: widget.hint,
      hintMaxLines: 1,
      suffixIcon: controller.text.isEmpty
          ? null
          : IconButton(
              tooltip: MaterialLocalizations.of(context).clearButtonTooltip,
              icon: const Icon(Icons.close, size: 18),
              onPressed: () {
                controller.clear();
                setState(() {});
                widget.changed('');
              },
            ),
    ),
    onChanged: (value) {
      setState(() {});
      widget.changed(value);
    },
  );
}

Widget _noMatches() => SingleChildScrollView(
  child: EmptyStateWidget(
    icon: Icons.search_off_outlined,
    title: L10n.t('aiNoMatch'),
  ),
);
