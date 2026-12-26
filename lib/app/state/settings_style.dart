import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum StyleOption {
  miuix('HyperOS', false),
  pages('首页、音乐库与搜索等页面', true),
  navigation('悬浮导航栏', true),
  player('玻璃播放控制', true),
  largeTitle('可折叠大标题', true),
  glass('玻璃顶栏', true),
  icons('显示彩色图标', true),
  headings('显示分组标题', true),
  compact('紧凑列表', false),
  dividers('显示分隔线', false),
  search('设置首页搜索框', true),
  accent('跟随应用主题色', false),
  dialogs('HyperOS 弹窗与排序', true);

  const StyleOption(this.label, this.initial);
  final String label;
  final bool initial;
}

class SettingsStyle {
  static const _prefix = 'settings.style.';
  static final options = ValueNotifier<Set<StyleOption>>({
    for (final option in StyleOption.values)
      if (option.initial) option,
  });

  static bool get enabled => options.value.contains(StyleOption.miuix);

  static Future<void> ensureLoaded() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      options.value = {
        for (final option in StyleOption.values)
          if (prefs.getBool('$_prefix${option.name}') ?? option.initial) option,
      };
    } catch (error) {
      if (kDebugMode) debugPrint('读取设置界面风格失败 $error');
    }
  }

  static Future<void> update(StyleOption option, bool value) async {
    final next = {...options.value};
    if (value) {
      next.add(option);
    } else {
      next.remove(option);
    }
    options.value = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('$_prefix${option.name}', value);
    } catch (error) {
      if (kDebugMode) debugPrint('保存设置界面风格失败 $error');
    }
  }
}
