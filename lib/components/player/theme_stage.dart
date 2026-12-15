import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_lyric/core/lyric_model.dart';

import '../../app/state/settings_player_style_state.dart';
import '../../app/state/settings_performance_state.dart';
import '../../app/theme/player_art.dart';
import '../../app/theme/tokens.dart';
import '../../app/state/song_state.dart';
import '../../pages/player/widgets/particle_cover.dart';

class ThemeStage extends StatefulWidget {
  const ThemeStage({
    super.key,
    required this.style,
    required this.cover,
    this.playing = false,
    this.progress = 0,
    this.lines = const [],
    this.active = 0,
    this.lyricLines = const [],
    this.position = Duration.zero,
    this.song,
    this.particleAssetName,
  });
  final PlayerStylePreset style;
  final Widget cover;
  final bool playing;
  final double progress;
  final List<String> lines;
  final int active;
  final List<LyricLine> lyricLines;
  final Duration position;
  final SongEntity? song;
  final String? particleAssetName;

  @override
  State<ThemeStage> createState() => _ThemeStageState();
}

class _ThemeStageState extends State<ThemeStage>
    with SingleTickerProviderStateMixin {
  late final _phase = AnimationController(
    vsync: this,
    duration: PlayerArt.period,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(ThemeStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void initState() {
    super.initState();
    for (final notifier in [
      PlayerStyleSettings.vinylMotion,
      PlayerStyleSettings.cassetteMotion,
      PlayerStyleSettings.silkMotion,
      PlayerStyleSettings.planetMotion,
      PlayerStyleSettings.clockMotion,
      AppPerformanceSettings.streamlinedMode,
    ]) {
      notifier.addListener(_handleMotionChanged);
    }
  }

  void _handleMotionChanged() {
    if (mounted) {
      _sync();
      setState(() {});
    }
  }

  void _sync() {
    final running =
        widget.playing &&
        (widget.style != PlayerStylePreset.classic && widget.style != PlayerStylePreset.poster) &&
        PlayerStyleSettings.motionEnabled(widget.style) &&
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context);
    final period = widget.style == PlayerStylePreset.pendolo
        ? PlayerArt.dialPeriod
        : PlayerArt.period;
    if (running && (!_phase.isAnimating || _phase.duration != period)) {
      _phase.duration = period;
      _phase.repeat();
    }
    if (!running && _phase.isAnimating) _phase.stop();
  }

  @override
  void dispose() {
    for (final notifier in [
      PlayerStyleSettings.vinylMotion,
      PlayerStyleSettings.cassetteMotion,
      PlayerStyleSettings.silkMotion,
      PlayerStyleSettings.planetMotion,
      PlayerStyleSettings.clockMotion,
      AppPerformanceSettings.streamlinedMode,
    ]) {
      notifier.removeListener(_handleMotionChanged);
    }
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cover = RepaintBoundary(child: widget.cover);
    final style = widget.style;
    if (style == PlayerStylePreset.pendolo) {
      return RepaintBoundary(
        child: LayoutBuilder(
          builder: (context, box) {
            final width = math.min(
              box.maxWidth,
              math.min(box.maxHeight * 1.16, PlayerArt.maxStage),
            );
            return Column(
              children: [
                SizedBox(
                  width: width,
                  height: width * .47,
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _ClockHand(
                        _phase,
                        widget.progress,
                        Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: widget.lines.isEmpty
                      ? Center(
                          child: FractionallySizedBox(
                            heightFactor: .78,
                            child: AspectRatio(
                              aspectRatio: 1,
                              child: ClipOval(child: cover),
                            ),
                          ),
                        )
                      : _DialLyrics(
                          lines: widget.lines,
                          active: widget.active,
                          lyricLines: widget.lyricLines,
                          position: widget.position,
                          animate: widget.playing,
                        ),
                ),
              ],
            );
          },
        ),
      );
    }
    final art = CustomPaint(
      painter: _StagePainter(
        style,
        _phase,
        widget.progress,
        widget.playing,
        Theme.of(context).brightness,
      ),
    );
    return RepaintBoundary(
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: style == PlayerStylePreset.magazine
                ? PlayerArt.maxStage * 1.12
                : PlayerArt.maxStage,
          ),
          child: AspectRatio(
            aspectRatio: 1,
            child: Stack(
              fit: StackFit.expand,
              clipBehavior: Clip.none,
              children: [
                switch (style) {
                  PlayerStylePreset.immersive => LayoutBuilder(
                    builder: (context, constraints) {
                      final side = math.min(
                        constraints.maxWidth,
                        constraints.maxHeight,
                      ) * .82;
                      final particle = widget.song == null &&
                              widget.particleAssetName != null
                          ? ParticleCover.asset(
                              assetName: widget.particleAssetName!,
                              side: side,
                              playbackProgress: widget.progress,
                              isPlaying: widget.playing && PlayerStyleSettings.motionEnabled(PlayerStylePreset.planet),
                            )
                          : ParticleCover(
                              song: widget.song,
                              side: side,
                              playbackProgress: widget.progress,
                              isPlaying: widget.playing && PlayerStyleSettings.motionEnabled(PlayerStylePreset.planet),
                            );
                      return Center(
                        child: SizedBox.square(
                          dimension: side,
                          child: particle,
                        ),
                      );
                    },
                  ),
                  PlayerStylePreset.magazine => LayoutBuilder(
                    builder: (context, constraints) => Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: Center(
                                child: RotatedBox(
                                  quarterTurns: 3,
                                  child: Text(
                                    'FEINIU MUSIC',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.caption,
                                  ),
                                ),
                              ),
                            ),
                            Expanded(
                              flex: 17,
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: AspectRatio(aspectRatio: 1, child: cover),
                              ),
                            ),
                          ],
                        ),
                        Positioned(
                          left: constraints.maxWidth * .15,
                          top: -4,
                          bottom: -4,
                          child: Container(
                            width: PlayerArt.thinTrack *
                                (constraints.maxWidth / PlayerArt.maxStage)
                                    .clamp(0.0, 1.0),
                            color: PlayerArt.copper,
                          ),
                        ),
                      ],
                    ),
                  ),
                  PlayerStylePreset.silk => AnimatedBuilder(
                    animation: _phase,
                    child: cover,
                    builder: (context, child) {
                      final angle = _phase.value * math.pi * 2;
                      return Transform.rotate(
                        angle: .08 * math.sin(angle),
                        child: ClipPath(
                          clipper: _SilkClip(angle),
                          child: ShaderMask(
                            blendMode: BlendMode.srcATop,
                            shaderCallback: (rect) => LinearGradient(
                              begin: Alignment(-1, math.cos(angle) * .4),
                              end: Alignment(1, math.sin(angle) * .35),
                              colors: const [
                                PlayerArt.glint,
                                Colors.transparent,
                                PlayerArt.shadow,
                                Colors.transparent,
                                PlayerArt.glint,
                                Colors.transparent,
                                PlayerArt.shadow,
                                PlayerArt.glint,
                              ],
                            ).createShader(rect),
                            child: child,
                          ),
                        ),
                      );
                    },
                  ),
                  PlayerStylePreset.vinyl => Stack(
                    fit: StackFit.expand,
                    children: [
                      art,
                      Align(
                        alignment: const Alignment(-1, .25),
                        child: FractionallySizedBox(
                          widthFactor: .51,
                          heightFactor: .51,
                          child: Transform.rotate(
                            angle: -.16,
                            child: DecoratedBox(
                              decoration: const BoxDecoration(
                                boxShadow: [
                                  BoxShadow(
                                    color: PlayerArt.shadow,
                                    blurRadius: AppSpacing.md,
                                  ),
                                ],
                              ),
                              child: cover,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  PlayerStylePreset.cassette => Stack(
                    fit: StackFit.expand,
                    children: [
                      Center(
                        child: FractionallySizedBox(
                          widthFactor: .95,
                          heightFactor: .617,
                          child: DecoratedBox(
                            decoration: const BoxDecoration(
                              borderRadius: AppRadii.rCard,
                              boxShadow: [PlayerArt.objectShadow],
                            ),
                            child: ClipRRect(
                              borderRadius: AppRadii.rCard,
                              child: Image.asset(
                                'assets/player/tape.webp',
                                fit: BoxFit.fill,
                              ),
                            ),
                          ),
                        ),
                      ),
                      art,
                      Align(
                        alignment: const Alignment(.02, .008),
                        child: FractionallySizedBox(
                          widthFactor: .24,
                          heightFactor: .24,
                          child: cover,
                        ),
                      ),
                    ],
                  ),
                  PlayerStylePreset.planet => art,
                  _ => cover,
                },
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SilkClip extends CustomClipper<Path> {
  const _SilkClip(this.angle);
  final double angle;
  @override
  Path getClip(Size size) {
    final path = Path();
    for (var index = 0; index <= 120; index++) {
      final fraction = index / 120;
      final offset =
          .12 +
          .06 * math.sin(8 * fraction + angle) +
          .025 * math.cos(14 * fraction - angle);
      if (index == 0) {
        path.moveTo(0, offset * size.height);
      } else {
        path.lineTo(fraction * size.width, offset * size.height);
      }
    }
    for (var index = 120; index >= 0; index--) {
      final fraction = index / 120;
      path.lineTo(
        fraction * size.width,
        (.86 + .08 * math.sin(7 * fraction + angle)) * size.height,
      );
    }
    return path..close();
  }

  @override
  bool shouldReclip(_SilkClip oldClipper) => angle != oldClipper.angle;
}

class _ClockHand extends CustomPainter {
  _ClockHand(this.phase, this.progress, this.tint) : super(repaint: phase);
  final Color tint;
  final Animation<double> phase;
  final double progress;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    canvas.scale(size.width / 500);
    canvas.translate(250, -56);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final path = Rect.fromCircle(center: Offset.zero, radius: 267);
    const start = math.pi - .39;
    const span = math.pi - .78;
    final turn = phase.value * math.pi * 2;
    canvas.save();
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: 222)),
    );
    for (final radius in [105.0, 176.0, 215.0]) {
      canvas.drawCircle(
        Offset.zero,
        radius,
        pen..color = tint.withValues(alpha: .16),
      );
    }
    void gear(
      double horizontal,
      double vertical,
      int teeth,
      double angle,
      double opacity,
    ) {
      final radius = teeth * 2.5;
      canvas.save();
      canvas.translate(horizontal, vertical);
      canvas.rotate(angle);
      pen
        ..color = tint.withValues(alpha: opacity)
        ..strokeWidth = 1.35;
      canvas.drawPath(_profile(teeth), pen);
      for (final ratio in [.85, .76, .26, .13]) {
        canvas.drawCircle(
          Offset.zero,
          radius * ratio,
          pen..strokeWidth = ratio == .85 ? 1.5 : .85,
        );
      }
      for (var spoke = 0; spoke < 6; spoke++) {
        canvas.drawLine(
          Offset(-2, radius * .26),
          Offset(-4, radius * .76),
          pen,
        );
        canvas.drawLine(Offset(2, radius * .26), Offset(4, radius * .76), pen);
        canvas.drawCircle(Offset(0, radius * .54), 1.3, pen);
        canvas.rotate(math.pi / 3);
      }
      canvas.restore();
    }

    gear(-170, 71, 24, 2 * turn, .45);
    gear(-79, 132, 20, -2.4 * turn + .14, .78);
    gear(0, 56, 24, 2 * turn, .84);
    gear(96, 93, 16, -3 * turn + .18, .56);
    gear(172, 85, 14, 24 / 7 * turn, .36);
    gear(35, 150, 16, -3 * turn, .94);
    canvas.restore();
    for (final radius in [223.0, 228.0, 260.0]) {
      canvas.drawCircle(
        Offset.zero,
        radius,
        pen
          ..color = tint.withValues(alpha: .64)
          ..strokeWidth = 1,
      );
    }
    for (var mark = -34; mark <= 34; mark++) {
      final angle = math.pi / 2 + mark * math.pi / 90;
      final major = mark % 5 == 0;
      canvas.drawLine(
        Offset.fromDirection(angle, major ? 233 : 246),
        Offset.fromDirection(angle, 256),
        pen
          ..color = tint.withValues(alpha: major ? .95 : .51)
          ..strokeWidth = major ? 1.8 : 1,
      );
      if (major) {
        canvas.drawCircle(
          Offset.fromDirection(angle, 240),
          2.5,
          Paint()..color = tint,
        );
      }
    }
    canvas.drawArc(
      path,
      start,
      -span,
      false,
      pen..color = tint.withValues(alpha: .24),
    );
    canvas.drawArc(
      path,
      start,
      -span * progress,
      false,
      pen
        ..color = tint
        ..strokeWidth = 2,
    );
    final marker = Offset.fromDirection(start - span * progress, 267);
    canvas.drawCircle(marker, 6, Paint()..color = tint.withValues(alpha: .25));
    canvas.drawCircle(marker, 3, Paint()..color = tint);
    canvas.drawLine(
      const Offset(0, 56),
      const Offset(0, 283),
      pen
        ..color = tint
        ..strokeWidth = 1.6,
    );
    canvas.drawPath(
      Path()
        ..moveTo(0, 272)
        ..lineTo(4, 279)
        ..lineTo(0, 287)
        ..lineTo(-4, 279)
        ..close(),
      Paint()..color = tint,
    );
  }

  static final _profiles = <int, Path>{};
  static Path _profile(int teeth) => _profiles.putIfAbsent(teeth, () {
    final radius = teeth * 2.5;
    final pitch = math.pi * 2 / teeth;
    final path = Path()..moveTo(radius - 3, 0);
    for (var tooth = 0; tooth < teeth; tooth++) {
      for (final point in const [
        (.13, -3),
        (.28, 3),
        (.63, 3),
        (.78, -3),
        (1.0, -3),
      ]) {
        final position = Offset.fromDirection(
          (tooth + point.$1) * pitch,
          radius + point.$2,
        );
        path.lineTo(position.dx, position.dy);
      }
    }
    return path..close();
  });

  @override
  bool shouldRepaint(_ClockHand oldDelegate) =>
      tint != oldDelegate.tint ||
      progress != oldDelegate.progress ||
      phase != oldDelegate.phase;
}

class _DialLyrics extends StatelessWidget {
  const _DialLyrics({
    required this.lines,
    required this.active,
    required this.lyricLines,
    required this.position,
    required this.animate,
  });
  final List<String> lines;
  final int active;
  final List<LyricLine> lyricLines;
  final Duration position;
  final bool animate;
  Widget _verticalLyric(
    String value, {
    required int limit,
    required TextStyle style,
  }) {
    if (value.isEmpty) return const SizedBox.shrink();
    final characters = value.characters.toList();
    if (characters.length <= limit) {
      return Text(
        characters.join('\n'),
        textAlign: TextAlign.center,
        maxLines: math.max(1, limit),
        overflow: TextOverflow.visible,
        style: style,
      );
    }
    // 普通歌词维持两竖排，不占用后续指针位置。
    final splitAt = (characters.length / 2).ceil();
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          characters.take(splitAt).join('\n'),
          textAlign: TextAlign.center,
          maxLines: math.max(1, limit),
          overflow: TextOverflow.visible,
          style: style,
        ),
        const SizedBox(width: 4),
        Text(
          characters.skip(splitAt).join('\n'),
          textAlign: TextAlign.center,
          maxLines: math.max(1, limit),
          overflow: TextOverflow.visible,
          style: style,
        ),
      ],
    );
  }
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final extent =
          MediaQuery.textScalerOf(context).scale(PlayerArt.dialText.fontSize!) *
          1.3;
      final limit = ((box.maxHeight - AppSpacing.lg) / extent).floor();
      final current = lines[active].trim();
      final karaokeLine = active < lyricLines.length ? lyricLines[active] : null;
      final words = karaokeLine?.words;
      final tint = Theme.of(context).colorScheme.primary;
      final emphasis = PlayerArt.dialText.on(
        Color.lerp(tint, Theme.of(context).colorScheme.onSurface, .45)!,
      );
      final duration = animate && !MediaQuery.disableAnimationsOf(context)
          ? AppMotion.slow
          : Duration.zero;
      if ((limit < 4 || box.maxWidth < extent * 7) &&
          (words == null || words.isEmpty)) {
        return Center(
          child: Padding(
            padding: AppSpacing.page,
            child: AnimatedSwitcher(
              duration: duration,
              child: _verticalLyric(
                current,
                limit: math.max(1, limit),
                style: emphasis,
              ),
            ),
          ),
        );
      }
      // 逐字歌词按字级时间戳断句；播放到哪一段，哪一段就移动到指针位置。
      if (words != null && words.isNotEmpty) {
        final chunks = <List<LyricWord>>[];
        final chunkLimit = math.max(1, limit);
        var chunk = <LyricWord>[];
        var count = 0;
        for (final word in words) {
          final length = word.text.characters.length;
          if (chunk.isNotEmpty && count + length > chunkLimit) {
            chunks.add(chunk);
            chunk = <LyricWord>[];
            count = 0;
          }
          chunk.add(word);
          count += length;
        }
        if (chunk.isNotEmpty) chunks.add(chunk);
        var activeChunk = 0;
        for (var i = 0; i < chunks.length; i++) {
          if (position.compareTo(chunks[i].first.start) >= 0) activeChunk = i;
        }
        final entries = <({int position, String text, bool highlighted})>[];
        // 当前逐字歌词拆分后，前后位置继续补充相邻整句，避免只剩当前句或出现空位。
        if (activeChunk == 0 && active > 0) {
          final previous = lines[active - 1].trim();
          if (previous.isNotEmpty) {
            entries.add((
              position: -1,
              text: previous,
              highlighted: false,
            ));
          }
        }
        for (var i = 0; i < chunks.length; i++) {
          entries.add((
            position: i - activeChunk,
            text: chunks[i].map((word) => word.text).join(),
            highlighted: i == activeChunk,
          ));
        }
        if (activeChunk == chunks.length - 1 && active + 1 < lines.length) {
          final following = lines[active + 1].trim();
          if (following.isNotEmpty) {
            entries.add((
              position: 1,
              text: following,
              highlighted: false,
            ));
          }
        }
        return Stack(
          fit: StackFit.expand,
          children: [
            for (final entry in entries)
              TweenAnimationBuilder<double>(
                key: ValueKey('${active}:${entry.position}:${entry.text}'),
                duration: duration,
                curve: AppMotion.curve,
                tween: Tween(end: entry.position.toDouble()),
                builder: (context, distance, child) => Transform.translate(
                  offset: Offset(distance * box.maxWidth * .19, 0),
                  child: Transform.rotate(
                    angle: -distance * .24,
                    alignment: Alignment.topCenter,
                    child: child,
                  ),
                ),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: Padding(
                    padding: AppSpacing.vSm,
                    child: _verticalLyric(
                      entry.text,
                      limit: limit,
                      style: entry.highlighted
                          ? emphasis
                          : PlayerArt.dialSecondary.on(
                              tint.withValues(alpha: .62),
                            ),
                    ),
                  ),
                ),
              ),
          ],
        );
      }
      // 普通歌词只占当前指针，超长内容由 _verticalLyric 分成两竖排。
      final currentChunks = <String>[current];
      final previous = active > 0 ? lines[active - 1].trim() : '';
      final followingChunks = <String>[];
      for (var sourceIndex = active + 1;
          sourceIndex < lines.length && followingChunks.length < 4;
          sourceIndex++) {
        followingChunks.add(lines[sourceIndex].trim());
      }
      final entries = <({int position, String text, bool highlighted})>[];
      if (previous.isNotEmpty) {
        entries.add((
          position: -1,
          text: previous,
          highlighted: false,
        ));
      }
      for (var i = 0; i < currentChunks.length; i++) {
        entries.add((
          position: i,
          text: currentChunks[i],
          highlighted: true,
        ));
      }
      for (var i = 0; i < followingChunks.length; i++) {
        entries.add((
          position: currentChunks.length + i,
          text: followingChunks[i],
          highlighted: false,
        ));
      }
      return Stack(
        fit: StackFit.expand,
        children: [
          for (final entry in entries)
            TweenAnimationBuilder<double>(
              key: ValueKey('${active}:${entry.position}:${entry.text}'),
              duration: duration,
              curve: AppMotion.curve,
              tween: Tween(end: entry.position.toDouble()),
              builder: (context, distance, child) => Transform.translate(
                offset: Offset(distance * box.maxWidth * .19, 0),
                child: Transform.rotate(
                  angle: -distance * .24,
                  alignment: Alignment.topCenter,
                  child: child,
                ),
              ),
              child: Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: AppSpacing.vSm,
                  child: _verticalLyric(
                    entry.text,
                    limit: limit,
                    style: entry.highlighted
                        ? emphasis
                        : PlayerArt.dialSecondary.on(
                            tint.withValues(alpha: .62),
                          ),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

class _StagePainter extends CustomPainter {
  final Brightness brightness;
  _StagePainter(
    this.style,
    this.phase,
    this.progress,
    this.playing,
    this.brightness,
  ) : super(repaint: phase);
  final PlayerStylePreset style;
  final Animation<double> phase;
  final double progress;
  final bool playing;
  double get turn => phase.value * math.pi * 2;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.scale(size.shortestSide / 400);
    switch (style) {
      case PlayerStylePreset.immersive:
        _immersive(canvas);
      case PlayerStylePreset.vinyl:
        _vinyl(canvas);
      case PlayerStylePreset.cassette:
        _cassette(canvas);
      case PlayerStylePreset.planet:
        _planet(canvas);
      default:
        break;
    }
  }

  void _immersive(Canvas canvas) {
    canvas.translate(200, 200);
    final glow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (var ring = 0; ring < 5; ring++) {
      canvas.drawCircle(
        Offset.zero,
        142 + ring * 9,
        glow..color = PlayerArt.cyan.withValues(alpha: .10 - ring * .012),
      );
    }
    final points = <Offset>[];
    for (var index = 0; index < 180; index++) {
      final angle = index * 2.399963229728653;
      final radius = 112 + (index % 37) * 2.15;
      final drift = math.sin(turn + index * .17) * 8;
      points.add(Offset.fromDirection(angle + turn * .08, radius + drift));
    }
    canvas.drawPoints(
      ui.PointMode.points,
      points,
      Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2.2
        ..color = PlayerArt.cyan.withValues(alpha: .75),
    );
    final orbit = Rect.fromCircle(center: Offset.zero, radius: 176);
    canvas.drawArc(
      orbit,
      turn,
      math.pi * 1.25,
      false,
      glow
        ..strokeWidth = 2
        ..color = PlayerArt.copper.withValues(alpha: .62),
    );
    canvas.drawCircle(
      Offset.fromDirection(turn * .7, 176),
      5,
      Paint()..color = PlayerArt.copper,
    );
  }

  void _vinyl(Canvas canvas) {
    const center = Offset(218, 200);
    final disc = Rect.fromCircle(center: center, radius: 159);
    canvas.drawShadow(Path()..addOval(disc), PlayerArt.ink, 8, true);
    canvas.drawOval(
      disc,
      Paint()
        ..shader = const SweepGradient(
          colors: [
            PlayerArt.ink,
            PlayerArt.rim,
            PlayerArt.ink,
            PlayerArt.ink,
            PlayerArt.rim,
            PlayerArt.ink,
          ],
          transform: GradientRotation(.35),
        ).createShader(disc),
    );
    final groove = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .6
      ..color = PlayerArt.shadow;
    for (var radius = 57.0; radius < 159; radius += 2) {
      canvas.drawCircle(center, radius, groove);
    }
    canvas.drawCircle(center, 53, Paint()..color = PlayerArt.copper);
    canvas.drawCircle(
      center,
      157,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..shader = SweepGradient(
          transform: GradientRotation(turn),
          colors: const [
            PlayerArt.rim,
            PlayerArt.silver,
            PlayerArt.rim,
            PlayerArt.ink,
            PlayerArt.reflection,
            PlayerArt.rim,
          ],
        ).createShader(disc),
    );
    canvas.drawCircle(
      center,
      101,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 91
        ..shader = SweepGradient(
          transform: GradientRotation(.2 + .06 * math.sin(turn)),
          colors: const [
            Colors.transparent,
            PlayerArt.glint,
            Colors.transparent,
            Colors.transparent,
            PlayerArt.glint,
            Colors.transparent,
          ],
          stops: const [0, .06, .14, .49, .56, .64],
        ).createShader(disc),
    );
    canvas.drawCircle(center, 5, Paint()..color = PlayerArt.silver);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: 44),
      turn,
      1.5,
      false,
      groove
        ..strokeWidth = 3
        ..color = PlayerArt.paper,
    );
    canvas.save();
    canvas.translate(365, 64);
    canvas.rotate(playing ? .11 + .32 * progress : -.12);
    const metal = LinearGradient(
      colors: [
        PlayerArt.ink,
        PlayerArt.reflection,
        PlayerArt.paper,
        PlayerArt.silver,
        PlayerArt.rim,
        PlayerArt.ink,
      ],
    );
    void sleeve(double width, double top, double length) {
      final rect = Rect.fromLTWH(-width / 2, top, width, length);
      final shape = Path()
        ..addRRect(RRect.fromRectAndRadius(rect, const Radius.circular(2)));
      canvas.drawShadow(shape, PlayerArt.ink, 4, true);
      canvas.drawPath(shape, Paint()..shader = metal.createShader(rect));
    }

    final joint = Rect.fromCircle(center: Offset.zero, radius: 25);
    canvas.drawShadow(Path()..addOval(joint), PlayerArt.ink, 6, true);
    canvas.drawOval(joint, Paint()..shader = metal.createShader(joint));
    canvas.drawCircle(Offset.zero, 21, Paint()..color = PlayerArt.ink);
    sleeve(9, -50, 222);
    sleeve(26, -41, 23);
    sleeve(21, -14, 32);
    canvas.translate(0, 170);
    canvas.rotate(.48);
    sleeve(9, -2, 29);
    sleeve(19, 22, 37);
    for (final offset in [32.0, 45.0]) {
      canvas.drawCircle(Offset(0, offset), 3, Paint()..color = PlayerArt.ink);
    }
    canvas.drawRect(
      const Rect.fromLTWH(-5, 59, 10, 6),
      Paint()..color = PlayerArt.copper,
    );
    canvas.restore();
  }

  void _cassette(Canvas canvas) {
    final paint = Paint();
    for (final left in [true, false]) {
      final horizontal = left ? 119.0 : 281.0;
      canvas.save();
      canvas.translate(horizontal, 186);
      canvas.scale(.65);
      canvas.drawCircle(
        Offset.zero,
        32 + 9 * (left ? 1 - progress : progress),
        paint..color = PlayerArt.shadow,
      );
      canvas.drawCircle(Offset.zero, 28, paint..color = PlayerArt.silver);
      canvas.drawCircle(Offset.zero, 19, paint..color = PlayerArt.rim);
      canvas.rotate(turn * 2);
      for (var tooth = 0; tooth < 6; tooth++) {
        canvas.drawRect(
          const Rect.fromLTWH(-3, 14, 6, 8),
          paint..color = PlayerArt.paper,
        );
        canvas.rotate(math.pi / 3);
      }
      canvas.restore();
    }
  }

  void _planet(Canvas canvas) {
    canvas.translate(200, 200);
    final paint = Paint()..strokeCap = StrokeCap.round;
    for (var band = 0; band < 36; band++) {
      final latitude = (band - 17.5) * math.pi / 37;
      final radius = 165 * math.cos(latitude);
      final points = <Offset>[];
      final distant = <Offset>[];
      final count = (radius * .72).round();
      for (var index = 0; index < count; index++) {
        final angle = index * 2 * math.pi / count + turn + band * .1;
        final depth = math.sin(angle);
        final wave = math.sin(3 * angle + turn + latitude * 5) * radius * .12;
        (depth < 0 ? distant : points).add(
          Offset(
            radius * math.cos(angle),
            154 * math.sin(latitude) + wave + depth * radius * .28,
          ),
        );
      }
      paint
        ..color = Color.lerp(
          brightness == Brightness.light ? PlayerArt.dayCyan : PlayerArt.cyan,
          brightness == Brightness.light
              ? PlayerArt.dayCopper
              : PlayerArt.copper,
          (1 + math.sin(latitude * 7 + turn)) / 2,
        )!
        ..strokeWidth = band % 5 == 0 ? 3 : 1.65;
      if (band % 5 == 0) {
        canvas.drawPoints(
          ui.PointMode.points,
          points,
          Paint()
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 7
            ..color = paint.color.withValues(alpha: .1),
        );
      }
      canvas.drawPoints(ui.PointMode.points, points, paint);
      canvas.drawPoints(
        ui.PointMode.points,
        distant,
        paint
          ..color = paint.color.withValues(alpha: .4)
          ..strokeWidth = 1.4,
      );
    }
  }

  @override
  bool shouldRepaint(_StagePainter oldDelegate) =>
      brightness != oldDelegate.brightness ||
      style != oldDelegate.style ||
      progress != oldDelegate.progress ||
      playing != oldDelegate.playing ||
      phase != oldDelegate.phase;
}
