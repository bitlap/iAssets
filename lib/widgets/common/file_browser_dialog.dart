import 'scroll_edges.dart';
import '../../utils/center_toast.dart';
import 'empty_state_widget.dart';
import 'app_option_tile.dart';
import '../../l10n/l10n.dart';
import '../../services/backup_export_policy.dart';

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../config/app_config.dart';
import 'app_colors.dart';
import 'app_ui.dart';
import 'dialog_utils.dart';
import 'action_sheet.dart';
import 'form_sheet.dart';

/// 自定义文件浏览器对话框 - 固定宽度，支持目录导航，筛选 .json 文件
///
/// [isSaveMode] 为 true 时用于保存文件（输入文件名 + 保存按钮），
/// 否则用于选取文件（点击 .json 文件返回路径）。
class FileBrowserDialog extends StatefulWidget {
  /// 文件过滤器，返回 true 表示该文件可以被选中
  final bool Function(File file)? fileFilter;

  /// 保存模式：true = 输入文件名保存文件；false = 选取已有文件
  final bool isSaveMode;

  /// 保存模式下预填的文件名
  final String? defaultFileName;

  const FileBrowserDialog({
    super.key,
    this.fileFilter,
    this.isSaveMode = false,
    this.defaultFileName,
  });

  /// 显示文件浏览器对话框，返回选中的文件路径
  ///
  /// 保存模式下返回目标保存路径（目录 + 文件名），选取模式下返回选中文件路径。
  static Future<String?> show(
    BuildContext context, {
    bool Function(File file)? fileFilter,
    bool isSaveMode = false,
    String? defaultFileName,
  }) {
    return showAppBottomSheet<String>(
      context: context,
      builder: (dialogContext) => FileBrowserDialog(
        fileFilter: fileFilter,
        isSaveMode: isSaveMode,
        defaultFileName: defaultFileName,
      ),
    );
  }

  @override
  State<FileBrowserDialog> createState() => _FileBrowserDialogState();
}

