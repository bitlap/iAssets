part of 'explore_page.dart';

String _limitLabel(CallLimit mode) => L10n.t('calls${mode.name}');

class _ModelList extends StatefulWidget {
  const _ModelList({
    required this.models,
    this.selection,
    required this.ready,
    required this.users,
    required this.edit,
    required this.remove,
  });
  final ModelProfile? selection;
  final bool Function(ModelProfile) ready;
  final List<ModelProfile> Function() models;
  final List<String> Function(ModelProfile) users;
  final Future<void> Function(ModelProfile, ModelProfile?) edit;
  final Future<void> Function(ModelProfile) remove;
  @override
  State<_ModelList> createState() => _ModelListState();
}

class _ModelListState extends State<_ModelList> {
  bool busy = false;

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } catch (_) {
      if (mounted) CenterToast.error(context, L10n.t('assetSaveFailed'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> search() => run(() async {
    final model = await ResearchNavigation.of(context)
        .push<ModelProfile>('model-search', (_) => const _ModelPicker());
    if (!mounted || model == null) return;
    final existing = widget.models().where(model.matches).firstOrNull;
    if (widget.selection != null &&
        existing != null &&
        widget.ready(existing)) {
      Navigator.pop(context, existing);
      return;
    }
    await widget.edit(existing ?? model, existing);
  });

  Future<void> remove(ModelProfile model) => run(() async {
    final users = widget.users(model);
    final confirmed = await ConfirmDeleteDialog.show(
      context,
      title: L10n.t('removeModel'),
      content: [model.vendorLabel, if (model.remote) model.model].join(' · '),
      details: !model.remote && users.isEmpty
          ? null
          : Column(
              spacing: AppLayout.listItemGap,
              children: [
                if (model.remote)
                  Text(
                    L10n.t('removeModelKey'),
                    textAlign: TextAlign.center,
                    style: _ExploreText.body,
                  ),
                if (users.isNotEmpty) ...[
                  Text(
                    L10n.t('unlinkModelAgents'),
                    textAlign: TextAlign.center,
                    style: _ExploreText.detail,
                  ),
                  Text(
                    users.join(L10n.listSeparator),
                    textAlign: TextAlign.center,
                    style: _ExploreText.title,
                  ),
                ],
              ],
            ),
    );
    if (mounted && confirmed) await widget.remove(model);
  });

  Widget row(ModelProfile model) {
    final name = model.remote ? model.model : model.vendorLabel;
    if (widget.selection case final current?) {
      final checked = current.matches(model);
      return appOptionTile(
        key: ValueKey(ResearchCredential.forModel(model).account),
        title: Text(name, style: _ExploreText.title),
        subtitle: model.remote
            ? _modelSubtitle(
                model,
                '${model.vendorLabel} · ${BriefProvider.target(model).host}',
              )
            : null,
        trailing: checked
            ? Icon(Icons.check_rounded, color: AppColors.accent)
            : null,
        onTap: () => Navigator.pop(context, model),
      );
    }
    return appOptionTile(
      key: ValueKey(ResearchCredential.forModel(model).account),
      title: Text(name, style: _ExploreText.title),
      subtitle: model.remote ? _modelSubtitle(model, model.vendorLabel) : null,
      onTap: model.remote ? () => run(() => widget.edit(model, model)) : null,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (model.remote)
            IconButton(
              tooltip: L10n.t('recordsEditTitle').replaceAll('{desc}', name),
              icon: Icon(
                Icons.edit_outlined,
                color: AppColors.accent,
                size: 20,
              ),
              onPressed: () => run(() => widget.edit(model, model)),
            ),
          IconButton(
            tooltip: L10n.t('btnDelete'),
            icon: Icon(Icons.delete_outline, color: _deleteColor, size: 20),
            onPressed: () => remove(model),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final models = widget.selection == null
        ? widget.models()
        : widget.models().where(widget.ready).toList();
    final header = <Widget>[
      _options([
        appOptionTile(
          key: const ValueKey('catalog'),
          leading: Icon(Icons.search, color: AppColors.accent, size: 20),
          title: Text(
            L10n.t('addModelSearch'),
            style: _ExploreText.title.copyWith(color: AppColors.accent),
          ),
          trailing: _disclosure,
          onTap: search,
        ),
      ]),
      _gap,
      _sectionHeading(
        Icons.hub_outlined,
        L10n.t('configuredModels'),
        subtitle: models.isEmpty ? null : _sectionTotal(models.length),
      ),
      if (widget.selection != null && models.isNotEmpty) ...[
        _gap,
        _explanation('researchDisclaimer'),
      ],
    ];
    return PopScope(
      canPop: !busy,
      child: _frame(
        context,
        L10n.t('exploreModel'),
        AbsorbPointer(
          absorbing: busy,
          child: models.isEmpty
              ? _emptyResults(
                  icon: Icons.hub_outlined,
                  title: L10n.t('profitNoData'),
                  header: [
                    ...header,
                    if (widget.selection == null) ...[
                      _gap,
                      const _ModelCallGuide(),
                    ],
                  ],
                )
              : ListView(
                  padding: _pagePadding,
                  children: [
                    ...header,
                    _gap,
                    _options([for (final m in models) row(m)]),
                    if (widget.selection == null) ...[
                      _gap,
                      const _ModelCallGuide(),
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}

extension _ModelDisplay on ModelProfile {
  String get vendorLabel => service == ModelService.custom
      ? Uri.tryParse(endpoint)?.host ?? 'HTTPS'
      : _service(service);
}

class _ModelCallGuide extends StatelessWidget {
  const _ModelCallGuide();
  @override
  Widget build(BuildContext context) => DetailPanel.list(
    child: ExpansionTile(
      minTileHeight: AppOptionSpacing.height,
      key: const PageStorageKey('model-call-guide'),
      tilePadding: EdgeInsets.zero,
      shape: const Border(),
      collapsedShape: const Border(),
      title: _sectionHeading(Icons.info_outline, L10n.t('modelUsageGuide')),
      childrenPadding: const EdgeInsets.only(bottom: AppFormSpacing.action),
      children: [
        for (final (index, entry) in const [
          (Icons.hub_outlined, 'modelUsageWhen'),
          (Icons.visibility_outlined, 'modelUsageFree'),
          (Icons.tune_rounded, 'modelUsageSave'),
          (Icons.speed_outlined, 'callsInfo'),
        ].indexed) ...[
          if (index > 0) const AppDivider(),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppLayout.sectionGap,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                  entry.$1,
                  size: _sectionIconSize,
                  color: AppColors.accent,
                ),
              ),
              Expanded(child: Text(L10n.t(entry.$2), style: _ExploreText.body)),
            ],
          ),
        ],
      ],
    ),
  );
}

class _ModelKey extends StatefulWidget {
  const _ModelKey(
    this.profile,
    this.calls, {
    super.key,
    required this.onCommit,
  });
  final Future<void> Function(ResearchCredential) onCommit;
  final ModelProfile profile;
  final ModelCalls calls;
  @override
  State<_ModelKey> createState() => _ModelKeyState();
}

class _ModelKeyState extends State<_ModelKey>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  late final credential = ResearchCredential.forModel(widget.profile);
  final controller = TextEditingController(), limit = TextEditingController();
  ModelUsage? usage;
  Set<ModelFeature> verified = const {};
  CallLimit mode = CallLimit.unlimited;
  Object? failure;
  bool pending = false, saved = false, tested = false, loadFailed = false;
  bool granted = false, draftGrant = false;
  bool get replacingKey => saved && controller.text.trim().isNotEmpty;
  bool get sharing => saved && !replacingKey ? granted : draftGrant;

  Future<void> _toggleSharing(bool value) async {
    if (pending) return;
    if (!saved || replacingKey) {
      setState(() => draftGrant = value);
      return;
    }
    setState(() => pending = true);
    try {
      await credential.setReportSharing(widget.calls.db, value);
      if (mounted) setState(() => granted = value);
    } catch (_) {
      if (mounted) CenterToast.error(context, L10n.t('operationStorageError'));
    } finally {
      if (mounted) setState(() => pending = false);
    }
  }

  int get cap =>
      mode == CallLimit.unlimited ? 0 : int.tryParse(limit.text.trim()) ?? 0;
  bool get dirty => mode != usage?.mode || cap != usage?.cap;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (loadFailed) setState(() => loadFailed = false);
    try {
      final state = await widget.calls.usage();
      final exists = await credential.exists();
      final allowed = exists && await credential.allowsReports(widget.calls.db);
      final capabilities = exists
          ? await credential.capabilities(widget.calls.db)
          : const <ModelFeature>{};
      if (!mounted) return;
      setState(() {
        usage = state;
        mode = state.mode;
        if (state.cap > 0) limit.text = state.cap.toString();
        saved = exists;
        granted = allowed;
        verified = capabilities;
      });
    } catch (_) {
      if (mounted) setState(() => loadFailed = true);
    }
  }

  @override
  void dispose() {
    controller.dispose();
    limit.dispose();
    super.dispose();
  }

  Future<void> _perform(Future<void> Function() action) async {
    if (pending) return;
    FocusScope.of(context).unfocus();
    setState(() {
      pending = true;
      failure = null;
    });
    try {
      await action();
      if (mounted) CenterToast.success(context, L10n.t('callsOK'));
    } catch (e) {
      if (mounted) {
        failure = e is LimitReached ? e : ResearchFailure.from(e);
        CenterToast.error(context, _problem(failure!, model: true));
      }
    } finally {
      try {
        final current = await widget.calls.usage();
        if (mounted) setState(() => usage = current);
      } catch (_) {
        if (mounted) setState(() => loadFailed = true);
      }
      if (mounted) setState(() => pending = false);
    }
  }

  Future<void> _test() async {
    if (!sharing) return;
    setState(() => tested = false);
    final typed = controller.text.trim();
    final token = typed.isEmpty && saved ? await credential.read() : typed;
    if (token.trim().isEmpty) throw const FormatException();
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    final p = widget.profile;
    try {
      if (!await widget.calls.test(p, BriefProvider(p.service, token: token))) {
        throw const FormatException();
      }
    } on ResearchFailure catch (error) {
      if (typed.isEmpty && saved && error.status == 401) {
        await credential.clearVerification(widget.calls.db);
        granted = false;
        verified = const {};
      }
      rethrow;
    }
    if (typed.isEmpty && saved) {
      await credential.saveTested(widget.calls, p, token);
    }
    if (mounted) setState(() => tested = true);
  }

  Future<void> _save() => _perform(() async {
    final token = controller.text.trim();
    if (!sharing ||
        token.isEmpty ||
        !tested ||
        !widget.calls.verified(widget.profile, token)) {
      throw StateError('Test required');
    }
    await widget.calls.clearCache();
    if (!mounted) return;
    await credential.saveTested(widget.calls, widget.profile, token);
    if (!mounted) return;
    if (mounted) await widget.onCommit(credential);
  });

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final state = usage;
    final p = widget.profile;
    final Widget content;
    if (loadFailed) {
      content = Column(
        children: [
          Text(L10n.t('operationStorageError'), style: _ExploreText.detail),
          TextButton(onPressed: _load, child: Text(L10n.t('analysisRetry'))),
        ],
      );
    } else if (state == null) {
      content = const Center(child: CircularProgressIndicator());
    } else {
      final access = DetailPanel(
        children: [
          _sectionHeading(Icons.key_outlined, 'API Key *'),

          TextField(
            style: TextStyles.inputText,
            key: const ValueKey('model-secret'),
            controller: controller,
            enabled: !pending,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            enableIMEPersonalizedLearning: false,
            decoration: appInputDecoration().copyWith(
              hintText: saved ? '••••••••' : 'API Key / API Secret',
            ),
            onChanged: (_) => setState(() {
              if (saved && controller.text.trim().isEmpty) draftGrant = false;
              tested = false;
              failure = null;
            }),
          ),
          if (failure != null)
            Semantics(
              liveRegion: true,
              child: Text(
                _problem(failure!, model: true, persistent: true),
                style: _ExploreText.detail.copyWith(
                  color: AppColors.warningText,
                ),
              ),
            ),
          if (!tested) Text(L10n.t('modelTestFee'), style: _ExploreText.detail),
          if (!tested || controller.text.trim().isEmpty)
            AppActionButton(
              text: tested ? '✓ ${L10n.t("cryptoTest")}' : L10n.t('cryptoTest'),
              loading: pending,
              onTap:
                  pending ||
                      !sharing ||
                      tested ||
                      dirty ||
                      state.exhausted ||
                      (controller.text.trim().isEmpty && !saved)
                  ? null
                  : () => _perform(_test),
            ),
          if (tested && controller.text.trim().isNotEmpty)
            AppActionButton(
              text: L10n.t('btnSave'),
              onTap: !sharing || dirty || pending ? null : _save,
            ),
        ],
      );
      final quota = DetailPanel.list(
        child: ExpansionTile(
          minTileHeight: AppOptionSpacing.height,
          tilePadding: EdgeInsets.zero,
          shape: const Border(),
          collapsedShape: const Border(),
          initiallyExpanded: state.exhausted,
          title: _sectionHeading(
            Icons.speed_outlined,
            L10n.t('modelCallLimit'),
          ),
          subtitle: _tileDetail(
            Text(
              [
                _limitLabel(state.mode),
                if (state.mode != CallLimit.unlimited)
                  '${formatModelCount(state.mode == CallLimit.daily ? state.today : state.total)} / ${formatModelCount(state.cap)}',
                if (state.exhausted) L10n.t('callsFull'),
              ].join(' · '),
              style: state.exhausted
                  ? _ExploreText.detail.copyWith(color: AppColors.warningText)
                  : _ExploreText.detail,
            ),
          ),
          childrenPadding: const EdgeInsets.only(bottom: AppFormSpacing.action),
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppLayout.sectionGap,
              children: [
                Wrap(
                  spacing: AppLayout.sectionGap,
                  children: [
                    for (final value in CallLimit.values)
                      appChoiceChip(
                        embedded: true,
                        label: Text(_limitLabel(value)),
                        selected: mode == value,
                        onSelected: pending
                            ? null
                            : (_) => setState(() => mode = value),
                      ),
                  ],
                ),
                if (mode != CallLimit.unlimited)
                  AppFormFieldGroup(
                    label: _limitLabel(mode),
                    child: TextField(
                      style: TextStyles.inputText,
                      controller: limit,
                      enabled: !pending,
                      keyboardType: TextInputType.number,
                      maxLength: 9,
                      decoration: appInputDecoration().copyWith(
                        counterText: '',
                        errorText: limit.text.isNotEmpty && cap < 1
                            ? L10n.t('operationInvalidData')
                            : null,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                _explanation('callsInfo'),
                if (dirty)
                  AppActionButton(
                    text: L10n.t('btnSave'),
                    onTap: pending || (mode != CallLimit.unlimited && cap < 1)
                        ? null
                        : () =>
                              _perform(() => widget.calls.configure(mode, cap)),
                  ),
              ],
            ),
          ],
        ),
      );
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppLayout.sectionGap,
        children: [
          _ModelSharingPanel(
            profile: p,
            allowed: sharing,
            onChanged: pending ? null : _toggleSharing,
          ),
          access,
          _capabilityPanel(
            p,
            controller.text.trim().isEmpty ? verified : const {},
          ),
          if (saved || state.total > 0) ModelUsagePanel(state),
          quota,
        ],
      );
    }
    return content;
  }
}
