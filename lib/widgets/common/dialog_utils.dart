import 'app_glass_transition.dart';
import '../../utils/date_time_util.dart';
import 'scroll_edges.dart';
import 'app_glass.dart';
import 'app_borders.dart';
import 'operation_feedback_anchor.dart';

import 'dart:async';

import 'app_button_style.dart';
import 'app_action_button.dart';

import 'package:material_ui/material_ui.dart';

import '../../config/app_config.dart';
import 'app_colors.dart';
import 'app_ui.dart';

Color get _bg => AppColors.surfaceOverlay;
Color get _borderColor => AppColors.overlayBorder;

BorderRadius _dialogRadius = BorderRadius.circular(28);

BoxDecoration dialogFrameDecoration({
  BorderRadius? borderRadius,
  Color? bgColor,
  Color? borderColor,
  EdgeInsets? padding,
}) {
  return BoxDecoration(
    borderRadius: borderRadius ?? _dialogRadius,
    border: Border.all(
      color: borderColor ?? _borderColor,
      width: AppBorders.width,
    ),
    color: bgColor,
  );
}

Widget dialogFrame({
  required BuildContext context,
  required Widget child,
  Color? bgColor,
  BorderRadius? borderRadius,
  EdgeInsets? insetPadding,
  Color? borderColor,
  EdgeInsets? padding,
  double? widthRatio,
  Widget? footer,
}) {
  final media = MediaQuery.of(context);
  final vInset = insetPadding?.vertical ?? 48;
  final vPad = padding?.vertical ?? 40;
  final maxContentHeight =
      (media.size.height -
              media.viewInsets.bottom -
              media.padding.vertical -
              vInset -
              vPad -
              16)
          .clamp(0.0, double.infinity);

  return Dialog(
    backgroundColor: Colors.transparent,
    elevation: 0,
    shape: RoundedRectangleBorder(borderRadius: borderRadius ?? _dialogRadius),
    insetPadding:
        insetPadding ??
        const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
    child: SizedBox(
      width:
          MediaQuery.of(context).size.width *
          (widthRatio ?? AppLayout.dialogWidthRatio),
      child: AppGlass(
        panel: true,
        tint: bgColor ?? _bg,
        borderColor: borderColor,
        borderRadius: borderRadius ?? _dialogRadius,
        child: Padding(
          padding: padding ?? const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxContentHeight),
            child: footer == null
                ? SingleChildScrollView(child: child).withScrollEdges()
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Flexible(
                        child: SingleChildScrollView(child: child)
                            .withScrollEdges(),
                      ),
                      const SizedBox(height: 12),
                      footer,
                    ],
                  ),
          ),
        ),
      ),
    ),
  );
}

Widget cancelButton({required VoidCallback? onTap, String? text, Key? key}) =>
    OutlinedButton(
      key: key,
      onPressed: onTap,
      // 弹窗背景高于页面底色，取消按钮使用弹窗分隔线保持可辨识的轮廓。
      style: AppButtonStyle.outlined(borderColor: AppColors.overlayBorder),
      child: Text(text ?? AppConfig.btnCancel, textAlign: TextAlign.center),
    );

Widget confirmButton({
  required FutureOr<void> Function()? onTap,
  Key? key,
  required String text,
  Color? bgColor,
  Gradient? gradient,
  bool loading = false,
  bool autoLoading = true,
}) => OperationFeedbackAnchor(
  child: AppActionButton(
    buttonKey: key,
    onTap: onTap,
    text: text,
    background: bgColor,
    gradient: gradient,
    loading: loading,
    autoLoading: autoLoading,
  ),
);

Widget actionButtonRow({
  required VoidCallback? onCancel,
  required FutureOr<void> Function()? onConfirm,
  required String confirmText,
  Color? confirmBgColor,
  Gradient? confirmGradient,
  String? cancelText,
}) {
  final cancel = cancelButton(onTap: onCancel, text: cancelText);
  final confirm = confirmButton(
    onTap: onConfirm,
    text: confirmText,
    bgColor: confirmBgColor,
    gradient: confirmGradient,
  );
  return LayoutBuilder(
    builder: (context, constraints) {
      final scaler = MediaQuery.textScalerOf(context);
      final longest = [cancelText ?? AppConfig.btnCancel, confirmText]
          .map((text) {
            final painter = TextPainter(
              text: TextSpan(
                text: text,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              textDirection: Directionality.of(context),
              textScaler: scaler,
            )..layout();
            final width = painter.width;
            painter.dispose();
            return width;
          })
          .reduce((a, b) => a > b ? a : b);
      if (longest * 2 + 76 > constraints.maxWidth) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [cancel, const SizedBox(height: 12), confirm],
        );
      }
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: cancel),
            const SizedBox(width: 12),
            Expanded(child: confirm),
          ],
        ),
      );
    },
  );
}

