import 'app_glass.dart';
import '../../utils/center_toast.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'scroll_edges.dart';
import 'operation_feedback_anchor.dart';
import 'app_borders.dart';
import 'app_ui.dart';
import 'app_tap_surface.dart';
import 'dialog_utils.dart';
import 'app_button_style.dart';

/// 编辑表单共用固定底部按钮，正文随键盘和窗口变化滚动。
class AppSheetForm extends StatefulWidget {
  final String title;
  final List<Widget> fields;
  final FutureOr<void> Function() onConfirm;
  final String confirmText;
  final String? errorText;
  final bool confirmEnabled;
  final bool closeButtonOnRight;
  const AppSheetForm({
    super.key,
    required this.title,
    required this.fields,
    required this.onConfirm,
    required this.confirmText,
    this.errorText,
    this.confirmEnabled = true,
    this.closeButtonOnRight = true,
  });

  @override
  State<AppSheetForm> createState() => _AppSheetFormState();
}

class _AppSheetFormState extends State<AppSheetForm> {
  bool _saving = false;
  String? _submitError;

  Future<void> _submit() async {
    if (_saving || !widget.confirmEnabled) return;
    setState(() {
      _saving = true;
      _submitError = null;
    });
    FocusScope.of(context).unfocus();
    try {
      await widget.onConfirm();
    } catch (error) {
      if (mounted) CenterToast.failure(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragUpdate: _saving ? (_) {} : null,
      child: AppFormSheet(
        title: widget.title,
        closeButtonOnRight: widget.closeButtonOnRight,
        onClose: _saving ? null : () => Navigator.pop(context),
        child: AppSheetBody(
          footer: OperationFeedbackAnchor(
            key: const ValueKey('form-feedback-actions'),
            onFailure: (text) {
              if (_saving && mounted) setState(() => _submitError = text);
            },
            child: SizedBox(
              width: double.infinity,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.errorText != null || _submitError != null) ...[
                    Text(
                      _submitError ?? widget.errorText!,
                      style: TextStyles.body13.copyWith(
                        color: AppColors.danger,
                      ),
                    ),
                    const SizedBox(height: AppFormSpacing.label),
                  ],
                  confirmButton(
                    onTap: _saving || !widget.confirmEnabled ? null : _submit,
                    loading: _saving,
                    autoLoading: false,
                    text: widget.confirmText,
                    bgColor: AppColors.primaryButton,
                  ),
                ],
              ),
            ),
          ),
          child: AbsorbPointer(
            absorbing: _saving,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: widget.fields,
            ),
          ),
        ),
      ),
    ),
  );
}

