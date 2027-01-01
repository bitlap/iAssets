import 'app_filter_tabs.dart';
import '../../l10n/l10n.dart';
import 'app_option_tile.dart';

import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../config/app_config.dart';
import '../../utils/center_toast.dart';
import 'action_sheet.dart';
import '../common/confirm_delete_dialog.dart';
import '../common/file_browser_dialog.dart';
import '../../services/backup_service.dart';
import '../pro/pro_page.dart';

class BackupDialog extends StatefulWidget {
  final BuildContext? rootContext;

  final BackupScope initialScope;
  const BackupDialog({
    super.key,
    this.rootContext,
    this.initialScope = BackupScope.all,
  });

  static Future<void> show(
    BuildContext context, {
    BackupScope initialScope = BackupScope.all,
  }) async {
    if (!await ensurePro(context, reason: ProReason.backup) ||
        !context.mounted) {
      return;
    }
    await showAppBottomSheet<void>(
      context: context,
      builder: (_) =>
          BackupDialog(rootContext: context, initialScope: initialScope),
    );
  }

  @override
  State<BackupDialog> createState() => _BackupDialogState();
}

class _BackupDialogState extends State<BackupDialog> {
  late BackupScope _scope = widget.initialScope;
  String _label(BackupScope scope) => L10n.t(switch (scope) {
    BackupScope.all => 'backupScopeAll',
    BackupScope.assets => 'backupScopeAssets',
    BackupScope.research => 'exploreTitle',
  });
  BackupScope? _rollback;

  @override
  void initState() {
    super.initState();
    _checkBackup();
  }

