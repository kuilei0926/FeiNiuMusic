import 'dart:async';
import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart' as mx;

import '../../components/layout/base/miuix_settings_layout.dart';

import '../../app/services/feiniu/api_client.dart';
import '../../app/services/feiniu/api_models.dart';
import '../../app/services/feiniu/track_service.dart';
import '../../app/services/player_service.dart';
import '../../app/state/song_state.dart';
import '../../app/theme/app_styles.dart';
import '../../components/index.dart';
import '../../components/focus/tv_focusable.dart';
import '../library/library_detail_pages.dart';
import '../songs/song_detail_sheet.dart';

enum SearchCategory { all, song, album, artist }

class SearchPage extends StatefulWidget {
  final SearchCategory initialCategory;

  const SearchPage({super.key, this.initialCategory = SearchCategory.song});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _focus = FocusNode();
  bool _expanded = false;
  final TextEditingController _controller = TextEditingController();
  final FeiNiuApiClient _api = FeiNiuApiClient.instance;
  final FeiNiuTrackService _trackService = FeiNiuTrackService.instance;
  final PlayerService _player = PlayerService.instance;
  SearchCategory _category = SearchCategory.song;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _category = widget.initialCategory;
    _scrollController.addListener(_onResultsScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _focus.context != null) _focus.requestFocus();
    });
  }

  String _query = '';
  bool _searching = false;
  bool _loadingMore = false;
  int _songPage = 1;
  int _albumPage = 1;
  int _artistPage = 1;
  int _songTotal = 0;
  int _albumTotal = 0;
  int _artistTotal = 0;

  bool get _hasMoreSongs => _songs.length < _songTotal;
  bool get _hasMoreAlbums => _albums.length < _albumTotal;
  bool get _hasMoreArtists => _artists.length < _artistTotal;
  int _searchToken = 0;
  Timer? _searchDebounce;
  CancelToken? _searchCancelToken;

  // 搜索结果
  List<SongEntity> _songs = [];
  List<FeiNiuAlbum> _albums = [];
  List<FeiNiuArtist> _artists = [];

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCancelToken?.cancel();
    _searchToken++;
    _focus.dispose();
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scheduleSearch(String value) {
    _searchDebounce?.cancel();
    _searchCancelToken?.cancel();
    _searchToken++;
    setState(() {
      _query = value;
      _songs = [];
      _albums = [];
      _artists = [];
      _songPage = 1;
      _albumPage = 1;
      _artistPage = 1;
      _songTotal = 0;
      _albumTotal = 0;
      _artistTotal = 0;
      _loadingMore = false;
      _searching = value.trim().isNotEmpty;
    });
    if (value.trim().isEmpty) return;
    _searchDebounce = Timer(const Duration(milliseconds: 300), _runSearch);
  }

  Future<void> _runSearch() async {
    _searchDebounce?.cancel();
    _searchCancelToken?.cancel();
    final token = ++_searchToken;
    final q = _query.trim();
    if (q.isEmpty) {
      setState(() {
        _songs = [];
        _albums = [];
        _artists = [];
        _songPage = 1;
        _albumPage = 1;
        _artistPage = 1;
        _songTotal = 0;
        _albumTotal = 0;
        _artistTotal = 0;
        _loadingMore = false;
        _searching = false;
      });
      return;
    }

    final cancelToken = CancelToken();
    _searchCancelToken = cancelToken;
    setState(() {
      _searching = true;
    });

    try {
      // 并行请求三个搜索接口
      final results = await Future.wait([
        _api.searchTrack(query: q, page: 1, size: 50, cancelToken: cancelToken),
        _api.searchAlbum(query: q, page: 1, size: 24, cancelToken: cancelToken),
        _api.searchArtist(
          query: q,
          page: 1,
          size: 24,
          cancelToken: cancelToken,
        ),
      ]);

      if (!mounted || token != _searchToken) return;

      final trackPage = results[0] as FeiNiuPageData<FeiNiuSearchTrack>;
      final albumPage = results[1] as FeiNiuPageData<FeiNiuAlbum>;
      final artistPage = results[2] as FeiNiuPageData<FeiNiuArtist>;

      final songs = trackPage.list.map((t) {
        final entity = _trackService.trackToSongEntity(t);
        final streamUrl =
            '${_api.baseUrl}/music/api/v1/track/stream?guid=${entity.id}';
        return entity.copyWith(uri: streamUrl);
      }).toList();

      setState(() {
        _songs = songs;
        _albums = albumPage.list;
        _artists = artistPage.list;
        _songPage = 1;
        _albumPage = 1;
        _artistPage = 1;
        _songTotal = trackPage.total;
        _albumTotal = albumPage.total;
        _artistTotal = artistPage.total;
        _loadingMore = false;
        _searching = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _onResultsScroll();
      });
    } catch (e, stack) {
      if (!mounted ||
          token != _searchToken ||
          (e is DioException && CancelToken.isCancel(e))) {
        return;
      }
      debugPrint('[SearchPage] search failed: $e\n$stack');
      setState(() {
        _songs = [];
        _albums = [];
        _artists = [];
        _songPage = 1;
        _albumPage = 1;
        _artistPage = 1;
        _songTotal = 0;
        _albumTotal = 0;
        _artistTotal = 0;
        _loadingMore = false;
        _searching = false;
      });
    }
  }

  void _onResultsScroll() {
    if (!_scrollController.hasClients ||
        _loadingMore ||
        _category == SearchCategory.all) {
      return;
    }
    if (_scrollController.position.extentAfter < 500) {
      _loadMore();
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _query.trim().isEmpty) return;
    final query = _query.trim();
    final category = _category;
    final nextPage = switch (category) {
      SearchCategory.song => _songPage + 1,
      SearchCategory.album => _albumPage + 1,
      SearchCategory.artist => _artistPage + 1,
      SearchCategory.all => 1,
    };
    final hasMore = switch (category) {
      SearchCategory.song => _hasMoreSongs,
      SearchCategory.album => _hasMoreAlbums,
      SearchCategory.artist => _hasMoreArtists,
      SearchCategory.all => false,
    };
    if (!hasMore) return;

    setState(() => _loadingMore = true);
    try {
      if (category == SearchCategory.song) {
        final pageData = await _api.searchTrack(
          query: query,
          page: nextPage,
          size: 50,
        );
        if (!mounted || query != _query.trim() || category != _category) return;
        final songs = pageData.list.map((track) {
          final entity = _trackService.trackToSongEntity(track);
          final streamUrl =
              '${_api.baseUrl}/music/api/v1/track/stream?guid=${entity.id}';
          return entity.copyWith(uri: streamUrl);
        }).toList();
        setState(() {
          _songs.addAll(songs);
          _songPage = nextPage;
          _songTotal = songs.isEmpty ? _songs.length : pageData.total;
          _loadingMore = false;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _onResultsScroll();
        });
      } else if (category == SearchCategory.album) {
        final pageData = await _api.searchAlbum(
          query: query,
          page: nextPage,
          size: 24,
        );
        if (!mounted || query != _query.trim() || category != _category) return;
        setState(() {
          _albums.addAll(pageData.list);
          _albumPage = nextPage;
          _albumTotal = pageData.list.isEmpty ? _albums.length : pageData.total;
          _loadingMore = false;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _onResultsScroll();
        });
      } else if (category == SearchCategory.artist) {
        final pageData = await _api.searchArtist(
          query: query,
          page: nextPage,
          size: 24,
        );
        if (!mounted || query != _query.trim() || category != _category) return;
        setState(() {
          _artists.addAll(pageData.list);
          _artistPage = nextPage;
          _artistTotal = pageData.list.isEmpty
              ? _artists.length
              : pageData.total;
          _loadingMore = false;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _onResultsScroll();
        });
      }
    } catch (e, stack) {
      if (!mounted || query != _query.trim() || category != _category) return;
      debugPrint('[SearchPage] load more failed: $e\n$stack');
      setState(() => _loadingMore = false);
    }
  }

  void _openCategory(SearchCategory category) {
    setState(() {
      _category = category;
      _loadingMore = false;
    });
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _onResultsScroll();
    });
  }

  bool _hasResults() =>
      _songs.isNotEmpty || _albums.isNotEmpty || _artists.isNotEmpty;

  /// 拉取「已加载页之后」的第 [page] 页搜索结果（供填充播放使用）。
  /// 当前 _songs 已是第 1 页，填充从第 2 页起。
  Future<List<SongEntity>> _fetchSearchPage(int page, String query) async {
    final pageData = await _api.searchTrack(
      query: query,
      page: page + 1,
      size: 50,
    );
    return pageData.list.map((t) {
      final entity = _trackService.trackToSongEntity(t);
      final streamUrl =
          '${_api.baseUrl}/music/api/v1/track/stream?guid=${entity.id}';
      return entity.copyWith(uri: streamUrl);
    }).toList();
  }

  /// 播放搜索结果：首屏 50 首不足队列上限时，自动分页拉取更多搜索结果填充。
  void _playSong(int index) {
    if (_songs.isEmpty) return;
    final query = _query.trim();
    _player.playQueueFilledToLimit(
      _songs,
      index,
      fetchMore: (page) => _fetchSearchPage(page, query),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    const topBarHeight = 48.0;

    return AppPageScaffold(
      extendBodyBehindAppBar: true,
      resizeToAvoidBottomInset: false,
      keepBottomOverlayFixed: true,
      ignoreKeyboardInsets: true,
      // 搜索页为沉浸式搜索体验，屏蔽底部迷你播放器（含平板/TV/Windows 外壳）。
      showMiniPlayer: false,
      appBar: AppTopBar(
        title: '搜索',
        backgroundColor: Colors.transparent,
        elevation: 0,
        showBackButton: true,
      ),
      body: Builder(
        builder: (context) {
          final hyper = SettingsScope.of(context) != null;
          return Padding(
            padding: EdgeInsets.only(top: hyper ? 8 : topBarHeight),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (hyper) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Theme(
                      data: theme.copyWith(
                        inputDecorationTheme: const InputDecorationThemeData(
                          filled: false,
                        ),
                      ),
                      child: mx.MiuixInputField(
                        query: _query,
                        label: '搜索歌曲、专辑或歌手',
                        expanded: _expanded,
                        focusNode: _focus,
                        onExpandedChange: (v) => setState(() => _expanded = v),
                        onQueryChange: _scheduleSearch,
                        onSearch: (_) => _runSearch(),
                      ),
                    ),
                  ),
                ] else ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 4,
                    ),
                    child: TextField(
                      controller: _controller,
                      // 进入搜索页自动聚焦，可直接输入。
                      autofocus: true,
                      onChanged: _scheduleSearch,
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: '搜索',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: _query.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.clear),
                                onPressed: () {
                                  _controller.clear();
                                  _scheduleSearch('');
                                },
                              ),
                        filled: true,
                        fillColor: theme.appPanelColor,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        border: const OutlineInputBorder(
                          borderRadius: BorderRadius.all(Radius.circular(20)),
                          borderSide: BorderSide.none,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: const BorderRadius.all(
                            Radius.circular(20),
                          ),
                          borderSide: BorderSide(
                            color: theme.colorScheme.outlineVariant.withValues(
                              alpha: 0.6,
                            ),
                            width: 1,
                          ),
                        ),
                      ),
                      onSubmitted: (_) => _runSearch(),
                    ),
                  ),
                ],
                AppSettingDropdown<SearchCategory>(
                  title: '搜索范围',
                  items: const {
                    SearchCategory.all: '全部',
                    SearchCategory.song: '歌曲',
                    SearchCategory.album: '专辑',
                    SearchCategory.artist: '歌手',
                  },
                  value: _category,
                  onChanged: _openCategory,
                ),
                Expanded(child: _buildResults(theme, isDark)),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildResults(ThemeData theme, bool isDark) {
    final listCoverCacheSize = coverMemoryCacheDimensionOf(context, 48);
    final q = _query.trim();

    if (q.isEmpty) {
      return Center(
        child: Text(
          '请输入关键字进行搜索',
          style: TextStyle(
            color: isDark
                ? Colors.white70
                : const Color.fromARGB(255, 110, 110, 110),
          ),
        ),
      );
    }

    if (_searching) {
      return const Center(child: CircularProgressIndicator());
    }

    if (!_hasResults()) {
      return Center(
        child: Text(
          '没有匹配的结果',
          style: TextStyle(
            color: isDark
                ? Colors.white70
                : const Color.fromARGB(255, 110, 110, 110),
          ),
        ),
      );
    }

    return ListView(
      controller: _scrollController,
      padding: EdgeInsets.only(
        top: 4,
        bottom: AppPageScaffold.scrollableBottomPadding(
          context,
          showMiniPlayer: false,
        ),
      ),
      children: [
        // 歌曲结果
        if (_songs.isNotEmpty &&
            (_category == SearchCategory.all ||
                _category == SearchCategory.song))
          _SectionCard(
            title: '歌曲',
            child: Column(
              children: [
                ...(_category == SearchCategory.all
                        ? _songs.take(5).toList()
                        : _songs)
                    .asMap()
                    .entries
                    .map((entry) {
                      final i = entry.key;
                      final song = entry.value;
                      void showSongDetail() {
                        showModalBottomSheet<void>(
                          context: context,
                          backgroundColor: Colors.transparent,
                          isScrollControlled: true,
                          builder: (_) => SongDetailSheet(
                            song: song,
                            onUpdated: (_) => _runSearch(),
                          ),
                        );
                      }

                      return TvContextMenuAction(
                        onInvoke: showSongDetail,
                        child: ListTile(
                          leading: ArtworkWidget(
                            song: song,
                            size: 48,
                            borderRadius: 6,
                          ),
                          title: Text(
                            song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            _artistNames(song.artist),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => _playSong(i),
                          onLongPress: showSongDetail,
                        ),
                      );
                    })
                    .toList(),
                if (_category == SearchCategory.all && _songTotal > 5)
                  _viewMoreButton('查看更多歌曲', SearchCategory.song),
                if (_category == SearchCategory.song && _loadingMore)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(child: CircularProgressIndicator()),
                  ),
              ],
            ),
          ),

        // 专辑结果
        if (_albums.isNotEmpty &&
            (_category == SearchCategory.all ||
                _category == SearchCategory.album))
          _SectionCard(
            title: '专辑',
            child: Column(
              children: [
                ...(_category == SearchCategory.all ? _albums.take(5) : _albums)
                    .map((album) {
                      final coverUrl =
                          album.coverId != null && album.coverId!.isNotEmpty
                          ? _api.coverUrl(
                              album.coverId!,
                              size: FeiNiuApiClient.coverRequestSize,
                              updatedAt: album.updatedAt,
                            )
                          : null;
                      return ListTile(
                        leading: coverUrl != null
                            ? ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: CachedNetworkImage(
                                  imageUrl: coverUrl,
                                  httpHeaders:
                                      FeiNiuApiClient.imageAuthHeaders(),
                                  width: 48,
                                  height: 48,
                                  memCacheWidth: listCoverCacheSize,
                                  memCacheHeight: listCoverCacheSize,
                                  fit: BoxFit.cover,
                                  fadeInDuration: Duration.zero,
                                  fadeOutDuration: Duration.zero,
                                  useOldImageOnUrlChange: true,
                                  errorWidget: (_, _, _) =>
                                      _albumPlaceholder(theme),
                                ),
                              )
                            : _albumPlaceholder(theme),
                        title: Text(
                          album.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: album.trackCount != null
                            ? Text('${album.trackCount} 首')
                            : null,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => AlbumDetailPage(
                              albumName: album.name,
                              albumGuid: album.guid.isNotEmpty
                                  ? album.guid
                                  : null,
                            ),
                          ),
                        ),
                      );
                    })
                    .toList(),
                if (_category == SearchCategory.all && _albumTotal > 5)
                  _viewMoreButton('查看更多专辑', SearchCategory.album),
                if (_category == SearchCategory.album && _loadingMore)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(child: CircularProgressIndicator()),
                  ),
              ],
            ),
          ),

        // 歌手结果
        if (_artists.isNotEmpty &&
            (_category == SearchCategory.all ||
                _category == SearchCategory.artist))
          _SectionCard(
            title: '歌手',
            child: Column(
              children: [
                ...(_category == SearchCategory.all
                        ? _artists.take(5)
                        : _artists)
                    .map((artist) {
                      final coverUrl =
                          artist.coverId != null && artist.coverId!.isNotEmpty
                          ? _api.coverUrl(
                              artist.coverId!,
                              size: FeiNiuApiClient.coverRequestSize,
                              updatedAt: artist.updatedAt,
                            )
                          : null;
                      return ListTile(
                        leading: coverUrl != null
                            ? ClipOval(
                                child: CachedNetworkImage(
                                  imageUrl: coverUrl,
                                  httpHeaders:
                                      FeiNiuApiClient.imageAuthHeaders(),
                                  width: 48,
                                  height: 48,
                                  memCacheWidth: listCoverCacheSize,
                                  memCacheHeight: listCoverCacheSize,
                                  fit: BoxFit.cover,
                                  fadeInDuration: Duration.zero,
                                  fadeOutDuration: Duration.zero,
                                  useOldImageOnUrlChange: true,
                                  placeholder: (_, _) => CircleAvatar(
                                    radius: 24,
                                    child: Text(
                                      artist.name.isNotEmpty
                                          ? artist.name.characters.first
                                          : '?',
                                    ),
                                  ),
                                  errorWidget: (_, _, _) => CircleAvatar(
                                    radius: 24,
                                    child: Text(
                                      artist.name.isNotEmpty
                                          ? artist.name.characters.first
                                          : '?',
                                    ),
                                  ),
                                ),
                              )
                            : CircleAvatar(
                                radius: 24,
                                child: Text(
                                  artist.name.isNotEmpty
                                      ? artist.name.characters.first
                                      : '?',
                                ),
                              ),
                        title: Text(
                          artist.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: artist.trackCount != null
                            ? Text('${artist.trackCount} 首')
                            : null,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => ArtistDetailPage(
                              artistName: artist.name,
                              artistGuid: artist.guid,
                            ),
                          ),
                        ),
                      );
                    })
                    .toList(),
                if (_category == SearchCategory.all && _artistTotal > 5)
                  _viewMoreButton('查看更多歌手', SearchCategory.artist),
                if (_category == SearchCategory.artist && _loadingMore)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(child: CircularProgressIndicator()),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _viewMoreButton(String label, SearchCategory category) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Center(
        child: TextButton(
          onPressed: () => _openCategory(category),
          child: Text(label),
        ),
      ),
    );
  }

  String _artistNames(String artistJson) {
    try {
      final list = jsonDecode(artistJson) as List<dynamic>;
      return list
          .map((e) => (e as Map<String, dynamic>)['name'] as String? ?? '')
          .where((n) => n.isNotEmpty)
          .join(' / ');
    } catch (_) {
      return artistJson;
    }
  }

  Widget _albumPlaceholder(ThemeData theme) {
    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Icon(
        Icons.album_rounded,
        color: theme.colorScheme.primary.withValues(alpha: 0.4),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final Widget child;
  const _SectionCard({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}