class _FileBrowserDialogState extends State<FileBrowserDialog> {
  Directory? _currentDir;
  String? _documentsPath;
  late Future<List<FileSystemEntity>> _entitiesFuture;
  late final TextEditingController _fileNameController;
  String? _selectedPath;
  bool _initialFailed = false;
  bool _checkingDestination = false;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    _fileNameController = TextEditingController(
      text: widget.defaultFileName ?? '',
    );
    _fileNameController.addListener(_onFileNameChanged);
    _entitiesFuture = _initAndList();
  }

  @override
  void dispose() {
    _fileNameController.removeListener(_onFileNameChanged);
    _fileNameController.dispose();
    super.dispose();
  }

  void _onFileNameChanged() {
    setState(() => _saveError = null);
  }

  Future<List<FileSystemEntity>> _initAndList() async {
    Directory dir;
    try {
      dir = await getApplicationDocumentsDirectory();
    } catch (e) {
      debugPrint('[FileBrowser] get documents dir failed: $e');
      if (mounted) CenterToast.failure(context, e);
      if (mounted) setState(() => _initialFailed = true);
      return [];
    }
    if (mounted) {
      setState(() {
        _documentsPath = dir.path;
        _currentDir = dir;
      });
    }
    return _listEntities(dir);
  }

  /// 提取文件/目录名。
  ///
  /// 不能用 [FileSystemEntity.uri] 的 pathSegments 取 last：
  /// 目录 uri 以 `/` 结尾，最后一段是空字符串，会导致目录名显示为空白。
  String _nameOf(FileSystemEntity entity) =>
      entity.path.split(Platform.pathSeparator).last;

  Future<List<FileSystemEntity>> _listEntities(Directory dir) async {
    try {
      final entities = await dir.list().toList();
      entities.sort((a, b) {
        final aDir = a is Directory;
        final bDir = b is Directory;
        if (aDir && !bDir) return -1;
        if (!aDir && bDir) return 1;
        return _nameOf(a).compareTo(_nameOf(b));
      });
      return entities;
    } catch (e) {
      debugPrint('[FileBrowser] list directory failed: $e');
      if (mounted) CenterToast.failure(context, e);
      rethrow;
    }
  }

  void _navigateTo(Directory dir) {
    setState(() {
      _selectedPath = null;
      _currentDir = dir;
      _entitiesFuture = _listEntities(dir);
    });
  }

  void _navigateUp() {
    final parent = _currentDir!.parent;
    if (parent.path != _currentDir!.path) {
      _navigateTo(parent);
    }
  }

  String? get _exportFileName =>
      BackupExportPolicy.fileNameForInput(_fileNameController.text);

  String? get _fileNameError =>
      _saveError ??
      (_fileNameController.text.trim().isNotEmpty && _exportFileName == null
          ? L10n.t('backupInvalidFileName')
          : null);

  Future<void> _handleSave() async {
    final dir = _currentDir;
    final name = _exportFileName;
    if (dir == null || name == null || _checkingDestination) return;
    setState(() => _checkingDestination = true);
    final destination = await BackupExportPolicy.destination(
      '${dir.path}${Platform.pathSeparator}$name',
    );
    if (!mounted) return;
    setState(() => _checkingDestination = false);
    if (destination == null) {
      setState(() => _saveError = L10n.t('backupInvalidFileName'));
      return;
    }
    Navigator.pop(context, destination);
  }

  /// 确认选择当前高亮的文件并返回其路径
  void _handleConfirmSelect() {
    final path = _selectedPath;
    if (path == null) return;
    Navigator.pop(context, path);
  }

  @override
  Widget build(BuildContext context) {
    return AppFormSheet(
      title: widget.isSaveMode
          ? StockConfig.fileBrowserExportTitle
          : StockConfig.fileBrowserTitle,
      closeButtonOnRight: true,
      onClose: () => Navigator.pop(context),
      child: Padding(
        padding: const EdgeInsets.all(AppFormSpacing.inset),
        child: _buildContent(),
      ),
    );
  }

  Widget _buildContent() {
    final dir = _currentDir;
    if (dir == null && _initialFailed) {
      return TextButton(
        onPressed: () => setState(() {
          _initialFailed = false;
          _entitiesFuture = _initAndList();
        }),
        child: Text(L10n.t('activityRetry')),
      );
    }
    if (dir == null) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Center(heightFactor: 1, child: CircularProgressIndicator()),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: FutureBuilder<List<FileSystemEntity>>(
            future: _entitiesFuture,
            builder: (context, snapshot) {
              final entities = snapshot.data ?? [];
              return CustomScrollView(
                shrinkWrap: true,
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (widget.isSaveMode) ...[
                          AppFormFieldGroup(
                            label: StockConfig.fileBrowserFileName,
                            child: TextField(
                              controller: _fileNameController,
                              style: TextStyles.inputText,
                              decoration: appInputDecoration().copyWith(
                                error: _fileNameError == null
                                    ? null
                                    : Text(
                                        _fileNameError!,
                                        style: TextStyles.caption.copyWith(
                                          color: AppColors.danger,
                                        ),
                                      ),
                              ),
                            ),
                          ),
                          const SizedBox(height: AppFormSpacing.inputField),
                        ],
                        Text(
                          dir.path,
                          style: TextStyles.body13Grey,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (dir.parent.path != dir.path) ...[
                          appOptionTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              Icons.chevron_left,
                              color: AppColors.textSecondary,
                            ),
                            title: Text(
                              StockConfig.fileBrowserGoUp,
                              style: TextStyles.bodyRegular,
                            ),
                            onTap: _navigateUp,
                          ),
                          if (entities.isNotEmpty) const AppDivider(height: 1),
                        ],
                        if (snapshot.hasError)
                          TextButton(
                            onPressed: () => _navigateTo(dir),
                            child: Text(L10n.t('activityRetry')),
                          )
                        else if (!snapshot.hasData)
                          const Center(child: CircularProgressIndicator())
                        else if (entities.isEmpty)
                          EmptyStateWidget(
                            icon: Icons.folder_open_outlined,
                            title: StockConfig.fileBrowserEmpty,
                          ),
                      ],
                    ),
                  ),
                  SliverList.separated(
                    itemCount: entities.length,
                    itemBuilder: (context, index) =>
                        _entityTile(entities[index]),
                    separatorBuilder: (_, _) => const AppDivider(height: 1),
                  ),
                ],
              ).withScrollEdges();
            },
          ),
        ),
        const SizedBox(height: AppFormSpacing.inputField),
        confirmButton(
          autoLoading: false,
          onTap: widget.isSaveMode
              ? (_exportFileName == null || _checkingDestination
                    ? null
                    : _handleSave)
              : (_selectedPath == null ? null : _handleConfirmSelect),
          text: widget.isSaveMode
              ? L10n.t('btnSave')
              : StockConfig.fileBrowserImportConfirm,
          bgColor: AppColors.primaryButton,
        ),
      ],
    );
  }

  Widget _entityTile(FileSystemEntity entity) {
    final name = _nameOf(entity);
    if (entity is Directory) {
      return appOptionTile(
        leading: Icon(Icons.folder, color: AppColors.warning),
        title: Text(name, style: TextStyles.listTileTitle),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        onTap: () => _navigateTo(entity),
      );
    } else if (entity is File) {
      final isJson = name.toLowerCase().endsWith('.json');
      if (widget.isSaveMode) {
        final protected = BackupExportPolicy.isReservedName(name);
        // 保存模式下文件不可选，点击仅用于快速填入文件名
        return appOptionTile(
          leading: Icon(
            Icons.insert_drive_file,
            color: isJson && !protected
                ? AppColors.accent
                : AppColors.textSecondary,
          ),
          title: Text(
            name,
            style: TextStyles.listTileTitle.copyWith(
              color: isJson && !protected ? null : AppColors.textSecondary,
            ),
          ),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          trailing: protected
              ? Tooltip(
                  message: L10n.t('backupInvalidFileName'),
                  child: Icon(
                    Icons.lock_outline,
                    color: AppColors.textSecondary,
                    size: 18,
                  ),
                )
              : null,
          onTap: isJson && !protected
              ? () => _fileNameController.text = name
              : null,
        );
      }
      final internal =
          entity.parent.path == _documentsPath &&
          BackupExportPolicy.isReservedName(name);
      final canSelect =
          isJson && !internal && (widget.fileFilter?.call(entity) ?? true);
      final selected = _selectedPath == entity.path;
      return appOptionTile(
        leading: Icon(
          Icons.insert_drive_file,
          color: canSelect ? AppColors.accent : AppColors.textSecondary,
        ),
        title: Text(
          name,
          style: TextStyles.listTileTitle.copyWith(
            color: canSelect
                ? (selected ? AppColors.accent : null)
                : AppColors.textSecondary,
          ),
        ),
        trailing: canSelect
            ? Icon(
                selected ? Icons.check_circle : Icons.check_circle_outline,
                color: selected ? AppColors.accent : AppColors.textSecondary,
                size: 20,
              )
            : null,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        onTap: canSelect
            ? () {
                setState(() {
                  _selectedPath = selected ? null : entity.path;
                });
              }
            : null,
      );
    }
    return const SizedBox.shrink();
  }
}