/// 详情和编辑表单共用滚动区域与固定底栏，避免两侧重复添加留白。
class AppSheetBody extends StatelessWidget {
  final Widget child;
  final Widget? footer;
  const AppSheetBody({super.key, required this.child, this.footer});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final footerWidget = footer;
      final compact =
          appSheetConstraints(context).maxHeight <
          MediaQuery.textScalerOf(context).scale(240);
      // 横屏键盘挤到不足两行时，将操作区放在右侧。保持同一棵
      // Flex 子树，让输入框在键盘开合时保留焦点和选区。
      final sideActions =
          footerWidget != null &&
          MediaQuery.viewInsetsOf(context).bottom > 0 &&
          box.maxWidth >= 480 &&
          box.maxHeight < MediaQuery.textScalerOf(context).scale(108);
      // 操作区按自然高度布局；极矮窗口或长错误文案时限制其高度，
      // 让正文和操作区分别滚动，保留可访问的输入与提交入口。
      final maxFooterHeight = box.maxHeight.isFinite
          ? box.maxHeight - (box.maxHeight * .35).clamp(0.0, 48.0)
          : double.infinity;
      return Flex(
        direction: sideActions ? Axis.horizontal : Axis.vertical,
        mainAxisSize: sideActions ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment: sideActions
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.stretch,
        children: [
          Flexible(
            fit: sideActions ? FlexFit.tight : FlexFit.loose,
            child: ScrollEdges(
              footer: footerWidget != null,
              child: SingleChildScrollView(
                padding: footerWidget == null
                    ? AppFormSpacing.bodyPadding
                    : compact
                    ? const EdgeInsets.symmetric(horizontal: 20)
                    : AppFormSpacing.bodyWithFooterPadding,
                child: child,
              ),
            ),
          ),
          if (footerWidget != null)
            ConstrainedBox(
              constraints: sideActions
                  ? BoxConstraints.tightFor(
                      width: (box.maxWidth * .28).clamp(144.0, 220.0),
                    )
                  : BoxConstraints(maxHeight: maxFooterHeight),
              child: SingleChildScrollView(
                primary: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!sideActions) const AppDivider(height: 1),
                    Padding(
                      padding: sideActions
                          ? const EdgeInsetsDirectional.only(end: 20)
                          : compact
                          ? const EdgeInsets.symmetric(horizontal: 20)
                          : AppFormSpacing.footerPadding,
                      child: footerWidget,
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );
}

/// 底部表单和弹窗共用的标签、字段及分组间距。
class AppFormSpacing {
  AppFormSpacing._();
  static const double label = 6;

  /// 同一表单内字段及独立内容组之间的间距。
  static const double inputField = 12;
  static const double inset = 20;
  static const double action = 12;
  static const double bodyBottom = 8;
  static const bodyPadding = EdgeInsets.symmetric(
    horizontal: inset,
    vertical: action,
  );
  // 正文与底栏分隔线保留少量间距，按钮上方的间距由底栏提供。
  static const bodyWithFooterPadding = EdgeInsets.fromLTRB(
    inset,
    action,
    inset,
    bodyBottom,
  );
  static const footerPadding = EdgeInsets.fromLTRB(inset, action, inset, inset);
}

class AppFormFieldGroup extends StatelessWidget {
  final Color? helperColor;
  final String label;
  final Widget child;
  final AppFormFieldAction? action;
  final String? helper;
  const AppFormFieldGroup({
    super.key,
    required this.label,
    required this.child,
    this.action,
    this.helper,
    this.helperColor,
  });

  @override
  Widget build(BuildContext context) {
    final action = this.action;
    final title = Text(label, style: TextStyles.body13Grey);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (action == null) ...[
          title,
          const SizedBox(height: AppFormSpacing.label),
        ] else
          LayoutBuilder(
            builder: (context, constraints) => Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(
                      bottom: AppFormSpacing.label,
                    ),
                    child: title,
                  ),
                ),
                const SizedBox(width: 8),
                // 短操作按内容占宽，只有长操作才在自己的区域内换行。
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth / 2,
                  ),
                  child: action,
                ),
              ],
            ),
          ),
        child,
        if (helper != null) ...[
          const SizedBox(height: AppFormSpacing.label),
          Text(helper!, style: TextStyles.caption.copyWith(color: helperColor)),
        ],
      ],
    );
  }
}

/// 表单字段标题右侧的文字操作。
class AppFormFieldAction extends StatelessWidget {
  const AppFormFieldAction({
    super.key,
    required this.label,
    required this.onTap,
    this.visible = true,
    this.tooltip,
  });

  final String label;
  final VoidCallback? onTap;
  final bool visible;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final button = AppTapSurface(
      onTap: onTap,
      minimumSize: const Size(44, 0),
      child: Padding(
        padding: const EdgeInsets.only(bottom: AppFormSpacing.label),
        child: Align(
          alignment: AlignmentDirectional.bottomEnd,
          widthFactor: 1,
          heightFactor: 1,
          child: Text(
            label,
            textAlign: TextAlign.end,
            style: TextStyles.body13Grey.copyWith(
              color: onTap == null ? AppColors.textSecondary : AppColors.accent,
            ),
          ),
        ),
      ),
    );
    return Visibility(
      visible: visible,
      // 清除后保持标题行高度，输入框与相邻字段不会跳动。
      maintainState: true,
      maintainAnimation: true,
      maintainSize: true,
      child: tooltip == null
          ? button
          : Tooltip(message: tooltip!, child: button),
    );
  }
}

/// 内容自然展开，仅以可用窗口的九成为上限，不预占空白高度。
BoxConstraints appSheetConstraints(BuildContext context) {
  final keyboard = MediaQuery.viewInsetsOf(context).bottom;
  final available =
      (MediaQuery.sizeOf(context).height -
              keyboard -
              MediaQuery.paddingOf(context).top)
          .clamp(0.0, double.infinity);
  // 横屏键盘占据大部分窗口时使用剩余高度，给输入正文留出完整行高。
  return BoxConstraints(
    maxHeight:
        available *
        (keyboard > 0 && available < 320 ? 1 : AppFormSheet.heightFactor),
  );
}

