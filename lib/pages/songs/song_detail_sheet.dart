import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../app/router/app_page_route.dart';
import '../../app/services/feiniu/api_client.dart';
import '../../app/services/feiniu/track_service.dart';
import '../../app/services/feiniu/folder_service.dart';
import '../../app/services/feiniu/transcode_service.dart';
import '../../app/services/player/player_engine.dart';
import '../../app/services/player_service.dart';
import '../../app/state/settings_state.dart';
import '../../app/state/song_state.dart';
import '../../components/common/app_list_tile.dart';
import '../../components/focus/tv_focusable.dart';
import '../../components/dialog/app_dialog.dart';
import '../../components/feedback/app_toast.dart';
import '../library/folders_page.dart';
import '../library/library_detail_pages.dart';
import '../library/playlists_page.dart';
import '../player/widgets/player_bottom_panel.dart';
import '../player/widgets/player_transcode_tag.dart';
import 'song_edit_page.dart';

class SongDetailSheet extends StatefulWidget {
  final SongEntity song;
  final ValueChanged<SongEntity>? onUpdated;
  final VoidCallback? onDeleted;
  final ValueChanged<String>? onOpenArtist;
  final ValueChanged<String>? onOpenAlbum;

  /// 额外操作项（如「移出最近播放」），渲染在「添加到歌单」之后。
  /// 由调用方决定是否传，避免所有入口都显示。
  final List<AppListTile>? extraActions;

  /// 是否显示播放控制（音量 / 倍速 / 解码器）。
  ///
  /// 这些选项只在**播放器界面**打开本面板时显示（右下角「⋯」、海报模式
  /// 「更多」），其余入口（列表/搜索/收藏等）打开的是「歌曲信息 + 管理」面板，
  /// 不显示播放控制。默认 false。
  final bool showPlayerControls;

  const SongDetailSheet({
    super.key,
    required this.song,
    this.onUpdated,
    this.onDeleted,
    this.onOpenArtist,
    this.onOpenAlbum,
    this.extraActions,
    this.showPlayerControls = false,
  });

  @override
  State<SongDetailSheet> createState() => _SongDetailSheetState();
}

class _SongDetailSheetState extends State<SongDetailSheet> {
  bool _deleting = false;
  bool _openingFolder = false;

