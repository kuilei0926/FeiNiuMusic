import 'package:flutter/material.dart';

import '../../app/state/song_state.dart';
import '../../app/theme/app_tokens.dart';
import 'artwork_widget.dart';

/// 一摞唱片：最多 [depth] 张不同封面，后面的依次缩小、压暗、向右错开，
/// 每张露出一条，像唱片架上露出的一排书脊。没有底色、没有描边，颜色只
/// 来自封面本身。
///
/// 宽度固定为 [widthOf]，封面多少不影响旁边的排版。
class RecordStack extends StatelessWidget {
  final List<SongEntity> songs;
  final double size;

  /// 没有任何封面时，占位方块里的图标。
  final IconData placeholderIcon;

  const RecordStack({
    super.key,
    required this.songs,
    required this.size,
    this.placeholderIcon = Icons.music_note_rounded,
  });

  static const int depth = 3;

  /// 每往后一张，封面缩小的比例。
  static const double shrinkRatio = 0.1;

  /// 每往后一张，露出来的一条占封面边长的比例。
  static const double revealRatio = 0.12;

  /// 每张向右错开的距离：抵消缩小量之后，正好露出 [revealRatio]。
  static const double stepRatio = shrinkRatio + revealRatio;

  static double widthOf(double size) => size * (1 + revealRatio * (depth - 1));

  List<SongEntity> get _covers {
    final seen = <String>{};
    final result = <SongEntity>[];
    for (final song in songs) {
      final id = song.coverId;
      if (id == null || id.isEmpty || !seen.add(id)) continue;
      result.add(song);
      if (result.length == depth) break;
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final background = Theme.of(context).scaffoldBackgroundColor;
    final covers = _covers;
    final step = size * stepRatio;
    final radius = BorderRadius.circular(AppRadius.xs);
    final layers = covers.isEmpty ? 1 : covers.length;
    return SizedBox(
      width: widthOf(size),
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // 从最后面一张画起，最前面的封面压在最上层。
          for (var i = layers - 1; i >= 0; i--)
            Positioned(
              left: step * i,
              top: size * shrinkRatio * i / 2,
              child: _layer(
                depth: i,
                radius: radius,
                background: background,
                child: covers.isEmpty
                    ? Container(
                        width: size,
                        height: size,
                        decoration: BoxDecoration(
                          color: tokens.surfaceHigh,
                          borderRadius: radius,
                        ),
                        child: Icon(
                          placeholderIcon,
                          size: size * 0.4,
                          color: tokens.textTertiary,
                        ),
                      )
                    : ArtworkWidget(
                        song: covers[i],
                        size: size * (1 - shrinkRatio * i),
                        borderRadius: AppRadius.xs,
                      ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _layer({
    required int depth,
    required BorderRadius radius,
    required Color background,
    required Widget child,
  }) {
    if (depth == 0) return child;
    // 后面的唱片压暗，层次靠明暗而不是阴影。
    return Stack(
      children: [
        child,
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: background.withValues(alpha: 0.3 + 0.15 * depth),
              borderRadius: radius,
            ),
          ),
        ),
      ],
    );
  }
}
