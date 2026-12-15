import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/services/player_service.dart';
import '../../app/state/settings_performance_state.dart';
import '../../app/theme/app_tokens.dart';
import '../../pages/player/widgets/player_background.dart';

/// 专辑 / 歌手 / 歌单详情页头部：左对齐的一件实物，下面是它的标签。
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
          artwork,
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
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: AppType.subhead.copyWith(color: tokens.textSecondary),
            ),
          ],
          if (meta != null && meta.isNotEmpty) ...[
            const SizedBox(height: AppSpace.xs),
            Text(
              meta,
              maxLines: 1,
              textAlign: TextAlign.center,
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

  const PlayingSleeve({
    super.key,
    required this.size,
    required this.cover,
    required this.songIds,
    this.trackTitles = const [],
  });

  @override
  State<PlayingSleeve> createState() => _PlayingSleeveState();
}

class _PlayingSleeveState extends State<PlayingSleeve>
    with SingleTickerProviderStateMixin {
  late final AnimationController _open = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 850),
  );

  double _rotationX = 0;
  double _rotationY = -.28;
  @override
  void dispose() {
    _open.dispose();
    super.dispose();
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    final size = widget.size;
    // 只响应左右拖动，不限制旋转角度，支持连续无限旋转。
    setState(() {
      _rotationY -= details.delta.dx / size * 2.6;
      _rotationX = 0;
    });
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
      ]),
      builder: (context, _) {
        final current = player.currentSong.value;
        final ours = current != null && widget.songIds.contains(current.id);
        final tint = ours
            ? PlayerCoverColor.instance.color.value ??
                theme.colorScheme.outline
            : theme.colorScheme.outline;
        // 流畅模式下不构建 3D 唱片盒、透视变换和动画，只显示原始封面图片。
        if (AppPerformanceSettings.streamlinedMode.value) {
          return SizedBox(
            width: widget.size,
            height: widget.size,
            child: widget.cover,
          );
        }
        return ExcludeSemantics(
          child: GestureDetector(
              excludeFromSemantics: true,
              behavior: HitTestBehavior.opaque,
              onPanUpdate: _handleDragUpdate,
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
                    offset: Offset(size * .5 * progress, 0),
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
                            child: _AlbumThicknessStack(depth: size * .07, color: Theme.of(context).colorScheme.surface, edgeColor: Theme.of(context).colorScheme.outline),
                          ),
                          Positioned(
                            left: size * .5,
                            top: 0,
                            width: size,
                            height: size,
                            child: _AlbumTrayFace(
                              size: size,
                              cover: widget.cover,
                              tint: tint,
                              showOutside: showTrayOutside,
                              opacity: progress,
                              trackTitles: widget.trackTitles,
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
                              child: _AlbumThicknessStack(depth: size * .055, color: const Color(0xFF080808), edgeColor: const Color(0xFF45413B)),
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
      children: List.generate(33, (index) {
        final z = -depth + depth * index / 32;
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

class _AlbumPanelThickness extends CustomPainter {
  final double depth;
  final Color color;
  final Color edgeColor;

  const _AlbumPanelThickness({
    required this.depth,
    required this.color,
    required this.edgeColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final sidePaint = Paint()..color = color;
    final edgePaint = Paint()
      ..color = edgeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;

    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(depth, depth)
      ..lineTo(size.width + depth, depth)
      ..lineTo(size.width, 0)
      ..close()
      ..moveTo(size.width, 0)
      ..lineTo(size.width + depth, depth)
      ..lineTo(size.width + depth, size.height + depth)
      ..lineTo(size.width, size.height)
      ..close()
      ..moveTo(0, size.height)
      ..lineTo(depth, size.height + depth)
      ..lineTo(size.width + depth, size.height + depth)
      ..lineTo(size.width, size.height)
      ..close();

    canvas.drawPath(path, sidePaint);
    canvas.drawPath(path, edgePaint);
  }

  @override
  bool shouldRepaint(covariant _AlbumPanelThickness oldDelegate) =>
      depth != oldDelegate.depth ||
      color != oldDelegate.color ||
      edgeColor != oldDelegate.edgeColor;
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
    final shell = tokens.surface;
    final edge = tokens.separator;
    final ink = tokens.textPrimary;
    final mutedInk = tokens.textTertiary;
    if (!isBack) {
      // 深色硬壳封套：封面嵌入纸板框内，左侧为实体书脊。
      return DecoratedBox(
        decoration: const BoxDecoration(
          color: shell,
          border: Border.fromBorderSide(BorderSide(color: edge, width: 1.2)),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(13, 9, 9, 9),
                child: DecoratedBox(
                  decoration: const BoxDecoration(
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
                    colors: [Theme.of(context).colorScheme.surface, Theme.of(context).colorScheme.surfaceContainerHighest, Theme.of(context).colorScheme.surface],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 10, top: 0, bottom: 0, width: 1,
              child: ColoredBox(color: Theme.of(context).colorScheme.outline),
            ),
            Positioned(
              right: 0, top: 0, bottom: 0, width: 1,
              child: ColoredBox(color: Color(0xFF55514A)),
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
            color: tokens.surface,
            border: Border.fromBorderSide(BorderSide(color: tokens.separator, width: 1.2)),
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
                Container(height: 1, width: compact ? 14 : 34, color: tint.withValues(alpha: .8)),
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

  static const _shell = Color(0xFF171717);
  static const _edge = Color(0xFF343434);
  static const _ink = Color(0xFFE0D7C8);
  static const _mutedInk = Color(0xFF9B948A);

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: _shell,
        border: Border.fromBorderSide(BorderSide(color: _edge, width: 1.2)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('ALBUM NOTES', style: TextStyle(
              color: mutedInk, fontSize: 8, letterSpacing: 2.2,
              fontWeight: FontWeight.w600,
            )),
            const SizedBox(height: 12),
            Container(height: 1, width: 34, color: tint.withValues(alpha: .8)),
            const SizedBox(height: 10),
            const Text('SIDE A', style: TextStyle(
              color: ink, fontSize: 8, letterSpacing: 1.5,
              fontWeight: FontWeight.w600,
            )),
            const SizedBox(height: 6),
            // 曲目区域使用剩余高度并允许内部滚动，歌曲较多时不再撑破封套边界。
            Expanded(
              child: ListView.builder(
                padding: EdgeInsets.zero,
                itemCount: trackTitles.length,
                itemBuilder: (context, index) => Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 22,
                        child: Text((index + 1).toString().padLeft(2, '0'),
                          style: const TextStyle(color: _mutedInk, fontSize: 7)),
                      ),
                      Expanded(child: Text(trackTitles[index],
                        maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: _ink, fontSize: 8))),
                    ],
                  ),
                ),
              ),
            ),
            Container(height: 1, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 7),
            const Text('STEREO  ·  33 RPM', style: TextStyle(
              color: _mutedInk, fontSize: 7, letterSpacing: 1.3,
            )),
          ],
        ),
      ),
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
    return Opacity(
      opacity: opacity,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: Color(0xFF171717),
          border: Border.fromBorderSide(BorderSide(color: Color(0xFF393939), width: 1.2)),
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
                      color: const Color(0xFF101010),
                      border: Border.all(color: const Color(0xFF292929), width: 2),
                      boxShadow: const [
                        BoxShadow(color: Colors.black54, blurRadius: 5, spreadRadius: 1),
                        BoxShadow(color: Color(0xFF303030), blurRadius: 1, spreadRadius: -1),
                      ],
                    ),
                  ),
                  _AlbumDisc(size: size, cover: cover, tint: tint, rotation: 0),
                  Positioned(
                    right: size * .025,
                    top: size * .43,
                    child: Container(
                      width: size * .07,
                      height: size * .14,
                      decoration: const BoxDecoration(
                        color: Color(0xFF171717),
                        borderRadius: BorderRadius.horizontal(left: Radius.circular(8)),
                      ),
                    ),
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
  final Color tint;
  final double rotation;

  const _AlbumDisc({
    super.key,
    required this.size,
    required this.cover,
    required this.tint,
    required this.rotation,
  });

  @override
  Widget build(BuildContext context) {
    final diameter = size * .88;
    return Transform.rotate(
      angle: rotation,
      child: SizedBox(
        width: diameter,
        height: diameter,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xFF090909),
            border: Border.all(color: const Color(0xFF484848), width: 1),
            boxShadow: const [
              BoxShadow(color: Colors.black87, blurRadius: 7, offset: Offset(2, 3)),
            ],
          ),
          child: ClipOval(
            child: Stack(
              alignment: Alignment.center,
              children: [
                // 专辑封面铺在唱片的大圆面上，沟槽叠加在封面之上。
                Positioned.fill(child: cover),
                Positioned.fill(
                  child: CustomPaint(painter: _AlbumDiscGrooves(color: Colors.white)),
                ),
                // 中心小圆仅作为唱片标签，不再承载整张专辑封面。
                Container(
                  width: size * .235,
                  height: size * .235,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: tint.withValues(alpha: .94),
                    border: Border.all(color: const Color(0xFFB5A995), width: 1),
                  ),
                  child: const Center(
                    child: Text('SIDE A', style: TextStyle(
                      color: Color(0xFFE9E0D1), fontSize: 7,
                      letterSpacing: 1.4, fontWeight: FontWeight.w600,
                      shadows: [Shadow(color: Colors.black87, blurRadius: 3)],
                    )),
                  ),
                ),
                Container(
                  width: size * .035,
                  height: size * .035,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(0xFF080808),
                    border: Border.fromBorderSide(BorderSide(color: Color(0xFF777777), width: .7)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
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
