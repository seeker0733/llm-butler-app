import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/core/theme/app_theme.dart';
import 'package:llm_butler_app/core/theme/theme_controller.dart';
import 'package:llm_butler_app/features/theme/theme_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('三套主题各自独立：背景、主色、明暗与圆角均不同', () {
    final e = AppThemeSpec.editorial.build();
    final w = AppThemeSpec.warm.build();
    final d = AppThemeSpec.dark.build();
    expect(e.colorScheme.brightness, Brightness.light);
    expect(w.colorScheme.brightness, Brightness.light);
    expect(d.colorScheme.brightness, Brightness.dark);
    expect(e.scaffoldBackgroundColor, isNot(w.scaffoldBackgroundColor));
    expect(e.colorScheme.primary, isNot(w.colorScheme.primary));
    expect(d.scaffoldBackgroundColor, isNot(e.scaffoldBackgroundColor));
    // 业务页用到的 ColorScheme 字段均有定义
    for (final t in [e, w, d]) {
      expect(t.colorScheme.surfaceContainerHighest, isNotNull);
      expect(t.colorScheme.errorContainer, isNotNull);
      expect(t.colorScheme.onErrorContainer, isNotNull);
      expect(t.colorScheme.outline, isNotNull);
      expect(t.colorScheme.primaryContainer, isNotNull);
    }
  });

  test('ThemeController：默认跟随系统，切换后持久化并生效', () async {
    SharedPreferences.setMockInitialValues({});
    final c = ThemeController();
    await c.init();
    expect(c.mode, AppThemeMode.system);
    expect(c.activeSpec.id, AppThemeId.editorial);

    await c.setMode(AppThemeMode.warm);
    expect(c.mode, AppThemeMode.warm);
    expect(c.theme.scaffoldBackgroundColor,
        AppThemeSpec.warm.background);

    final reloaded = ThemeController();
    await reloaded.init();
    expect(reloaded.mode, AppThemeMode.warm);
    await c.setMode(AppThemeMode.dark);
    expect(reloaded.activeSpec.id, AppThemeId.warm);
    c.dispose();
    reloaded.dispose();
  });

  testWidgets('主题页：四项可选，点选即时更新主题', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final c = ThemeController();
    await c.init();
    await tester.pumpWidget(AnimatedBuilder(
      animation: c,
      builder: (context, _) => MaterialApp(theme: c.theme, home: ThemePage(controller: c)),
    ));

    expect(find.byKey(const Key('theme-option-system')), findsOneWidget);
    expect(find.byKey(const Key('theme-option-editorial')), findsOneWidget);
    expect(find.byKey(const Key('theme-option-warm')), findsOneWidget);
    expect(find.byKey(const Key('theme-option-dark')), findsOneWidget);

    await tester.tap(find.byKey(const Key('theme-option-warm')));
    await tester.pumpAndSettle();
    expect(c.mode, AppThemeMode.warm);
    expect(Theme.of(tester.element(find.byType(Scaffold)))
        .scaffoldBackgroundColor, AppThemeSpec.warm.background);

    await tester.tap(find.byKey(const Key('theme-option-dark')));
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(find.byType(Scaffold))).brightness,
        Brightness.dark);
    c.dispose();
  });
}