/// Only sheets presented by the tablet dialog route use four rounded corners.
class AppSheetDialog extends InheritedWidget {
  const AppSheetDialog({super.key, required super.child});
  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppSheetDialog>() != null;
  @override
  bool updateShouldNotify(AppSheetDialog oldWidget) => false;
}

/// 手机底部表单和平板居中弹窗共用固定标题、键盘避让和滚动区域。
class AppFormSheet extends StatelessWidget {
  static const heightFactor = .9;

  final String title;
  final String? subtitle;
  final Widget child;
  final VoidCallback? onClose;
  final Widget? action;
  final Color? backgroundColor;
  final bool closeButtonOnRight;
  final bool showHeaderDivider;
  const AppFormSheet({
    super.key,
    required this.title,
    this.subtitle,
    required this.child,
    required this.onClose,
    this.action,
    this.backgroundColor,
    this.closeButtonOnRight = true,
    this.showHeaderDivider = true,
  });

  @override
  Widget build(BuildContext context) => AnimatedPadding(
    duration: AppButtonStyle.duration(context, 240),
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: ConstrainedBox(
      constraints: appSheetConstraints(context)
          .copyWith(minWidth: MediaQuery.sizeOf(context).width),
      child: AppGlass(
        panel: true,
        tint: backgroundColor,
        borderRadius: AppSheetDialog.of(context)
            ? BorderRadius.circular(28)
            : const BorderRadius.vertical(top: Radius.circular(28)),
        child: Material(
          type: MaterialType.transparency,
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _header(context),
                if (showHeaderDivider) const AppDivider.sheetHeader(),
                Flexible(child: child),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _header(BuildContext context) {
    final available = appSheetConstraints(context).maxHeight;
    final compact = available < MediaQuery.textScalerOf(context).scale(240);
    // 矮窗口隐藏拖动柄，标题自行滚动；关闭和操作按钮保持完整点击范围。
    final titleHeight = compact ? 48.0 : (available * .35).clamp(48.0, 180.0);
    return Padding(
      padding: EdgeInsets.fromLTRB(8, compact ? 0 : 10, 8, compact ? 0 : 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!compact && !AppSheetDialog.of(context)) ...[
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.separator,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 8),
          ],
          Row(
            children: [
              if (closeButtonOnRight)
                SizedBox(width: 48, child: action)
              else
                _closeButton(context),
              Expanded(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: titleHeight),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          style: TextStyles.sectionTitle,
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: AppFormSpacing.label),
                          Text(
                            subtitle!,
                            textAlign: TextAlign.center,
                            style: TextStyles.body13Grey,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              if (closeButtonOnRight)
                _closeButton(context)
              else
                SizedBox(width: 48, child: action),
            ],
          ),
        ],
      ),
    );
  }

  Widget _closeButton(BuildContext context) => SizedBox(
    width: 48,
    child: IconButton(
      style: IconButton.styleFrom(
        backgroundColor: AppColors.textPrimary.withValues(
          alpha: AppColors.isDark ? .10 : .055,
        ),
        shape: const CircleBorder(),
      ),
      onPressed: onClose,
      tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
      icon: Icon(Icons.close, color: AppColors.headerAction),
    ),
  );
}

/// 复用股票表单的圆角输入框及语义颜色。
InputDecoration appInputDecoration({
  String? hintText,
  String? labelText,
  Widget? prefixIcon,
}) {
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(16),
    borderSide: AppBorders.side(),
  );
  return InputDecoration(
    labelText: labelText,
    labelStyle: TextStyles.body13Grey,
    hintText: hintText,
    hintStyle: TextStyles.hintText,
    prefixIcon: prefixIcon,
    prefixIconColor: AppColors.textSecondary,
    filled: true,
    fillColor: AppColors.surface,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    border: border,
    enabledBorder: border,
    disabledBorder: border,
    errorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: AppBorders.side(color: AppColors.danger),
    ),
    focusedErrorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: AppBorders.side(color: AppColors.danger),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: AppBorders.side(color: AppColors.accent),
    ),
  );
}
