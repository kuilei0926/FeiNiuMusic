import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_lyric/core/lyric_model.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:signals_flutter/signals_flutter.dart' hide computed;

import '../../app/router/app_router.dart';
import '../../app/services/lyrics/lyrics_service.dart';
import '../../app/services/player_service.dart';
import '../../app/state/settings_state.dart';
import '../../app/state/settings_layout_state.dart';
import '../../components/player/player_spectrum.dart';
import '../../app/state/song_state.dart';
import '../../app/theme/app_tokens.dart';
import '../../app/tv/tv_ui_scale.dart';
import '../../app/utils/route_visibility.dart';
import '../../components/common/artwork_widget.dart';
import '../../components/focus/tv_focusable.dart';
import '../../components/player/lyric_preview.dart';
import '../../components/player/sleeve_artwork.dart';
import '../../components/player/vinyl_record.dart';
import '../../components/player/theme_stage.dart';
import 'lyrics/lyric_view.dart';
import 'widgets/player_audio_spec.dart';
import 'widgets/player_background.dart';
import 'widgets/player_bottom_panel.dart';
import 'widgets/player_header.dart';
import 'widgets/player_favorite_button.dart';
import 'widgets/player_portrait_top_bar.dart';
import 'widgets/player_seek_track.dart';
import 'widgets/player_typography.dart';
import 'tv_player_focus_scope.dart';

class PlayerPage extends StatefulWidget {
  final VoidCallback? onClose;

