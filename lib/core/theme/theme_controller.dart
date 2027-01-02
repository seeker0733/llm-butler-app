/// 主题控制器：读取/持久化主题模式，响应系统明暗变化。
library;

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_theme.dart';

class ThemeController extends ChangeNotifier {
  static const prefKey = 'llm_butler_theme_mode';
  static const systemChannel = 'dev.llmbutler/theme';

  AppThemeMode _mode = AppThemeMode.system;
  ThemeData? _cached;
  bool _listening = false;
  VoidCallback? _previousBrightnessCallback;
  SharedPreferences? _prefs;

  AppThemeMode get mode => _mode;

  /// 当前生效主题（system 按系统明暗解析为 editorial 或 dark）。
  ThemeData get theme {
    final cached = _cached;
    if (cached != null) return cached;
    final brightness = WidgetsBinding.instance.platformDispatcher.platformBrightness;
    return _cached = AppThemeSpec.of(_mode, brightness).build();
  }

  AppThemeSpec get activeSpec =>
      AppThemeSpec.of(_mode, WidgetsBinding.instance.platformDispatcher.platformBrightness);

  Future<void> init() async {
    _prefs ??= await SharedPreferences.getInstance();
    final raw = _prefs!.getString(prefKey);
    _mode = _parse(raw) ?? AppThemeMode.system;
    _cached = null;
    _listenBrightness();
    notifyListeners();
  }

  Future<void> setMode(AppThemeMode next) async {
    if (_mode == next) return;
    _mode = next;
    _cached = null;
    // 先刷新 UI，再落盘，保证切换即时生效。
    notifyListeners();
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setString(prefKey, next.name);
  }

  /// 测试注入用：不写磁盘直接切换。
  void setModeForTest(AppThemeMode next) {
    _mode = next;
    _cached = null;
    notifyListeners();
  }

  void _listenBrightness() {
    if (_listening) return;
    _listening = true;
    final d = WidgetsBinding.instance.platformDispatcher;
    _previousBrightnessCallback = d.onPlatformBrightnessChanged;
    d.onPlatformBrightnessChanged = () {
      _previousBrightnessCallback?.call();
      _onSystemBrightness();
    };
  }

  void _onSystemBrightness() {
    if (_mode != AppThemeMode.system) return;
    _cached = null;
    notifyListeners();
  }

  static AppThemeMode? _parse(String? raw) {
    if (raw == null) return null;
    for (final m in AppThemeMode.values) {
      if (m.name == raw) return m;
    }
    return null;
  }

  @override
  void dispose() {
    if (_listening) {
      WidgetsBinding.instance.platformDispatcher.onPlatformBrightnessChanged =
          _previousBrightnessCallback;
    }
    super.dispose();
  }
}
