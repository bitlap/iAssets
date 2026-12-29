part of 'explore_page.dart';

/// A route override is intentionally independent of the saved default.
class _HeadlinePage extends StatefulWidget {
  const _HeadlinePage(
    this.desk,
    this.title,
    this.body, {
    this.actions,
    this.embedded = false,
  });
  final bool embedded;
  final ResearchDesk desk;
  final String title;
  final Widget body;
  final List<Widget>? actions;
  @override
  State<_HeadlinePage> createState() => _HeadlinePageState();
}

class _HeadlinePageState extends State<_HeadlinePage> {
  bool? overrideMode;
  final readers = <_ReadingTextState>{};
  bool busy = false, hasTranslation = false, queued = false;
  int revision = 0;

  void syncStatus() {
    if (queued) return;
    queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      queued = false;
      if (!mounted) return;
      final active = readers.any((r) => r.translated != null && r.visible());
      if (active != hasTranslation) setState(() => hasTranslation = active);
    });
  }

  Future<void> toggle() async {
    if (busy) return;
    final visible = readers.where((r) => r.visible()).toList();
    if (visible.any((r) => r.translated != null)) {
      setState(() => overrideMode = false);
      return;
    }
    final tag = L10n.currentLocale.toLanguageTag();
    final service = widget.desk.headlines;
    final items = [
      for (final r in visible) (r.widget.original, r.widget.publicTitle),
    ];
    setState(() => busy = true);
    try {
      Future<bool> translate() async => (await Future.wait([
        for (final (text, public) in items)
          service.lookup(text, tag, publicTitle: public),
      ])).any((value) => value != null);
      var success = await translate();
      bool current() =>
          mounted &&
          L10n.currentLocale.toLanguageTag() == tag &&
          (ModalRoute.of(context)?.isCurrent ?? true);
      if (!current()) return;
      if (!success) {
        final status = await service.prepare(
          items.map((e) => e.$1),
          tag,
          L10n.t('btnCancel'),
        );
        if (!current() || status == 'cancelled') return;
        if (status == 'ready') success = await translate();
        if (!current()) return;
        if (!success && mounted) {
          CenterToast.warning(
            context,
            L10n.t(
              status == 'same'
                  ? 'translationSameLanguage'
                  : 'translationUnavailable',
            ),
          );
          return;
        }
      }
      if (mounted) {
        setState(() {
          overrideMode = true;
          revision++;
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void initState() {
    super.initState();
    unawaited(widget.desk.headlines.initialize());
  }

  @override
  Widget build(BuildContext context) {
    final service = widget.desk.headlines;
    return ListenableBuilder(
      listenable: Listenable.merge([service, L10n.notifier]),
      builder: (_, _) {
        final show = overrideMode ?? service.automatic;
        final active = show && hasTranslation;
        final body = _HeadlineMode(
          owner: this,
          revision: revision,
          target: service.available && show
              ? L10n.currentLocale.toLanguageTag()
              : null,
          child: NotificationListener<ScrollNotification>(
            onNotification: (_) {
              syncStatus();
              return false;
            },
            child: widget.body,
          ),
        );
        final actions = <Widget>[
          if (service.available)
            IconButton(
              key: const ValueKey('toggle-headlines'),
              tooltip: L10n.t(
                active ? 'showOriginalText' : 'showTranslatedText',
              ),
              color: active ? AppColors.accent : AppColors.textSecondary,
              icon: busy
                  ? const SizedBox.square(
                      dimension: 19,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.language_rounded, size: 21),
              onPressed: busy ? null : toggle,
            ),
          ...?widget.actions,
        ];
        if (widget.embedded) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: _searchPadding,
                child: _sectionHeading(
                  Icons.history,
                  widget.title,
                  trailing: actions.firstOrNull,
                ),
              ),
              Expanded(child: body),
            ],
          );
        }
        return _frame(context, widget.title, body, actions: actions);
      },
    );
  }
}

class _HeadlineMode extends InheritedWidget {
  const _HeadlineMode({
    required this.owner,
    required this.revision,
    required this.target,
    required super.child,
  });
  final _HeadlinePageState owner;
  final int revision;
  final String? target;
  @override
  bool updateShouldNotify(_HeadlineMode oldWidget) =>
      target != oldWidget.target ||
      revision != oldWidget.revision ||
      owner != oldWidget.owner;
}

class _ReadingText extends StatefulWidget {
  const _ReadingText(
    this.desk,
    this.original, {
    this.number,
    this.publicTitle = false,
    this.style,
    this.selectable = false,
    this.ai = false,
    this.detail = false,
    this.maxLines,
  });
  final ResearchDesk desk;
  final String original;
  final int? number, maxLines;
  final bool ai, detail, publicTitle, selectable;
  final TextStyle? style;
  @override
  State<_ReadingText> createState() => _ReadingTextState();
}

class _ReadingTextState extends State<_ReadingText> {
  _HeadlinePageState? owner;
  String? target, translated;
  ScrollPosition? position;
  bool scheduled = false;
  int generation = 0;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reset();
  }

  @override
  void didUpdateWidget(_ReadingText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.original != widget.original ||
        oldWidget.publicTitle != widget.publicTitle ||
        oldWidget.desk != widget.desk) {
      _reset();
    }
  }

  void _reset() {
    generation++;
    _stop();
    final mode = context.dependOnInheritedWidgetOfExactType<_HeadlineMode>();
    owner?.readers.remove(this);
    owner = mode?.owner;
    owner?.readers.add(this);
    owner?.syncStatus();
    target = mode?.target;
    final tag = target;
    translated = tag == null
        ? null
        : widget.desk.headlines.peek(widget.original, tag);
    if (tag == null || translated != null) return;
    position = Scrollable.maybeOf(context)?.position;
    position?.addListener(_schedule);
    _schedule();
  }

  void _stop() {
    position?.removeListener(_schedule);
    position = null;
  }

  bool visible([double margin = 0]) {
    if (!mounted) return false;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    final y = box.localToGlobal(Offset.zero).dy;
    return y.isFinite &&
        y + box.size.height > -margin &&
        y < MediaQuery.sizeOf(context).height + margin;
  }

  void _schedule() {
    if (scheduled) return;
    scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scheduled = false;
      if (!mounted || target == null || translated != null) return;
      if (!visible(100)) return;
      _stop();
      final ticket = generation;
      widget.desk.headlines
          .lookup(widget.original, target!, publicTitle: widget.publicTitle)
          .then((value) {
            if (mounted && generation == ticket && value != null) {
              setState(() => translated = value);
              owner?.syncStatus();
            }
          });
    });
  }

  @override
  void dispose() {
    owner?.readers.remove(this);
    owner?.syncStatus();
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = translated ?? widget.original;
    if (widget.detail || widget.selectable) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppLayout.listItemGap,
        children: [
          if (widget.detail)
            _sectionHeading(Icons.article_outlined, text)
          else if (widget.ai)
            SelectableText.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: 'AI  ',
                    style: _ExploreText.detail.copyWith(
                      color: AppColors.accent,
                    ),
                  ),
                  TextSpan(text: text),
                ],
              ),
              style: widget.style,
            )
          else
            SelectableText(text, style: widget.style),
          if (translated != null)
            SelectableText(widget.original, style: _ExploreText.detail),
        ],
      );
    }
    return Text(
      '${widget.number == null ? '' : '[${widget.number}] '}$text',
      style: widget.style ?? _ExploreText.title,
      maxLines: widget.maxLines,
      overflow: widget.maxLines == null ? null : TextOverflow.ellipsis,
    );
  }
}
