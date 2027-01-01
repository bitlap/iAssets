import 'app_system_bars.dart';

import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'app_borders.dart';
import 'app_button_style.dart';

class AppTheme {
  AppTheme._();

  static const String system = 'system';
  static const String light = 'light';
  static const String dark = 'dark';

  static final ValueNotifier<String> notifier = ValueNotifier(system);

  static ThemeMode get mode => switch (notifier.value) {
    light => ThemeMode.light,
    dark => ThemeMode.dark,
    _ => ThemeMode.system,
  };

  static void apply(String value) {
    final normalized = switch (value) {
      light => light,
      dark => dark,
      _ => system,
    };
    notifier.value = normalized;
  }

  static ThemeData data(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final surface = isDark ? const Color(0xFF101217) : const Color(0xFFF8FAFD);
    final surfaceElevated = isDark
        ? const Color(0xFF2C2C2E)
        : const Color(0xFFF2F2F7);
    final textPrimary = isDark
        ? const Color(0xFFFFFFFF)
        : const Color(0xFF111111);
    final textSecondary = isDark
        ? const Color(0xFF8E8E93)
        : const Color(0xFF636366);
    final accent = isDark ? const Color(0xFF5B9CF6) : const Color(0xFF007AFF);

    final colorScheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: brightness,
      surface: surfaceElevated,
    );

    return ThemeData(
      brightness: brightness,
      colorScheme: colorScheme,
      useMaterial3: true,
      splashFactory: NoSplash.splashFactory,
      highlightColor: accent.withValues(alpha: .06),
      hoverColor: accent.withValues(alpha: .04),
      focusColor: accent.withValues(alpha: .10),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: accent),

      filledButtonTheme: FilledButtonThemeData(
        style: AppButtonStyle.filled(dark: isDark),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: AppButtonStyle.filled(dark: isDark),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: AppButtonStyle.outlined(dark: isDark),
      ),
      textButtonTheme: TextButtonThemeData(
        style: AppButtonStyle.text(dark: isDark),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: AppButtonStyle.base(compact: true).copyWith(
          foregroundBuilder: AppButtonStyle.pressedIcon,
          padding: const WidgetStatePropertyAll(EdgeInsets.all(10)),
          shape: const WidgetStatePropertyAll(CircleBorder()),
          overlayColor: WidgetStatePropertyAll(accent.withValues(alpha: .10)),
        ),
      ),
      chipTheme: ChipThemeData(
        selectedColor: AppColors.primaryButton,
        backgroundColor: Colors.transparent,
        showCheckmark: false,
        labelStyle: TextStyle(color: textPrimary),
        side: AppBorders.side(brightness: brightness),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      ),
      dividerTheme: DividerThemeData(
        color: AppBorders.dividerColorFor(brightness),
        thickness: AppBorders.width,
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: AppBorders.side(brightness: brightness),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: AppBorders.side(brightness: brightness),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: AppBorders.side(brightness: brightness),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: AppBorders.side(color: accent),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: AppBorders.side(color: AppColors.danger),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: AppBorders.side(color: AppColors.danger),
        ),
      ),
      scaffoldBackgroundColor: surface,
      appBarTheme: AppBarTheme(
        centerTitle: true,
        scrolledUnderElevation: 0,
        systemOverlayStyle: AppSystemBars.style(brightness),
        backgroundColor: surface,
        foregroundColor: textPrimary,
        iconTheme: IconThemeData(color: AppColors.headerActionFor(brightness)),
        actionsIconTheme: IconThemeData(color: textPrimary),
        surfaceTintColor: Colors.transparent,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: isDark ? AppColors.darkMenu : surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: isDark ? AppColors.darkPanelBorder : const Color(0xFFD1D1D6),
            width: AppBorders.width,
          ),
        ),
      ),
      timePickerTheme: TimePickerThemeData(
        backgroundColor: isDark ? AppColors.darkPanel : surface,
        dialHandColor: AppColors.primaryButton,
        hourMinuteColor: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? AppColors.primaryButton
              : surfaceElevated,
        ),
        hourMinuteTextColor: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? AppColors.onAccent
              : textPrimary,
        ),
        dialTextColor: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? AppColors.onAccent
              : textPrimary,
        ),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: isDark ? AppColors.darkPanel : surface,
        surfaceTintColor: Colors.transparent,
        // “今天”的默认描边会叠在选中蓝底上，统一用文字颜色区分未选中的今天。
        todayBorder: BorderSide.none,
        dayShape: const WidgetStatePropertyAll(CircleBorder()),
        dayForegroundColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? AppColors.onAccent : null,
        ),
        dayBackgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? AppColors.primaryButton
              : null,
        ),
        todayForegroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? textSecondary.withValues(alpha: .38)
              : states.contains(WidgetState.selected)
              ? AppColors.onAccent
              : accent,
        ),
        todayBackgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? AppColors.primaryButton
              : Colors.transparent,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: isDark ? AppColors.darkPanelBorder : const Color(0xFFD1D1D6),
            width: AppBorders.width,
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        barrierColor: Colors.black.withValues(alpha: isDark ? .40 : .28),
        backgroundColor: isDark ? AppColors.darkPanel : surfaceElevated,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      ),
      // 手机底部弹窗铺满可用宽度，平板走居中弹窗路由。
      bottomSheetTheme: const BottomSheetThemeData(
        constraints: BoxConstraints(maxWidth: double.infinity),
      ),
      checkboxTheme: CheckboxThemeData(
        checkColor: const WidgetStatePropertyAll(AppColors.onAccent),
        fillColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) &&
                  !states.contains(WidgetState.disabled)
              ? AppColors.primaryButton
              : null,
        ),
        side: WidgetStateBorderSide.resolveWith(
          (states) => AppBorders.side(
            color: states.contains(WidgetState.error)
                ? AppColors.danger
                : states.contains(WidgetState.selected)
                ? Colors.transparent
                : AppBorders.colorFor(brightness),
          ),
        ),
      ),
      switchTheme: const SwitchThemeData(
        trackOutlineColor: WidgetStatePropertyAll(Colors.transparent),
        trackOutlineWidth: WidgetStatePropertyAll(0),
      ),
      textTheme: TextTheme(
        bodyLarge: TextStyle(color: textPrimary),
        bodyMedium: TextStyle(color: textPrimary),
        displayLarge: TextStyle(color: textPrimary),
        headlineMedium: TextStyle(color: textPrimary),
        labelLarge: TextStyle(color: textPrimary),
        bodySmall: TextStyle(color: textSecondary),
      ),
    );
  }
}