  Future<void> _checkBackup() async {
    final has = await BackupService.rollbackScope();
    if (mounted) {
      setState(() => _rollback = has);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppActionSheet(
      title: StockConfig.backupTitle,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 8),
          AppFilterTabs<BackupScope>(
            prefix: 'backup-scope',
            options: BackupScope.values,
            value: _scope,
            label: _label,
            onChanged: (scope) => setState(() => _scope = scope),
          ),
          const SizedBox(height: 8),
          AppOptionList(
            children: [
              AppSheetAction(
                icon: Icons.upload_file_outlined,
                title: StockConfig.backupExport,
                subtitle: switch (_scope) {
                  BackupScope.all => StockConfig.backupExportDesc,
                  BackupScope.assets => [
                    'tabStock',
                    'institutionWalletType',
                    'profitChartTitle',
                    'settingsTitle',
                  ].map(L10n.t).join(' · '),
                  BackupScope.research => [
                    'exploreAgents',
                    'exploreFeed',
                    'exploreModel',
                    'reportHistory',
                    'exploreNotes',
                  ].map(L10n.t).join(' · '),
                },
                onTap: _handleExport,
              ),
              AppSheetAction(
                icon: Icons.download_outlined,
                title: StockConfig.backupImport,
                subtitle: switch (_scope) {
                  BackupScope.all => StockConfig.backupImportDesc,
                  BackupScope.assets => L10n.t('backupAssetsOnly'),
                  BackupScope.research =>
                    "${L10n.t('backupReplaceResearch')} ${L10n.t('backupResearchOnly')}",
                },
                onTap: _handleImport,
              ),
              if (_rollback != null &&
                  (_scope == BackupScope.all || _scope == _rollback))
                AppSheetAction(
                  icon: Icons.restore,
                  title: StockConfig.backupRollback,
                  subtitle:
                      '${_label(_rollback!)} · ${StockConfig.backupRollbackDesc}',
                  destructive: true,
                  onTap: _handleRollback,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _handleExport() async {
    if (!await ensurePro(context, reason: ProReason.backup) || !mounted) return;
    final parentCtx = widget.rootContext;
    if (parentCtx == null || !parentCtx.mounted || !mounted) return;

    final now = DateTime.now();
    final defaultName =
        'iassets_backup_${_scope.name}_${now.year}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}'
        '${now.minute.toString().padLeft(2, '0')}'
        '${now.second.toString().padLeft(2, '0')}.json';

    // 文件浏览器展示在备份弹窗上方，关闭备份弹窗在其返回后进行
    final targetPath = await FileBrowserDialog.show(
      parentCtx,
      isSaveMode: true,
      defaultFileName: defaultName,
    );
    if (mounted) Navigator.pop(context);
    if (targetPath == null) return;

    if (!parentCtx.mounted) return;
    bool ok;
    Object? exportError;
    try {
      ok = await BackupService.exportToFile(
        targetPath,
        scope: _scope,
        throwOnError: true,
      );
    } catch (error) {
      exportError = error;
      ok = false;
    }
    if (!parentCtx.mounted) return;
    if (ok) {
      // ignore: use_build_context_synchronously
      CenterToast.success(parentCtx, StockConfig.backupExportSuccess);
    } else {
      // ignore: use_build_context_synchronously
      if (!parentCtx.mounted) return;
      CenterToast.failure(
        parentCtx,
        exportError ?? StateError('export'),
        message: exportError is EmptyResearchBackup
            ? StockConfig.backupNoData
            : StockConfig.backupExportFail,
      );
    }
  }

  Future<void> _handleImport() async {
    if (!await ensurePro(context, reason: ProReason.backup) || !mounted) return;
    final parentCtx = widget.rootContext;
    if (parentCtx == null || !parentCtx.mounted || !mounted) return;

    // 文件浏览器展示在备份弹窗上方，关闭备份弹窗在其返回后进行
    final selectedPath = await FileBrowserDialog.show(parentCtx);
    if (mounted) Navigator.pop(context);
    if (selectedPath == null) return;

    try {
      final data = jsonDecode(await File(selectedPath).readAsString());
      if (data is! Map<String, dynamic> ||
          !BackupService.validateImportData(data)) {
        throw const FormatException('Invalid backup');
      }
      if (BackupService.contents(data, _scope) == null) {
        if (parentCtx.mounted) {
          CenterToast.error(parentCtx, L10n.t('backupMissingScope'));
        }
        return;
      }
      if (!await BackupService.importAll(
        data,
        scope: _scope,
        throwOnError: true,
      )) {
        throw const FormatException('Invalid backup');
      }
    } catch (e) {
      if (!parentCtx.mounted) return;
      CenterToast.failure(parentCtx, e, message: StockConfig.backupImportFail);
      return;
    }
    // 导入与回滚由 dataRevision 通知所有页面刷新，弹窗只负责显示结果。
    if (!parentCtx.mounted) return;
    CenterToast.success(parentCtx, StockConfig.backupImportSuccess);
  }

  Future<void> _handleRollback() async {
    if (!await ensurePro(context, reason: ProReason.backup) || !mounted) return;
    final parentCtx = widget.rootContext;
    if (parentCtx == null || !parentCtx.mounted || !mounted) return;
    final confirmed = await ConfirmDeleteDialog.show(
      context,
      title: StockConfig.backupRollback,
      content: '${_label(_rollback!)}\n${StockConfig.backupRollbackConfirm}',
      confirmText: StockConfig.btnConfirmRollback,
      icon: Icons.restore,
    );
    if (!confirmed || !mounted) return;

    // 确认后关闭备份弹窗，再用页面级 context 提示结果
    if (mounted) Navigator.pop(context);

    final bool ok;
    try {
      ok = await BackupService.rollbackFromBackup(
        scope: _rollback!,
        throwOnError: true,
      );
    } catch (e) {
      if (!parentCtx.mounted) return;
      CenterToast.failure(
        parentCtx,
        e,
        message: StockConfig.backupRollbackFail,
      );
      return;
    }
    if (!parentCtx.mounted) return;
    if (ok) {
      CenterToast.success(parentCtx, StockConfig.backupRollbackSuccess);
    } else {
      CenterToast.error(parentCtx, StockConfig.backupRollbackFail);
    }
  }
}
