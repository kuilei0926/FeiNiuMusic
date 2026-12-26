import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:signals_flutter/signals_flutter.dart' hide computed;

import '../../../app/state/settings_state.dart';
import '../../../app/state/settings_layout_state.dart';
import '../../../components/focus/tv_focusable.dart';
import '../../../app/router/app_router.dart';
import 'player_background.dart';
import '../../settings/player_background_image_settings.dart';
import '../../../app/theme/player_art.dart';
import '../../../components/player/player_spectrum.dart';
import 'cast_button.dart';
import '../../../components/feedback/app_toast.dart';
import '../../../app/state/song_state.dart';
import 'player_typography.dart';
import '../../../components/player/player_style_preview.dart';
import '../../../components/dialog/adaptive_surfaces.dart';
import '../../../components/common/setting_widgets.dart';
import '../../../components/dialog/overlay_choices.dart';

/// 经典竖屏播放页顶栏：下拉指示条 + 投屏按钮。
///
/// 歌名在封面页位于封面下方；横滑到歌词页时，顶栏中间的紧凑歌名随
/// [pageController] 的滑动进度渐显，保证歌词页仍有歌曲上下文。
class PlayerPortraitTopBar extends StatelessWidget {
  final Signal<SongEntity?> songSignal;
  final PageController pageController;
  final VoidCallback? onClose;

  const PlayerPortraitTopBar({
    super.key,
    required this.songSignal,
    required this.pageController,
    this.onClose,
  });

  /// 两侧等宽预留，右侧容纳投屏与更多按钮，标题保持居中。
  static const double _sideSlot = 88;

