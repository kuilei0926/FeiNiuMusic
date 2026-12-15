import 'package:flutter/material.dart';
import 'package:signals_flutter/signals_flutter.dart' hide computed;

import '../../../app/state/settings_state.dart';
import '../../../app/theme/player_art.dart';
import '../../../app/state/song_state.dart';
import 'cast_button.dart';
import 'player_favorite_button.dart';
import 'player_typography.dart';

class PlayerHeader extends StatelessWidget {
  final Signal<SongEntity?> songSignal;
  final PlayerStylePreset stylePreset;

  /// 竖屏经典布局的投屏按钮在顶栏，标题行不再重复显示。
  final bool showCastButton;
  final EdgeInsetsGeometry padding;
  final bool centered;

  const PlayerHeader({
    super.key,
    required this.songSignal,
    this.stylePreset = PlayerStylePreset.classic,
    this.showCastButton = true,
    this.padding = const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
    this.centered = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: Listenable.merge([
        PlayerStyleSettings.titlePosition,
        PlayerStyleSettings.artistAlignment,
      ]),
      builder: (context, _) => Watch.builder(
      builder: (context) {
        final song = songSignal.value;
        final title = song?.title ?? '未知歌曲';
        final artist = song?.artistDisplayName ?? '未知歌手';
        final isMagazine = stylePreset == PlayerStylePreset.magazine;
        final titleStyle = isMagazine
            ? PlayerArt.editorial.copyWith(fontSize: 32, letterSpacing: 1.2)
            : PlayerTypography.title(scheme);
        final titleBlock = Transform.translate(
          offset: Offset(0, isMagazine ? -10 : 0),
          child: LayoutBuilder(
            builder: (context, constraints) {
            final position = PlayerStyleSettings.titlePosition.value;
            final textAlign = position == 0.5 ? TextAlign.center : TextAlign.left;
            final artistTextAlign = switch (PlayerStyleSettings.artistAlignment.value) {
              'center' => TextAlign.center,
              'right' => TextAlign.right,
              _ => TextAlign.left,
            };
            // 以歌名实际排版宽度作为歌手文字的对齐区域，
            // 避免 IntrinsicWidth 被较长的歌手名撑宽，导致 TextAlign 看起来无效。
            final titlePainter = TextPainter(
              text: TextSpan(text: title, style: titleStyle),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
              maxLines: isMagazine ? 2 : 1,
              ellipsis: '…',
            )..layout(maxWidth: constraints.maxWidth);
            final titleWidth = titlePainter.computeLineMetrics().fold<double>(
              0,
              (width, line) => width > line.width ? width : line.width,
            ).clamp(1.0, constraints.maxWidth);
            titlePainter.dispose();
            return Align(
              alignment: Alignment(-1 + 2 * position, 0),
              child: SizedBox(
                width: titleWidth,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      title,
                      maxLines: isMagazine ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: textAlign,
                      style: titleStyle,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: artistTextAlign,
                      style: isMagazine
                          ? const TextStyle(fontFamily: 'serif', fontSize: 14).copyWith(
                              color: scheme.onSurfaceVariant,
                              letterSpacing: .5,
                            )
                          : PlayerTypography.subtitle(scheme),
                    ),
                  ],
                ),
              ),
            );
            },
          ),
        );
        final actions = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            PlayerFavoriteButton(song: song),
            // DLNA 投屏按钮（仅 Android 显示）
            if (showCastButton) CastButton(songSignal: songSignal),
          ],
        );
        return Padding(
          padding: padding,
          child: centered
              ? SizedBox(
                  width: double.infinity,
                  child: Stack(
                    alignment: Alignment.center,
                    clipBehavior: Clip.none,
                    children: [
                      // 标题作为非定位子项参与 Stack 高度计算，避免杂志双行标题
                      // 被右侧操作按钮的高度压缩而产生底部溢出。
                      titleBlock,
                      Align(alignment: Alignment.centerRight, child: actions),
                    ],
                  ),
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(child: titleBlock),
                    actions,
                  ],
                ),
        );
      },
    ));
  }
}
