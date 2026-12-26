import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart' as mx;

import '../../../app/state/settings_style.dart';
import '../../../components/layout/base/miuix_settings_layout.dart';

import '../../../app/router/app_router.dart';
import '../../../app/services/player_service.dart';
import '../../../app/state/settings_state.dart';
import '../../../app/state/song_state.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../pages/player/widgets/player_background.dart';
import '../../../pages/player/widgets/player_bottom_panel.dart';
import '../../common/artwork_widget.dart';
import '../../player/sleeve_artwork.dart';
import '../../player/mini_player/mini_player_bar.dart';
import '../../feedback/app_toast.dart';
import '../modern_navigation_bar.dart';
import 'bottom_island_layout.dart';

BottomIslandLayout resolveBottomIslandLayout(
  BuildContext context, {
  bool hasNavigation = true,
  bool showPlayer = true,
  bool visible = true,
  bool keepVisibleWithKeyboard = false,
}) => BottomIslandLayout.resolve(
  glassNavigation: SettingsStyle.enabled && SettingsStyle.options.value.contains(StyleOption.navigation) && !AppLayoutSettings.tvMode.value,
  width: MediaQuery.sizeOf(context).width,
  textScale: MediaQuery.textScalerOf(context).scale(14) / 14,
  bottomInset: MediaQuery.paddingOf(context).bottom,
  hasNavigation: hasNavigation,
  showPlayer: showPlayer,
  isVisible: visible,
  keyboardVisible: MediaQuery.viewInsetsOf(context).bottom > 0,
  keepVisibleWithKeyboard: keepVisibleWithKeyboard,
  isLargeLayout: AppLayoutSettings.effectiveTabletMode,
);

class BottomIslandHost extends StatefulWidget {
  final bool hasNavigation;
  final bool showPlayer;
  final bool keepVisibleWithKeyboard;
  final ValueChanged<int>? onSelected;

  const BottomIslandHost({
    super.key,
    this.hasNavigation = true,
    this.showPlayer = true,
    this.keepVisibleWithKeyboard = false,
    this.onSelected,
  });

  @override
  State<BottomIslandHost> createState() => _BottomIslandHostState();
}

class _BottomIslandHostState extends State<BottomIslandHost> {
  bool _opening = false;
  bool _commandBusy = false;

  @override
  void initState() {
    super.initState();
    PlayerService.instance.currentSong.addListener(_trackCoverColor);
    _trackCoverColor();
  }

  @override
  void dispose() {
    PlayerService.instance.currentSong.removeListener(_trackCoverColor);
    super.dispose();
  }

  // 卡片底色取自封面主色；播放页没打开时也要跟着切歌更新。track 会同步
  // 通知监听者，所以放到帧后执行，避免在 build 期间触发重建。
  void _trackCoverColor() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      PlayerCoverColor.instance.track(
        PlayerService.instance.currentSong.value?.coverId,
      );
    });
  }

  Future<void> _command(Future<void> Function() command) async {
    if (_commandBusy) return;
    _commandBusy = true;
    try {
      await command();
    } catch (error) {
      if (mounted) AppToast.show(context, '播放操作失败，请重试', type: ToastType.error);
    } finally {
      _commandBusy = false;
    }
  }

  Future<void> _open({bool queue = false}) async {
    if (_opening || PlayerService.instance.currentSong.value == null) return;
    _opening = true;
    final navigator = Navigator.of(context);
    try {
      if (queue) {
        // Keep the lock until the queue's modal route has been removed.
        final route = ModalBottomSheetRoute<void>(
          builder: (_) => PlayerPlaylistSheet(player: PlayerService.instance),
          isScrollControlled: true,
          useSafeArea: true,
          backgroundColor: Colors.transparent,
        );
        await navigator.push(route);
        await route.completed;
        return;
      }
      await navigator.pushNamed(AppRoutes.player);
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      AppLayoutSettings.effectiveTabletModeNotifier,
      primaryNavigationIndex,
      SettingsStyle.options,
    ]),
    builder: (context, _) {
      final player = PlayerService.instance;
      return ListenableBuilder(
        listenable: Listenable.merge([
          player.currentSong,
          PlayerCoverColor.instance.color,
        ]),
        builder: (context, _) {
          // 没有歌曲时不显示播放卡片，底部只剩标签栏。
          final layout = resolveBottomIslandLayout(
            context,
            hasNavigation: widget.hasNavigation,
            showPlayer: widget.showPlayer && player.currentSong.value != null,
            keepVisibleWithKeyboard: widget.keepVisibleWithKeyboard,
          );
          if (layout.occupiedHeight == 0) return const SizedBox.shrink();
          return BottomIslandView(
            layout: layout,
            selectedIndex: primaryNavigationIndex.value,
            song: player.currentSong.value,
            coverColor: PlayerCoverColor.instance.color.value,
            player: player,
            onSelected:
                widget.onSelected ??
                (index) => navigateToPrimaryDestination(context, index),
            onOpen: () => _open(),
            onQueue: () => _open(queue: true),
            onPlay: () => _command(player.togglePlayPause),
            onNext: () => _command(player.next),
          );
        },
      );
    },
  );
}

