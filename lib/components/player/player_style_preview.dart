import 'package:flutter/material.dart';

import '../../app/theme/player_art.dart';

import '../../app/state/settings_state.dart';
import '../../app/state/settings_player_style_state.dart';
import '../../app/state/song_state.dart';
import '../common/artwork_widget.dart';
import '../../pages/player/widgets/player_background.dart';
import 'theme_stage.dart';

/// Mini preview of the player UI for a given [PlayerStylePreset].
///
/// Used by the player-style picker (with its own gradient card background) and
/// by the 流光 settings preview (`fill: true`, transparent — sits over the real
/// dynamic background). [lyricsOnly] renders the lyrics-page mock instead of the
/// player, so the 流光 preview can show "player + lyrics" side by side.
class PlayerStylePreview extends StatelessWidget {
  final PlayerStylePreset preset;
  final bool selected;
  final bool fill;
  final bool lyricsOnly;
  final SongEntity? song;

  static const String _sampleTitle = '逆光';
  static const String _sampleArtist = '孙燕姿';
  static const String sampleCoverAsset =
      'assets/preview/style_preview_cover.jpg';
  static const String _coverAsset = sampleCoverAsset;
  String get _title => song?.title.trim().isNotEmpty == true ? song!.title.trim() : _sampleTitle;
  String get _artist => song?.artistDisplayName.isNotEmpty == true ? song!.artistDisplayName : _sampleArtist;