  @override
  void initState() {
    super.initState();
    // 模态底部面板打开：平板/TV/Windows 外壳据此隐藏迷你播放器
    // （外壳在 Navigator 外，sheet 盖不住它，会挡住 sheet 底部按钮）。
    // 延迟到帧后置位：本 initState 可能在 build 阶段（sheet 动画/通知重建
    // 中）执行，同步通知外壳 ValueListenableBuilder 会触发
    // "setState during build"。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppLayoutSettings.modalSheetActive.value = true;
    });
    AppPlaybackVolumeSettings.ensureLoaded();
    AppPlaybackSpeedSettings.ensureLoaded();
  }

  @override
  void dispose() {
    // 帧后复位：dispose 常在 widget tree 锁定期（sheet 关闭动画）执行，
    // 同步 notify 祖先会触发 "setState when widget tree was locked"。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AppLayoutSettings.modalSheetActive.value = false;
    });
    super.dispose();
  }

  /// 点击解码 tag：弹出二选一解码器选择。选定后切换当前歌曲的解码引擎并关掉
  /// 面板（重载期间避免拖其他控件）。
  Future<void> _showDecoderPicker(
    BuildContext context,
    EngineKind current,
  ) async {
    final selected = await showModalBottomSheet<EngineKind>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _DecoderPickerSheet(current: current),
    );
    if (selected == null || !mounted) return;
    final nav = Navigator.of(this.context);
    nav.pop();
    await PlayerService.instance.setDecoderEngine(selected);
  }

  /// 点击转码格式 tag：弹出「直连 / OPUS / MP3」三选一。选定后切换当前
  /// 歌曲的转码格式（直连=强制本曲不转码；格式=强制本曲按该格式转码，
  /// **不依赖全局「开启转码」开关**，直接请求转码地址）并关掉面板。
  Future<void> _showTranscodeFormatPicker(BuildContext context) async {
    final selected = await showModalBottomSheet<Object?>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _TranscodeFormatPickerSheet(song: widget.song),
    );
    // null = 关闭面板（未选择）
    if (selected == null || !mounted) return;
    final nav = Navigator.of(this.context);
    nav.pop();
    if (selected == _TranscodeChoice.direct) {
      await PlayerService.instance.setTranscodeDirect();
    } else {
      await PlayerService.instance.setTranscodeOverride(
        selected as TranscodeFormat,
      );
    }
  }

  Future<void> _showArtistPicker() async {
    final names = splitArtists(widget.song.artistDisplayName);
    if (names.isEmpty) return;

    String? selectedName;
    if (names.length == 1) {
      selectedName = names.first;
    } else {
      selectedName = await showModalBottomSheet<String>(
        context: context,
        backgroundColor: Colors.transparent,
        builder: (context) {
          final theme = Theme.of(context);
          return Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: theme.scaffoldBackgroundColor,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(24),
              ),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
                      child: Text(
                        '选择歌手',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                    ...names.map((name) {
                      final coverId = widget.song.artistCoverIdForName(name);
                      final fallback = CircleAvatar(
                        radius: 22,
                        backgroundColor: theme.colorScheme.surfaceContainerHighest,
                        child: Icon(
                          Icons.person_outline_rounded,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      );
                      final avatar = coverId == null || coverId.isEmpty
                          ? fallback
                          : ClipOval(
                              child: SizedBox(
                                width: 44,
                                height: 44,
                                child: CachedNetworkImage(
                                  imageUrl: FeiNiuApiClient.instance.coverUrl(
                                    coverId,
                                    size: FeiNiuApiClient.coverRequestSize,
                                    updatedAt: widget.song.artistUpdatedAtForName(name),
                                  ),
                                  httpHeaders:
                                      FeiNiuApiClient.imageAuthHeaders(),
                                  fit: BoxFit.cover,
                                  fadeInDuration: Duration.zero,
                                  fadeOutDuration: Duration.zero,
                                  useOldImageOnUrlChange: true,
                                  placeholder: (_, _) => fallback,
                                  errorWidget: (_, _, _) => fallback,
                                ),
                              ),
                            );
                      return ListTile(
                        autofocus: AppLayoutSettings.tvMode.value &&
                            name == names.first,
                        leading: avatar,
                        title: Text(
                          name,
                          style: TextStyle(
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                        onTap: () => Navigator.of(context).pop(name),
                      );
                    }),
                  ],
                ),
              ),
            ),
          );
        },
      );
    }
    if (selectedName == null || !mounted) return;

    final nav = Navigator.of(context);
    nav.pop();
    final callback = widget.onOpenArtist;
    if (callback != null) {
      callback(selectedName);
      return;
    }

    final guid = widget.song.artistGuidForName(selectedName);
    if (guid != null) {
      nav.push(
        MaterialPageRoute(
          builder: (_) => ArtistDetailPage(
            artistName: selectedName!,
            artistGuid: guid,
          ),
        ),
      );
    }
  }

  /// 优先使用歌曲对象和文件夹列表中的已有路径，未命中时再请求 metadata。
  Future<void> _openSongFolder() async {
    if (_openingFolder) return;
    setState(() => _openingFolder = true);
    try {
      var path = widget.song.audioPath;
      path ??= FeiNiuFolderService.instance.findCachedTrackPath(widget.song.id);
      if (path == null || path.trim().isEmpty) {
        final metadata = await FeiNiuApiClient.instance.getTrackMetadata(
          widget.song.id,
        );
        path = metadata?.audioSpec?.path;
      }
      if (path == null || path.trim().isEmpty) {
        throw Exception('未找到歌曲文件路径');
      }
      if (!mounted) return;
      final separator = path.lastIndexOf('/');
      final folderPath = separator <= 0 ? '/' : path.substring(0, separator);
      final navigator = Navigator.of(context);
      navigator.pop();
      await navigator.push(
        MaterialPageRoute(
          builder: (_) => FoldersPage(initialPath: folderPath),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      AppToast.show(
        context,
        error.toString().replaceFirst('Exception: ', ''),
        type: ToastType.error,
      );
    } finally {
      if (mounted) setState(() => _openingFolder = false);
    }
  }

  Future<void> _showDeleteOptions() async {
    if (_deleting) return;
    final operation = await showModalBottomSheet<_SongDeleteOperation>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _SongDeleteSheet(song: widget.song),
    );
    if (operation == null || !mounted) return;

    if (operation == _SongDeleteOperation.removeAndDeleteFile) {
      final confirmed = await AppDialog.showConfirm(
        context,
        title: '永久删除音乐文件？',
        content:
            '「${widget.song.title}」将从音乐库及关联歌单中移除，之后将不再被扫描添加到音乐库中。\n\n确认同时永久删除 NAS 上的音频文件吗？此操作无法撤销。',
        confirmText: '删除文件',
        isDestructive: true,
      );
      if (confirmed != true || !mounted) return;
    }

    setState(() => _deleting = true);
    try {
      final deleteFiles =
          operation == _SongDeleteOperation.removeAndDeleteFile;
      await FeiNiuTrackService.instance.deleteTracks(
        [widget.song.id],
        deleteFiles: deleteFiles,
      );
      try {
        await PlayerService.instance.removeSongsById([widget.song.id]);
      } catch (error) {
        if (kDebugMode) {
          debugPrint('[SongDetailSheet] remove deleted song from queue: $error');
        }
      }
      if (!mounted) return;
      final callback = widget.onDeleted;
      if (callback != null) {
        callback();
      } else {
        widget.onUpdated?.call(widget.song);
      }
      if (!mounted) return;
      AppToast.show(
        context,
        deleteFiles ? '已删除音乐和文件' : '已从音乐库移除',
      );
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _deleting = false);
      AppToast.show(
        context,
        error.toString().replaceFirst('Exception: ', ''),
        type: ToastType.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final cardColor = theme.scaffoldBackgroundColor;
    final secondaryTextColor = isDark
        ? Colors.white70
        : const Color.fromARGB(255, 100, 100, 100);
    final song = widget.song;
    final artist = song.artistDisplayName;
    final album = song.albumDisplayName;
    final primaryArtist = song.artistDisplayName;
    final canOpenAlbum = song.albumGuid != null;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Container(
                  margin: const EdgeInsets.symmetric(vertical: 12),
                  width: 32,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark ? Colors.grey[800] : Colors.grey[300],
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: _buildCover(theme, song),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '$artist · $album',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: secondaryTextColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: '打开所在文件夹',
                      visualDensity: VisualDensity.compact,
                      onPressed: _openingFolder ? null : _openSongFolder,
                      icon: _openingFolder
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.folder_open_rounded),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, thickness: 0.6),
              // 播放控制（音量/倍速/解码器）：仅播放器界面打开时显示，
              // 列表/搜索等入口打开的是「歌曲信息」面板，不显示播放控制。
              if (widget.showPlayerControls) ...[
                const _AppVolumeControl(),
                const _PlaybackSpeedControl(),
                const _SleepTimerActionTile(),
              ],
              AppListTile(
                leading: const Icon(Icons.queue_play_next),
                title: '下首播放',
                autofocus: !widget.showPlayerControls,
                onTap: () async {
                  final api = FeiNiuApiClient.instance;
                  final streamUrl = api.baseUrl.isNotEmpty
                      ? '${api.baseUrl}/music/api/v1/track/stream?guid=${song.id}'
                      : song.uri;
                  final playable = song.copyWith(uri: streamUrl ?? '');
                  await PlayerService.instance.playNext(playable);
                  if (!context.mounted) return;
                  AppToast.show(context, '已添加到下一首');
                  Navigator.of(context).pop();
                },
              ),
              AppListTile(
                leading: const Icon(Icons.add_to_photos_outlined),
                title: '加到歌单',
                onTap: () async {
                  await showAddToPlaylistDialog(context, songIds: [song.id]);
                  if (!context.mounted) return;
                  Navigator.of(context).pop();
                },
              ),
              AppListTile(
                leading: const Icon(Icons.edit_outlined),
                title: '编辑歌曲',
                onTap: () async {
                  final nav = Navigator.of(context);
                  nav.pop(); // 关闭详情 sheet
                  final updated = await nav.push<SongEntity>(
                    buildAppPageRoute((_) => SongEditPage(song: widget.song)),
                  );
                  if (updated != null) {
                    // 激活回调刷新列表 + 更新当前播放/队列
                    widget.onUpdated?.call(updated);
                    await PlayerService.instance.updateSongMetadata(updated);
                  }
                },
              ),
              if (widget.extraActions != null) ...widget.extraActions!,
              AppListTile(
                leading: const Icon(Icons.delete_outline_rounded),
                title: '删除音乐',
                trailing: _deleting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : null,
                onTap: _deleting ? null : _showDeleteOptions,
              ),
              AppListTile(
                leading: const Icon(Icons.person),
                title: '歌手：$primaryArtist',
                onTap: _showArtistPicker,
              ),
              if (canOpenAlbum)
                AppListTile(
                  leading: const Icon(Icons.album),
                  title: '专辑：$album',
                  onTap: () {
                    final nav = Navigator.of(context);
                    nav.pop();
                    final callback = widget.onOpenAlbum;
                    if (callback != null) {
                      callback(song.albumDisplayName);
                    } else {
                      // 未提供回调时自行导航（默认行为）
                      final guid = song.albumGuid;
                      if (guid != null) {
                        nav.push(
                          MaterialPageRoute(
                            builder: (_) => AlbumDetailPage(
                              albumName: song.albumDisplayName,
                              albumGuid: guid,
                            ),
                          ),
                        );
                      }
                    }
                  },
                ),
              if (song.audioSpec != null && song.audioSpec!.isNotEmpty)
                AppListTile(
                  leading: const Icon(Icons.info_outline),
                  title: '音频规格',
                  subtitle: song.audioSpec,
                  // 转码格式 tag + 解码器 tag 属于播放控制：仅播放器界面打开时显示，
                  // 点击可切换。转码 tag 跟随实际播放源，配置选择由弹出面板显示。
                  trailing: widget.showPlayerControls
                      ? ValueListenableBuilder<EngineKind>(
                          valueListenable: PlayerService.instance.decoderEngine,
                          builder: (context, engine, _) => Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              PlayerTranscodeTag(
                                playbackCodecListenable: PlayerService
                                    .instance
                                    .playbackTranscodeCodec,
                                onTap: () =>
                                    _showTranscodeFormatPicker(context),
                              ),
                              const SizedBox(width: 6),
                              _DecoderTag(
                                engine: engine,
                                // 桌面端只有 media_kit（FFmpeg）引擎，
                                // 禁止手动切到 just_audio（无实现）。
                                onTap:
                                    Platform.isWindows ||
                                        Platform.isMacOS ||
                                        Platform.isLinux
                                    ? null
                                    : () => _showDecoderPicker(context, engine),
                              ),
                            ],
                          ),
                        )
                      : null,
                  onTap: () {
                    final nav = Navigator.of(context);
                    nav.pop();
                  },
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCover(ThemeData theme, SongEntity song) {
    if (song.coverId != null && song.coverId!.isNotEmpty) {
      final coverUrl = FeiNiuApiClient.instance.coverUrl(
        song.coverId!,
        size: FeiNiuApiClient.coverRequestSize,
        updatedAt: song.updatedAt,
      );
      return CachedNetworkImage(
        imageUrl: coverUrl,
        httpHeaders: FeiNiuApiClient.imageAuthHeaders(),
        width: 52,
        height: 52,
        memCacheWidth: 52,
        memCacheHeight: 52,
        fit: BoxFit.cover,
        fadeInDuration: Duration.zero,
        fadeOutDuration: Duration.zero,
        useOldImageOnUrlChange: true,
        placeholder: (_, _) => _coverPlaceholder(theme, song.title),
        errorWidget: (_, _, _) => _coverPlaceholder(theme, song.title),
      );
    }
    return _coverPlaceholder(theme, song.title);
  }

  Widget _coverPlaceholder(ThemeData theme, String title) {
    final letter = title.trim().isEmpty ? '?' : title.trim().substring(0, 1);
    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(8),
      ),
      alignment: Alignment.center,
      child: Text(
        letter.toUpperCase(),
        style: TextStyle(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _AppVolumeControl extends StatelessWidget {
  const _AppVolumeControl();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    // 与下方 AppListTile 的标题对齐：同用 ListTileTheme 的 contentPadding，
    // leading（图标宽 24）与标题之间留 16（ListTile 默认 horizontalTitleGap）。
    final tilePadding =
        ListTileTheme.of(
          context,
        ).contentPadding?.resolve(Directionality.of(context)) ??
        const EdgeInsets.symmetric(horizontal: 16);
    return Padding(
      padding: EdgeInsets.only(
        left: tilePadding.left,
        right: tilePadding.right,
        top: 8,
        bottom: 2,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 24,
            child: Icon(
              Icons.volume_down_rounded,
              size: 24,
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: ValueListenableBuilder<double>(
              valueListenable: AppPlaybackVolumeSettings.volume,
              builder: (context, volume, _) {
                final percent = (volume * 100).round();
                return Row(
                  children: [
                    SizedBox(
                      width: 42,
                      child: Text(
                        '音量',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Slider(
                        value: volume,
                        min: 0,
                        max: 1,
                        divisions: 20,
                        label: '$percent%',
                        onChanged: AppPlaybackVolumeSettings.setVolume,
                      ),
                    ),
                    SizedBox(
                      width: 42,
                      child: Text(
                        '$percent%',
                        textAlign: TextAlign.end,
                        style: TextStyle(
                          fontSize: 13,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// 播放速度倍率滑条（0.1×–5.0×，0.1 步进）。与 [_AppVolumeControl] 完全同构：
/// leading 图标 + 标题「倍速」（宽 42）+ 滑条 + 右侧倍速值（宽 42 右对齐）。
/// 离散滑条，每格 0.1，松手即持久化。
class _PlaybackSpeedControl extends StatelessWidget {
  const _PlaybackSpeedControl();

  /// 显示用倍速文本：去尾零（1×、1.5×、2.5×、5×）。
  static String _formatSpeed(double speed) {
    final text = speed == speed.roundToDouble()
        ? speed.toInt().toString()
        : speed.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');
    return '$text×';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    // 与下方 AppListTile 的标题对齐：同用 ListTileTheme 的 contentPadding。
    final tilePadding =
        ListTileTheme.of(
          context,
        ).contentPadding?.resolve(Directionality.of(context)) ??
        const EdgeInsets.symmetric(horizontal: 16);
    return Padding(
      padding: EdgeInsets.only(
        left: tilePadding.left,
        right: tilePadding.right,
        top: 8,
        bottom: 2,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 24,
            child: Icon(
              Icons.speed_rounded,
              size: 24,
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: ValueListenableBuilder<double>(
              valueListenable: AppPlaybackSpeedSettings.speed,
              builder: (context, persisted, _) {
                final valueText = _formatSpeed(persisted);
                return Row(
                  children: [
                    SizedBox(
                      width: 42,
                      child: Text(
                        '倍速',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Slider(
                        value: persisted,
                        min: AppPlaybackSpeedSettings.minSpeed,
                        max: AppPlaybackSpeedSettings.maxSpeed,
                        divisions: 49,
                        label: valueText,
                        onChanged: (v) => PlayerService.instance.setSpeed(v),
                      ),
                    ),
                    SizedBox(
                      width: 42,
                      child: Text(
                        valueText,
                        textAlign: TextAlign.end,
                        style: TextStyle(
                          fontSize: 13,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// 睡眠定时入口：海报模式歌词页等界面没有独立定时按钮，统一从「更多」
/// 面板进入，与底栏定时按钮共用同一个面板。
class _SleepTimerActionTile extends StatelessWidget {
  const _SleepTimerActionTile();

  @override
  Widget build(BuildContext context) {
    final player = PlayerService.instance;
    return ValueListenableBuilder<String?>(
      valueListenable: player.sleepTimerDisplayText,
      builder: (context, remaining, _) {
        return AppListTile(
          leading: const Icon(Icons.bedtime_outlined),
          title: '定时关闭',
          autofocus: true,
          onTap: () {
            // 先关掉「更多」面板再打开定时面板，避免两层底部面板叠在一起。
            final navigator = Navigator.of(context);
            navigator.pop();
            showPlayerSleepTimerSheet(navigator.context, player);
          },
        );
      },
    );
  }
}

/// 解码引擎标签：显示当前歌曲由哪个播放器解码。可点击弹出解码器选择。
class _DecoderTag extends StatelessWidget {
  final EngineKind engine;
  final VoidCallback? onTap;
  const _DecoderTag({required this.engine, this.onTap});

  @override
  Widget build(BuildContext context) {
    final isMediaKit = engine == EngineKind.mediaKit;
    final color = isMediaKit
        ? const Color(0xFF6750A4) // 紫：FFmpeg 软解
        : const Color(0xFF00897B); // 青绿：系统解码器
    final tag = InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Text(
          isMediaKit ? 'FFmpeg' : '系统解码',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ),
    );
    return TvFocusable(
      enabled: AppLayoutSettings.tvMode.value && onTap != null,
      borderRadius: BorderRadius.circular(6),
      onActivate: onTap,
      child: tag,
    );
  }
}

/// 解码器二选一选择面板：系统解码（just_audio / ExoPlayer）或 FFmpeg（media_kit）。
class _DecoderPickerSheet extends StatelessWidget {
  final EngineKind current;

  const _DecoderPickerSheet({required this.current});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final cardColor = theme.scaffoldBackgroundColor;
    final secondaryTextColor = isDark
        ? Colors.white70
        : const Color.fromARGB(255, 100, 100, 100);

    Widget tile(EngineKind kind, String title, String subtitle, Color color) {
      final selected = kind == current;
      return AppListTile(
        autofocus: kind == EngineKind.justAudio,
        leading: Icon(
          selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
          color: selected ? color : secondaryTextColor,
        ),
        title: title,
        titleColor: selected ? color : null,
        subtitle: subtitle,
        onTap: () => Navigator.of(context).pop(kind),
      );
    }

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 12),
                width: 32,
                height: 4,
                decoration: BoxDecoration(
                  color: isDark ? Colors.grey[800] : Colors.grey[300],
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                '选择解码器',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
            tile(
              EngineKind.justAudio,
              '系统解码',
              'ExoPlayer 硬件/系统解码，省电、支持倍速',
              const Color(0xFF00897B),
            ),
            tile(
              EngineKind.mediaKit,
              'FFmpeg 软解',
              'media_kit / libmpv，兼容性最强，支持无损与罕见格式',
              const Color(0xFF6750A4),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

/// 选择直连、MP3 或 OPUS。选择格式会强制本曲转码，不依赖全局开关。
/// 高亮表示本曲的配置选择；信息标签和进度条规格则显示实际播放格式，
/// 命中原始缓存或转码回退时，两者可能不同。
class _TranscodeFormatPickerSheet extends StatelessWidget {
  final SongEntity song;
  const _TranscodeFormatPickerSheet({required this.song});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final cardColor = theme.scaffoldBackgroundColor;
    final secondaryTextColor = isDark
        ? Colors.white70
        : const Color.fromARGB(255, 100, 100, 100);

    const labels = {
      TranscodeFormat.mp3: ('MP3', '高兼容，适合多数设备'),
      TranscodeFormat.opus: ('OPUS', '更省流量，文件更小'),
    };
    const color = Color(0xFFB08000);
    const directColor = Color(0xFF607D8B);

    Widget tile(
      Object? choice,
      String title,
      String subtitle, {
      required bool selected,
      required Color accent,
    }) {
      return AppListTile(
        autofocus: choice == _TranscodeChoice.direct,
        leading: Icon(
          selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
          color: selected ? accent : secondaryTextColor,
        ),
        title: title,
        titleColor: selected ? accent : null,
        subtitle: subtitle,
        onTap: () => Navigator.of(context).pop(choice),
      );
    }

    final player = PlayerService.instance;
    final svc = FeiNiuTranscodeService.instance;
    final forcedDirect = player.isTranscodeDirect(song.id);
    final failed = player.isTranscodeFailed(song.id);
    // 本歌实际生效的转码格式：null = 直连
    final actualFormat = forcedDirect || failed
        ? null
        : svc.configuredTranscodeLabel(song);
    final isDirect = actualFormat == null;
    TranscodeFormat? selectedFormat;
    if (!isDirect) {
      selectedFormat = AppTranscodeSettings.availableFormats.firstWhere(
        (f) => f.name.toUpperCase() == actualFormat,
        orElse: () => TranscodeFormat.opus,
      );
    }

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 12),
                width: 32,
                height: 4,
                decoration: BoxDecoration(
                  color: isDark ? Colors.grey[800] : Colors.grey[300],
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                '选择转码格式',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
            tile(
              _TranscodeChoice.direct,
              '直连',
              '本曲直接播放原始文件',
              selected: isDirect,
              accent: directColor,
            ),
            for (final fmt in AppTranscodeSettings.availableFormats)
              tile(
                fmt,
                labels[fmt]!.$1,
                labels[fmt]!.$2,
                selected: !isDirect && fmt == selectedFormat,
                accent: color,
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

/// 转码选择面板的「直连」哨兵（与关闭面板返回 null 区分）。
enum _TranscodeChoice { direct }

/// 删除音乐时保留文件，或连同 NAS 文件一起永久删除。
enum _SongDeleteOperation { removeOnly, removeAndDeleteFile }

class _SongDeleteSheet extends StatelessWidget {
  final SongEntity song;

  const _SongDeleteSheet({required this.song});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final cardColor = theme.scaffoldBackgroundColor;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 12),
                width: 32,
                height: 4,
                decoration: BoxDecoration(
                  color: isDark ? Colors.grey[800] : Colors.grey[300],
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '删除「${song.title}」',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                '所选歌曲或文件夹将从音乐库及关联歌单中移除，之后将不再被扫描添加到音乐库中。请确认是否同时删除文件。',
                style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
            ),
            AppListTile(
              autofocus: true,
              leading: const Icon(Icons.library_music_outlined),
              title: '仅从音乐库移除',
              subtitle: '保留 NAS 上的音频文件',
              onTap: () => Navigator.of(
                context,
              ).pop(_SongDeleteOperation.removeOnly),
            ),
            AppListTile(
              leading: Icon(
                Icons.delete_forever_rounded,
                color: theme.colorScheme.error,
              ),
              title: '移除并删除文件',
              subtitle: '同时永久删除 NAS 上的音频文件',
              titleColor: theme.colorScheme.error,
              onTap: () => Navigator.of(
                context,
              ).pop(_SongDeleteOperation.removeAndDeleteFile),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}