  double _pageProgress() {
    if (!pageController.hasClients) return 0;
    final position = pageController.position;
    if (!position.hasContentDimensions || !position.hasPixels) return 0;
    return (pageController.page ?? 0).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 78,
      child: Column(
        children: [
          const SizedBox(height: 6),
          Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: scheme.onSurface.withValues(alpha: 0.24),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: PlayerStyleSettings.topSpectrum,
            builder: (context, enabled, _) =>
                enabled ? const PlayerSpectrum() : const SizedBox.shrink(),
          ),
          Expanded(
            child: Row(
              children: [
                SizedBox(
                  width: _sideSlot,
                  child: AnimatedBuilder(
                    animation: pageController,
                    builder: (context, _) => _pageProgress() >= 0.5
                        ? const SizedBox.shrink()
                        : Center(
                            child: IconButton(
                              tooltip: '收起播放器',
                              onPressed: onClose,
                              icon: const Icon(
                                Icons.keyboard_arrow_down_rounded,
                              ),
                            ),
                          ),
                  ),
                ),
                Expanded(
                  child: AnimatedBuilder(
                    animation: pageController,
                    builder: (context, _) {
                      final progress = _pageProgress();
                      // 封面页（progress≈0）不构建紧凑标题，避免与封面下方
                      // 的完整标题重复出现在语义树/测试查找中。
                      if (progress < 0.01) return const SizedBox.shrink();
                      return Opacity(
                        opacity: progress,
                        child: _CompactTitle(songSignal: songSignal),
                      );
                    },
                  ),
                ),
                SizedBox(
                  width: _sideSlot,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        CastButton(songSignal: songSignal),
                        AnimatedBuilder(
                          animation: pageController,
                          builder: (context, _) => _pageProgress() >= 0.5
                              ? const SizedBox(width: 40, height: 40)
                              : SizedBox(
                                  width: 40,
                                  height: 40,
                                  child: IconButton(
                                    visualDensity: const VisualDensity(
                                      horizontal: -4,
                                      vertical: -4,
                                    ),
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints.tightFor(
                                      width: 40,
                                      height: 40,
                                    ),
                                    tooltip: '切换播放页风格',
                                    onPressed: () => showPlayerStylePicker(
                                      context,
                                      songSignal: songSignal,
                                    ),
                                    icon: const Icon(Icons.more_horiz_rounded),
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactTitle extends StatelessWidget {
  final Signal<SongEntity?> songSignal;

  const _CompactTitle({required this.songSignal});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Watch.builder(
      builder: (context) {
        final song = songSignal.value;
        final title = song?.title.trim().isNotEmpty == true
            ? song!.title.trim()
            : '未知歌曲';
        final artist = song?.artistDisplayName.isNotEmpty == true
            ? song!.artistDisplayName
            : '未知歌手';
        return LayoutBuilder(
          builder: (context, constraints) => SizedBox(
            width: constraints.maxWidth,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: PlayerTypography.title(
                    scheme,
                  ).copyWith(fontSize: 15, fontWeight: FontWeight.w600),
                ),
                Text(
                  artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: PlayerTypography.subtitle(
                    scheme,
                  ).copyWith(fontSize: 12),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

Future<void> showPlayerStylePicker(
  BuildContext context, {
  required Signal<SongEntity?> songSignal,
}) async {
  await PlayerStyleSettings.ensureLoaded();
  await PlayerBackgroundSettings.ensureLoaded();
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: !useGlassOverlays,
    backgroundColor: useGlassOverlays ? Colors.transparent : null,
    builder: (sheetContext) {
      final picker = FractionallySizedBox(
        heightFactor: .9,
        child: DefaultTabController(
          length: 2,
          child: Column(
            children: [
              Builder(
                builder: (context) {
                  final controller = DefaultTabController.of(context);
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                    child: ListenableBuilder(
                      listenable: controller,
                      builder: (context, _) => AppSettingDropdown<int>(
                        title: '样式选择',
                        items: const {0: '主题', 1: '自定义'},
                        value: controller.index,
                        onChanged: controller.animateTo,
                      ),
                    ),
                  );
                },
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    ValueListenableBuilder<PlayerStylePreset>(
                      valueListenable: PlayerStyleSettings.stylePreset,
                      builder: (context, selected, _) => SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final columns =
                                (constraints.maxWidth / PlayerArt.gridWidth)
                                    .round()
                                    .clamp(1, 5);
                            const spacing = 14.0;
                            final itemWidth =
                                (constraints.maxWidth -
                                    spacing * (columns - 1)) /
                                columns;
                            return Watch.builder(
                              builder: (context) {
                                final song = songSignal.value;
                                return Wrap(
                                  spacing: spacing,
                                  runSpacing: spacing,
                                  children: [
                                    for (final preset
                                        in PlayerStylePreset.values)
                                      SizedBox(
                                        width: itemWidth,
                                        child: TvFocusable(
                                          enabled:
                                              AppLayoutSettings.tvMode.value,
                                          borderRadius: BorderRadius.circular(
                                            14,
                                          ),
                                          onActivate: () =>
                                              PlayerStyleSettings.setStylePreset(
                                                preset,
                                              ),
                                          child: GestureDetector(
                                            behavior: HitTestBehavior.opaque,
                                            onTap: () =>
                                                PlayerStyleSettings.setStylePreset(
                                                  preset,
                                                ),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Stack(
                                                  children: [
                                                    Container(
                                                      clipBehavior:
                                                          Clip.antiAlias,
                                                      decoration: BoxDecoration(
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              14,
                                                            ),
                                                        boxShadow: [
                                                          BoxShadow(
                                                            color: Colors.black
                                                                .withValues(
                                                                  alpha:
                                                                      preset ==
                                                                          selected
                                                                      ? .22
                                                                      : .12,
                                                                ),
                                                            blurRadius:
                                                                preset ==
                                                                    selected
                                                                ? 16
                                                                : 10,
                                                            offset:
                                                                const Offset(
                                                                  0,
                                                                  4,
                                                                ),
                                                          ),
                                                        ],
                                                      ),
                                                      child: PlayerStylePreview(
                                                        preset: preset,
                                                        selected:
                                                            preset == selected,
                                                        song: song,
                                                      ),
                                                    ),
                                                    if (preset == selected)
                                                      Positioned(
                                                        right: 8,
                                                        top: 8,
                                                        child: Container(
                                                          padding:
                                                              const EdgeInsets.all(
                                                                2,
                                                              ),
                                                          decoration: BoxDecoration(
                                                            color:
                                                                Theme.of(
                                                                      context,
                                                                    )
                                                                    .colorScheme
                                                                    .primary,
                                                            shape:
                                                                BoxShape.circle,
                                                          ),
                                                          child: Icon(
                                                            Icons.check_rounded,
                                                            size: 17,
                                                            color:
                                                                Theme.of(
                                                                      context,
                                                                    )
                                                                    .colorScheme
                                                                    .onPrimary,
                                                          ),
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                                const SizedBox(height: 6),
                                                Text(
                                                  preset.label,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w600,
                                                    color: preset == selected
                                                        ? Theme.of(
                                                            context,
                                                          ).colorScheme.primary
                                                        : Theme.of(context)
                                                              .colorScheme
                                                              .onSurface,
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  preset.description,
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                    height: 1.2,
                                                    color: Theme.of(context)
                                                        .colorScheme
                                                        .onSurfaceVariant
                                                        .withValues(alpha: .78),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                );
                              },
                            );
                          },
                        ),
                      ),
                    ),
                    const _PlayerCustomSettings(),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
      if (!useGlassOverlays) return picker;
      return AppSheetSurface(
        color: Theme.of(sheetContext).colorScheme.surface,
        child: picker,
      );
    },
  );
}

class _PlayerCustomSettings extends StatelessWidget {
  const _PlayerCustomSettings();

  Widget _positionTile(
    BuildContext context, {
    required String title,
    required ValueNotifier<double> value,
    required Future<void> Function(double) onChanged,
  }) {
    return ValueListenableBuilder<double>(
      valueListenable: value,
      builder: (context, position, _) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(title)),
                Text(
                  position == 0.5 ? '居中' : '自定义位置',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
            AppOverlaySlider(
              label: '${(position * 100).round()}%',
              min: 0,
              max: 1,
              divisions: 100,
              value: position,
              onChanged: (next) {
                value.value = (next - .5).abs() <= .035 ? .5 : next;
              },
              onChangeEnd: (next) {
                final snapped = (next - .5).abs() <= .035 ? .5 : next;
                onChanged(snapped);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _artistAlignmentTile(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: PlayerStyleSettings.artistAlignment,
      builder: (context, alignment, _) => AppSettingDropdown<String>(
        title: '歌手文字对齐方式',
        items: const {'left': '左对齐', 'center': '居中', 'right': '右对齐'},
        value: alignment,
        onChanged: PlayerStyleSettings.setArtistAlignment,
      ),
    );
  }

  Widget _lyricAlignmentTile(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: PlayerStyleSettings.lyricAlignment,
      builder: (context, alignment, _) => AppSettingDropdown<String>(
        title: '歌词位置',
        items: const {'left': '左对齐', 'center': '居中', 'right': '右对齐'},
        value: alignment,
        onChanged: PlayerStyleSettings.setLyricAlignment,
      ),
    );
  }

  Widget _switch(
    BuildContext context, {
    required String title,
    required String subtitle,
    required ValueListenable<bool> value,
    required ValueChanged<bool> onChanged,
  }) {
    return ValueListenableBuilder<bool>(
      valueListenable: value,
      builder: (context, enabled, _) => OverlaySwitch(
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        title: Text(title),
        subtitle: Text(subtitle),
        value: enabled,
        onChanged: onChanged,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        PlayerStyleSettings.stylePreset,
        PlayerStyleSettings.vinylMotion,
        PlayerStyleSettings.cassetteMotion,
        PlayerStyleSettings.silkMotion,
        PlayerStyleSettings.planetMotion,
        PlayerStyleSettings.clockMotion,
        PlayerStyleSettings.topSpectrum,
        PlayerStyleSettings.miniLyricsEnabled,
        PlayerBackgroundSettings.dynamicGradientEnabled,
        PlayerBackgroundSettings.roundCover,
        PlayerBackgroundSettings.rotatingRoundCover,
        PlayerBackgroundSettings.rotateCover,
        PlayerBackgroundSettings.playbackThemeMode,
      ]),
      builder: (context, _) {
        final preset = PlayerStyleSettings.stylePreset.value;
        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 28),
          children: [
            if ({
              PlayerStylePreset.vinyl,
              PlayerStylePreset.cassette,
              PlayerStylePreset.silk,
              PlayerStylePreset.planet,
              PlayerStylePreset.pendolo,
              PlayerStylePreset.rotating,
              PlayerStylePreset.classic,
            }.contains(preset)) ...[
              Text('主题动效', style: Theme.of(context).textTheme.titleSmall),
              if (preset == PlayerStylePreset.classic)
                _switch(
                  context,
                  title: '黑胶唱片',
                  subtitle: '封面做成唱片封套，播放时唱片从侧面滑出',
                  value: PlayerBackgroundSettings.roundCover,
                  onChanged: PlayerBackgroundSettings.setRoundCover,
                ),
              if (preset == PlayerStylePreset.vinyl)
                _switch(
                  context,
                  title: '黑胶唱机动效',
                  subtitle: '控制唱片旋转与唱臂动画',
                  value: PlayerStyleSettings.vinylMotion,
                  onChanged: PlayerStyleSettings.setVinylMotion,
                ),
              if (preset == PlayerStylePreset.cassette)
                _switch(
                  context,
                  title: '卡带动效',
                  subtitle: '控制卡带盘芯与播放动画',
                  value: PlayerStyleSettings.cassetteMotion,
                  onChanged: PlayerStyleSettings.setCassetteMotion,
                ),
              if (preset == PlayerStylePreset.silk)
                _switch(
                  context,
                  title: '丝绸封面动效',
                  subtitle: '控制封面织纹起伏与光泽动画',
                  value: PlayerStyleSettings.silkMotion,
                  onChanged: PlayerStyleSettings.setSilkMotion,
                ),
              if (preset == PlayerStylePreset.planet)
                _switch(
                  context,
                  title: '粒子星球动效',
                  subtitle: '控制粒子环绕与流动效果',
                  value: PlayerStyleSettings.planetMotion,
                  onChanged: PlayerStyleSettings.setPlanetMotion,
                ),
              if (preset == PlayerStylePreset.pendolo)
                _switch(
                  context,
                  title: '时钟动效',
                  subtitle: '控制齿轮、指针与刻度动画',
                  value: PlayerStyleSettings.clockMotion,
                  onChanged: PlayerStyleSettings.setClockMotion,
                ),
              if (preset == PlayerStylePreset.rotating) ...[
                _switch(
                  context,
                  title: '封面形状',
                  subtitle: '切换圆形或方形封面',
                  value: PlayerBackgroundSettings.rotatingRoundCover,
                  onChanged: PlayerBackgroundSettings.setRotatingRoundCover,
                ),
                if (PlayerBackgroundSettings.rotatingRoundCover.value)
                  _switch(
                    context,
                    title: '封面旋转',
                    subtitle: '播放时缓慢旋转封面',
                    value: PlayerBackgroundSettings.rotateCover,
                    onChanged: PlayerBackgroundSettings.setRotateCover,
                  ),
              ],
            ],
            if (defaultTargetPlatform == TargetPlatform.android)
              _switch(
                context,
                title: '顶部频谱',
                subtitle: '显示实时音频频谱，需要麦克风权限',
                value: PlayerStyleSettings.topSpectrum,
                onChanged: (enabled) async {
                  if (enabled) {
                    final permission = await Permission.microphone.request();
                    if (!permission.isGranted) {
                      if (context.mounted) {
                        AppToast.show(
                          context,
                          permission.isPermanentlyDenied
                              ? '请在系统应用权限中允许麦克风以显示频谱'
                              : '未授权，频谱已关闭',
                        );
                      }
                      return;
                    }
                  }
                  await PlayerStyleSettings.setTopSpectrum(enabled);
                },
              ),
            const Divider(height: 24),
            Text('文字位置', style: Theme.of(context).textTheme.titleSmall),
            _positionTile(
              context,
              title: '歌名 / 歌手',
              value: PlayerStyleSettings.titlePosition,
              onChanged: PlayerStyleSettings.setTitlePosition,
            ),
            _artistAlignmentTile(context),
            _switch(
              context,
              title: '三行歌词',
              subtitle: '在封面页显示当前歌词及上下两行',
              value: PlayerStyleSettings.miniLyricsEnabled,
              onChanged: PlayerStyleSettings.setMiniLyricsEnabled,
            ),
            _lyricAlignmentTile(context),
            const Divider(height: 24),
            Text('播放页外观', style: Theme.of(context).textTheme.titleSmall),
            const PlayerBackgroundImageSettings(),
            _switch(
              context,
              title: '动态流光',
              subtitle: '背景随专辑封面颜色流动变化',
              value: PlayerBackgroundSettings.dynamicGradientEnabled,
              onChanged: PlayerBackgroundSettings.setDynamicGradientEnabled,
            ),
            if (PlayerBackgroundSettings.dynamicGradientEnabled.value)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                title: const Text('流光设置'),
                subtitle: const Text('调整封面流光与渐变参数'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () =>
                    Navigator.pushNamed(context, AppRoutes.gradientSettings),
              ),
            AppSettingDropdown<ThemeMode>(
              title: '播放器配色',
              items: const {
                ThemeMode.system: '系统',
                ThemeMode.light: '浅色',
                ThemeMode.dark: '深色',
              },
              value: PlayerBackgroundSettings.playbackThemeMode.value,
              onChanged: PlayerBackgroundSettings.setPlaybackThemeMode,
            ),
          ],
        );
      },
    );
  }
}
