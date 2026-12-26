import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import '../../app/router/app_router.dart';
import '../../app/state/settings_state.dart';
import '../../app/state/settings_style.dart';
import '../../components/layout/base/miuix_settings_layout.dart';
import '../../components/index.dart';
import '../player/widgets/player_background.dart';
import '../../components/dialog/adaptive_surfaces.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String _query = '';
  bool _expanded = false;
  Widget _desktopSection(BuildContext context) => AppSettingSection(
    title: '桌面端',
    showDividers: true,
    hasLeadingIcons: true,
    children: [
      ValueListenableBuilder<bool>(
        valueListenable: DesktopLyricsSettings.enabled,
        builder: (context, enabled, _) {
          return AppSettingSwitchTile(
            leading: const Icon(Icons.subtitles_outlined),
            title: '桌面歌词',
            subtitle: enabled ? '在其它窗口上方显示当前歌词，可拖动调整位置' : '在桌面上显示当前播放歌词',
            value: enabled,
            onChanged: DesktopLyricsSettings.setEnabled,
          );
        },
      ),
      AppSettingTile(
        leading: const Icon(Icons.text_fields_rounded),
        title: '桌面歌词样式',
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          builder: (_) => const _DesktopLyricsStyleSheet(),
        ),
      ),
      if (Platform.isMacOS || Platform.isWindows || Platform.isLinux)
        ValueListenableBuilder<bool>(
          valueListenable: CloseToTraySettings.enabled,
          builder: (context, enabled, _) {
            return AppSettingSwitchTile(
              leading: const Icon(Icons.minimize_rounded),
              title: '关闭按钮隐藏到托盘',
              subtitle: Platform.isMacOS
                  ? '状态栏播放状态开启时，点击关闭按钮隐藏到菜单栏'
                  : Platform.isLinux
                  ? '需要桌面支持 AppIndicator；GNOME 需启用托盘扩展'
                  : '点击窗口关闭按钮时隐藏到系统托盘，而不是退出应用',
              value: enabled,
              onChanged: (value) {
                CloseToTraySettings.setEnabled(value);
              },
            );
          },
        ),
      if (Platform.isMacOS)
        ValueListenableBuilder<bool>(
          valueListenable: StatusBarSettings.enabled,
          builder: (context, enabled, _) {
            return AppSettingSwitchTile(
              leading: const Icon(Icons.short_text_rounded),
              title: '状态栏播放状态',
              subtitle: '播放时显示当前歌词，无歌词或暂停时显示歌曲名',
              value: enabled,
              onChanged: (value) {
                StatusBarSettings.setEnabled(value);
              },
            );
          },
        ),
    ],
  );

  @override
  void initState() {
    super.initState();
    PlayerBackgroundSettings.ensureLoaded();
    AppPlaybackVolumeSettings.ensureLoaded();
    PlayerBottomActionSettings.ensureLoaded();
    MediaNotificationSettings.ensureLoaded();
    StatusBarSettings.ensureLoaded();
    CloseToTraySettings.ensureLoaded();
    DesktopLyricsSettings.ensureLoaded();
    AppLayoutSettings.ensureLoaded();
    AppBackgroundSettings.ensureLoaded();
  }

  @override
  Widget build(BuildContext context) {
    return AppNavigationModeBuilder(
      builder: (context, useBottomNavigation) {
        final bottomPadding = AppPageScaffold.scrollableBottomPadding(
          context,
          hasBottomNav: useBottomNavigation,
          showMiniPlayer: false,
        );
        return AppPageScaffold(
          settingsLayout: true,
          extendBodyBehindAppBar: true,
          appBar: AppTopBar(
            title: '设置',
            // 设置页总是被 push 成独立路由（从「我的」齿轮、连接失败入口或侧边栏进入），
            // 从不是底部导航的 tab，因此必须始终提供返回按钮——尤其 iOS 手机端
            // 底部导航模式下旧逻辑 `!useBottomNavigation` 会错误地隐藏它。
            showBackButton: true,
            backgroundColor: Colors.transparent,
            elevation: 0,
          ),
          body: Builder(
            builder: (context) {
              final style = SettingsScope.of(context);
              final miuix = style != null;
              final search = style?.has(StyleOption.search) ?? false;
              final query = search ? _query.trim().toLowerCase() : '';
              final groups = <String, List<AppSettingTile>>{};
              void add(
                String group,
                String title,
                IconData icon,
                String route,
              ) {
                if (!title.toLowerCase().contains(query)) return;
                (groups[group] ??= []).add(
                  AppSettingTile(
                    leading: Icon(icon),
                    title: title,
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.pushNamed(context, route),
                  ),
                );
              }

              final look = miuix ? '个性化' : '外观';
              final playback = miuix ? '声音与播放' : '功能';
              final system = miuix ? '连接与启动' : '功能';
              final storage = miuix ? '数据与存储' : '应用';
              add(
                miuix ? '账号与服务' : '账号',
                '账号管理',
                Icons.manage_accounts_outlined,
                AppRoutes.accounts,
              );
              if (miuix &&
                  (AppFnConnectionSettings.lastFnId ?? '').isNotEmpty) {
                add(
                  '账号与服务',
                  'FN Connect',
                  Icons.hub_outlined,
                  AppRoutes.fnConnectSettings,
                );
              }
              add(
                look,
                '应用外观',
                Icons.palette_outlined,
                AppRoutes.appAppearanceSettings,
              );
              if (!miuix &&
                  (AppFnConnectionSettings.lastFnId ?? '').isNotEmpty) {
                add(
                  system,
                  'FN Connect',
                  Icons.hub_outlined,
                  AppRoutes.fnConnectSettings,
                );
              }
              add(
                playback,
                '播放器控制',
                Icons.tune_rounded,
                AppRoutes.playerControlsSettings,
              );
              add(
                playback,
                '音量设置',
                Icons.volume_up_outlined,
                AppRoutes.volumeScheduleSettings,
              );
              if (Platform.isAndroid) {
                add(
                  miuix ? '通知与歌词' : playback,
                  '通知设置',
                  Icons.notifications_none_rounded,
                  AppRoutes.notificationSettings,
                );
                add(
                  miuix ? '通知与歌词' : playback,
                  '歌词设置',
                  Icons.lyrics_outlined,
                  AppRoutes.lyricsSettings,
                );
              }
              add(
                miuix ? storage : playback,
                '元数据管理',
                Icons.library_music_outlined,
                AppRoutes.metadataMatchSettings,
              );
              add(
                system,
                '启动设置',
                Icons.rocket_launch_outlined,
                AppRoutes.launchSettings,
              );
              add(
                playback,
                '转码设置',
                Icons.transform_rounded,
                AppRoutes.transcodeSettings,
              );
              add(system, 'DLNA', Icons.cast_rounded, AppRoutes.dlnaSettings);
              add(
                storage,
                '数据备份',
                Icons.backup_outlined,
                AppRoutes.backupRestore,
              );
              if (Platform.isAndroid) {
                add(
                  miuix ? system : storage,
                  '权限管理',
                  Icons.shield_outlined,
                  AppRoutes.permissionSettings,
                );
              }
              add(
                storage,
                '缓存管理',
                Icons.storage_rounded,
                AppRoutes.cacheSettings,
              );
              add(
                '应用',
                '版本信息',
                Icons.info_outline_rounded,
                AppRoutes.versionInfo,
              );
              final desktop =
                  (Platform.isMacOS ||
                      Platform.isWindows ||
                      Platform.isLinux) &&
                  (query.isEmpty ||
                      [
                        '桌面歌词样式',
                        '关闭到托盘',
                        '状态栏播放状态',
                      ].any((name) => name.contains(query)));
              final sections = <Widget>[
                for (final entry in groups.entries) ...[
                  if (desktop && entry.key == '应用') _desktopSection(context),
                  AppSettingSection(
                    title: entry.key,
                    showDividers: true,
                    hasLeadingIcons: true,
                    children: entry.value,
                  ),
                ],
                if (desktop && !groups.containsKey('应用'))
                  _desktopSection(context),
              ];
              return ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.fromLTRB(16, 12, 16, bottomPadding),
                children: [
                  if (search) ...[
                    Theme(
                      data: Theme.of(context).copyWith(
                        inputDecorationTheme: const InputDecorationThemeData(
                          filled: false,
                        ),
                      ),
                      child: MiuixInputField(
                        query: _query,
                        label: '搜索设置',
                        onQueryChange: (text) => setState(() => _query = text),
                        onSearch: (_) => FocusScope.of(context).unfocus(),
                        expanded: _expanded,
                        onExpandedChange: (value) =>
                            setState(() => _expanded = value),
                      ),
                    ),
                    const SizedBox(height: 20),
                  ],
                  if (sections.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(child: Text('未找到相关设置')),
                    ),
                  for (final section in sections) ...[
                    section,
                    const SizedBox(height: 16),
                  ],
                ],
              );
            },
          ),
          bottomNavIndex: null,
          showMiniPlayer: false,
        );
      },
    );
  }
}

