part of 'assets_page.dart';

const _walletDuration = WalletCard.motionDuration;
const _walletSpring = Cubic(.22, .8, .26, 1.035);

class _WalletFold extends StatefulWidget {
  const _WalletFold({
    required this.card,
    required this.details,
    required this.expanded,
    required this.reveal,
    required this.collapse,
    required this.onRevealed,
  });

  final Widget card;
  final Widget? details;
  final bool expanded, reveal;
  final VoidCallback collapse, onRevealed;

  @override
  State<_WalletFold> createState() => _WalletFoldState();
}

class _WalletFoldState extends State<_WalletFold>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(
    vsync: this,
    duration: _walletDuration,
    value: widget.expanded ? 1 : 0,
  )..addListener(_alignCard);
  Widget? _outgoing;
  double? _start, _pullOrigin;
  Drag? _scrollDrag;
  double _pull = 0;
  bool _reduce = false;
  ScrollPosition get _position =>
      Scrollable.of(context, axis: Axis.vertical).position;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduce = MediaQuery.disableAnimationsOf(context);
  }

  @override
  void didUpdateWidget(_WalletFold old) {
    super.didUpdateWidget(old);
    if (old.expanded == widget.expanded) return;
    _outgoing = widget.expanded || _reduce ? null : old.details;
    _start = widget.expanded && widget.reveal ? _position.pixels : null;
    if (_reduce) {
      _motion.value = widget.expanded ? 1 : 0;
    } else if (widget.expanded) {
      _motion.animateTo(1, curve: _walletSpring);
    } else {
      _motion.animateBack(0, curve: _walletSpring).whenCompleteOrCancel(() {
        if (mounted && _motion.isDismissed) setState(() => _outgoing = null);
      });
    }
  }

  // The preceding card may itself be folding. Measure after layout on each
  // frame instead of scrolling to a stale offset or waiting for the fold.
  void _alignCard() {
    if (_start == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _start == null) return;
      final target = context.findRenderObject();
      if (target == null || !target.attached) return;
      final scroll = _position;
      final top = RenderAbstractViewport.of(target)
          .getOffsetToReveal(target, 0)
          .offset;
      final value = _start! + (top - _start!) * _motion.value;
      final offset = value.clamp(
        scroll.minScrollExtent,
        scroll.maxScrollExtent,
      );
      if ((offset - scroll.pixels).abs() > .1) scroll.jumpTo(offset);
      if (_motion.isCompleted) {
        _start = null;
        widget.onRevealed();
      }
    });
  }

  void _dragStart(DragStartDetails details) {
    _start = null;
    _pullOrigin = _position.pixels;
    _pull = 0;
    _scrollDrag = _position.drag(details, () => _scrollDrag = null);
  }

  void _dragEnd(DragEndDetails details, {bool cancel = false}) {
    final origin = _pullOrigin;
    _pullOrigin = null;
    if (origin == null || _scrollDrag == null) return;
    // A short wallet may have no scroll extent even after expansion.
    final distance = _pull;
    if (distance <= 0) {
      _scrollDrag?.end(details);
      return;
    }
    _scrollDrag?.cancel();
    if (!cancel &&
        (distance >= 72 ||
            (distance > 12 && (details.primaryVelocity ?? 0) > 720))) {
      widget.collapse();
    } else if (_reduce) {
      _position.jumpTo(origin);
    } else {
      _position.animateTo(
        origin,
        duration: _walletDuration,
        curve: _walletSpring,
      );
    }
  }

  @override
  void dispose() {
    _scrollDrag?.cancel();
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final details = widget.details ?? _outgoing;
    final card = GestureDetector(
      onVerticalDragStart: widget.expanded ? _dragStart : null,
      onVerticalDragUpdate: widget.expanded
          ? (d) {
              _pull += d.delta.dy;
              _scrollDrag?.update(d);
            }
          : null,
      onVerticalDragEnd: widget.expanded ? _dragEnd : null,
      onVerticalDragCancel: widget.expanded
          ? () => _dragEnd(DragEndDetails(), cancel: true)
          : null,
      child: widget.card,
    );
    return AnimatedBuilder(
      animation: _motion,
      builder: (_, child) {
        final t = _motion.value.clamp(0.0, 1.0);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(height: 16 * t),
            child!,
            if (details != null)
              ClipRect(
                child: Align(
                  alignment: Alignment.topCenter,
                  heightFactor: t,
                  child: IgnorePointer(
                    ignoring: !widget.expanded,
                    child: Opacity(
                      opacity: t * t,
                      child: Transform.translate(
                        offset: Offset(0, -18 * (1 - t)),
                        child: details,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
      child: card,
    );
  }
}
