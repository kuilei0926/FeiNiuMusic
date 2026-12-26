import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart' as mx;

import '../../../components/layout/base/miuix_settings_layout.dart';

import '../../../app/state/settings_state.dart';
import '../../../app/state/song_state.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../components/common/record_stack.dart';
import '../../../components/focus/tv_focusable.dart';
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
    final scope = SettingsScope.of(context);
    if (scope != null) {
      return mx.MiuixCard(
        child: Column(
          children: [
            for (final action in actions)
              mx.MiuixBasicComponent(
                title: action.title,
                summary: action.subtitle,
                insideMargin: scope.inset,
                startAction: Padding(
                  padding: const EdgeInsets.only(right: 14),
                  child: _PlayableStack(
                    songs: action.songs,
                    icon: action.icon,
                    size: 46,
                    onPlay: action.onPlay,
                  ),
                ),
                onClick: action.onTap,
                endActions: [
                  mx.MiuixIcon(vector: mx.MiuixIcons.basic.arrowRight),
                ],
              ),
          ],
        ),
      );
    }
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
    return TvFocusable(
      enabled: AppLayoutSettings.tvMode.value,
      allowDescendants: true,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      onActivate: action.onTap,
      child: Focus(
        canRequestFocus: false,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: action.onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
            child: Row(
              children: [
                _PlayableStack(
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
        ),
      ),
    );
  }
}

/// 一摞唱片 + 右下角的直接播放键。
class _PlayableStack extends StatelessWidget {
  final List<SongEntity> songs;
  final IconData icon;
  final double size;
  final VoidCallback? onPlay;

  const _PlayableStack({
    required this.songs,
    required this.icon,
    required this.size,
    required this.onPlay,
  });

  @override
  Widget build(BuildContext context) {
    final onPlay = this.onPlay;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        RecordStack(songs: songs, size: size, placeholderIcon: icon),
        if (onPlay != null)
          Positioned(
            left: size - 30,
            top: size - 30,
            child: HomeGlassPlayButton(onPlay: onPlay, size: 26),
          ),
      ],
    );
  }
}
