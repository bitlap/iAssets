import 'package:assets/widgets/common/app_system_bars.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('系统栏跟随手动应用主题，支持反向系统主题与连续切换：$platform', (tester) async {
      final theme = ValueNotifier(ThemeMode.light);
      addTearDown(theme.dispose);
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await tester.pumpWidget(
        ValueListenableBuilder<ThemeMode>(
          valueListenable: theme,
          builder: (_, mode, _) => MaterialApp(
            theme: AppTheme.data(Brightness.light).copyWith(platform: platform),
            darkTheme: AppTheme.data(Brightness.dark)
                .copyWith(platform: platform),
            themeMode: mode,
            builder: (_, child) => AppSystemBars(child: child!),
            home: const Scaffold(body: Text('Balance')),
          ),
        ),
      );
      for (final (mode, systemBrightness, dark) in [
        (ThemeMode.light, Brightness.dark, false),
        (ThemeMode.dark, Brightness.light, true),
        (ThemeMode.light, Brightness.dark, false),
        (ThemeMode.system, Brightness.dark, true),
        (ThemeMode.system, Brightness.light, false),
      ]) {
        tester.platformDispatcher.platformBrightnessTestValue =
            systemBrightness;
        theme.value = mode;
        await tester.pumpAndSettle();
        final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
          find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
        );
        expect(
          region.value.statusBarIconBrightness,
          dark ? Brightness.light : Brightness.dark,
        );
        expect(
          region.value.systemNavigationBarIconBrightness,
          dark ? Brightness.light : Brightness.dark,
        );
        expect(
          region.value.statusBarBrightness,
          dark ? Brightness.dark : Brightness.light,
        );
        expect(tester.takeException(), isNull);
      }
    });
  }
}
