import '../../utils/center_toast.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'operation_feedback_anchor.dart';
import 'app_borders.dart';
import 'app_ui.dart';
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
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Flexible(
        child: SingleChildScrollView(
          padding: footer == null
              ? AppFormSpacing.bodyPadding
              : AppFormSpacing.bodyWithFooterPadding,
          child: child,
        ),
      ),
      if (footer != null) ...[
        const AppDivider(height: 1),
        Padding(padding: AppFormSpacing.footerPadding, child: footer),
      ],
    ],
  );
}

/// 底部表单和弹窗共用的标签、字段及分组间距。
class AppFormSpacing {
  AppFormSpacing._();
  static const double label = 6;
  static const double field = 16;
  static const double section = 20;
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
  final String label;
  final Widget child;
  final Widget? action;
  final String? helper;
  const AppFormFieldGroup({
    super.key,
    required this.label,
    required this.child,
    this.action,
    this.helper,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (action == null)
        Text(label, style: TextStyles.body13Grey)
      else
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(child: Text(label, style: TextStyles.body13Grey)),
            const SizedBox(width: 8),
            Flexible(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: action!,
              ),
            ),
          ],
        ),
      const SizedBox(height: AppFormSpacing.label),
      child,
      if (helper != null) ...[
        const SizedBox(height: AppFormSpacing.label),
        Text(helper!, style: TextStyles.caption),
      ],
    ],
  );
}

/// 内容自然展开，仅以可用窗口的九成为上限，不预占空白高度。
BoxConstraints appSheetConstraints(BuildContext context) => BoxConstraints(
  maxHeight:
      (MediaQuery.sizeOf(context).height -
              MediaQuery.viewInsetsOf(context).bottom -
              MediaQuery.paddingOf(context).top)
          .clamp(0, double.infinity) *
      AppFormSheet.heightFactor,
);

/// 股票与账户表单共用的底部弹窗，处理键盘、安全区域与固定标题。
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
      child: Material(
        color: backgroundColor ?? AppColors.surfaceOverlay,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          side: BorderSide(
            color: AppColors.isDark
                ? AppColors.overlayBorder
                : Colors.transparent,
            width: AppBorders.width,
          ),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
                child: Column(
                  children: [
                    Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.separator,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        if (closeButtonOnRight)
                          SizedBox(width: 48, child: action)
                        else
                          _closeButton(context),
                        Expanded(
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
                        if (closeButtonOnRight)
                          _closeButton(context)
                        else
                          SizedBox(width: 48, child: action),
                      ],
                    ),
                  ],
                ),
              ),
              if (showHeaderDivider) const AppDivider(height: 1),
              Flexible(child: child),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _closeButton(BuildContext context) => SizedBox(
    width: 48,
    child: IconButton(
      onPressed: onClose,
      tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
      icon: Icon(Icons.close, color: AppColors.textSecondary),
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
    borderRadius: BorderRadius.circular(12),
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
      borderRadius: BorderRadius.circular(12),
      borderSide: AppBorders.side(color: AppColors.danger),
    ),
    focusedErrorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: AppBorders.side(color: AppColors.danger),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: AppBorders.side(color: AppColors.accent),
    ),
  );
}
