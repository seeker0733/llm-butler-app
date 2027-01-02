/// 外观与主题页：跟随系统 + 三套内置主题，选择即时生效并持久化。
library;

import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/theme_controller.dart';

class ThemePage extends StatelessWidget {
  const ThemePage({super.key, required this.controller});

  final ThemeController controller;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('外观与主题')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Text(
              '选择 llm-butler 的显示风格，随时可在首页右上角 ⋮ 更换。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            _option(
              context: context,
              key: const Key('theme-option-system'),
              title: '跟随系统',
              subtitle: '浅色使用「克制专业」，深色使用「深色极简」',
              selected: controller.mode == AppThemeMode.system,
              spec: AppThemeSpec.editorial,
              systemDark: true,
              onTap: () => controller.setMode(AppThemeMode.system),
            ),
            for (final mode in [
              AppThemeMode.editorial,
              AppThemeMode.warm,
              AppThemeMode.dark,
            ])
              _option(
                context: context,
                key: Key('theme-option-${mode.name}'),
                title: AppThemeSpec.of(mode, Brightness.light).label,
                subtitle: AppThemeSpec.of(mode, Brightness.light).subtitle,
                selected: controller.mode == mode,
                spec: AppThemeSpec.of(mode, Brightness.light),
                onTap: () => controller.setMode(mode),
              ),
            const SizedBox(height: 8),
            Text(
              '主题选择只保存在本机，不影响服务端与对话数据。',
              style: TextStyle(fontSize: 11, color: cs.outline),
            ),
          ],
        ),
      ),
    );
  }

  Widget _option({
    required BuildContext context,
    required Key key,
    required String title,
    required String subtitle,
    required bool selected,
    required AppThemeSpec spec,
    bool systemDark = false,
    required VoidCallback onTap,
  }) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: cs.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? cs.primary : cs.outline,
              width: selected ? 1.6 : 0.8,
            ),
          ),
          child: Row(
            children: [
              _Swatch(spec: spec, split: systemDark),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(title,
                            style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: cs.onSurface)),
                        if (selected) ...[
                          const SizedBox(width: 8),
                          Icon(Icons.check_circle,
                              size: 16, color: cs.primary),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(subtitle,
                        style: TextStyle(fontSize: 11.5, color: cs.outline)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.spec, this.split = false});

  final AppThemeSpec spec;
  final bool split;

  @override
  Widget build(BuildContext context) {
    final dark = AppThemeSpec.dark;
    return SizedBox(
      width: 44,
      height: 34,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Row(
          children: [
            Expanded(
              child: Container(
                color: spec.background,
                child: Center(
                  child: Container(
                    width: 14,
                    height: 10,
                    decoration: BoxDecoration(
                      color: spec.primary,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ),
            ),
            if (split)
              Expanded(
                child: Container(
                  color: dark.background,
                  child: Center(
                    child: Container(
                      width: 14,
                      height: 10,
                      decoration: BoxDecoration(
                        color: dark.primary,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
