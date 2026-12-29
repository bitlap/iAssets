part of 'explore_page.dart';

String _retryLabel(DateTime until, {required bool persistent}) {
  final remaining = (until.difference(DateTime.now()).inMilliseconds / 1000)
      .ceil();
  final time = persistent
      ? AppDateTime.timestamp(until, seconds: true)
      : reportDuration(Duration(seconds: remaining < 1 ? 1 : remaining));
  return '${L10n.t("analysisRetry")} · $time';
}

String _problem(Object error, {bool model = false, bool persistent = false}) {
  if (error is LimitReached) return L10n.t('callsFull');
  final failure = ResearchFailure.from(error);
  final until = failure.retryAt;
  if (until != null && until.isAfter(DateTime.now())) {
    if (!persistent && failure.status == 429) {
      final seconds = (until.difference(DateTime.now()).inMilliseconds / 1000)
          .ceil();
      return L10n.t('searchRateLimit')
          .replaceAll('{secs}', _count(seconds < 1 ? 1 : seconds));
    }
    return '${L10n.t(failure.key)}\n${_retryLabel(until, persistent: persistent)}';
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
    style: TextStyles.inputText,
    controller: controller,
    key: widget.fieldKey,
    autofocus: widget.autofocus,
    autocorrect: false,
    enableSuggestions: false,
    textInputAction: TextInputAction.search,
    decoration: _searchDecoration(
      context,
      widget.hint,
      controller.text.isEmpty
          ? null
          : () {
              setState(controller.clear);
              widget.changed('');
            },
    ),
    onChanged: (value) {
      setState(() {});
      widget.changed(value);
    },
  );
}
