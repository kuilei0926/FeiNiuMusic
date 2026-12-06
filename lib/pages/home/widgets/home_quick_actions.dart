import 'package:flutter/material.dart';

import '../../../app/state/settings_state.dart';
import '../../../app/state/song_state.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../components/common/artwork_widget.dart';
import 'home_glass_play_button.dart';

/// 首页功能入口数据。
class HomeQuickAction {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  /// 「直接播放」回调。为 null 时不显示按钮。
  final VoidCallback? onPlay;

  /// 入口里的歌曲，取前几首不同的封面叠成一摞唱片。
  final List<SongEntity> songs;

  const HomeQuickAction({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
    this.onPlay,
    this.songs = const [],
  });
}

/// 首页功能入口 — 最近播放 / 收藏，一行两列。
///
/// 每个入口是一摞唱片：最近的几张封面错开叠放，像唱片架里露出的一排
/// 书脊。没有底色、没有描边，颜色只来自封面本身。
class HomeQuickActions extends StatelessWidget {
  final List<HomeQuickAction> actions;

  const HomeQuickActions({super.key, required this.actions});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < actions.length; i++) ...[
          if (i > 0) const SizedBox(width: AppSpace.sm),
          Expanded(child: _QuickActionTile(action: actions[i])),
        ],
      ],
    );
  }
}

class _QuickActionTile extends StatelessWidget {
  final HomeQuickAction action;

  const _QuickActionTile({required this.action});

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final scale = AppLayoutSettings.tvMode.value ? 1.25 : 1.0;
    final onPlay = action.onPlay;
    return InkWell(
      onTap: action.onTap,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
        child: Row(
          children: [
            _RecordStack(
              songs: action.songs,
              icon: action.icon,
              size: 56 * scale,
              onPlay: onPlay,
            ),
            const SizedBox(width: AppSpace.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    action.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.body.copyWith(
                      fontSize: AppType.body.fontSize! * scale,
                      fontWeight: FontWeight.w600,
                      color: tokens.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    action.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.footnote.copyWith(
                      fontSize: AppType.footnote.fontSize! * scale,
                      color: tokens.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 一摞唱片：最多 3 张不同封面，后面的依次缩小、变暗、向右错开。
class _RecordStack extends StatelessWidget {
  final List<SongEntity> songs;
  final IconData icon;
  final double size;
  final VoidCallback? onPlay;

  const _RecordStack({
    required this.songs,
    required this.icon,
    required this.size,
    required this.onPlay,
  });

  static const int _depth = 3;

  List<SongEntity> get _covers {
    final seen = <String>{};
    final result = <SongEntity>[];
    for (final song in songs) {
      final id = song.coverId;
      if (id == null || id.isEmpty || !seen.add(id)) continue;
      result.add(song);
      if (result.length == _depth) break;
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final covers = _covers;
    final step = size * 0.16;
    final radius = AppRadius.xs;
    Widget placeholder(double edge) => Container(
      width: edge,
      height: edge,
      decoration: BoxDecoration(
        color: tokens.surfaceHigh,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Icon(icon, size: edge * 0.4, color: tokens.textTertiary),
    );
    final layers = covers.isEmpty ? 1 : covers.length;
    return SizedBox(
      width: size + step * (_depth - 1),
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // 从最后面一张画起，最前面的封面压在最上层。
          for (var i = layers - 1; i >= 0; i--)
            Positioned(
              left: step * i,
              top: size * 0.06 * i,
              child: _layer(
                context,
                depth: i,
                edge: size * (1 - 0.12 * i),
                child: covers.isEmpty
                    ? placeholder(size)
                    : ArtworkWidget(
                        song: covers[i],
                        size: size * (1 - 0.12 * i),
                        borderRadius: radius,
                      ),
              ),
            ),
          if (onPlay != null)
            Positioned(
              left: size - 30,
              top: size - 30,
              child: HomeGlassPlayButton(onPlay: onPlay!, size: 26),
            ),
        ],
      ),
    );
  }

  Widget _layer(
    BuildContext context, {
    required int depth,
    required double edge,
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
              color: Theme.of(
                context,
              ).scaffoldBackgroundColor.withValues(alpha: 0.35 + 0.2 * depth),
              borderRadius: BorderRadius.circular(AppRadius.xs),
            ),
          ),
        ),
      ],
    );
  }
}