class DialogInfoTitle extends StatelessWidget {
  final IconData icon;
  final String title;
  final Color? iconColor;
  const DialogInfoTitle({
    super.key,
    required this.icon,
    required this.title,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 20, color: iconColor ?? AppColors.textPrimary),
        const SizedBox(width: 8),
        Text(title, style: TextStyles.inputText),
      ],
    );
  }
}

class InfoDialog extends StatelessWidget {
  final Widget title;
  final Widget content;
  final String? closeText;
  final bool pinClose;
  const InfoDialog({
    super.key,
    required this.title,
    required this.content,
    this.closeText,
    this.pinClose = false,
  });

  static Future<void> show(
    BuildContext context, {
    required Widget title,
    required Widget content,
    String? closeText,
    bool pinClose = false,
  }) {
    return showAppDialog(
      context: context,
      builder: (_) => InfoDialog(
        title: title,
        content: content,
        closeText: closeText,
        pinClose: pinClose,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fixed =
        pinClose &&
        MediaQuery.sizeOf(context).height -
                MediaQuery.viewInsetsOf(context).bottom >
            300;
    final button = confirmButton(
      onTap: () => Navigator.pop(context),
      text: closeText ?? AppConfig.btnClose,
      bgColor: AppColors.primaryButton,
    );
    return dialogFrame(
      context: context,
      footer: fixed ? button : null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(child: title),
          const SizedBox(height: 16),
          content,
          if (!fixed) ...[const SizedBox(height: 20), button],
        ],
      ),
    );
  }
}

class HintRow extends StatelessWidget {
  final Color color;
  final String label;
  final String desc;
  const HintRow({
    super.key,
    required this.color,
    required this.label,
    required this.desc,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: RichText(
            text: TextSpan(
              children: [
                TextSpan(
                  text: '$label：',
                  style: TextStyles.body13.copyWith(
                    color: color,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                TextSpan(
                  text: desc,
                  style: TextStyles.body13.copyWith(
                    color: AppColors.textSecondary,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Use the app locale for both the time label and the picker, even when
/// the device uses a different 12/24-hour preference.
Future<TimeOfDay?> showAppTimePicker(BuildContext context, int minutes) =>
    showAppDialog<TimeOfDay>(
      context: context,
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(alwaysUse24HourFormat: AppDateTime.uses24HourFormat),
        child: TimePickerDialog(
          initialTime: TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
        ),
      ),
    );

/// 统一的日期选择器弹窗
Future<DateTime?> showDatePickerDialog(
  BuildContext context, {
  required DateTime initialDate,
  DateTime? firstDate,
  DateTime? lastDate,
}) {
  final picker = DatePickerDialog(
    initialDate: initialDate,
    firstDate:
        firstDate ??
        (initialDate.isBefore(DateTime(2000))
            ? DateUtils.dateOnly(initialDate)
            : DateTime(2000)),
    lastDate:
        lastDate ??
        (initialDate.isAfter(DateTime(2100, 12, 31))
            ? DateUtils.dateOnly(initialDate)
            : DateTime(2100, 12, 31)),
  );
  return showAppDialog<DateTime>(
    context: context,
    builder: (context) {
      return Theme(
        data: Theme.of(context).copyWith(
          colorScheme: Theme.of(context).colorScheme.copyWith(
            primary: AppColors.primaryButton,
            onPrimary: AppColors.onAccent,
            surface: AppColors.surfaceOverlay,
            onSurface: AppColors.textPrimary,
          ),
        ),
        child: picker,
      );
    },
  );
}

/// 统一的帮助说明弹窗
Future<void> showHelpDialog(
  BuildContext context, {
  required String title,
  required Widget content,
  IconData? icon,
  Color? iconColor,
  bool pinClose = false,
}) {
  return InfoDialog.show(
    context,
    pinClose: pinClose,
    title: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, color: iconColor ?? AppColors.textPrimary, size: 28),
          const SizedBox(height: 8),
        ],
        Text(title, textAlign: TextAlign.center, style: TextStyles.subtitle),
      ],
    ),
    content: content,
  );
}