/// 手机底部栏：迷你播放器 + 标签栏，没有任何底块。
///
/// 页面在底部渐隐到背景色；一条细时间线把内容和底栏分开，并随播放
/// 慢慢走满；迷你播放器左侧是「封套与唱片」，播放时唱片滑出一截。
/// 颜色只来自封面本身，界面只有黑白灰。时间线只在跨过一个像素时重绘，
/// 其余部分只在切歌、播放/暂停、切换标签时更新。
class BottomIslandView extends StatelessWidget {
  final BottomIslandLayout layout;
  final int selectedIndex;
  final SongEntity? song;

  /// 当前封面主色，只用来给黑胶带一丝暗调。
  final Color? coverColor;

  /// 为 null 时不监听播放状态（测试用）：显示为暂停、无进度。
  final PlayerService? player;
  final ValueChanged<int>? onSelected;
  final VoidCallback? onOpen;
  final VoidCallback? onPlay;
  final VoidCallback? onNext;
  final VoidCallback? onQueue;

  /// 替换封面（测试与截图用，避免网络图片）。
  @visibleForTesting
  final Widget? artwork;

  /// 固定进度（测试与截图用）；为 null 时跟随 [player]。
  @visibleForTesting
  final double? progress;

  /// 固定播放状态（测试与截图用）；为 null 时跟随 [player]。
  @visibleForTesting
  final bool? playing;

  const BottomIslandView({
    super.key,
    required this.layout,
    this.selectedIndex = 0,
    this.song,
    this.coverColor,
    this.player,
    this.onSelected,
    this.onOpen,
    this.onPlay,
    this.onNext,
    this.onQueue,
    this.artwork,
    this.progress,
    this.playing,
  });

  /// 封套边长。
  static const double coverSize = 44;

  /// 渐隐区伸出到底栏上方的高度，不占布局。
  static const double fadeExtent = 32;