  const PlayerStylePreview({
    super.key,
    required this.preset,
    this.selected = true,
    this.fill = false,
    this.lyricsOnly = false,
    this.song,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = selected ? scheme.primary : scheme.secondary;
    final content = lyricsOnly
        ? _lyricsPage(context)
        : switch (preset) {
            PlayerStylePreset.classic => _classicPreview(context, accent),
            PlayerStylePreset.poster => _posterPreview(context, accent),
            PlayerStylePreset.rotating => _rotatingPreview(context, accent),
            PlayerStylePreset.immersive ||
            PlayerStylePreset.magazine ||
            PlayerStylePreset.vinyl ||
            PlayerStylePreset.cassette ||
            PlayerStylePreset.silk ||
            PlayerStylePreset.planet ||
            PlayerStylePreset.pendolo =>
              _themedPreview(context, preset, accent),
          };

    // Over the real 流光: no own background / aspect / clip (parent provides).
    if (fill) return content;

    final bg = Color.alphaBlend(
      accent.withValues(alpha: selected ? 0.20 : 0.12),
      scheme.surfaceContainerHighest,
    );
    final size = MediaQuery.sizeOf(context);
    final portraitRatio = size.shortestSide / size.longestSide;
    // TV/平板大屏引导页卡片：横屏下 shortest/longest ≈ 0.56，会让预览卡几乎
    // 全屏。大屏统一用固定手机竖屏观感比例（≈ 0.56），并钳制最大高度，
    // 让预览在横屏大屏上依然是"手机小样"，而非占满整屏的大图。
    final isLarge = AppLayoutSettings.effectiveTabletMode;
    // 宽屏下仍按手机比例预览，给封面下的曲名、歌词和控制栏留足高度。
    final aspectRatio = isLarge ? 0.56 : portraitRatio.clamp(0.35, 0.5);
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          // 大屏下钳制高度：约 412px 的手机小样观感（1280×720 下宽度约 232px），
          // 不再占满横屏。手机端仍不限高，由纵向滚动承接。
          maxHeight: isLarge ? 412 : double.infinity,
        ),
        child: AspectRatio(
          aspectRatio: aspectRatio,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [bg, scheme.surface.withValues(alpha: 0.78)],
                ),
              ),
              child: content,
            ),
          ),
        ),
      ),
    );
  }

  Widget _lyricsPage(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _lyricLine(context, '不解释 低着头沉默', size: 8),
          const SizedBox(height: 10),
          _lyricLine(context, '我该相信你很爱我', size: 8),
          const SizedBox(height: 10),
          _lyricLine(context, '有一束光 那瞬间', size: 8),
          const SizedBox(height: 10),
          _lyricLine(context, '是什么痛得刺眼', active: true, size: 11),
          const SizedBox(height: 10),
          _lyricLine(context, '你的视线 是谅解', size: 8),
          const SizedBox(height: 10),
          _lyricLine(context, '为什么舍不得熄灭', size: 8),
        ],
      ),
    );
  }

  Widget _classicPreview(BuildContext context, Color accent) {
    // 订阅「圆形封面」开关：切换时预览封面立即在圆形/圆角间切换
    return ValueListenableBuilder<bool>(
      valueListenable: PlayerBackgroundSettings.roundCover,
      builder: (context, roundCover, _) {
        return _classicPreviewBody(context, accent, roundCover);
      },
    );
  }

  Widget _classicPreviewBody(
    BuildContext context,
    Color accent,
    bool roundCover, {
    bool rotatingStyle = false,
    bool rotateCover = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(9, 6, 9, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 12,
                color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
              ),
              Icon(
                Icons.more_horiz_rounded,
                size: 12,
                color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
              ),
            ],
          ),
          // 封面占满可用宽度并保持正方形（对应实际播放页 Expanded+Center），
          // 「黑胶唱片」开关打开时显示为唱片。水平内边距收窄 → 封面更大
          Expanded(
            flex: 8,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Center(
                child: AspectRatio(
                  aspectRatio: 1,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      // 预览封面远小于真机封面：圆角按封面尺寸等比缩放，与真实
                      // 播放页观感一致（真机约 12px @ ~320px 封面 ≈ 4%）。
                      final coverSize = constraints.maxWidth / (rotatingStyle ? 1 : 1.28);
                      final radius = rotatingStyle
                          ? (roundCover ? coverSize / 2 : 0.0)
                          : (coverSize * 0.04).clamp(4.0, 12.0);
                      if (!rotatingStyle) {
                        // 默认布局预览展示封套与侧滑黑胶唱片。
                        return SizedBox(
                          width: coverSize * 1.28,
                          height: coverSize,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Positioned(
                                right: 0,
                                child: _vinylDiscPreview(coverSize),
                              ),
                              Positioned(
                                left: 0,
                                child: SizedBox(
                                  width: coverSize,
                                  height: coverSize,
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(radius),
                                    child: _coverArtwork(size: coverSize, radius: radius),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }
                      final cover = _cover(
                        accent,
                        size: coverSize,
                        circle: roundCover,
                        radius: radius,
                      );
                      return AnimatedRotation(
                        turns: rotateCover ? 0.08 : 0,
                        duration: const Duration(milliseconds: 500),
                        curve: Curves.easeOutCubic,
                        child: cover,
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
          // 标题在封面下方（对应实际播放页的标题行）。
          const SizedBox(height: 4),
          _titleText(context, _title, size: 11, centered: rotatingStyle),
          const SizedBox(height: 1),
          _titleText(context, _artist, size: 7, secondary: true, centered: rotatingStyle),
          // 迷你歌词预览：封面与控制栏之间上下居中（对应 _MiniLyricsPreview）
          Expanded(
            flex: 2,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _lyricLine(
                  context,
                  '有一束光 那瞬间',
                  size: 7,
                  centered: rotatingStyle,
                  stretch: true,
                ),
                const SizedBox(height: 3),
                _lyricLine(
                  context,
                  '是什么痛得刺眼',
                  active: true,
                  size: 8,
                  centered: rotatingStyle,
                  stretch: true,
                ),
                const SizedBox(height: 3),
                _lyricLine(
                  context,
                  '你的视线 是谅解',
                  size: 7,
                  centered: rotatingStyle,
                  stretch: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          _progress(context, times: true),
          const SizedBox(height: 6),
          _controls(context, accent),
          const SizedBox(height: 6),
          _bottomActions(context),
        ],
      ),
    );
  }

  Widget _rotatingPreview(BuildContext context, Color accent) =>
      ValueListenableBuilder<bool>(
        valueListenable: PlayerBackgroundSettings.rotatingRoundCover,
        builder: (context, roundCover, _) => ValueListenableBuilder<bool>(
          valueListenable: PlayerBackgroundSettings.rotateCover,
          builder: (context, rotateCover, _) => _classicPreviewBody(
            context,
            accent,
            roundCover,
            rotatingStyle: true,
            rotateCover: rotateCover,
          ),
        ),
      );

  Widget _themedPreview(
    BuildContext context,
    PlayerStylePreset preset,
    Color accent,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final immersive = preset == PlayerStylePreset.immersive;
    final magazine = preset == PlayerStylePreset.magazine;
    final pendolo = preset == PlayerStylePreset.pendolo;
    final stage = ThemeStage(
      style: preset,
      playing: false,
      progress: .58,
      song: song,
      lines: const ['有一束光 那瞬间', '是什么痛得刺眼', '你的视线 是谅解'],
      active: 1,
      particleAssetName: immersive && song == null ? _coverAsset : null,
      cover: _coverArtwork(size: PlayerArt.maxStage),
    );

    Widget lyricsPreview({bool centered = true, TextAlign? textAlign}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _lyricLine(
            context,
            '有一束光 那瞬间',
            size: 8,
            centered: centered,
            textAlign: textAlign,
            stretch: true,
          ),
          const SizedBox(height: 3),
          _lyricLine(
            context,
            '是什么痛得刺眼',
            active: true,
            size: 10,
            centered: centered,
            textAlign: textAlign,
            stretch: true,
          ),
          const SizedBox(height: 3),
          _lyricLine(
            context,
            '你的视线 是谅解',
            size: 8,
            centered: centered,
            textAlign: textAlign,
            stretch: true,
          ),
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: Column(
        children: [
          Row(
            children: [
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 12,
                color: scheme.onSurfaceVariant,
              ),
              const Spacer(),
              Icon(
                Icons.more_horiz_rounded,
                size: 12,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
          if (immersive)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
              child: Column(
                children: [
                  Text(
                    _title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 10,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            flex: immersive ? 5 : 6,
            child: magazine
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 8, 10, 5),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: PlayerArt.editorial.copyWith(
                                fontSize: 22,
                                height: 1.05,
                                color: scheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'serif',
                                fontSize: 9,
                              ).copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                          child: Center(child: stage),
                        ),
                      ),
                    ],
                  )
                : Center(child: stage),
          ),
          if (!immersive && !magazine) ...[
            const SizedBox(height: 5),
            _titleText(
              context,
              _title,
              size: 11,
              centered: true,
            ),
            _titleText(
              context,
              _artist,
              size: 7,
              secondary: true,
              centered: true,
            ),
          ],
          if (!pendolo) ...[
            const SizedBox(height: 3),
            if (magazine)
              ValueListenableBuilder<String>(
                valueListenable: PlayerStyleSettings.lyricAlignment,
                builder: (context, alignment, _) => lyricsPreview(
                  centered: alignment == 'center',
                  textAlign: switch (alignment) {
                    'left' => TextAlign.left,
                    'right' => TextAlign.right,
                    _ => TextAlign.center,
                  },
                ),
              )
            else
              lyricsPreview(),
          ],
          const Spacer(),
          _progress(context, times: true),
          const SizedBox(height: 6),
          _controls(context, accent),
          const SizedBox(height: 6),
          _bottomActions(context),
        ],
      ),
    );
  }

  Widget _posterPreview(BuildContext context, Color accent) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        Expanded(
          flex: 5,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: ClipRect(
                  child: _coverArtwork(size: PlayerArt.previewHeight),
                ),
              ),
              // In fill mode let the cover meet the 流光 directly; otherwise fade
              // into the card's surface.
              if (!fill)
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        scheme.surface.withValues(alpha: 0.55),
                        scheme.surface,
                      ],
                      stops: const [0.5, 0.85, 1],
                    ),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          flex: 6,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(9, 4, 9, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 标题/歌手 + 歌词：在海报封面与控制栏之间垂直居中，水平左对齐
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _titleText(context, _title, size: 11),
                      const SizedBox(height: 2),
                      _titleText(
                        context,
                        _artist,
                        size: 7,
                        secondary: true,
                      ),
                      const SizedBox(height: 8),
                      _lyricLine(context, '有一束光 那瞬间', size: 7),
                      const SizedBox(height: 5),
                      _lyricLine(context, '是什么痛得刺眼', active: true, size: 9),
                      const SizedBox(height: 5),
                      _lyricLine(context, '你的视线 是谅解', size: 7),
                    ],
                  ),
                ),
                Row(
                  children: [
                    Icon(
                      Icons.favorite_border_rounded,
                      size: 13,
                      color: scheme.onSurface.withValues(alpha: 0.72),
                    ),
                    const Spacer(),
                    Icon(
                      Icons.menu_rounded,
                      size: 13,
                      color: scheme.onSurface.withValues(alpha: 0.72),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                _progress(context, times: true, accentTrack: false),
                const SizedBox(height: 6),
                _posterControls(context),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _coverArtwork({double size = 62, double radius = 0}) {
    if (song != null) {
      return ArtworkWidget(
        song: song!,
        size: size,
        borderRadius: radius,
        placeholder: const ColoredBox(
          color: PlayerArt.previewPlaceholder,
          child: Center(child: Icon(Icons.music_note_rounded)),
        ),
      );
    }
    return Image.asset(
      _coverAsset,
      fit: BoxFit.cover,
      errorBuilder: (context, error, stackTrace) => const ColoredBox(
        color: PlayerArt.previewPlaceholder,
        child: Center(child: Icon(Icons.music_note_rounded)),
      ),
    );
  }

  Widget _vinylDiscPreview(double size) {
    return SizedBox(
      width: size,
      height: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: PlayerArt.vinylDisc,
          border: Border.all(color: PlayerArt.vinylRim, width: 1),
          boxShadow: const [
            BoxShadow(color: PlayerArt.vinylShadow, blurRadius: 5, offset: Offset(1, 2)),
          ],
        ),
        child: Center(
          child: Container(
            width: size * 0.34,
            height: size * 0.34,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: PlayerArt.vinylLabel,
              border: Border.all(color: PlayerArt.vinylLabelRim, width: 2),
            ),
            child: Center(
              child: Container(
                width: size * 0.055,
                height: size * 0.055,
                decoration: const BoxDecoration(
                  color: PlayerArt.vinylDisc,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _cover(
    Color color, {
    double? size,
    double? radius,
    bool circle = false,
    bool spinningCircle = false,
  }) {
    final liveCover = _coverArtwork(size: size ?? 62, radius: radius ?? 0);
    final clip = spinningCircle
        ? _spinningCover(size ?? 62)
        : circle
        ? ClipOval(child: liveCover)
        : ClipRRect(
            borderRadius: BorderRadius.circular(radius ?? 0),
            child: liveCover,
          );
    if (size == null) return SizedBox.expand(child: clip);
    return SizedBox(width: size, height: size, child: clip);
  }

  Widget _spinningCover(double size) {
    return SizedBox(
      width: size,
      height: size,
      child: ClipOval(
        child: _coverArtwork(size: size),
      ),
    );
  }


  Widget _titleText(
    BuildContext context,
    String text, {
    required double size,
    bool centered = false,
    bool secondary = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final textWidget = Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: centered ? TextAlign.center : TextAlign.left,
      style: TextStyle(
        fontSize: size,
        height: 1.1,
        fontWeight: secondary ? FontWeight.w500 : FontWeight.w700,
        color: secondary
            ? scheme.onSurfaceVariant.withValues(alpha: 0.72)
            : scheme.onSurface,
      ),
    );
    return centered
        ? SizedBox(width: double.infinity, child: textWidget)
        : textWidget;
  }

  Widget _lyricLine(
    BuildContext context,
    String text, {
    bool active = false,
    bool centered = false,
    TextAlign? textAlign,
    bool stretch = false,
    required double size,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final line = Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: textAlign ?? (centered ? TextAlign.center : TextAlign.left),
      style: TextStyle(
        fontSize: size,
        height: 1.1,
        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
        color: active
            ? scheme.onSurface
            : scheme.onSurfaceVariant.withValues(alpha: 0.55),
      ),
    );
    if (!stretch) return line;
    return SizedBox(width: double.infinity, child: line);
  }

  Widget _progress(
    BuildContext context, {
    bool thick = false,
    bool times = false,
    bool accentTrack = true,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final height = thick ? 3.0 : 2.5;
    final fillColor = accentTrack
        ? scheme.onSurface.withValues(alpha: 0.72)
        : scheme.onSurface.withValues(alpha: 0.6);
    final bar = Stack(
      alignment: Alignment.centerLeft,
      children: [
        Container(
          height: height,
          decoration: BoxDecoration(
            color: scheme.onSurface.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(999),
          ),
        ),
        FractionallySizedBox(
          widthFactor: 0.4,
          child: Container(
            height: height,
            decoration: BoxDecoration(
              color: fillColor,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        ),
        const FractionallySizedBox(
          widthFactor: 0.4,
          alignment: Alignment.centerLeft,
          child: Align(
            alignment: Alignment.centerRight,
            child: _ProgressThumb(),
          ),
        ),
      ],
    );
    if (!times) return bar;
    return Column(
      children: [
        bar,
        const SizedBox(height: 4),
        LayoutBuilder(
          builder: (context, constraints) {
            final labels = Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _timeText(context, '1:28'),
                _timeText(context, '4:29'),
              ],
            );
            if (!constraints.maxWidth.isFinite) return labels;
            return SizedBox(
              width: constraints.maxWidth,
              child: FittedBox(
                alignment: Alignment.centerLeft,
                fit: BoxFit.scaleDown,
                child: labels,
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _timeText(BuildContext context, String text) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 6.5,
        color: Theme.of(
          context,
        ).colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
      ),
    );
  }

  Widget _controls(BuildContext context, Color accent) {
    final scheme = Theme.of(context).colorScheme;
    final sideColor = scheme.onSurface.withValues(alpha: 0.82);
    const mainSize = 24.0;
    const sideSize = 16.0;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        Icon(Icons.skip_previous_rounded, size: sideSize, color: sideColor),
        Container(
          width: mainSize,
          height: mainSize,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: scheme.primaryContainer,
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.play_arrow_rounded,
            size: mainSize * 0.62,
            color: scheme.onPrimaryContainer,
          ),
        ),
        Icon(Icons.skip_next_rounded, size: sideSize, color: sideColor),
      ],
    );
  }

  Widget _posterControls(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = scheme.onSurface.withValues(alpha: 0.78);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Icon(Icons.repeat_rounded, size: 12, color: color),
        Icon(Icons.skip_previous_rounded, size: 16, color: color),
        Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: scheme.onSurface,
          ),
          child: Icon(
            Icons.play_arrow_rounded,
            size: 15,
            color: scheme.surface,
          ),
        ),
        Icon(Icons.skip_next_rounded, size: 16, color: color),
        Icon(Icons.more_vert_rounded, size: 12, color: color),
      ],
    );
  }

  Widget _bottomActions(BuildContext context) {
    final color = Theme.of(
      context,
    ).colorScheme.onSurfaceVariant.withValues(alpha: 0.6);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Icon(Icons.repeat_rounded, size: 11, color: color),
        Icon(Icons.alarm_rounded, size: 11, color: color),
        Icon(Icons.format_list_bulleted_rounded, size: 11, color: color),
        Icon(Icons.more_horiz_rounded, size: 11, color: color),
      ],
    );
  }
}

class _ProgressThumb extends StatelessWidget {
  const _ProgressThumb();

  @override
  Widget build(BuildContext context) {
    return Transform.translate(
      offset: const Offset(2, 0),
      child: Container(
        width: 5,
        height: 5,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Theme.of(context).colorScheme.onSurface,
        ),
      ),
    );
  }
}
