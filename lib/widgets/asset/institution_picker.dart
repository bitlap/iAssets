import '../common/scroll_edges.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../config/institution.dart';
import '../../l10n/l10n.dart';
import '../common/empty_state_widget.dart';
import '../common/sliver_empty_state.dart';
import '../common/action_sheet.dart';
import '../common/app_colors.dart';
import '../common/app_tap_surface.dart';
import '../common/app_ui.dart';
import '../common/form_sheet.dart';

class InstitutionIcon extends StatelessWidget {
  const InstitutionIcon(this.item, {super.key, this.size = 34});
  final Institution item;
  final double size;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size * .23),
    child: ColoredBox(
      color: Colors.white,
      child: SizedBox.square(
        dimension: size,
        child: item.file.endsWith('.svg')
            ? Padding(
                padding: EdgeInsets.all(size * .07),
                child: SvgPicture.asset(item.path, excludeFromSemantics: true),
              )
            : Image.asset(
                item.path,
                cacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                    .ceil(),
                excludeFromSemantics: true,
              ),
      ),
    ),
  );
}

class InstitutionField extends StatelessWidget {
  const InstitutionField({
    super.key,
    required this.value,
    required this.recent,
    this.trading = false,
    required this.onChanged,
  });
  final String? value;
  final bool trading;
  final List<Institution> recent;
  final ValueChanged<String?> onChanged;

  Future<void> _pick(BuildContext context) async {
    FocusScope.of(context).unfocus();
    final result = await showAppBottomSheet<String>(
      context: context,
      builder: (_) => InstitutionPicker(selected: value, recent: recent),
    );
    if (context.mounted && result != null && result != value) onChanged(result);
  }