class _DesktopLyricsStyleSheet extends StatefulWidget {
  const _DesktopLyricsStyleSheet();

  @override
  State<_DesktopLyricsStyleSheet> createState() =>
      _DesktopLyricsStyleSheetState();
}

class _DesktopLyricsStyleSheetState extends State<_DesktopLyricsStyleSheet> {
  late final TextEditingController _textColorController;
  late final TextEditingController _highlightColorController;
  late double _fontSize;

  @override
  void initState() {
    super.initState();
    _textColorController = TextEditingController(
      text: _toHex(DesktopLyricsSettings.textColor.value),
    );
    _highlightColorController = TextEditingController(
      text: _toHex(DesktopLyricsSettings.highlightColor.value),
    );
    _fontSize = DesktopLyricsSettings.fontSize.value;
  }

  @override
  void dispose() {
    _textColorController.dispose();
    _highlightColorController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AppSheetSafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('桌面歌词样式', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            SystemFontPicker(
              value: DesktopLyricsSettings.fontFamily.value,
              onChanged: (value) {
                DesktopLyricsSettings.setFontFamily(value);
                setState(() {});
              },
            ),
            const SizedBox(height: 8),
            AppSettingSlider(
              title: '字号',
              value: _fontSize,
              min: 14,
              max: 48,
              divisions: 34,
              valueText: '${_fontSize.round()} px',
              onChanged: (value) {
                setState(() => _fontSize = value);
                DesktopLyricsSettings.setFontSize(value);
              },
            ),
            const SizedBox(height: 4),
            _colorField(
              controller: _textColorController,
              label: '歌词颜色',
              onSubmitted: (value) =>
                  _saveColor(value, DesktopLyricsSettings.setTextColor),
            ),
            const SizedBox(height: 12),
            _colorField(
              controller: _highlightColorController,
              label: '高亮颜色',
              onSubmitted: (value) =>
                  _saveColor(value, DesktopLyricsSettings.setHighlightColor),
            ),
            const SizedBox(height: 12),
            Text(
              '歌词背景始终透明。直接拖动歌词调整位置，点击歌词右上角的小锁锁定或解锁；位置会自动记住。',
              style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }

  Widget _colorField({
    required TextEditingController controller,
    required String label,
    required ValueChanged<String> onSubmitted,
  }) {
    return TextField(
      controller: controller,
      textCapitalization: TextCapitalization.characters,
      decoration: InputDecoration(
        labelText: label,
        hintText: '#FFFFFFFF 或 #80FFFFFF',
        border: const OutlineInputBorder(),
      ),
      onSubmitted: onSubmitted,
      onEditingComplete: () => onSubmitted(controller.text),
    );
  }

  void _saveColor(String value, Future<void> Function(int) setter) {
    final color = _parseColor(value);
    if (color == null) return;
    setter(color);
  }

  int? _parseColor(String value) {
    final normalized = value.trim().replaceFirst('#', '');
    final full = normalized.length == 6 ? 'FF$normalized' : normalized;
    if (full.length != 8) return null;
    return int.tryParse(full, radix: 16);
  }

  String _toHex(int value) =>
      '#${value.toRadixString(16).padLeft(8, '0').toUpperCase()}';
}
