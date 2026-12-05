import 'package:flutter/material.dart';

import '../../../app/router/app_router.dart';
import '../../../app/services/player_service.dart';
import '../../../app/state/settings_state.dart';
import '../../../app/state/song_state.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../pages/player/widgets/player_bottom_panel.dart';
import '../../common/artwork_widget.dart';
import '../../feedback/app_toast.dart';
import '../modern_navigation_bar.dart';
import 'bottom_island_layout.dart';
import 'island_surface.dart';

BottomIslandLayout resolveBottomIslandLayout(
  BuildContext context, {
  bool hasNavigation = true,
  bool showPlayer = true,
  bool visible = true,
  bool keepVisibleWithKeyboard = false,
}) => BottomIslandLayout.resolve(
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
    ]),
    builder: (context, _) {
      final layout = resolveBottomIslandLayout(
        context,
        hasNavigation: widget.hasNavigation,
        showPlayer: widget.showPlayer,
        keepVisibleWithKeyboard: widget.keepVisibleWithKeyboard,
      );
      if (layout.occupiedHeight == 0) return const SizedBox.shrink();
      final player = PlayerService.instance;
      return ValueListenableBuilder<SongEntity?>(
        valueListenable: player.currentSong,
        builder: (context, song, _) => BottomIslandView(
          layout: layout,
          selectedIndex: primaryNavigationIndex.value,
          song: song,
          player: player,
          onSelected:
              widget.onSelected ??
              (index) => navigateToPrimaryDestination(context, index),
          onOpen: () => _open(),
          onQueue: () => _open(queue: true),
          onPlay: () => _command(player.togglePlayPause),
          onNext: () => _command(player.next),
        ),
      );
    },
  );
}

/// 手机底部悬浮栏：上层迷你播放器、下层标签栏，各是一块独立的胶囊。
///
/// 常驻每个页面，所以这里不放任何持续动画或按进度刷新的元素：静止时
/// 整块不重绘，只在切歌、播放/暂停、切换标签时更新。
class BottomIslandView extends StatelessWidget {
  final BottomIslandLayout layout;
  final int selectedIndex;
  final SongEntity? song;

  /// 为 null 时不监听播放状态（测试用），播放键固定显示「播放」。
  final PlayerService? player;
  final ValueChanged<int>? onSelected;
  final VoidCallback? onOpen;
  final VoidCallback? onPlay;
  final VoidCallback? onNext;
  final VoidCallback? onQueue;

  /// 替换封面（测试与截图用，避免网络图片）。
  @visibleForTesting
  final Widget? artwork;

  const BottomIslandView({
    super.key,
    required this.layout,
    this.selectedIndex = 0,
    this.song,
    this.player,
    this.onSelected,
    this.onOpen,
    this.onPlay,
    this.onNext,
    this.onQueue,
    this.artwork,
  });

  /// 迷你播放器的封面边长。
  static const double coverSize = 40;

  @override
  Widget build(BuildContext context) {
    final hasNav = layout.navigationIndices.isNotEmpty;
    return Padding(
      key: const ValueKey('bottom-island'),
      padding: EdgeInsets.fromLTRB(
        AppSpace.lg,
        0,
        AppSpace.lg,
        layout.bottomGap + layout.bottomInset,
      ),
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
                  player: player,
                  artwork: artwork,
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
                child: _TabBar(
                  indices: layout.navigationIndices,
                  selectedIndex: selectedIndex,
                  onSelected: onSelected,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MiniPlayer extends StatelessWidget {
  final SongEntity? song;
  final PlayerService? player;
  final Widget? artwork;
  final VoidCallback? onOpen;
  final VoidCallback? onPlay;
  final VoidCallback? onNext;
  final VoidCallback? onQueue;

  const _MiniPlayer({
    required this.song,
    required this.player,
    required this.artwork,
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
    final cover =
        artwork ??
        (song == null
            ? Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  color: tokens.surfaceHigh,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: Icon(
                  Icons.music_note_rounded,
                  size: 20,
                  color: tokens.textTertiary,
                ),
              )
            : ArtworkWidget(
                song: song,
                size: size,
                borderRadius: AppRadius.sm,
              ));
    final artist = song?.artistDisplayName.trim() ?? '';
    return IslandSurface(
      child: Semantics(
        onLongPressHint: '播放队列',
        child: InkWell(
          key: const ValueKey('island-open-player'),
          customBorder: const StadiumBorder(),
          onTap: enabled ? onOpen : null,
          onLongPress: enabled ? onQueue : null,
          child: Padding(
            padding: const EdgeInsets.only(left: AppSpace.xs, right: 4),
            child: Row(
              children: [
                SizedBox.square(dimension: size, child: cover),
                const SizedBox(width: AppSpace.sm),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        song?.title ?? '未在播放',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.subhead.copyWith(
                          fontWeight: FontWeight.w600,
                          height: 1.25,
                          color: enabled
                              ? tokens.textPrimary
                              : tokens.textSecondary,
                        ),
                      ),
                      if (artist.isNotEmpty)
                        Text(
                          artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.footnote.copyWith(
                            height: 1.25,
                            color: tokens.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
                _PlayPauseButton(
                  player: player,
                  onPressed: enabled ? onPlay : null,
                ),
                _ControlButton(
                  key: const ValueKey('island-next'),
                  tooltip: '下一首',
                  onPressed: enabled ? onNext : null,
                  child: const Icon(Icons.fast_forward_rounded, size: 28),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PlayPauseButton extends StatelessWidget {
  final PlayerService? player;
  final VoidCallback? onPressed;

  const _PlayPauseButton({required this.player, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final player = this.player;
    if (player == null) return _button(context, playing: false, loading: false);
    // 只听播放/加载两个状态，不听进度：播放中这里不会每 250ms 重建。
    return ListenableBuilder(
      listenable: Listenable.merge([player.isPlaying, player.isLoading]),
      builder: (context, _) => _button(
        context,
        playing: player.isPlaying.value,
        loading: player.isLoading.value,
      ),
    );
  }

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
            size: 32,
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

class _TabBar extends StatelessWidget {
  final List<int> indices;
  final int selectedIndex;
  final ValueChanged<int>? onSelected;

  const _TabBar({
    required this.indices,
    required this.selectedIndex,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final slot = indices.indexOf(selectedIndex);
    return IslandSurface(
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth / indices.length;
            return Stack(
              children: [
                if (slot >= 0)
                  AnimatedPositioned(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 320),
                    curve: Curves.easeOutCubic,
                    left: width * slot,
                    width: width,
                    top: 0,
                    bottom: 0,
                    child: DecoratedBox(
                      key: const ValueKey('island-tab-indicator'),
                      decoration: ShapeDecoration(
                        shape: const StadiumBorder(),
                        color: tokens.textPrimary.withValues(
                          alpha: dark ? 0.10 : 0.06,
                        ),
                      ),
                    ),
                  ),
                Row(
                  children: [
                    for (final index in indices)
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
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  final int index;
  final bool selected;
  final VoidCallback? onTap;

  const _Tab({required this.index, required this.selected, this.onTap});

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final color = selected ? tokens.accent : tokens.textSecondary;
    final label = primaryNavigationLabels[index];
    return Semantics(
      selected: selected,
      button: true,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('island-tab-$index'),
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(primaryNavigationIcons[index], size: 24, color: color),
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