  const PlayerPage({super.key, this.onClose});

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage>
    with SingleTickerProviderStateMixin {
  final PlayerService _player = PlayerService.instance;
  final PageController _pageController = PageController();
  late final AnimationController _dismissController;
  // Drives only the dismiss transform wrapper, so dragging doesn't rebuild the
  // whole player tree (background, header, lyrics, controls) every frame.
  final ValueNotifier<double> _dismissOffset = ValueNotifier(0);
  double? _dismissDragStartY;

  /// TV 遥控下键的落点：底部操作栏（随机/定时等按钮）的焦点节点。
  final FocusNode _bottomPanelFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    PlayerStyleSettings.ensureLoaded();
    _applyPlayerOrientations();
    // 播放页路由激活标记：TV 模式据此隐藏侧栏与迷你播放器。
    // 延迟到首帧后设置：initState 在 build 阶段执行，此时直接改
    // playerRouteActive 会通知祖先的 ValueListenableBuilder 触发
    // markNeedsBuild → "setState() called during build" 崩溃
    // （栈：_PlayerPageState.initState → _ValueListenableBuilderState._valueChanged）。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        AppLayoutSettings.playerRouteActive.value = true;
      }
    });
    _dismissController =
        AnimationController.unbounded(
          vsync: this,
          duration: const Duration(milliseconds: 220),
        )..addListener(() {
          if (!mounted) return;
          _dismissOffset.value = _dismissController.value;
        });
  }

  void _handleDismissDragStart(DragStartDetails details) {
    _dismissController.stop();
    _dismissDragStartY = details.globalPosition.dy;
  }

  void _handleDismissDragUpdate(DragUpdateDetails details) {
    final startY = _dismissDragStartY;
    if (startY == null) return;
    final offset = details.globalPosition.dy - startY;
    if (offset <= 0) return;
    final maxOffset = MediaQuery.sizeOf(context).height;
    final clamped = offset.clamp(0.0, maxOffset);
    _dismissOffset.value = clamped;
    _dismissController.value = clamped;
  }

  void _handleDismissDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    final shouldDismiss = _dismissOffset.value > 72 || velocity > 700;
    final startOffset = _dismissOffset.value;
    _dismissDragStartY = null;
    if (shouldDismiss) {
      final screenHeight = MediaQuery.sizeOf(context).height;
      final remaining = (screenHeight - startOffset).clamp(120.0, screenHeight);
      _dismissController.duration = Duration(
        milliseconds: velocity > 0
            ? (remaining / velocity * 1000).clamp(120, 240).round()
            : 180,
      );
      _dismissController.value = startOffset;
      _dismissController
          .animateTo(screenHeight, curve: Curves.easeOutCubic)
          .whenComplete(() {
            if (!mounted) return;
            _closePlayer();
          });
      return;
    }
    _dismissController.duration = const Duration(milliseconds: 220);
    _dismissController.value = startOffset;
    _dismissController.animateBack(0, curve: Curves.easeOutCubic);
  }

  void _handleDismissDragCancel() {
    if (_dismissOffset.value == 0) return;
    _dismissDragStartY = null;
    _dismissController.duration = const Duration(milliseconds: 220);
    _dismissController.value = _dismissOffset.value;
    _dismissController.animateBack(0, curve: Curves.easeOutCubic);
  }

  void _closePlayer() {
    final onClose = widget.onClose;
    if (onClose != null) {
      onClose();
      return;
    }
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
      return;
    }
    final rootNavigator = Navigator.of(context, rootNavigator: true);
    if (rootNavigator.canPop()) {
      rootNavigator.pop();
      return;
    }
    // 自动打开场景：PlayerPage 是唯一路由，回到首页
    navigator.pushReplacementNamed(AppRoutes.home);
  }

  void _applyPlayerOrientations() {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    SystemChrome.setPreferredOrientations(
      AppLayoutSettings.orientationsForPlayer(
        isTv: AppLayoutSettings.tvMode.value,
      ),
    );
  }

  void _restoreAppOrientations() {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    SystemChrome.setPreferredOrientations(
      AppLayoutSettings.orientationsForDevice(
        isTv: AppLayoutSettings.tvMode.value,
        shortestSide: AppLayoutSettings.currentShortestSide(),
        manualTabletMode: AppLayoutSettings.tabletMode.value,
      ),
    );
  }

  @override
  void dispose() {
    _restoreAppOrientations();
    _dismissController.dispose();
    _pageController.dispose();
    _dismissOffset.dispose();
    _bottomPanelFocus.dispose();
    // 卸载阶段（finalizeTree → _unmountAll）widget tree 已锁定，这里直接给
    // playerRouteActive 赋值会 notify 仍挂在树上的祖先 ValueListenableBuilder
    // （tablet_layout_host）→ markNeedsBuild → "setState() called when widget
    // tree was locked"。且异常中断 _unmountAll，播放页子树残留未卸载。
    // 与 initState 对称，延迟到帧后写，避开锁定期。
    final routeActive = AppLayoutSettings.playerRouteActive;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      routeActive.value = false;
    });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 系统返回键：可退时正常 pop，不可退时（自动打开场景）走 _closePlayer 回到首页
    final isTv = AppLayoutSettings.tvMode.value;
    final isLandscapePlayer =
        isTv || MediaQuery.orientationOf(context) == Orientation.landscape;
    final Widget page = PopScope(
      canPop: widget.onClose == null ? Navigator.of(context).canPop() : false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _closePlayer();
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        resizeToAvoidBottomInset: false,
        body: ValueListenableBuilder<double>(
          valueListenable: _dismissOffset,
          builder: (context, dragOffset, child) {
            final dismissProgress = (dragOffset / 120).clamp(0.0, 1.0);
            return Transform.translate(
              offset: Offset(0, dragOffset),
              child: Opacity(
                opacity: 1 - dismissProgress * 0.08,
                child: ClipRRect(
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(dismissProgress * 24),
                  ),
                  child: child,
                ),
              ),
            );
          },
          child: Stack(
            children: [
              PlayerBackground(songSignal: _player.currentSongSignal),
              PlayerTheme(
                child: ValueListenableBuilder<PlayerStylePreset>(
                  valueListenable: PlayerStyleSettings.stylePreset,
                  builder: (context, stylePreset, _) {
                    final isPoster = stylePreset == PlayerStylePreset.poster;
                    // Poster 关闭顶部/底部 SafeArea 让封面延伸到屏幕边缘
                    // （覆盖状态栏/导航栏），歌词页再手动补回 inset 避免文字
                    // 滑入系统栏下方。
                    final topInset = MediaQuery.paddingOf(context).top;
                    final bottomInset = MediaQuery.paddingOf(context).bottom;
                    return SafeArea(
                      // 横屏采用左右分栏，封面不再贴边覆盖系统栏；竖屏海报
                      // 继续保留原有的沉浸式封面行为。
                      top: isLandscapePlayer || !isPoster,
                      bottom: isLandscapePlayer || !isPoster,
                      child: Column(
                        children: [
                          GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onVerticalDragStart: _handleDismissDragStart,
                            onVerticalDragUpdate: _handleDismissDragUpdate,
                            onVerticalDragEnd: _handleDismissDragEnd,
                            onVerticalDragCancel: _handleDismissDragCancel,
                            child: isLandscapePlayer
                                ? const SizedBox.shrink()
                                : SafeArea(
                                    top: true,
                                    bottom: false,
                                    child: PlayerPortraitTopBar(
                                      songSignal: _player.currentSongSignal,
                                      pageController: _pageController,
                                      onClose: _closePlayer,
                                    ),
                                  ),
                          ),
                          Expanded(
                            child: isLandscapePlayer
                                ? _LandscapePlayerLayout(
                                    player: _player,
                                    stylePreset: stylePreset,
                                    bottomPanelFocus: _bottomPanelFocus,
                                  )
                                : PageView(
                                    controller: _pageController,
                                    onPageChanged: (page) {
                                      // 离开歌词页（切回封面页）时释放全局拖动选中状态：
                                      // LyricController 是全局单例，歌词页拖动选中后若直接
                                      // 横滑回封面页，残留状态会传染给共享 controller 的
                                      // 歌词预览（底栏迷你歌词/海报预览）。
                                      if (page != 1) {
                                        LyricsService.instance.controller
                                            .stopSelection();
                                      }
                                    },
                                    children: [
                                      _PlayerView(
                                        player: _player,
                                        bottomPanelFocus: _bottomPanelFocus,
                                        onTapLyrics: () =>
                                            _pageController.animateToPage(
                                              1,
                                              duration: const Duration(
                                                milliseconds: 280,
                                              ),
                                              curve: Curves.easeOut,
                                            ),
                                      ),
                                      isPoster
                                          ? Padding(
                                              // SafeArea 已关闭，歌词页手动补回顶部/底部 inset，
                                              // 防止歌词行滑入状态栏或系统导航栏下方。
                                              padding: EdgeInsets.only(
                                                top: topInset,
                                                bottom: bottomInset,
                                              ),
                                              child: const PlayerLyricsView(
                                                showControls: true,
                                                fadeEdges: true,
                                              ),
                                            )
                                          : const PlayerLyricsView(
                                              showControls: true,
                                              fadeEdges: true,
                                            ),
                                    ],
                                  ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              if (isLandscapePlayer)
                Positioned(
                  top: 8,
                  right: 12,
                  child: SafeArea(
                    child: IconButton(
                      tooltip: '切换播放页风格',
                      style: IconButton.styleFrom(
                        backgroundColor: Theme.of(context).colorScheme.surface,
                      ),
                      onPressed: () => showPlayerStylePicker(context, songSignal: _player.currentSongSignal),
                      icon: const Icon(Icons.palette_outlined),
                    ),
                  ),
                ),
              ValueListenableBuilder<PlayerStylePreset>(
                valueListenable: PlayerStyleSettings.stylePreset,
                builder: (context, stylePreset, _) {
                  final theme = Theme.of(context);
                  final showBack = switch (theme.platform) {
                    TargetPlatform.android => isLandscapePlayer,
                    TargetPlatform.iOS =>
                      stylePreset == PlayerStylePreset.poster && !isTv,
                    TargetPlatform.windows ||
                    TargetPlatform.macOS ||
                    TargetPlatform.linux => true,
                    _ => false,
                  };
                  if (!showBack) return const SizedBox.shrink();
                  final isAndroid = theme.platform == TargetPlatform.android;
                  final buttonSize = isAndroid ? 48.0 : 40.0;
                  return Positioned(
                    top: 8,
                    left: 12,
                    child: SafeArea(
                      child: IconButton(
                        tooltip: '返回',
                        visualDensity: isAndroid
                            ? VisualDensity.standard
                            : const VisualDensity(horizontal: -4, vertical: -4),
                        padding: EdgeInsets.zero,
                        constraints: BoxConstraints.tightFor(
                          width: buttonSize,
                          height: buttonSize,
                        ),
                        style: isAndroid
                            ? IconButton.styleFrom(
                                backgroundColor: theme.colorScheme.surface,
                              )
                            : null,
                        icon: Icon(
                          Icons.arrow_back_rounded,
                          size: 24,
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: isAndroid ? 1 : 0.72,
                          ),
                        ),
                        onPressed: _closePlayer,
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
    if (!isTv) return page;
    // TV 模式：包播放页遥控焦点域（OK 播放暂停 / 长按切歌 / 下键落底部操作栏）。
    return TvPlayerFocusScope(
      bottomActionsFocusNode: _bottomPanelFocus,
      onTogglePlayPause: () => _player.togglePlayPause(),
      onPrevious: _player.previous,
      onNext: _player.next,
      child: TvUiScale(child: page),
    );
  }
}

class _PlayerView extends StatelessWidget {
  final PlayerService player;
  final VoidCallback onTapLyrics;
  final FocusNode? bottomPanelFocus;

  const _PlayerView({
    required this.player,
    required this.onTapLyrics,
    this.bottomPanelFocus,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<PlayerStylePreset>(
      valueListenable: PlayerStyleSettings.stylePreset,
      builder: (context, stylePreset, _) {
        if (stylePreset == PlayerStylePreset.poster) {
          return _PosterPlayerLayout(player: player, onTapLyrics: onTapLyrics);
        }
        return _MobilePlayerLayout(
          player: player,
          stylePreset: stylePreset,
          onTapLyrics: onTapLyrics,
          bottomPanelFocus: bottomPanelFocus,
        );
      },
    );
  }
}

class _MobilePlayerLayout extends StatelessWidget {
  final PlayerService player;
  final PlayerStylePreset stylePreset;
  final VoidCallback onTapLyrics;
  final FocusNode? bottomPanelFocus;

  const _MobilePlayerLayout({
    required this.player,
    required this.stylePreset,
    required this.onTapLyrics,
    this.bottomPanelFocus,
  });

  @override
  Widget build(BuildContext context) {
    // 封面占满「面板上方」的全部剩余空间并居中；封面本身会按可用高度收缩
    // （见 _PlayerArtwork），矮屏/大字体机型下也不会把下方控制区挤出屏幕。
    final isClassic =
        stylePreset == PlayerStylePreset.classic ||
        stylePreset == PlayerStylePreset.rotating;
    final isImmersive = stylePreset == PlayerStylePreset.immersive;
    final isMagazine = stylePreset == PlayerStylePreset.magazine;
    final isCenteredStyle = {
      PlayerStylePreset.vinyl,
      PlayerStylePreset.cassette,
      PlayerStylePreset.silk,
      PlayerStylePreset.planet,
      PlayerStylePreset.pendolo,
      PlayerStylePreset.rotating,
    }.contains(stylePreset);

    Widget artwork = Center(
      child: isClassic
          ? _PlayerArtwork(
              songSignal: player.currentSongSignal,
              stylePreset: stylePreset,
            )
          : _ThemeStageArtwork(player: player, stylePreset: stylePreset),
    );

    final header = PlayerHeader(
      songSignal: player.currentSongSignal,
      stylePreset: stylePreset,
      showCastButton: false,
      centered: isImmersive || isCenteredStyle,
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
    );

    return Column(
      children: [
        Expanded(
          child: isImmersive
              ? Column(
                  children: [
                    header,
                    Expanded(child: artwork),
                  ],
                )
              : isMagazine
                  ? Column(
                      children: [
                        PlayerHeader(
                          songSignal: player.currentSongSignal,
                          stylePreset: stylePreset,
                          showCastButton: false,
                          centered: true,
                          // 保留上游杂志封面的 24px 左右留白；
                          // 标题仍在留白内使用完整宽度进行位置调整。
                          padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
                        ),
                        Expanded(
                          child: Padding(
                            // 标题独立放在封面上方；封面使用剩余区域的完整尺寸。
                            padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
                            child: Center(child: artwork),
                          ),
                        ),
                      ],
                    )
                  : artwork,
        ),
        if (!isImmersive && !isMagazine) header,
        PlayerBottomPanel(
          player: player,
          stylePreset: stylePreset,
          onTapLyrics: onTapLyrics,
          showMiniLyrics: stylePreset != PlayerStylePreset.pendolo,
          compact: MediaQuery.sizeOf(context).height < 600,
          bottomPanelFocus: bottomPanelFocus,
        ),
      ],
    );
  }
}

/// 横屏播放页布局。
///
/// 高屏（平板/桌面横屏）沿用「封面 + 标题 + 控制区」纵向排布，全部常驻可见；
/// 矮屏（手机横屏，可用高度不到 500）隐藏左栏标题，让封面相对整列居中，
/// 控制区做底部浮层；否则标题和控制区会把自转封面挤小并推向下方。
class _LandscapePlayerLayout extends StatefulWidget {
  final PlayerService player;
  final PlayerStylePreset stylePreset;
  final FocusNode? bottomPanelFocus;

  const _LandscapePlayerLayout({
    required this.player,
    required this.stylePreset,
    this.bottomPanelFocus,
  });

  @override
  State<_LandscapePlayerLayout> createState() => _LandscapePlayerLayoutState();
}

class _LandscapePlayerLayoutState extends State<_LandscapePlayerLayout> {
  /// 矮屏阈值：手机横屏（844×390 等）可用高度不到 400，平板/桌面横屏通常 ≥ 600。
  static const double shortHeightThreshold = 500;

  /// 播放中控制浮层静置多久后自动隐藏。
  static const Duration autoHideDelay = Duration(seconds: 4);

  /// 矮屏下控制浮层是否显示：点击封面区域切换，播放中静置后自动隐藏。
  bool _controlsVisible = true;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    // 播放状态变化时重新计时：开始播放 → 起计时；暂停 → 取消，浮层常驻。
    widget.player.isPlaying.addListener(_scheduleAutoHide);
    _scheduleAutoHide();
  }

  @override
  void dispose() {
    widget.player.isPlaying.removeListener(_scheduleAutoHide);
    _hideTimer?.cancel();
    super.dispose();
  }

  void _scheduleAutoHide() {
    _hideTimer?.cancel();
    // 暂停/缓冲时保持常驻，否则想继续播放还得先点一下屏幕。
    if (!widget.player.isPlaying.value) return;
    _hideTimer = Timer(autoHideDelay, () {
      if (!mounted) return;
      setState(() => _controlsVisible = false);
    });
  }

  void _toggleControls() {
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) {
      _scheduleAutoHide();
    } else {
      _hideTimer?.cancel();
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final compact = size.width < 900;
    final horizontalPadding = compact ? 12.0 : 24.0;
    final gap = compact ? 12.0 : 24.0;

    return Padding(
      key: const ValueKey('landscape-player-layout'),
      padding: EdgeInsets.fromLTRB(horizontalPadding, 8, horizontalPadding, 8),
      child: Column(
        children: [
          ValueListenableBuilder<bool>(
            valueListenable: PlayerStyleSettings.topSpectrum,
            builder: (context, enabled, _) => enabled
                ? const PlayerSpectrum()
                : const SizedBox.shrink(),
          ),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 5,
            child: size.height < shortHeightThreshold
                ? _buildOverlayColumn(context, compact: compact)
                : _buildStackedColumn(compact: compact),
          ),
          SizedBox(width: gap),
                const Expanded(flex: 6, child: PlayerLyricsView(fadeEdges: true)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _artwork() {
    return widget.stylePreset == PlayerStylePreset.classic ||
            widget.stylePreset == PlayerStylePreset.rotating ||
            widget.stylePreset == PlayerStylePreset.poster
        ? _PlayerArtwork(
            key: const ValueKey('landscape-player-artwork'),
            songSignal: widget.player.currentSongSignal,
            stylePreset: widget.stylePreset,
          )
        : _ThemeStageArtwork(
            player: widget.player,
            stylePreset: widget.stylePreset,
          );
  }

  Widget _bottomPanel({required bool compact}) {
    return PlayerBottomPanel(
      player: widget.player,
      stylePreset: widget.stylePreset,
      // 横屏右侧已经显示完整歌词，不再在左栏重复显示迷你歌词预览。
      onTapLyrics: () {},
      showMiniLyrics: false,
      compact: compact,
      bottomPanelFocus: widget.bottomPanelFocus,
    );
  }

  /// 高屏：纵向排布。控制区按内容高度优先布局（上限 62% 高度，超出时内部
  /// 滚动兜底），封面只吃剩余空间并按可用高度收缩。
  Widget _buildStackedColumn({required bool compact}) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final panelMaxHeight = (constraints.maxHeight * 0.62).clamp(
          120.0,
          constraints.maxHeight,
        );
        return Column(
          children: [
            Expanded(child: Center(child: _artwork())),
            SizedBox(height: compact ? 4 : 12),
            PlayerHeader(
              songSignal: widget.player.currentSongSignal,
              stylePreset: widget.stylePreset,
              centered: widget.stylePreset == PlayerStylePreset.rotating,
            ),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: panelMaxHeight),
              child: SingleChildScrollView(
                child: _bottomPanel(compact: compact),
              ),
            ),
          ],
        );
      },
    );
  }

  /// 矮屏（手机横屏）：隐藏标题，封面相对整列居中；控制区浮在底部，
  /// 点击封面区域显隐。歌曲标题在右侧歌词区已有上下文，不在狭窄左栏重复。
  Widget _buildOverlayColumn(BuildContext context, {required bool compact}) {
    return Stack(
      key: const ValueKey('short-landscape-artwork-area'),
      children: [
        Positioned.fill(
          child: AppLayoutSettings.tvMode.value
              ? TvFocusable(
                  borderRadius: BorderRadius.circular(12),
                  onActivate: _toggleControls,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _toggleControls,
                    child: Center(child: _artwork()),
                  ),
                )
              : GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _toggleControls,
                  child: Center(child: _artwork()),
                ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: IgnorePointer(
            ignoring: !_controlsVisible,
            child: AnimatedOpacity(
              opacity: _controlsVisible ? 1 : 0,
              duration: const Duration(milliseconds: 180),
              child: Listener(
                // 操作浮层时重新计时，避免拖进度条拖到一半浮层消失。
                onPointerDown: (_) => _scheduleAutoHide(),
                onPointerUp: (_) => _scheduleAutoHide(),
                child: DecoratedBox(
                  // 控制浮层压在封面/背景上，补一层渐变遮罩保证按钮可读。
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.55),
                      ],
                    ),
                  ),
                  child: _bottomPanel(compact: compact),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 海报模式 Slider 轨道两端的内缩量。`BaseSliderTrackShape.getPreferredRect` 按
/// `max(overlayWidth, thumbWidth) / 2` 收进两端：这里 overlay 半径为 0、
/// thumb 半径 6，因此每端内缩 6px，轨道并不会占满全宽。轨道、加载条、
/// 时间标签与下方按钮行都对齐同一个内缩量，保证水平几何一致。
const double _posterTrackInset = 6;

class _PosterPlayerLayout extends StatelessWidget {
  final PlayerService player;
  final VoidCallback onTapLyrics;

  const _PosterPlayerLayout({required this.player, required this.onTapLyrics});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final mq = MediaQuery.of(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    // 海报大封面高度：默认等于屏宽，封面完整呈现为正方形；矮屏/大字体
    // 机型下必须给底部控制区留足空间，否则底部内容溢出被裁掉。
    final heroIdeal = mq.size.width.clamp(270.0, 430.0);
    final heroMax = mq.size.height - 364.0;
    final hero = heroIdeal > heroMax ? heroMax : heroIdeal;
    final headerPad = mq.size.height < 760 ? 12.0 : 18.0;
    final bottomPad = bottomInset > 20 ? bottomInset + 8.0 : 18.0;
    return Watch.builder(
      builder: (context) {
        final song = player.currentSongSignal.value;
        final title = song?.title.trim().isNotEmpty == true
            ? song!.title.trim()
            : '未知歌曲';
        final artist = song?.artistDisplayName.isNotEmpty == true
            ? song!.artistDisplayName
            : '未知歌手';
        return Column(
          children: [
            _PosterArtwork(
              songSignal: player.currentSongSignal,
              player: player,
              heroHeight: hero,
            ),
            Expanded(
              child: Container(
                width: double.infinity,
                padding: EdgeInsets.fromLTRB(24, headerPad, 24, bottomPad),
                // Transparent so the cover-color + 流光 background shows through,
                // matching the lyrics page (no solid white panel).
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Skeletonizer(
                      enabled: song == null,
                      child: ValueListenableBuilder<double>(
                        valueListenable: PlayerStyleSettings.titlePosition,
                        builder: (context, position, _) => LayoutBuilder(
                          builder: (context, constraints) {
                                            return Align(
                              alignment: Alignment(-1 + 2 * position, 0),
                              child: ConstrainedBox(
                                constraints: BoxConstraints(maxWidth: constraints.maxWidth),
                                child: IntrinsicWidth(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: position == .5 ? TextAlign.center : TextAlign.left,
                                    style: PlayerTypography.title(scheme),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    artist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: position == .5 ? TextAlign.center : TextAlign.left,
                                    style: PlayerTypography.subtitle(scheme),
                                  ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    // 歌词预览：弹性占满「标题之下、控制区之上」的剩余空间，
                    // 空间不足时收缩（含收缩到 0），底栏永不溢出。
                    // 点击预览区跳转到右侧歌词页（与底栏迷你歌词行为一致）。
                    const SizedBox(height: 12),
                    Expanded(
                      child: Skeletonizer(
                        enabled: song == null,
                        child: AppLayoutSettings.tvMode.value
                            ? TvFocusable(
                                borderRadius: BorderRadius.circular(12),
                                onActivate: onTapLyrics,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: onTapLyrics,
                                  child: _PosterLyricsPreview(),
                                ),
                              )
                            : GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: onTapLyrics,
                                child: _PosterLyricsPreview(),
                              ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    // 收藏 / 音频规格 / 队列按钮（与 1.4.1 一致，位于进度条上方）。
                    // 规格文字夹在收藏与队列之间居中；两端与轨道内缩
                    // （_posterTrackInset）对齐，不超出轨道。
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: _posterTrackInset,
                      ),
                      child: _PosterMetaRow(player: player, song: song),
                    ),
                    const SizedBox(height: 2),
                    _PosterSeekBar(player: player),
                    const SizedBox(height: 20),
                    // 播放控制：行宽与轨道对齐（两端内缩 _posterTrackInset）。
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: _posterTrackInset,
                      ),
                      child: PosterControls(player: player, alignToTrack: true),
                    ),
                    // 底部留白：让控制栏整体抬离屏幕底部
                    SizedBox(height: bottomInset > 20 ? 16 : 28),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _PosterArtwork extends StatelessWidget {
  final Signal<SongEntity?> songSignal;
  final PlayerService player;

  /// 封面高度（由 [PosterPlayerLayout] 按屏幕高度与底部预留计算）。
  final double heroHeight;

  const _PosterArtwork({
    required this.songSignal,
    required this.player,
    required this.heroHeight,
  });

  @override
  Widget build(BuildContext context) {
    return Watch.builder(
      builder: (context) {
        // 遮罩深浅跟随状态栏图标亮度（app.dart 按主题设置图标颜色）。
        final isDark = Theme.of(context).brightness == Brightness.dark;
        // 封面就是封套正面：整幅方形、边缘利落，不做磨砂和渐隐。
        return SizedBox(
          height: heroHeight,
          width: double.infinity,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _buildCover(context),
              // 状态栏可读性遮罩：顶部渐暗/渐亮（随主题），确保状态栏图标可读。
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      isDark
                          ? const Color(0x40000000)
                          : const Color(0x40FFFFFF),
                      Colors.transparent,
                    ],
                    stops: const [0.0, 0.45],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// 封面主图（海报模式整幅方形铺满、不旋转）。矮屏下高度不足一个方形时
  /// 居中裁掉上下边缘。
  Widget _buildCover(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final song = songSignal.value;
        // 防御：尺寸钳制为正的有限值，避免横竖屏切换/首帧瞬态时
        // boxSize 为 0 或 NaN，连锁导致 ShaderMask/RotationTransition
        // 产生 Matrix4 非有限值 / RRect NaN 崩溃。
        final maxW = constraints.maxWidth.isFinite ? constraints.maxWidth : 0.0;
        final maxH = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : 0.0;
        final boxSize = (maxW > maxH ? maxW : maxH).clamp(1.0, 2000.0);
        final child = song == null
            ? Skeletonizer(
                enabled: true,
                child: _ArtworkPlaceholder(
                  border: BorderRadius.zero,
                  label: '',
                ),
              )
            : ArtworkWidget(
                song: song,
                size: boxSize,
                // 海报模式为大封面全屏布局：无论「圆形封面」开关如何
                // 均整幅方形铺满、不旋转（旋转仅对圆形封面有意义）。
                borderRadius: 0,
                placeholder: Skeletonizer(
                  enabled: true,
                  child: _ArtworkPlaceholder(
                    border: BorderRadius.zero,
                    label: song.title,
                  ),
                ),
              );
        return ClipRect(
          child: OverflowBox(
            maxWidth: boxSize,
            maxHeight: boxSize,
            child: child,
          ),
        );
      },
    );
  }
}

class _PosterLyricsPreview extends StatelessWidget {
  const _PosterLyricsPreview();

  @override
  Widget build(BuildContext context) {
    return Watch.builder(
      builder: (context) {
        final lyrics = LyricsService.instance;
        final snap = lyrics.snapshotSignal.value;
        final model = lyrics.lyricModelSignal.value;
        final lines = model?.lines ?? const <LyricLine>[];
        // No skeleton: keep blank while loading a new song's lyrics, show the
        // real lines as soon as they arrive.
        if (snap.status == LyricsLoadStatus.loading && lines.isEmpty) {
          return const SizedBox.shrink();
        }
        if (lines.isEmpty) {
          // Don't echo the song title/artist here — they already show in the
          // header above; use neutral placeholders to avoid duplication.
          return const Align(
            alignment: Alignment.topLeft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _PosterLyricLine(text: '暂无歌词', active: true),
                SizedBox(height: 8),
                _PosterLyricLine(text: '纯音乐或未匹配到歌词', active: false),
                SizedBox(height: 8),
                _PosterLyricLine(text: ' ', active: false),
              ],
            ),
          );
        }

        // 复用歌词页的 LyricView 渲染管线（AnimationController 驱动 +
        // CustomPainter 高亮），保证与歌词页一致的流畅逐字动画。
        // 外层用 LayoutBuilder 读取实际可用高度：海报布局中该预览区是弹性
        // 空间（Expanded），矮屏/大字体机型下会收缩而不是溢出。
        // contentPadding: EdgeInsets.zero —— 外层 Container 已带 24 水平内边距，
        // 避免歌词再右移 24 与标题错位（左对齐、左侧不留空白）。
        // 高度防御：LayoutBuilder 在某瞬态可能拿到 Infinity，若直接传给 LyricView
        // 会连锁出 Matrix4/NaN 崩溃，这里钳制为「有界上限」。
        return LayoutBuilder(
          builder: (context, constraints) {
            final h = constraints.hasBoundedHeight
                ? constraints.maxHeight
                : 118.0;
            return LyricPreview(
              height: h.clamp(0.0, 1000.0),
              textAlign: TextAlign.start,
              contentAlignment: CrossAxisAlignment.start,
              showTranslation: true,
              fontSize: 15,
              activeFontSize: 18,
              contentPadding: EdgeInsets.zero,
              // 上下边缘渐隐，歌词行滑出边界时淡出而非硬截断
              fadeEdges: true,
            );
          },
        );
      },
    );
  }
}

class _PosterLyricLine extends StatelessWidget {
  final String text;
  final bool active;

  const _PosterLyricLine({required this.text, required this.active});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: active
            ? scheme.onSurface.withValues(alpha: 0.92)
            : scheme.onSurfaceVariant.withValues(alpha: 0.68),
        fontSize: active ? 18 : 15,
        fontWeight: active ? FontWeight.w600 : FontWeight.w400,
        height: 1.15,
      ),
    );
  }
}

/// 海报模式进度条上方的按钮行：收藏在左、队列在右，音频规格居中。
class _PosterMetaRow extends StatelessWidget {
  final PlayerService player;
  final SongEntity? song;

  const _PosterMetaRow({required this.player, required this.song});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        PlayerFavoriteButton(song: song),
        Expanded(
          child: PlayerAudioSpec(
            songListenable: player.currentSong,
            padding: const EdgeInsets.symmetric(horizontal: 10),
          ),
        ),
        IconButton(
          visualDensity: const VisualDensity(horizontal: -4, vertical: -4),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 34, height: 34),
          icon: Icon(
            Icons.menu_rounded,
            color: scheme.onSurface.withValues(alpha: 0.72),
            size: 24,
          ),
          onPressed: () => showPlayerPlaylistSheet(context, player),
        ),
      ],
    );
  }
}

class _PosterSeekBar extends StatefulWidget {
  final PlayerService player;

  const _PosterSeekBar({required this.player});

  @override
  State<_PosterSeekBar> createState() => _PosterSeekBarState();
}

class _PosterSeekBarState extends State<_PosterSeekBar> with SignalsMixin {
  // 轨道两端内缩量见文件级 [_posterTrackInset]，加载条/时间标签/按钮行共用。

  late final _dragValue = createSignal<double?>(null);

  String _format(Duration? duration) {
    final total = duration?.inSeconds ?? 0;
    final minutes = total ~/ 60;
    final seconds = total % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Watch.builder(
      builder: (context) {
        final position = widget.player.positionSignal.value;
        final duration = widget.player.durationSignal.value;
        final buffered = widget.player.bufferedPositionSignal.value;
        final totalMs = duration?.inMilliseconds ?? 0;
        final max = totalMs <= 0 ? 1.0 : totalMs.toDouble();
        final currentMs = position.inMilliseconds.clamp(0, max.toInt()).toInt();
        final value = (_dragValue.value ?? currentMs.toDouble()).clamp(0, max);
        final bufferedRatio = totalMs > 0
            ? (buffered.inMilliseconds / totalMs).clamp(0.0, 1.0)
            : 0.0;
        final dragValue = _dragValue.value;
        final timeStyle = PlayerTypography.time(scheme);
        return Column(
          children: [
            // 进度条：平时细轨道、无滑块；拖动时轨道变粗、滑块浮现。
            // Slider 轨道两端按滑块 preferred size（半径 _posterTrackInset）内缩，
            // PlayerSeekThumbShape 隐藏时仍按该半径占位，几何与加载条/时间标签
            // /按钮行保持对齐。
            TweenAnimationBuilder<double>(
              tween: Tween(end: dragValue == null ? 0 : 1),
              duration: playerSeekTrackAnimation,
              curve: Curves.easeOutCubic,
              builder: (context, active, _) {
                final trackHeight = ui.lerpDouble(4, 7, active)!;
                return SizedBox(
                  height: 24,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Positioned.fill(
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: _posterTrackInset,
                            vertical: (24 - trackHeight) / 2,
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(
                              trackHeight / 2,
                            ),
                            child: LinearProgressIndicator(
                              value: bufferedRatio,
                              backgroundColor: Colors.transparent,
                              valueColor: AlwaysStoppedAnimation(
                                scheme.onSurface.withValues(alpha: 0.2),
                              ),
                              minHeight: trackHeight,
                            ),
                          ),
                        ),
                      ),
                      SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: trackHeight,
                          trackShape: const RoundedRectSliderTrackShape(),
                          thumbShape: PlayerSeekThumbShape(
                            preferredRadius: _posterTrackInset,
                            paintRadius: 7 * active,
                          ),
                          overlayShape: const RoundSliderOverlayShape(
                            overlayRadius: 0,
                          ),
                          activeTrackColor: scheme.onSurface.withValues(
                            alpha: 0.9,
                          ),
                          inactiveTrackColor: scheme.onSurface.withValues(
                            alpha: 0.12,
                          ),
                          thumbColor: scheme.onSurface,
                        ),
                        child: Slider(
                          value: value.toDouble(),
                          min: 0,
                          max: max,
                          onChanged: totalMs <= 0
                              ? null
                              : (next) => _dragValue.value = next,
                          onChangeEnd: totalMs <= 0
                              ? null
                              : (next) {
                                  _dragValue.value = null;
                                  widget.player.seek(
                                    Duration(milliseconds: next.round()),
                                  );
                                },
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            // 时间标签：位于进度条下方，两端与轨道内缩（_posterTrackInset）对齐，
            // 不超出进度条两端的实际长度。
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: _posterTrackInset,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _format(
                      Duration(milliseconds: (dragValue ?? currentMs).round()),
                    ),
                    style: timeStyle,
                  ),
                  Text(_format(duration), style: timeStyle),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _PlayerArtwork extends StatelessWidget {
  final Signal<SongEntity?> songSignal;
  final PlayerStylePreset stylePreset;

  const _PlayerArtwork({
    super.key,
    required this.songSignal,
    required this.stylePreset,
  });

  /// 暂停时封面微缩，播放时回弹：不开旋转也能一眼看出播放状态。
  static const double _pausedScale = 0.9;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: AppLayoutSettings.effectiveTabletModeNotifier,
      builder: (context, effectiveTabletMode, _) {
        final isTabletLayout =
            effectiveTabletMode && MediaQuery.sizeOf(context).width >= 720;
        final isTv = AppLayoutSettings.tvMode.value;
        return ValueListenableBuilder<bool>(
          valueListenable: PlayerBackgroundSettings.roundCover,
          builder: (context, roundCover, _) => ValueListenableBuilder<bool>(
            valueListenable: PlayerBackgroundSettings.rotatingRoundCover,
            builder: (context, rotatingRoundCover, _) => Watch.builder(
              builder: (context) {
              final song = songSignal.value;
              final spec = _ArtworkSpec.fromPreset(
                stylePreset,
                isTabletLayout,
                isTv,
              );
              final maxSize = spec.maxSize;
              return Padding(
                padding: EdgeInsets.symmetric(horizontal: spec.horizontalInset),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    // 矮屏/大字体机型：可用高度可能比宽度小，封面按高度收缩，
                    // 避免把下方控制区挤出屏幕（原布局固定 Spacer 会在溢出时
                    // 塌缩成 0，导致封面贴顶、居中失效、底栏消失）。
                    final width = constraints.maxWidth;
                    final boxSize = width < maxSize ? width : maxSize;
                    final size = boxSize < constraints.maxHeight
                        ? boxSize
                        : constraints.maxHeight;
                    final rotatingStyle = stylePreset == PlayerStylePreset.rotating;
                    final useRoundCover = rotatingStyle
                        ? rotatingRoundCover
                        : roundCover;
                    if (useRoundCover && !rotatingStyle && song != null) {
                      // 封套 + 滑出的唱片共占 1 + peekRatio 个封套宽。
                      final sleeve = math.min(
                        size,
                        boxSize / (1 + SleeveArtwork.peekRatio),
                      );
                      return Center(
                        child: _SleeveRecordArtwork(song: song, size: sleeve),
                      );
                    }
                    final radius = rotatingStyle
                        ? (useRoundCover ? size / 2 : 0.0)
                        : spec.borderRadius;
                    final border = BorderRadius.circular(radius);
                    final Widget artwork;
                    if (song == null) {
                      artwork = _ArtworkPlaceholder(border: border, label: '');
                    } else {
                      artwork = _RotatingArtwork(
                        song: song,
                        forceRotation: false,
                        allowRotation: rotatingStyle && rotatingRoundCover,
                        buildArtwork: (context, onCoverAvailable) =>
                            ArtworkWidget(
                              song: song,
                              size: size,
                              borderRadius: radius,
                              onCoverAvailableChanged: onCoverAvailable,
                              placeholder: _ArtworkPlaceholder(
                                border: border,
                                label: song.title,
                              ),
                            ),
                      );
                    }
                    return Center(
                      child: ValueListenableBuilder<bool>(
                        valueListenable: PlayerService.instance.isPlaying,
                        builder: (context, playing, child) => AnimatedScale(
                          scale: playing || song == null ? 1 : _pausedScale,
                          duration: const Duration(milliseconds: 420),
                          curve: Curves.easeOutCubic,
                          child: child,
                        ),
                        child: SizedBox(
                          width: size,
                          height: size,
                          child: _ArtworkShadowContainer(
                            border: border,
                            size: size,
                            child: artwork,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              );
              },
            ),
          ),
        );
      },
    );
  }
}

class _ThemeStageArtwork extends StatelessWidget {
  const _ThemeStageArtwork({
    required this.player,
    required this.stylePreset,
  });

  final PlayerService player;
  final PlayerStylePreset stylePreset;

  @override
  Widget build(BuildContext context) {
    return Watch.builder(
      builder: (context) {
        final song = player.currentSongSignal.value;
        final isMagazine = stylePreset == PlayerStylePreset.magazine;
        final coverRadius = isMagazine ? 0.0 : 18.0;
        final coverBorder = BorderRadius.circular(coverRadius);
        final position = player.positionSignal.value.inMilliseconds;
        final reportedDuration =
            player.durationSignal.value?.inMilliseconds ?? 0;
        final duration = reportedDuration > 0
            ? reportedDuration
            : (song?.durationMs ?? 0);
        final progress = duration > 0
            ? (position / duration).clamp(0.0, 1.0).toDouble()
            : 0.0;
        final lyricModel = LyricsService.instance.lyricModelSignal.value;
        final lyricLines = (lyricModel?.lines ?? const <LyricLine>[])
            .where((line) => line.text.trim().isNotEmpty)
            .toList(growable: false);
        final lyrics = lyricLines
                .map((line) => line.text)
                .where((line) => line.trim().isNotEmpty)
                .toList(growable: false);
        final active = LyricsService.instance.activeIndexSignal.value
            .clamp(0, lyrics.isEmpty ? 0 : lyrics.length - 1).toInt();
        return ThemeStage(
          style: stylePreset,
          song: song,
          playing: player.isPlayingSignal.value,
          progress: progress,
          lines: lyrics,
          active: active,
          lyricLines: lyricLines,
          position: player.positionSignal.value,
          cover: song == null
              ? _ArtworkPlaceholder(
                  border: coverBorder,
                  label: '',
                )
              : ArtworkWidget(
                  song: song,
                  size: 320,
                  borderRadius: coverRadius,
                  placeholder: _ArtworkPlaceholder(
                    border: coverBorder,
                    label: song.title,
                  ),
                ),
        );
      },
    );
  }
}

class _ArtworkSpec {
  final double borderRadius;
  final double horizontalInset;
  final double maxSize;

  const _ArtworkSpec({
    required this.borderRadius,
    required this.horizontalInset,
    required this.maxSize,
  });

  factory _ArtworkSpec.fromPreset(
    PlayerStylePreset preset,
    bool isTablet, [
    bool isTv = false,
  ]) {
    switch (preset) {
      case PlayerStylePreset.poster:
        // TV 大屏放开封面上限，让封面用满可用空间（横向布局下高度充足）。
        return _ArtworkSpec(
          borderRadius: 16,
          horizontalInset: 0,
          maxSize: isTv ? 640 : (isTablet ? 360 : double.infinity),
        );
      default:
        return _ArtworkSpec(
          borderRadius: 16,
          horizontalInset: 32,
          maxSize: isTv ? 560 : (isTablet ? 320 : double.infinity),
        );
    }
  }
}

/// 封面容器：圆角裁切 + 封面主色的柔和投影，让封面从背景上浮起。
class _ArtworkShadowContainer extends StatelessWidget {
  final BorderRadius border;
  final double size;
  final Widget child;

  const _ArtworkShadowContainer({
    required this.border,
    required this.size,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ValueListenableBuilder<Color?>(
      valueListenable: PlayerCoverColor.instance.color,
      builder: (context, coverColor, child) {
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: border,
            boxShadow: [
              _coverDropShadow(coverColor, isDark: isDark, size: size),
            ],
          ),
          child: child,
        );
      },
      // 封面旋转每帧重绘，隔离到独立图层，避免连带重绘大面积模糊阴影。
      child: RepaintBoundary(
        child: ClipRRect(borderRadius: border, child: child),
      ),
    );
  }
}

/// 封面主色的柔和投影，把封面从背景上托起。
BoxShadow _coverDropShadow(
  Color? coverColor, {
  required bool isDark,
  required double size,
}) {
  final tint = coverColor ?? Colors.black;
  final shadowColor = (Color.lerp(
    tint,
    Colors.black,
    isDark ? 0.55 : 0.25,
  )!).withValues(alpha: isDark ? 0.5 : 0.32);
  return BoxShadow(
    color: shadowColor,
    blurRadius: (size * 0.12).clamp(16.0, 48.0),
    spreadRadius: -size * 0.02,
    offset: Offset(0, (size * 0.05).clamp(6.0, 20.0)),
  );
}

/// 封套与唱片：方形封面完整呈现，不裁切。
///
/// 播放时唱片从封套右侧滑出，封套同时左移半个滑出量，整组始终居中；
/// 暂停时唱片收回、封套回到正中。
class _SleeveRecordArtwork extends StatelessWidget {
  final SongEntity song;
  final double size;

  const _SleeveRecordArtwork({required this.song, required this.size});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final shift = SleeveArtwork.peekOf(size) / 2 / SleeveArtwork.widthOf(size);
    final cover = ArtworkWidget(
      song: song,
      size: size,
      borderRadius: AppRadius.sm,
      placeholder: _ArtworkPlaceholder(
        border: BorderRadius.circular(AppRadius.sm),
        label: song.title,
      ),
    );
    return ListenableBuilder(
      listenable: Listenable.merge([
        PlayerService.instance.isPlaying,
        PlayerCoverColor.instance.color,
      ]),
      builder: (context, _) {
        final playing = PlayerService.instance.isPlaying.value;
        final tint = PlayerCoverColor.instance.color.value;
        return AnimatedSlide(
          offset: Offset(playing ? 0 : shift, 0),
          duration: reduceMotion ? Duration.zero : SleeveArtwork.motion,
          curve: SleeveArtwork.motionCurve,
          child: SleeveArtwork(
            key: const ValueKey('player-sleeve'),
            size: size,
            playing: playing,
            tint: tint,
            borderRadius: AppRadius.sm,
            shadows: [_coverDropShadow(tint, isDark: isDark, size: size)],
            cover: cover,
          ),
        );
      },
    );
  }
}

/// 封面旋转门控：仅当显示真实封面图时才旋转。
///
/// 通过 [ArtworkWidget.onCoverAvailableChanged] 获知当前是否显示真实封面：
/// 加载中 / 加载失败（文字占位图 / 骨架）时保持静止，只有真实封面在
/// 播放中才旋转。播放状态与「旋转封面」开关变化时自动启停旋转。
///
/// 旋转层始终挂载（只切换是否转动），避免启停时封面重建闪烁；切歌时
/// 角度归零，像换上一张新唱片，再随播放平滑起转。
class _RotatingArtwork extends StatefulWidget {
  /// 当前歌曲（null 表示无歌曲，显示占位图，不旋转）。
  final SongEntity? song;

  /// 构建封面内容（真实封面或占位图）。
  ///
  /// [onCoverAvailableChanged] 由 [ArtworkWidget] 在真实封面解码成功时回调
  /// true，占位 / 加载失败时回调 false。
  final Widget Function(BuildContext, ValueChanged<bool>) buildArtwork;
  final bool forceRotation;
  final bool allowRotation;

  const _RotatingArtwork({
    required this.song,
    required this.buildArtwork,
    this.forceRotation = false,
    this.allowRotation = true,
  });

  @override
  State<_RotatingArtwork> createState() => _RotatingArtworkState();
}

class _RotatingArtworkState extends State<_RotatingArtwork> {
  bool _hasRealCover = false;

  void _setCoverAvailable(bool ok) {
    if (_hasRealCover == ok) return;
    setState(() => _hasRealCover = ok);
  }

  @override
  void didUpdateWidget(_RotatingArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.song?.id == oldWidget.song?.id) return;
    // 切歌：重置封面可用状态。新封面加载期间显示占位（不旋转），
    // 解码成功后 imageBuilder 上报 true 才恢复旋转。
    if (_hasRealCover) _setCoverAvailable(false);
  }

  @override
  Widget build(BuildContext context) {
    final artwork = widget.buildArtwork(context, _setCoverAvailable);
    return ListenableBuilder(
      listenable: Listenable.merge([
        PlayerService.instance.isPlaying,
        PlayerBackgroundSettings.rotateCover,
        AppPerformanceSettings.streamlinedMode,
      ]),
      builder: (context, child) {
        final rotateEnabled = widget.allowRotation &&
            (widget.forceRotation || PlayerBackgroundSettings.effectiveRotateCover);
        return _RotatingCover(
          enabled: rotateEnabled,
          spinning:
              rotateEnabled &&
              _hasRealCover &&
              PlayerService.instance.isPlaying.value,
          resetToken: widget.song?.id,
          child: child!,
        );
      },
      child: artwork,
    );
  }
}

/// 封面旋转：带惯性的起转与停转。
///
/// 播放时约 1 秒平滑加速到匀速，暂停时像唱机断电一样缓缓减速停下，
/// 而不是瞬间冻结。[enabled] 关闭时角度归零（封面摆正）。
class _RotatingCover extends StatefulWidget {
  final bool enabled;
  final bool spinning;

  /// 变化时角度归零（切歌换唱片）。
  final Object? resetToken;
  final Widget child;

  const _RotatingCover({
    required this.enabled,
    required this.spinning,
    required this.resetToken,
    required this.child,
  });

  @override
  State<_RotatingCover> createState() => _RotatingCoverState();
}

class _RotatingCoverState extends State<_RotatingCover>
    with SingleTickerProviderStateMixin, AppRouteVisibilityMixin {
  /// 匀速：20 秒一圈。
  static const double _turnsPerSecond = 1 / 20;
  static const double _spinUpRate = 2.6;
  static const double _spinDownRate = 1.6;

  late final AnimationController _controller = AnimationController.unbounded(
    vsync: this,
  );

  @override
  AnimationController get visibilityController => _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _drive();
  }

  @override
  void didUpdateWidget(_RotatingCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.resetToken != oldWidget.resetToken ||
        (!widget.enabled && oldWidget.enabled)) {
      _controller.value = 0;
    }
    if (widget.spinning != oldWidget.spinning ||
        widget.enabled != oldWidget.enabled) {
      _drive();
    }
  }

  void _drive() {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final target = widget.spinning && !reduceMotion ? _turnsPerSecond : 0.0;
    final velocity = _controller.isAnimating ? _controller.velocity : 0.0;
    if (target == 0 && velocity.abs() < 1e-4) {
      _controller.stop();
      return;
    }
    _controller.animateWith(
      VinylSpinSimulation(
        // 取模保持数值小，旋转角度不变。
        start: _controller.value % 1,
        initialVelocity: velocity,
        targetVelocity: target,
        rate: target > 0 ? _spinUpRate : _spinDownRate,
      ),
    );
  }

  @override
  void resumeVisibilityAnimation() => _drive();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RotationTransition(turns: _controller, child: widget.child);
  }
}

class _ArtworkPlaceholder extends StatelessWidget {
  final BorderRadius border;
  final String label;

  const _ArtworkPlaceholder({required this.border, required this.label});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = label.trim().isEmpty ? '?' : label.trim().substring(0, 1);
    return Container(
      decoration: BoxDecoration(
        borderRadius: border,
        // 不透明底色：封面下方有投影，半透明会透出阴影形成「双层框」。
        color: Color.alphaBlend(
          scheme.primary.withValues(alpha: 0.16),
          scheme.surfaceContainerHigh,
        ),
      ),
      child: Center(
        child: Text(
          text.toUpperCase(),
          style: TextStyle(
            fontSize: 48,
            fontWeight: FontWeight.w700,
            color: scheme.primary,
          ),
        ),
      ),
    );
  }
}