  @override
  Widget build(BuildContext context) {
    final item = Institution.find(value);
    return AppFormFieldGroup(
      label: L10n.t('institutionOptional'),
      helper: trading ? null : L10n.t('institutionHelp'),
      action: AppFormFieldAction(
        label: L10n.t(trading ? 'clearInstitution' : 'institutionRemove'),
        visible: value != null,
        onTap: value == null ? null : () => onChanged(null),
      ),
      child: AppTapSurface(
        onTap: () => _pick(context),
        child: InputDecorator(
          decoration: appInputDecoration(),
          child: Row(
            children: [
              if (item == null)
                Icon(
                  Icons.account_balance_outlined,
                  color: AppColors.iconMuted,
                  size: 22,
                )
              else
                InstitutionIcon(item, size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  item?.displayName ?? L10n.t('institutionChoose'),
                  style: item == null
                      ? TextStyles.hintText
                      : TextStyles.inputText,
                ),
              ),
              if (item != null) _Region(item),
              Icon(Icons.chevron_right, color: AppColors.iconMuted, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

class _Region extends StatelessWidget {
  const _Region(this.item);
  final Institution item;
  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 95),
    child: Padding(
      padding: const EdgeInsetsDirectional.only(start: 8),
      child: Text(
        Institution.region(item.market),
        style: TextStyles.caption,
        textAlign: TextAlign.end,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
    ),
  );
}

class InstitutionPicker extends StatefulWidget {
  const InstitutionPicker({
    super.key,
    required this.selected,
    required this.recent,
    this.subtitle,
    this.onSubmit,
  });
  final String? subtitle;

  /// 独立补录时直接保存；返回错误时保留搜索和地区，供用户重选或重试。
  final Future<String?> Function(String?)? onSubmit;
  final String? selected;
  final List<Institution> recent;
  @override
  State<InstitutionPicker> createState() => _PickerState();
}

class _PickerState extends State<InstitutionPicker> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  String? _market;
  List<Institution> _results = Institution.all;
  bool _saving = false;
  String? _error;

  Future<void> _choose(String? id) async {
    if (_saving) return;
    final submit = widget.onSubmit;
    if (submit == null || id == widget.selected) {
      Navigator.pop(context, id);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final error = await submit(id);
      if (!mounted) return;
      if (error == null) {
        Navigator.pop(context, id);
      } else {
        setState(() => _error = error);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _filter(String? market) {
    setState(() {
      _error = null;
      _market = market;
      _results = Institution.search(_input.text, market: market);
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Widget _chip(String? market) => Semantics(
    selected: _market == market,
    child: FilterPill(
      label: market == null ? L10n.t('marketAll') : Institution.region(market),
      selected: _market == market,
      borderColor: AppDivider.colorFor(Theme.brightnessOf(context)),
      onTap: () => _filter(market),
    ),
  );

  Widget _recent(Institution item) => Expanded(
    child: Semantics(
      selected: widget.selected == item.id,
      child: AppTapSurface(
        onTap: () => _choose(item.id),
        child: Column(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                InstitutionIcon(item),
                if (widget.selected == item.id)
                  PositionedDirectional(
                    bottom: -3,
                    end: -4,
                    child: CircleAvatar(
                      radius: 8,
                      backgroundColor: AppColors.accent,
                      child: const Icon(
                        Icons.check,
                        size: 12,
                        color: Colors.white,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              item.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyles.caption,
            ),
          ],
        ),
      ),
    ),
  );

  Widget _header() {
    final query = _input.text.trim().isNotEmpty;
    final title = query
        ? L10n.t('institutionResults')
        : _market == null
        ? L10n.t('institutionAll')
        : Institution.region(_market!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _chip(null),
            for (final market in Institution.markets) _chip(market),
          ],
        ),
        const SizedBox(height: 12),
        if (!query &&
            _market == null &&
            widget.onSubmit != null &&
            widget.selected != null)
          TextButton.icon(
            onPressed: () => _choose(null),
            icon: const Icon(Icons.remove_circle_outline, size: 18),
            label: Text(L10n.t('unassignedAccount')),
          ),
        if (!query && _market == null && widget.recent.isNotEmpty) ...[
          Text(L10n.t('institutionRecent'), style: TextStyles.body13Grey),
          const SizedBox(height: 10),
          Row(
            children: [
              ...widget.recent.map(_recent),
              if (widget.recent.length < 4)
                Spacer(flex: 4 - widget.recent.length),
            ],
          ),
          const SizedBox(height: 16),
        ],
        if (_results.isNotEmpty)
          Text('$title (${_results.length})', style: TextStyles.body13Grey),
      ],
    );
  }

  Widget _match(String name, TextStyle style) {
    final query = _input.text.trim();
    if (query.isEmpty) return Text(name, style: style);
    final match = RegExp(
      RegExp.escape(query),
      caseSensitive: false,
    ).firstMatch(name);
    if (match == null) return Text(name, style: style);
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: name.substring(0, match.start)),
          TextSpan(
            text: match[0],
            style: TextStyle(
              color: AppColors.accent,
              fontWeight: FontWeight.w600,
            ),
          ),
          TextSpan(text: name.substring(match.end)),
        ],
      ),
      style: style,
    );
  }

  Widget _row(Institution item) {
    const checkSize = 21.0;
    final selected = widget.selected == item.id;
    return Semantics(
      selected: selected,
      child: AppTapSurface(
        onTap: () => _choose(item.id),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 11),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: AppColors.separator, width: .5),
            ),
          ),
          child: Row(
            children: [
              InstitutionIcon(item),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _match(
                      item.primary,
                      TextStyles.subtitle.copyWith(
                        color: selected
                            ? AppColors.accent
                            : AppColors.textPrimary,
                      ),
                    ),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: _match(item.secondary, TextStyles.caption),
                    ),
                  ],
                ),
              ),
              if (_market == null) _Region(item),
              if (selected)
                Icon(
                  Icons.check_rounded,
                  color: AppColors.accent,
                  size: checkSize,
                )
              else if (_market == null)
                const SizedBox(width: checkSize),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AbsorbPointer(
      absorbing: _saving,
      child: AppFormSheet(
        title: L10n.t('institutionChoose'),
        subtitle: widget.subtitle,
        onClose: _saving ? null : () => Navigator.pop(context),
        showHeaderDivider: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppFormSpacing.inset,
              ),
              child: TextField(
                controller: _input,
                onChanged: (_) => _filter(_market),
                autocorrect: false,
                textInputAction: TextInputAction.search,
                style: TextStyles.bodyRegular,
                decoration: InputDecoration(
                  filled: true,
                  fillColor: AppColors.surfaceMuted,
                  hintText: L10n.t('institutionSearch'),
                  hintStyle: TextStyles.body13Grey,
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _input.text.isEmpty
                      ? null
                      : IconButton(
                          onPressed: () {
                            _input.clear();
                            _filter(_market);
                          },
                          icon: const Icon(Icons.cancel_outlined),
                          tooltip: MaterialLocalizations.of(context)
                              .clearButtonTooltip,
                        ),
                  border: OutlineInputBorder(
                    borderSide: BorderSide.none,
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
            if (_saving) const LinearProgressIndicator(minHeight: 2),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppFormSpacing.inset,
                  8,
                  AppFormSpacing.inset,
                  0,
                ),
                child: Text(
                  _error!,
                  style: TextStyles.body13.copyWith(color: AppColors.danger),
                ),
              ),
            Expanded(
              child: CustomScrollView(
                controller: _scroll,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                      AppFormSpacing.inset,
                      12,
                      AppFormSpacing.inset,
                      0,
                    ),
                    sliver: SliverToBoxAdapter(child: _header()),
                  ),
                  if (_results.isEmpty)
                    SliverEmptyState(
                      footer: _market == null
                          ? null
                          : TextButton(
                              onPressed: () => _filter(null),
                              child: Text(L10n.t('institutionSearchAll')),
                            ),
                      child: EmptyStateWidget(
                        icon: Icons.search_off_outlined,
                        title: L10n.t('institutionEmpty'),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(
                        AppFormSpacing.inset,
                        0,
                        AppFormSpacing.inset,
                        12,
                      ),
                      sliver: SliverList.builder(
                        itemCount: _results.length,
                        itemBuilder: (_, i) => _row(_results[i]),
                      ),
                    ),
                ],
              ).withScrollEdges(),
            ),
          ],
        ),
      ),
    ),
  );
}
