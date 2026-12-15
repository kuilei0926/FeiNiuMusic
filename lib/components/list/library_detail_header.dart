import 'package:flutter/material.dart';

import '../../app/services/player_service.dart';
import '../../app/theme/app_tokens.dart';
import '../../pages/player/widgets/player_background.dart';
import '../player/sleeve_artwork.dart';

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
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          artwork,
          SizedBox(height: artworkTitleSpacing),
          Text(
            title,
            maxLines: 2,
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
              overflow: TextOverflow.ellipsis,
              style: AppType.subhead.copyWith(color: tokens.textSecondary),
            ),
          ],
          if (meta != null && meta.isNotEmpty) ...[
            const SizedBox(height: AppSpace.xs),
            Text(
              meta,
              maxLines: 1,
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

/// 详情页的封套唱片：这张专辑里有歌正在播放时，唱片从封套里滑出；
/// 否则收在封套里。和底栏、播放页是同一个动作、同一个含义。
class PlayingSleeve extends StatelessWidget {
  final double size;
  final Widget cover;

  /// 属于这张封套的歌曲 id。
  final Set<String> songIds;

  const PlayingSleeve({
    super.key,
    required this.size,
    required this.cover,
    required this.songIds,
  });

  @override
  Widget build(BuildContext context) {
    final player = PlayerService.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([
        player.currentSong,
        player.isPlaying,
        PlayerCoverColor.instance.color,
      ]),
      builder: (context, _) {
        final current = player.currentSong.value;
        final ours = current != null && songIds.contains(current.id);
        return SleeveArtwork(
          size: size,
          playing: ours && player.isPlaying.value,
          tint: ours ? PlayerCoverColor.instance.color.value : null,
          borderRadius: AppRadius.xs,
          cover: cover,
        );
      },
    );
  }
}
