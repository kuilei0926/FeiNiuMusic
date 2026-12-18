import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/theme/album_disc_palette.dart';
import 'package:flutter/physics.dart';

import '../../app/services/player_service.dart';
import '../../app/state/settings_layout_state.dart';
import '../../app/state/settings_performance_state.dart';
import '../../app/theme/app_tokens.dart';
import '../../pages/player/widgets/player_background.dart';

/// 专辑 / 歌手 / 歌单详情页头部：封面与标题信息整体居中。
///
/// 实物是封套唱片或一摞唱片；标签是标题、副标题和一行刻印式的规格
/// （数量、年份，等宽数字）。没有底色、没有卡片，和列表共用页边距。
class LibraryDetailHeader extends StatelessWidget {
  final Widget artwork;
  final String title;
  final String? subtitle;
  final String? meta;
  final double artworkTitleSpacing;
  final double topPadding;

  const LibraryDetailHeader({
    super.key,
    required this.artwork,
    required this.title,
    this.subtitle,
    this.meta,
    this.artworkTitleSpacing = AppSpace.lg,
    this.topPadding = AppSpace.md,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final subtitle = this.subtitle;
    final meta = this.meta;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpace.page,
        topPadding,
        AppSpace.page,
        AppSpace.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Center(child: artwork),
          SizedBox(height: artworkTitleSpacing),
          Text(
            title,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: AppType.title.copyWith(
              color: tokens.textPrimary,
              height: 1.2,
            ),
          ),
          if (subtitle != null && subtitle.isNotEmpty) ...[
            const SizedBox(height: AppSpace.xxs),
            Text(
              subtitle,
              maxLines: 1,
              textAlign: TextAlign.left,
              overflow: TextOverflow.ellipsis,
              style: AppType.subhead.copyWith(color: tokens.textSecondary),
            ),
          ],
          if (meta != null && meta.isNotEmpty) ...[
            const SizedBox(height: AppSpace.xs),
            Text(
              meta,
              maxLines: 1,
              textAlign: TextAlign.left,
              overflow: TextOverflow.ellipsis,
              style: AppType.caption.copyWith(
                color: tokens.textTertiary,
                letterSpacing: 1.2,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 可拖动观察、点击展开的 3D 实体唱片盒。
///
/// 初始以闭合状态展示；拖动可从不同角度观察盒体，点击切换展开状态。
/// 不影响底栏和播放页使用的 SleeveArtwork。
class PlayingSleeve extends StatefulWidget {
  final double size;
  final Widget cover;
  final Set<String> songIds;
  final List<String> trackTitles;
  final Color? tint;
  final bool respectStreamlinedMode;

  const PlayingSleeve({
    super.key,
    required this.size,
    required this.cover,
    required this.songIds,
    this.trackTitles = const [],
    this.tint,
    this.respectStreamlinedMode = true,
  });

  @override
  State<PlayingSleeve> createState() => _PlayingSleeveState();
}

class _PlayingSleeveState extends State<PlayingSleeve>
    with TickerProviderStateMixin {
  late final AnimationController _open = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 850),
  );

  double _rotationY = 0;
  late final AnimationController _rotation = AnimationController.unbounded(
    vsync: this,
    value: _rotationY,
  )..addListener(() {
      if (!mounted) return;
      setState(() => _rotationY = _rotation.value);
    });

  @override
  void dispose() {
    _rotation.dispose();
    _open.dispose();
    super.dispose();
  }

  void _handleDragStart(DragStartDetails details) {
    // 用户重新接管旋转时，立即停止上一段惯性动画。
    _rotation.stop();
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    final size = widget.size;
    // 只响应左右拖动，不限制旋转角度，支持连续无限旋转。
    _rotation.value -= details.delta.dx / size * 4.0;
  }

  void _handleDragEnd(DragEndDetails details) {
    if (MediaQuery.disableAnimationsOf(context)) return;
    final velocity = (-details.velocity.pixelsPerSecond.dx /
            widget.size *
            4.0)
        .clamp(-8.0, 8.0);
    // 根据松手速度继续旋转，并通过摩擦模拟自然减速，避免突然停住。
    if (velocity.abs() > .35) {
      _rotation.animateWith(
        FrictionSimulation(.18, _rotation.value, velocity),
      );
    }
  }

  void _toggleOpen() {
    // 以目标状态切换，而不是忽略动画期间的点击，避免手势状态导致
    // 展开过程被后续一次 tap 误判为关闭。
    final shouldClose = _open.status == AnimationStatus.completed ||
        _open.status == AnimationStatus.forward;
    if (MediaQuery.disableAnimationsOf(context)) {
      _open.value = shouldClose ? 0 : 1;
      return;
    }
    if (shouldClose) {
      _open.reverse();
    } else {
      _open.forward();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final player = PlayerService.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([
        player.currentSong,
        PlayerCoverColor.instance.color,
        AppPerformanceSettings.streamlinedMode,
        AppLayoutSettings.tvMode,
      ]),
      builder: (context, _) {
        final current = player.currentSong.value;
        final ours = current != null && widget.songIds.contains(current.id);
        final tint = widget.tint ??
            (ours
                ? PlayerCoverColor.instance.color.value ??
                    theme.colorScheme.outline
                : theme.colorScheme.outline);
        // 动态取色用于唱片盒外壳，不用于唱片中心标签。
        final shellColor = tint;
        final shellEdgeColor = Color.lerp(
          tint,
          theme.colorScheme.onSurface,
          .22,
        )!;
        // 流畅模式下不构建 3D 唱片盒；专辑详情页可显式保留实体模型。
        if (AppLayoutSettings.tvMode.value ||
            (widget.respectStreamlinedMode &&
                AppPerformanceSettings.streamlinedMode.value)) {
          return SizedBox(
            width: widget.size * 2,
            height: widget.size * 1.18,
            child: Center(
              child: SizedBox(
                width: widget.size * 1.5,
                height: widget.size * 1.5,
                child: widget.cover,
              ),
            ),
          );
        }
        return ExcludeSemantics(
          child: GestureDetector(
              excludeFromSemantics: true,
              behavior: HitTestBehavior.opaque,
              onPanStart: _handleDragStart,
              onPanUpdate: _handleDragUpdate,
              onPanEnd: _handleDragEnd,
              onTap: _toggleOpen,
              child: AnimatedBuilder(
            animation: _open,
            builder: (context, _) {
              final progress = Curves.easeInOutCubic.transform(_open.value);
              // 四个面分别属于两块实体面板：
              // 左面板：外侧封套背面 / 内侧左页；
              // 右面板：外侧封套正面 / 内侧唱片托盘。
              // 展开状态固定展示两块内页，避免整体旋转角度把右侧内页
              // 错误切换成封套背面；闭合状态仍可旋转查看外侧正反面。
              // 翻盖绕右侧铰链向左翻开 162°，保持书页向左展开的方向。
              final coverFaceAngle = _rotationY + math.pi * .9 * progress;
              final showCoverInside = progress > .02 && math.cos(coverFaceAngle) < 0;
              // 右侧托盘始终是同一块实体：从外侧观察显示原始封套正面，
              // 从内侧观察显示唱片托盘；展开状态也必须保留这组双面关系。
              final showTrayOutside = math.cos(_rotationY) < 0;
              final size = widget.size;
              final tilt = Matrix4.identity()
                ..setEntry(3, 2, .0018)
                // 先绕屏幕竖轴旋转，再俯仰，避免两个角度互相干扰。
                ..rotateY(_rotationY);
              return SizedBox(
                width: size * 2,
                height: size * 1.18,
                child: Center(
                  // 闭合时唱片盒应位于整个展示区域正中，旋转轴穿过
                  // 唱片盒中心；展开时再平滑回到以中间铰链为轴的左右布局。
                  child: Transform.translate(
                    // 展开时整体向右移动半个封面宽度，使原本位于封面左边缘的铰链
                    // 移到左右两张图片的中缝；位移与展开进度同步。
                    offset: Offset(size * (.5 * progress - .0833 * (1 - progress)), 0),
                    child: Transform.scale(
                      // 未展开时放大到原来的 150%，展开过程中平滑缩回原有尺寸。
                      scale: 1.5 - .62 * progress,
                      child: Transform(
                        // 闭合时绕唱片盒中心旋转；展开后将旋转轴平滑移到
                        // 左右两张图片之间的铰链位置。
                        alignment: Alignment.lerp(
                          Alignment.center,
                          const Alignment(-.5, 0),
                          progress,
                        )!,
                        transform: tilt,
                        child: SizedBox(
                      width: size * 2,
                      height: size,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          // 右侧唱片托盘的实体纸板厚度，作为独立侧壁绘制，
                          // 不用多层阴影模拟；展开时随托盘一起显露。
                          Positioned(
                            left: size * .5,
                            top: 0,
                            width: size,
                            height: size,
                            child: _AlbumThicknessStack(depth: size * .07, color: shellColor, edgeColor: shellEdgeColor),
                          ),
                          Positioned(
                            left: size * .5,
                            top: 0,
                            width: size,
                            height: size,
                            child: Transform(
                              // 右侧托盘表面沿 Z 轴向后移动，与实体侧壁厚度对齐。
                              transform: Matrix4.translationValues(0, 0, -size * .07),
                              child: _AlbumTrayFace(
                                size: size,
                                cover: widget.cover,
                                tint: tint,
                                showOutside: showTrayOutside,
                                opacity: progress,
                                trackTitles: widget.trackTitles,
                              ),
                            ),
                          ),
                          // 左侧翻盖同样具有真实侧壁厚度，侧壁与翻盖共用左边缘固定铰链。
                          Positioned(
                            left: size * .5,
                            top: 0,
                            width: size,
                            height: size,
                            child: Transform(
                              alignment: Alignment.centerLeft,
                              transform: Matrix4.identity()
                                ..setEntry(3, 2, .002)
                                ..rotateY(math.pi * .9 * progress),
                              child: _AlbumThicknessStack(depth: size * .055, color: shellColor, edgeColor: shellEdgeColor),
                            ),
                          ),
                          Positioned(
                            // 翻盖左边缘固定在铰链位置，像书页一样向外翻开。
                            left: size * .5,
                            top: 0,
                            width: size,
                            height: size,
                            child: Transform(
                              // 翻盖右边缘始终位于中缝，作为书本翻页的固定铰链。
                              alignment: Alignment.centerLeft,
                              transform: Matrix4.identity()
                                ..setEntry(3, 2, .002)
                                ..rotateY(math.pi * .9 * progress),
                              child: Transform(
                                // 只将封套表面沿 Z 轴向后移动，不移动侧壁本身，
                                // 避免改变盒体厚度；展开时表面仍跟随翻盖旋转。
                                transform: Matrix4.translationValues(0, 0, -size * .055),
                                child: progress <= .02
                                    ? (math.cos(_rotationY) < 0
                                      ? Transform.flip(
                                          flipX: true,
                                          child: _AlbumCaseFace(
                                            cover: widget.cover,
                                            tint: tint,
                                            isBack: true,
                                            trackTitles: widget.trackTitles,
                                          ),
                                        )
                                      : _AlbumCaseFace(
                                          cover: widget.cover,
                                          tint: tint,
                                          isBack: false,
                                          trackTitles: widget.trackTitles,
                                        ))
                                  : Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        // 展开时只绘制当前朝向观察者的那一面，
                                        // 避免两张相反面的内容重叠造成镜像/重影。
                                        if (showCoverInside)
                                          Transform.flip(
                                            // 翻盖绕左侧铰链旋转到内侧后，补偿背面观察产生的水平镜像，
                                            // 让展开后的内页文字和排版保持正常阅读方向。
                                            flipX: true,
                                            child: _AlbumInnerLeftFace(
                                              tint: tint,
                                              trackTitles: widget.trackTitles,
                                            ),
                                          )
                                        else
                                          // 展开后的外侧背面直接复用未展开时的封套背面内容方向，
                                          // 不做水平镜像；右侧则直接显示未展开时的封套正面。
                                          _AlbumCaseFace(
                                            cover: widget.cover,
                                            tint: tint,
                                            isBack: false,
                                            trackTitles: widget.trackTitles,
                                          ),
                                      ],
                                    ),
                              ),
                            ),
                          ),
                          Positioned(
                            left: size * .5 - 2,
                            top: 0,
                            width: 4,
                            height: size,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    theme.colorScheme.shadow.withValues(alpha: .75),
                                    theme.colorScheme.onSurface.withValues(alpha: .22),
                                    theme.colorScheme.shadow.withValues(alpha: .65),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                        ),
                      ),
                    ),
                    ),
                  ),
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

/// 唱片盒纸板的可见侧壁：顶边、右边和底边形成连续实体厚度。
/// 沿 Z 轴叠放纸板截面，旋转到侧面时仍能看到真实侧壁厚度。
class _AlbumThicknessStack extends StatelessWidget {
  final double depth;
  final Color color;
  final Color edgeColor;

  const _AlbumThicknessStack({
    required this.depth,
    required this.color,
    required this.edgeColor,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: List.generate(65, (index) {
        final z = -depth + depth * index / 64;
        return Transform(
          transform: Matrix4.translationValues(0, 0, z),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: color,
              border: Border.all(
                color: index == 32 ? edgeColor : color,
                width: index == 32 ? 1.1 : .35,
              ),
            ),
            child: const SizedBox.expand(),
          ),
        );
      }),
    );
  }
}

class _AlbumCaseFace extends StatelessWidget {
  final Widget cover;
  final Color tint;
  final bool isBack;
  final List<String> trackTitles;

  const _AlbumCaseFace({
    required this.cover,
    required this.tint,
    required this.isBack,
    required this.trackTitles,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    // 外壳直接使用专辑封面提取的主色，避免浅色混合后仍接近白色。
    final shell = tint;
    final edge = Color.lerp(tint, tokens.textPrimary, .22)!;
    if (!isBack) {
      // 深色硬壳封套：封面嵌入纸板框内，左侧为实体书脊。
      return DecoratedBox(
        decoration: BoxDecoration(
          color: shell,
          border: Border.fromBorderSide(BorderSide(color: edge, width: 1.2)),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(13, 9, 9, 9),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface,
                    border: Border.fromBorderSide(BorderSide(color: Theme.of(context).colorScheme.outline, width: 1)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: ClipRect(child: cover),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0, top: 0, bottom: 0, width: 10,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Color.lerp(tint, AlbumDiscPalette.color1, .18)!,
                      Color.lerp(tint, AlbumDiscPalette.color2, .12)!,
                      Color.lerp(tint, AlbumDiscPalette.color1, .12)!,
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 10, top: 0, bottom: 0, width: 1,
              child: ColoredBox(color: Color.lerp(tint, AlbumDiscPalette.color1, .28)!),
            ),
            Positioned(
              right: 0, top: 0, bottom: 0, width: 1,
              child: ColoredBox(color: Theme.of(context).colorScheme.outline),
            ),
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 150 || constraints.maxHeight < 150;
        final horizontal = compact ? 5.0 : 20.0;
        final vertical = compact ? 4.0 : 18.0;
        final tokens = context.tokens;
        return DecoratedBox(
          decoration: BoxDecoration(
            color: shell,
            border: Border.fromBorderSide(BorderSide(color: edge, width: 1.2)),
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(horizontal, vertical, compact ? 5 : 16, compact ? 4 : 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!compact)
                  Text('ALBUM NOTES', style: TextStyle(
                    color: tokens.textTertiary, fontSize: 8, letterSpacing: 2.2,
                    fontWeight: FontWeight.w600,
                  )),
                if (!compact) const SizedBox(height: 12),
                Container(height: 1, width: compact ? 14 : 34, color: tokens.separator),
                SizedBox(height: compact ? 3 : 10),
                Text('SIDE A', style: TextStyle(
                  color: tokens.textPrimary, fontSize: compact ? 6 : 8,
                  letterSpacing: compact ? .5 : 1.5,
                  fontWeight: FontWeight.w600,
                )),
                SizedBox(height: compact ? 2 : 6),
                Expanded(
                  child: ListView.builder(
                    padding: EdgeInsets.zero,
                    itemCount: trackTitles.length,
                    itemBuilder: (context, index) => Padding(
                      padding: EdgeInsets.only(bottom: compact ? 1 : 5),
                      child: Row(
                        children: [
                          SizedBox(
                            width: compact ? 12 : 22,
                            child: Text((index + 1).toString().padLeft(2, '0'),
                              style: TextStyle(color: tokens.textTertiary, fontSize: compact ? 5 : 7)),
                          ),
                          Expanded(child: Text(trackTitles[index],
                            maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: tokens.textPrimary, fontSize: compact ? 5 : 8))),
                        ],
                      ),
                    ),
                  ),
                ),
                Container(height: 1, color: tokens.separator),
                SizedBox(height: compact ? 2 : 7),
                if (!compact)
                  Text('STEREO  ·  33 RPM', style: TextStyle(
                    color: tokens.textTertiary, fontSize: 7, letterSpacing: 1.3,
                  )),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Gatefold 左侧内页，与封套背面分离。
class _AlbumInnerLeftFace extends StatelessWidget {
  final Color tint;
  final List<String> trackTitles;

  const _AlbumInnerLeftFace({
    required this.tint,
    required this.trackTitles,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact =
            constraints.maxWidth < 150 || constraints.maxHeight < 150;
        return DecoratedBox(
          decoration: BoxDecoration(
            color: tint,
            border: Border.fromBorderSide(
              BorderSide(color: tokens.separator, width: 1.2),
            ),
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              compact ? 5 : 20,
              compact ? 4 : 18,
              compact ? 5 : 16,
              compact ? 4 : 14,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!compact)
                  Text('ALBUM NOTES', style: TextStyle(
                    color: tokens.textTertiary, fontSize: 8, letterSpacing: 2.2,
                    fontWeight: FontWeight.w600,
                  )),
                if (!compact) const SizedBox(height: 12),
                Container(
                  height: 1,
                  width: compact ? 14 : 34,
                  color: tokens.separator,
                ),
                SizedBox(height: compact ? 3 : 10),
                Text('SIDE A', style: TextStyle(
                  color: tokens.textPrimary,
                  fontSize: compact ? 6 : 8,
                  letterSpacing: compact ? .5 : 1.5,
                  fontWeight: FontWeight.w600,
                )),
                SizedBox(height: compact ? 2 : 6),
                Expanded(
                  child: ListView.builder(
                    padding: EdgeInsets.zero,
                    itemCount: trackTitles.length,
                    itemBuilder: (context, index) => Padding(
                      padding: EdgeInsets.only(bottom: compact ? 1 : 5),
                      child: Row(
                        children: [
                          SizedBox(
                            width: compact ? 12 : 22,
                            child: Text(
                              (index + 1).toString().padLeft(2, '0'),
                              style: TextStyle(
                                color: tokens.textTertiary,
                                fontSize: compact ? 5 : 7,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              trackTitles[index],
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: tokens.textPrimary,
                                fontSize: compact ? 5 : 8,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Container(height: 1, color: tokens.separator),
                SizedBox(height: compact ? 2 : 7),
                if (!compact)
                  Text('STEREO  ·  33 RPM', style: TextStyle(
                    color: tokens.textTertiary, fontSize: 7, letterSpacing: 1.3,
                  )),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _AlbumTrayFace extends StatelessWidget {
  final double size;
  final Widget cover;
  final Color tint;
  final bool showOutside;
  final double opacity;
  final List<String> trackTitles;

  const _AlbumTrayFace({
    required this.size,
    required this.cover,
    required this.tint,
    required this.showOutside,
    required this.opacity,
    required this.trackTitles,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Opacity(
      opacity: opacity,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tint,
          border: Border.fromBorderSide(
            BorderSide(
              color: Color.lerp(tint, colors.onSurface, .22)!,
              width: 1.2,
            ),
          ),
        ),
        child: showOutside
            ? Transform.flip(
                // 右侧托盘从背面观察时，补偿绕竖轴旋转产生的水平镜像，
                // 保证封套背面的曲目文字和排版保持正常阅读方向。
                flipX: true,
                child: _AlbumCaseFace(
                  cover: cover,
                  tint: tint,
                  // 背面观察时，右侧显示封套背面，与左侧正面交换位置。
                  isBack: true,
                  trackTitles: trackTitles,
                ),
              )
            : Stack(
                alignment: Alignment.center,
                children: [
                  // 压入纸板的唱片槽，外圈与唱片之间保留窄小间隙。
                  Container(
                    width: size * .96,
                    height: size * .96,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AlbumDiscPalette.color3,
                      border: Border.all(color: colors.outline, width: 2),
                      boxShadow: [
                        BoxShadow(color: colors.shadow, blurRadius: 5, spreadRadius: 1),
                        BoxShadow(color: colors.outline, blurRadius: 1, spreadRadius: -1),
                      ],
                    ),
                  ),
                  _AlbumDisc(
                    key: const ValueKey('sleeve-record'),
                    size: size,
                    cover: cover,
                    rotation: 0,
                  ),
                ],
              ),
      ),
    );
  }
}

class _AlbumDisc extends StatelessWidget {
  final double size;
  final Widget cover;
  final double rotation;

  const _AlbumDisc({
    super.key,
    required this.size,
    required this.cover,
    required this.rotation,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final diameter = size * .88;
    return Transform.rotate(
      angle: rotation,
      child: SizedBox(
        width: diameter,
        height: diameter,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: colors.surface,
            border: Border.all(color: colors.outline, width: 1),
            boxShadow: [
              BoxShadow(color: colors.shadow, blurRadius: 7, offset: Offset(2, 3)),
            ],
          ),
          child: ClipOval(
            child: Stack(
              alignment: Alignment.center,
              children: [
                // 唱片外缘的压边高光与暗槽，形成略微凸起的实体边沿。
                Positioned.fill(
                  child: CustomPaint(
                    painter: _AlbumDiscRimPainter(color: colors.onSurface),
                  ),
                ),
                // 封面略微内缩，露出外圈厚度与反光边缘。
                Positioned.fill(
                  child: Padding(
                    padding: EdgeInsets.all(size * .012),
                    child: ClipOval(child: cover),
                  ),
                ),
                Positioned.fill(
                  child: CustomPaint(
                    painter: _AlbumDiscGrooves(color: colors.onSurface),
                  ),
                ),
                // 拟真唱片中心：外侧黑色压环、金属高光环、白色标签和中心主轴。
                _AlbumDiscCenter(size: size, colors: colors),

              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 唱片中心标签与主轴的分层结构，使用多层渐变模拟真实 CD 的金属压环。
class _AlbumDiscCenter extends StatelessWidget {
  final double size;
  final ColorScheme colors;

  const _AlbumDiscCenter({required this.size, required this.colors});

  @override
  Widget build(BuildContext context) {
    final diameter = size * .285;
    return SizedBox(
      width: diameter,
      height: diameter,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              AlbumDiscPalette.color4,
              AlbumDiscPalette.color5,
              AlbumDiscPalette.color6,
              AlbumDiscPalette.color7,
              AlbumDiscPalette.color8,
            ],
            stops: [0, .2, .48, .72, 1],
          ),
          border: Border.all(color: AlbumDiscPalette.color9, width: 1.2),
          boxShadow: const [
            BoxShadow(color: AlbumDiscPalette.color10, blurRadius: 5, offset: Offset(1, 2)),
            BoxShadow(color: AlbumDiscPalette.color11, blurRadius: 1, spreadRadius: .4),
          ],
        ),
        child: Padding(
          padding: EdgeInsets.all(diameter * .075),
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const RadialGradient(
                colors: [AlbumDiscPalette.color12, AlbumDiscPalette.color13, AlbumDiscPalette.color14],
                stops: [0, .72, 1],
              ),
              border: Border.all(color: AlbumDiscPalette.color15, width: 1),
              boxShadow: const [
                BoxShadow(color: AlbumDiscPalette.color16, blurRadius: 2, spreadRadius: -1),
              ],
            ),
            child: Padding(
              padding: EdgeInsets.all(diameter * .19),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const RadialGradient(
                    colors: [AlbumDiscPalette.color17, AlbumDiscPalette.color18, AlbumDiscPalette.color19],
                    stops: [0, .7, 1],
                  ),
                  border: Border.all(color: AlbumDiscPalette.color20, width: 1),
                ),
                child: CustomPaint(
                  painter: _AlbumSpindlePainter(),
                  child: Center(
                    child: Container(
                      width: diameter * .105,
                      height: diameter * .105,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const RadialGradient(
                          colors: [AlbumDiscPalette.color21, AlbumDiscPalette.color22],
                        ),
                        border: Border.all(color: AlbumDiscPalette.color23, width: .7),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 中心金属主轴的放射状刻纹。
class _AlbumSpindlePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide * .39;
    final paint = Paint()
      ..strokeWidth = size.shortestSide * .075
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 18; i++) {
      final angle = math.pi * 2 * i / 18;
      paint.color = i.isEven
          ? AlbumDiscPalette.color24.withValues(alpha: .9)
          : AlbumDiscPalette.color25.withValues(alpha: .55);
      final inner = radius * .28;
      final outer = radius * (i.isEven ? .95 : .78);
      canvas.drawLine(
        center + Offset(math.cos(angle) * inner, math.sin(angle) * inner),
        center + Offset(math.cos(angle) * outer, math.sin(angle) * outer),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _AlbumSpindlePainter oldDelegate) => false;
}

/// 外圈压边：内外双层高光与暗线，强调碟片略高于托盘的厚度。
class _AlbumDiscRimPainter extends CustomPainter {
  final Color color;

  const _AlbumDiscRimPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.shortestSide * .009
      ..shader = const SweepGradient(
        colors: [
          AlbumDiscPalette.color9,
          AlbumDiscPalette.color26,
          AlbumDiscPalette.color27,
          AlbumDiscPalette.color28,
          AlbumDiscPalette.color9,
        ],
      ).createShader(Offset.zero & size);
    canvas.drawCircle(center, radius * .985, rim);
    final highlight = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.shortestSide * .003
      ..color = color.withValues(alpha: .42);
    canvas.drawCircle(center, radius * .965, highlight);
    final shadow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.shortestSide * .006
      ..color = AlbumDiscPalette.color4.withValues(alpha: .72);
    canvas.drawCircle(center, radius * .945, shadow);
  }

  @override
  bool shouldRepaint(covariant _AlbumDiscRimPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _AlbumDiscGrooves extends CustomPainter {
  final Color color;

  const _AlbumDiscGrooves({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .65;
    for (var i = 0; i < 22; i++) {
      paint.color = color.withValues(alpha: i.isEven ? .12 : .045);
      canvas.drawCircle(center, radius * (.55 + i * .019), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _AlbumDiscGrooves oldDelegate) => false;
}