  @override
  Widget build(BuildContext context) {
    final hasNav = layout.navigationIndices.isNotEmpty;
    final background = Theme.of(context).scaffoldBackgroundColor;
    final total = fadeExtent + layout.occupiedHeight;
    return Stack(
      key: const ValueKey('bottom-island'),
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: -fadeExtent,
          bottom: 0,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [background.withValues(alpha: 0), background],
                  stops: [0, fadeExtent / total],
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.only(
            bottom: layout.bottomGap + layout.bottomInset,
          ),
          child: Material(
            type: MaterialType.transparency,
            child: SizedBox(
              height: layout.contentHeight,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (layout.playerVisible)
                    SizedBox(
                      height: layout.playerHeight,
                      child: _MiniPlayer(
                        song: song,
                        coverColor: coverColor,
                        player: player,
                        artwork: artwork,
                        progress: progress,
                        playing: playing,
                        onOpen: onOpen,
                        onPlay: onPlay,
                        onNext: onNext,
                        onQueue: onQueue,
                      ),
                    ),
                  if (layout.playerVisible && hasNav)
                    const SizedBox(height: BottomIslandLayout.stackGap),
                  if (hasNav)
                    SizedBox(
                      height: layout.navigationHeight,
                      child:
                          SettingsStyle.enabled &&
                              SettingsStyle.options.value.contains(
                                StyleOption.navigation,
                              ) &&
                              !AppLayoutSettings.tvMode.value &&
                              layout.navigationIndices.contains(selectedIndex)
                          ? Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              child: mx.MiuixTheme(
                                data: settingsTheme(context),
                                child: mx.MiuixGlassNavigationBar(
                                  height: layout.navigationHeight,
                                  items: [
                                    for (final index
                                        in layout.navigationIndices)
                                      mx.MiuixGlassNavigationItem(
                                        label: primaryNavigationLabels[index],
                                        icon: Icon(
                                          index == selectedIndex
                                              ? primaryNavigationIcons[index]
                                              : _outlinedNavigationIcons[index],
                                        ),
                                      ),
                                  ],
                                  selectedIndex: layout.navigationIndices
                                      .indexOf(selectedIndex),
                                  onSelect: (i) => onSelected?.call(
                                    layout.navigationIndices[i],
                                  ),
                                ),
                              ),
                            )
                          : Row(
                              children: [
                                for (final index in layout.navigationIndices)
                                  Expanded(
                                    child: _Tab(
                                      index: index,
                                      selected: index == selectedIndex,
                                      onTap: onSelected == null
                                          ? null
                                          : () => onSelected!(index),
                                    ),
                                  ),
                              ],
                            ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 播放状态：测试给定 [fixed] 时用它，否则跟随 [player]。
class _PlayingBuilder extends StatelessWidget {
  final PlayerService? player;
  final bool? fixed;
  final Widget Function(BuildContext context, bool playing, bool loading)
  builder;

  const _PlayingBuilder({
    required this.player,
    required this.fixed,
    required this.builder,
  });

  @override
  Widget build(BuildContext context) {
    final player = this.player;
    if (fixed != null || player == null) {
      return builder(context, fixed ?? false, false);
    }
    // 只听播放/加载两个状态，不听进度：播放中这里不会每 250ms 重建。
    return ListenableBuilder(
      listenable: Listenable.merge([player.isPlaying, player.isLoading]),
      builder: (context, _) =>
          builder(context, player.isPlaying.value, player.isLoading.value),
    );
  }
}

class _MiniPlayer extends StatelessWidget {
  final SongEntity? song;
  final Color? coverColor;
  final PlayerService? player;
  final Widget? artwork;
  final double? progress;
  final bool? playing;
  final VoidCallback? onOpen;
  final VoidCallback? onPlay;
  final VoidCallback? onNext;
  final VoidCallback? onQueue;

  const _MiniPlayer({
    required this.song,
    required this.coverColor,
    required this.player,
    required this.artwork,
    required this.progress,
    required this.playing,
    required this.onOpen,
    required this.onPlay,
    required this.onNext,
    required this.onQueue,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final song = this.song;
    final enabled = song != null;
    const size = BottomIslandView.coverSize;
    const radius = AppRadius.xs;
    final cover =
        artwork ??
        (song == null
            ? ColoredBox(
                color: tokens.surfaceHigh,
                child: Icon(
                  Icons.music_note_rounded,
                  size: size * 0.45,
                  color: tokens.textTertiary,
                ),
              )
            : ArtworkWidget(song: song, size: size, borderRadius: 0));
    return MiniPlayerDragDrawer(
      enabled: enabled,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Semantics(
            onLongPressHint: '播放队列',
            child: InkWell(
              key: const ValueKey('island-open-player'),
              splashFactory: NoSplash.splashFactory,
              highlightColor: tokens.textPrimary.withValues(alpha: 0.05),
              onTap: null,
              onLongPress: enabled ? onQueue : null,
              child: Padding(
                padding: const EdgeInsets.only(left: AppSpace.page, right: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: MiniPlayerInfo(
                        song: song,
                        enableSwipe: true,
                        player: player ?? PlayerService.instance,
                        onOpenPlayer: enabled ? (onOpen ?? () {}) : () {},
                        titleOverride: song == null
                            ? '未在播放'
                            : song.artistDisplayName.trim().isEmpty
                            ? song.title
                            : '${song.title} - ${song.artistDisplayName.trim()}',
                        artworkGap: AppSpace.sm,
                        artwork: _PlayingBuilder(
                          player: player,
                          fixed: playing,
                          builder: (context, isPlaying, _) => SleeveArtwork(
                            size: size,
                            playing: enabled && isPlaying,
                            borderRadius: radius,
                            tint: coverColor,
                            cover: cover,
                          ),
                        ),
                      ),
                    ),
                    _PlayPauseButton(
                      player: player,
                      fixed: playing,
                      onPressed: enabled ? onPlay : null,
                    ),
                    _ControlButton(
                      key: const ValueKey('island-next'),
                      tooltip: '下一首',
                      onPressed: enabled ? onNext : null,
                      child: const Icon(Icons.fast_forward_rounded, size: 26),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // 时间线：内容与底栏的分界，同时是进度，两端对齐页面边距。
          if (enabled)
            Positioned(
              left: AppSpace.page,
              right: AppSpace.page,
              top: 0,
              height: 2,
              child: _ProgressLine(player: player, fixed: progress),
            ),
        ],
      ),
    );
  }
}

/// 时间线。只在填充长度跨过一个物理像素时才重建，一首 4 分钟的歌
/// 大约每秒更新一次，而不是跟着 5Hz 的进度流。
class _ProgressLine extends StatefulWidget {
  final PlayerService? player;
  final double? fixed;

  const _ProgressLine({required this.player, required this.fixed});

  @override
  State<_ProgressLine> createState() => _ProgressLineState();
}

class _ProgressLineState extends State<_ProgressLine> {
  double _width = 0;
  int _filled = 0;

  @override
  void initState() {
    super.initState();
    _listen(widget.player);
  }

  @override
  void didUpdateWidget(_ProgressLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player) {
      _unlisten(oldWidget.player);
      _listen(widget.player);
    }
  }

  @override
  void dispose() {
    _unlisten(widget.player);
    super.dispose();
  }

  void _listen(PlayerService? player) {
    player?.position.addListener(_update);
    player?.duration.addListener(_update);
  }

  void _unlisten(PlayerService? player) {
    player?.position.removeListener(_update);
    player?.duration.removeListener(_update);
  }

  double get _fraction {
    final fixed = widget.fixed;
    if (fixed != null) return fixed.clamp(0.0, 1.0);
    final player = widget.player;
    final total = player?.duration.value?.inMilliseconds ?? 0;
    if (player == null || total <= 0) return 0;
    return (player.position.value.inMilliseconds / total).clamp(0.0, 1.0);
  }

  int _filledPixels() {
    final ratio = MediaQuery.devicePixelRatioOf(context);
    return (_fraction * _width * ratio).round();
  }

  void _update() {
    if (!mounted || _width == 0) return;
    final next = _filledPixels();
    if (next != _filled) setState(() => _filled = next);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return LayoutBuilder(
      builder: (context, constraints) {
        _width = constraints.maxWidth;
        _filled = _filledPixels();
        final ratio = MediaQuery.devicePixelRatioOf(context);
        return RepaintBoundary(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(1),
            child: Stack(
              children: [
                Positioned.fill(
                  child: ColoredBox(
                    color: tokens.textPrimary.withValues(alpha: 0.12),
                  ),
                ),
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: _filled / ratio,
                  child: ColoredBox(
                    key: const ValueKey('island-progress-fill'),
                    color: tokens.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _PlayPauseButton extends StatelessWidget {
  final PlayerService? player;
  final bool? fixed;
  final VoidCallback? onPressed;

  const _PlayPauseButton({
    required this.player,
    required this.fixed,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) => _PlayingBuilder(
    player: player,
    fixed: fixed,
    builder: (context, playing, loading) =>
        _button(context, playing: playing, loading: loading),
  );

  Widget _button(
    BuildContext context, {
    required bool playing,
    required bool loading,
  }) {
    final tokens = context.tokens;
    final Widget glyph = loading
        ? SizedBox.square(
            key: const ValueKey('loading'),
            dimension: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: tokens.textSecondary,
            ),
          )
        : Icon(
            playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
            key: ValueKey(playing),
            size: 30,
          );
    return _ControlButton(
      key: const ValueKey('island-play-pause'),
      tooltip: playing ? '暂停' : '播放',
      onPressed: onPressed,
      child: AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 160),
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween(begin: 0.7, end: 1.0).animate(animation),
            child: child,
          ),
        ),
        child: glyph,
      ),
    );
  }
}

class _ControlButton extends StatelessWidget {
  final String tooltip;
  final VoidCallback? onPressed;
  final Widget child;

  const _ControlButton({
    super.key,
    required this.tooltip,
    required this.onPressed,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return SizedBox.square(
      dimension: 48,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        padding: EdgeInsets.zero,
        color: tokens.textPrimary,
        disabledColor: tokens.textDisabled,
        icon: child,
      ),
    );
  }
}

/// 未选中用描边图标、选中用实心图标，颜色只分主次两档。
const _outlinedNavigationIcons = [
  Icons.home_outlined,
  Icons.queue_music_outlined,
  Icons.music_note_outlined,
  Icons.favorite_border_rounded,
  Icons.person_outline_rounded,
];

class _Tab extends StatelessWidget {
  final int index;
  final bool selected;
  final VoidCallback? onTap;

  const _Tab({required this.index, required this.selected, this.onTap});

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final color = selected ? tokens.textPrimary : tokens.textTertiary;
    final label = primaryNavigationLabels[index];
    return Semantics(
      selected: selected,
      button: true,
      label: label,
      excludeSemantics: true,
      child: InkResponse(
        key: ValueKey('island-tab-$index'),
        onTap: onTap,
        radius: 32,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              selected
                  ? primaryNavigationIcons[index]
                  : _outlinedNavigationIcons[index],
              size: 24,
              color: color,
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.clip,
              style: TextStyle(
                fontSize: 10.5,
                height: 1.2,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
