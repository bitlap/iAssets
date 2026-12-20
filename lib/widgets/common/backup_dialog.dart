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

  const BackupDialog({super.key, this.rootContext});

  @override
  State<BackupDialog> createState() => _BackupDialogState();
}

class _BackupDialogState extends State<BackupDialog> {
  bool _hasBackup = false;

  @override
  void initState() {
    super.initState();
    _checkBackup();
  }

  Future<void> _checkBackup() async {
    final has = await BackupService.hasRollbackBackup();
    if (mounted) {
      setState(() => _hasBackup = has);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppActionSheet(
      title: StockConfig.backupTitle,
      child: AppOptionList(
        children: [
          AppSheetAction(
            icon: Icons.upload_file_outlined,
            title: StockConfig.backupExport,
            subtitle: StockConfig.backupExportDesc,
            onTap: _handleExport,
          ),
          AppSheetAction(
            icon: Icons.download_outlined,
            title: StockConfig.backupImport,
            subtitle: StockConfig.backupImportDesc,
            onTap: _handleImport,
          ),
          if (_hasBackup)
            AppSheetAction(
              icon: Icons.restore,
              title: StockConfig.backupRollback,
              subtitle: StockConfig.backupRollbackDesc,
              destructive: true,
              onTap: _handleRollback,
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
        'iassets_backup_${now.year}'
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
      ok = await BackupService.exportToFile(targetPath, throwOnError: true);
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
        message: StockConfig.backupExportFail,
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
          !BackupService.validateImportData(data) ||
          !await BackupService.importAll(data, throwOnError: true)) {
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
      content: StockConfig.backupRollbackConfirm,
      confirmText: StockConfig.btnConfirmRollback,
      icon: Icons.restore,
    );
    if (!confirmed || !mounted) return;

    // 确认后关闭备份弹窗，再用页面级 context 提示结果
    if (mounted) Navigator.pop(context);

    final bool ok;
    try {
      ok = await BackupService.rollbackFromBackup(throwOnError: true);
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
