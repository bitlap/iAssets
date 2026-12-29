part of 'explore_page.dart';

/// A route override is intentionally independent of the saved default.
class _HeadlinePage extends StatefulWidget {
  const _HeadlinePage(this.desk, this.title, this.body, {this.actions});
  final ResearchDesk desk;
  final String title;
  final Widget body;
  final List<Widget>? actions;
  @override
  State<_HeadlinePage> createState() => _HeadlinePageState();
}

class _HeadlinePageState extends State<_HeadlinePage> {
  bool? overrideMode;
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
        return _frame(
          context,
          widget.title,
          _HeadlineMode(
            target: service.available && show
                ? L10n.currentLocale.toLanguageTag()
                : null,
            child: widget.body,
          ),
          actions: [
            if (service.available)
              IconButton(
                key: const ValueKey('toggle-headlines'),
                tooltip: L10n.t(
                  show ? 'showOriginalTitles' : 'translateTitles',
                ),
                color: show ? AppColors.accent : AppColors.textSecondary,
                icon: Icon(
                  show ? Icons.translate_rounded : Icons.translate_outlined,
                  size: 21,
                ),
                onPressed: () => setState(() => overrideMode = !show),
              ),
            ...?widget.actions,
          ],
        );
      },
    );
  }
}

class _HeadlineMode extends InheritedWidget {
  const _HeadlineMode({required this.target, required super.child});
  final String? target;
  @override
  bool updateShouldNotify(_HeadlineMode oldWidget) =>
      target != oldWidget.target;
}

class _Headline extends StatefulWidget {
  const _Headline(
    this.desk,
    this.original, {
    this.number,
    this.detail = false,
    this.maxLines,
  });
  final ResearchDesk desk;
  final String original;
  final int? number, maxLines;
  final bool detail;
  @override
  State<_Headline> createState() => _HeadlineState();
}

class _HeadlineState extends State<_Headline> {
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
  void didUpdateWidget(_Headline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.original != widget.original ||
        oldWidget.desk != widget.desk) {
      _reset();
    }
  }

  void _reset() {
    generation++;
    _stop();
    target = context
        .dependOnInheritedWidgetOfExactType<_HeadlineMode>()
        ?.target;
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

  void _schedule() {
    if (scheduled) return;
    scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scheduled = false;
      if (!mounted || target == null || translated != null) return;
      final box = context.findRenderObject();
      if (box is! RenderBox || !box.hasSize) return;
      final y = box.localToGlobal(Offset.zero).dy;
      final height = MediaQuery.sizeOf(context).height;
      if (!y.isFinite || y + box.size.height < -100 || y > height + 100) return;
      _stop();
      final ticket = generation;
      widget.desk.headlines.lookup(widget.original, target!).then((value) {
        if (mounted && generation == ticket && value != null) {
          setState(() => translated = value);
        }
      });
    });
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = translated ?? widget.original;
    if (widget.detail) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppLayout.listItemGap,
        children: [
          _sectionHeading(Icons.article_outlined, text),
          if (translated != null)
            SelectableText(widget.original, style: _ExploreText.detail),
        ],
      );
    }
    return Text(
      '${widget.number == null ? '' : '[${widget.number}] '}$text',
      style: _ExploreText.title,
      maxLines: widget.maxLines,
      overflow: widget.maxLines == null ? null : TextOverflow.ellipsis,
    );
  }
}
