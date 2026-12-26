import 'dart:async';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_displaymode/flutter_displaymode.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app.dart';
import 'app/build_flavor.dart';
import 'app/services/audio/stream_cache_service.dart';
import 'app/services/android_platform_service.dart';
import 'app/services/backup/backup_service.dart';
import 'app/services/debug_log_service.dart';
import 'app/services/desktop_tray_service.dart';
import 'app/services/fn_auto_reconnect_service.dart';
import 'app/services/island_lyric_service.dart';
import 'app/services/floating_lyrics_service.dart';
import 'app/services/macos_status_bar_service.dart';
import 'app/services/macos_app_exit_service.dart';
import 'app/services/player/media_kit_bootstrap.dart';
import 'app/services/player_service.dart';
import 'app/services/desktop_lyrics_service.dart';
import 'app/services/macos_window_background_service.dart';
import 'app/services/media_notification_service.dart';
import 'app/services/network_connection_service.dart';
import 'app/services/portable_storage_service.dart';
import 'app/services/tv_detection.dart';
import 'app/services/track_change_overlay_service.dart';
import 'app/services/feiniu/account_store.dart';
import 'app/services/feiniu/api_client.dart';
import 'app/services/feiniu/auth_service.dart';
import 'app/services/feiniu/fn_connection_probe_service.dart';
import 'app/services/feiniu/fn_models.dart';
import 'app/services/song_match/match_source_state.dart';
import 'app/state/settings_island_lyric.dart';
import 'app/state/settings_lyric_companion.dart';
import 'app/state/settings_match.dart';
import 'app/state/settings_state.dart';
import 'app/state/settings_style.dart';
import 'pages/player/desktop_lyrics_window.dart';
import 'tv_lite/tv_lite_app.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (DesktopLyricsService.supported) {
    final windowController = await WindowController.fromCurrentEngine();
    if (DesktopLyricsService.isDesktopLyricsWindow(
      windowController.arguments,
    )) {
      await runDesktopLyricsWindow(windowController);
      return;
    }
  }
  // 在一切之前安装进程级 SSL 拦截钩子
  // 此钩子覆盖进程内所有 HttpClient（Dio、CachedNetworkImage/flutter_cache_manager 等共用），
  // 使 SSL 忽略开关全局生效，无需逐处配置。
  if (HttpOverrides.current == null) {
    HttpOverrides.global = _SslOverride();
  }

  // 便携模式：Windows 下把数据目录重定向到 exe 旁 `feiniumusic_data/`。
  // 必须在任何 SharedPreferences / path_provider 读取之前替换全局实例，
  // 否则 prefs/数据库/缓存会落回系统 %APPDATA%。
  AppPortableStorage.overridePathProviderForPortable();
  // 初始化 media_kit（加载 libmpv 原生库）。必须在任何 Player() 构造前调用；
  // 放在认证恢复之前，不依赖网络/账号状态。Android 推迟到读取流畅模式之后：
  // 流畅模式下不在启动时加载，由 MediaKitEngine 首次创建 Player 前补上。
  if (!Platform.isAndroid) MediaKitBootstrap.ensureInitialized();
  await DebugLogService.instance.ensureLoaded();
  // 精简版的掉帧/内存采样写入调试日志，默认开启以便扫码查看。
  if (kTvLite && !DebugLogService.instance.enabled.value) {
    await DebugLogService.instance.setEnabled(true);
  }
  unawaited(_recordLastExitReport());
  // Linux 也由原生在退出前等待播放器释放，见 linux/runner/my_application.cc。
  if (Platform.isMacOS || Platform.isLinux) {
    await MacosAppExitService(
      prepareForExit: () => PlayerService.instance.prepareForExit(),
    ).init();
  }
  // 全局异常捕获：release 下 Flutter 默认只输出无信息的
  // “Another exception was thrown: Instance of 'DiagnosticsProperty<void>'”
  // 级联产物，真异常（含堆栈）被吞，无法定位闪退根因。这里把首条异常
  // + 堆栈写入调试日志（设置→版本信息→导出日志可见），同时转发给原 handler。
  final originalFlutterError = FlutterError.onError;
  FlutterError.onError = (FlutterErrorDetails details) {
    DebugLogService.instance.add(
      '[FlutterError] ${details.exceptionAsString()}\n'
      '${details.stack ?? ''}',
    );
    originalFlutterError?.call(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    DebugLogService.instance.add('[PlatformDispatcher] $error\n$stack');
    // 返回 false：仅记录，不拦截默认崩溃处理（避免掩盖真正的进程级错误）
    return false;
  };
  // TV 检测必须在 runApp 前完成，避免首帧后再切换布局造成闪变。
  // TV 面板固定 60Hz，强制高刷无意义甚至闪烁，因此高刷调用跳过 TV。
  await TvDetection.ensureLoaded();
  final isTvDevice = TvDetection.result.value;
  // 流畅模式（低内存 Android 自动开启）须在高刷、media_kit 与各视觉设置之前
  // 确定：它决定是否跳过这些高负载项。
  await AppPerformanceSettings.ensureLoaded();
  // 精简版没有外观设置页，始终按流畅模式运行（不写入持久化设置）。
  if (kTvLite) AppPerformanceSettings.streamlinedMode.value = true;
  final imageCache = PaintingBinding.instance.imageCache;
  AppPerformanceSettings.applyImageCacheLimits(imageCache);
  AppPerformanceSettings.streamlinedMode.addListener(
    () => AppPerformanceSettings.applyImageCacheLimits(imageCache),
  );
  final streamlined = AppPerformanceSettings.streamlinedMode.value;
  if (streamlined) {
    DebugLogService.instance.add(
      '[Performance] 流畅模式已开启 ${AppPerformanceSettings.profile}',
    );
  }
  if (Platform.isAndroid && !streamlined) {
    MediaKitBootstrap.ensureInitialized();
  }
  // flutter_displaymode 仅 Android 实现；Windows/桌面端跳过（无高刷概念）。
  // 流畅模式跳过：低端设备切到高刷显示模式只会加重负载。
  if (!isTvDevice && Platform.isAndroid && !streamlined) {
    await FlutterDisplayMode.setHighRefreshRate();
  }
  // 先加载设置：确保持久化的「TV 模式」手动开关已就位，再合并检测结果。
  // 必须放在 syncTvMode() 之前，否则重启后已开启的开关读不进来，
  // tvMode 会被算成 false（设置不丢失，但布局不会切到 TV）。
  await AppLayoutSettings.ensureLoaded();
  // 合并自动检测 + 设置页手动强制开关，写入 tvMode。
  TvDetectionAutoValue.value = isTvDevice || kTvLite;
  AppLayoutSettings.syncTvMode();
  // 按设备类型锁定方向：TV 恒横屏；平板（或手动平板模式）四方向自由旋转；
  // 手机锁竖屏。运行中开关切换由 app.dart 的 _TvOrientationSync 负责再应用。
  // 不能 await：系统或桌面先绑定媒体服务时，audio_service 会在 Activity
  // 出现前启动引擎执行 main()，此时 flutter/platform 通道不回复，await 会让
  // 启动永久卡住（投影首次打开黑屏）。
  unawaited(
    SystemChrome.setPreferredOrientations(
      AppLayoutSettings.orientationsForDevice(
        isTv: AppLayoutSettings.tvMode.value,
        shortestSide: AppLayoutSettings.currentShortestSide(),
        manualTabletMode: AppLayoutSettings.tabletMode.value,
      ),
    ),
  );
  // 必须先恢复认证信息（token / 服务器地址）再初始化播放相关服务：
  // MediaNotificationService.init() 会实例化 PlayerService，其启动恢复流程
  // （含「进入应用自动播放」）依赖 FeiNiuApiClient.baseUrl 已就绪，
  // 否则流地址解析失败，自动播放会被静默吞掉。
  //
  // 首次启动引导标记必须在 MediaNotificationService.init() 之前预加载：
  // isFirstLaunchSession 需在 PlayerService 启动恢复（_restorePlaybackState
  // 读 shouldAutoPlayOnAppLaunch）之前确定，否则首次启动引导页勾选的
  // 「进入应用自动播放」可能在本次启动就被自动播放（应等下次启动生效）。
  await AppOnboardingSettings.ensureLoaded();
  // 转码设置须在 PlayerService（MediaNotificationService.init）之前加载：
  // 启动恢复自动播放时 _sourceForSong 会同步读转码开关，未加载会读到默认关。
  await AppTranscodeSettings.ensureLoaded();
  // 播放器构建队列前获取当前网络类型，使「Wi-Fi 下直连」首次播放即可生效；
  // 后续网络切换由服务持续监听。
  await NetworkConnectionService.instance.init();
  // 便携模式·换机检测：数据目录跟随 exe，若文件夹被拷到另一台电脑运行，
  // 自动清空本机 NAS 密码/token/安全码（保留服务器地址与用户名），
  // 避免把本机凭据带到别的机器。须在 AuthService.init（恢复会话）之前执行。
  await AppPortableStorage.checkMachineOwner();
  await AuthService.instance.init();
  // Android：MediaSession / 通知栏 / Android Auto。
  // iOS/macOS：MPNowPlayingInfoCenter / MPRemoteCommandCenter（锁屏/控制中心“正在播放”）。
  //
  // 不 await 阻塞首帧：audio_service 在 Android Auto 场景（后台引擎/系统先绑定
  // MediaBrowserService）存在 configure 竞态，AudioService.init 可能长时间挂起。
  // 若在这里阻塞，手机端会永久卡在启动界面、车机端 getChildren 无响应转圈。
  // 内部已带超时 + 重试（见 _initHandler），此处放行让 runApp 立即渲染；
  // 首次播放的 _initListener 兜底仍会在需要时强制补齐 handler。
  if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS) {
    unawaited(
      MediaNotificationService.init().timeout(
        const Duration(seconds: 20),
        onTimeout: () {
          debugPrint('[MediaNotification] init timeout in main(), continuing');
        },
      ),
    );
  }
  // macOS 菜单栏（状态栏）播放状态指示器：在 macOS 原生 NSStatusItem 里
  // 显示当前歌曲与播放/暂停/上下首控制，仅 macOS 平台启用。
  if (Platform.isMacOS) {
    await MacosStatusBarService.init();
    // 窗口背景同步：把主题背景色推给原生 FlutterView，覆盖引擎默认黑底，
    // 消除滚动/切页时合成间隙露黑底的整窗闪烁。
    await MacosWindowBackgroundService.init();
  }
  // 桌面歌词使用 Flutter 第二窗口，macOS / Windows / Linux 共用渲染和样式。
  if (DesktopLyricsService.supported) {
    await DesktopLyricsService.init();
  }
  // 切歌通知监听：PlayerService 已构造（MediaNotificationService.init 内），
  // AppLayoutSettings 已在上面 ensureLoaded，可安全订阅 currentSong。
  // AppThemeSettings 需先 ensureLoaded：TrackChangeOverlayService 在切歌时
  // 用主题设置计算悬浮窗卡片配色（computeCardColors），若未加载会读到默认值。
  await AppThemeSettings.ensureLoaded();
  await SettingsStyle.ensureLoaded();
  // 切歌悬浮窗/灵动岛歌词均为 Android 系统级通知（SYSTEM_ALERT_WINDOW /
  // HyperOS 焦点通知），桌面端无对应实现，跳过启动避免无谓构造 PlayerService。
  if (Platform.isAndroid && !kTvLite) {
    TrackChangeOverlayService.start();
  }
  // 通知歌词灵动岛监听：依赖 PlayerService 与 LyricsService 已就绪。
  // 设置懒加载（IslandLyricSettings.ensureLoaded）由设置页与 start 内部处理，
  // 默认关闭不打扰。
  await IslandLyricSettings.ensureLoaded();
  if (Platform.isAndroid && !kTvLite) {
    IslandLyricService.start();
  }
  // Android 系统级悬浮歌词：独立于桌面歌词与通知歌词。
  if (Platform.isAndroid && !kTvLite) {
    FloatingLyricsService.start();
  }
  // 数据源匹配设置 + 服务端增强（FnMusicEnhance）设置：启动时加载。
  await MatchSettings.ensureLoaded();
  await MatchSourceState.instance.ensureLoaded();
  // 后台刷新可用平台（不阻塞启动）：首次运行拉取列表并默认全启用，
  // 后续启动读缓存；后端不可达时静默保留缓存。
  unawaited(() async {
    try {
      await MatchSourceState.instance.refresh();
    } catch (_) {
      // 后端不可达：保留缓存，不阻塞启动
    }
  }());
  await LyricCompanionSettings.ensureLoaded();
  await AppBackgroundSettings.ensureLoaded();
  await AppFnConnectionSettings.ensureLoaded();
  // 已保存账号列表初始化：迁移/校正当前账号，并注册 401 token 同步回调。
  // 需在 AuthService.init（恢复激活槽位）与 AppFnConnectionSettings.ensureLoaded
  // （读取安全码/FNID）之后执行。
  await AccountStore.instance.init();
  await PlayerStyleSettings.ensureLoaded();
  await DesktopMiniPlayerSettings.ensureLoaded();
  await AppLaunchNavigationSettings.ensureLoaded();
  // DLNA 投屏设置（播放页投屏按钮据此显示/隐藏）
  await DlnaCastSettings.ensureLoaded();
  // 桌面端「关闭按钮隐藏到托盘」（Windows/macOS/Linux 共用，默认开启）
  await CloseToTraySettings.ensureLoaded();
  // Windows / Linux 系统托盘；macOS 保留原生状态栏实现。
  if (DesktopTrayService.supported) {
    await DesktopTrayService.init();
  }
  // 初始化自动重连服务（监听网络变化 + API 失败）
  FnAutoReconnectService.instance.init();
  // 启动时不要把持久化的上次线路当作本次已连接线路；后台预热成功后再恢复状态。
  if (AuthService.instance.isLoggedIn.value &&
      (AppFnConnectionSettings.lastFnId ?? '').isNotEmpty &&
      AppFnConnectionSettings.cachedConnection != null) {
    AppFnConnectionSettings.serverConnected.value = false;
  }
  // 迁移歌曲缓存到系统标准缓存目录后，启动时顺手清理旧版 app-support 目录中的
  // 缓存（仅首次运行执行一次，见 StreamCacheService.cleanupLegacyDirOnce）。
  unawaited(StreamCacheService.instance.cleanupLegacyDirOnce());
  // 自动备份：每天首次打开 App 时静默备份到已配置的 WebDAV 目标。
  // fire-and-forget，失败不阻塞启动。
  if (!kTvLite) unawaited(BackupService.instance.maybeAutoBackupOnLaunch());
  // 精简版只构建自己的界面，跳过液体玻璃 shader 预热与整套手机版外壳。
  if (kTvLite) {
    runApp(const TvLiteApp());
  } else {
    await _runFullApp();
  }
  // Fire-and-forget warm-ups that run in parallel with the first frame so
  // per-page initState calls don't have to pay for these cold starts:
  //   - SharedPreferences.getInstance() reads its backing file once, then
  //     serves subsequent callers from the in-memory instance.
  SharedPreferences.getInstance();
  // 后台连接预热：静默验证缓存连接的可用性，不可用时自动回退完整探测
  // 不阻塞首页渲染，首页首次请求走已有连接，预热找到更好的 URL 会无缝切换。
  _warmupConnection();
}

Future<void> _runFullApp() async {
  runApp(const FeiNiuMusicApp());
}

/// 进程级 SSL 证书校验覆盖
///
/// 通过 [HttpOverrides.global] 安装，拦截进程内所有 [HttpClient]，
/// 覆盖 Dio、CachedNetworkImage / flutter_cache_manager 等所有基于 [HttpClient] 的请求。
///
/// [badCertificateCallback] 实时读取 [AppFnConnectionSettings.shouldBypassSslForHost]：
/// IP 字面量直连（IPv4/IPv6）恒放行自签名证书；域名连接按「忽略 SSL」开关。
/// 开关动态度生效，无需重启 APP。
class _SslOverride extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    client.badCertificateCallback = (_, host, _) {
      // 实时读取：IP 直连恒放行，域名按用户开关
      return AppFnConnectionSettings.shouldBypassSslForHost(host);
    };
    // 浏览器 UA：网易云等平台 CDN 拒绝 Dart/Dio 默认 UA（HTTP 403），
    // 全局覆盖使封面加载（CachedNetworkImage/NetworkImage/Dio）统一带浏览器 UA。
    client.userAgent = _browserUserAgent;
    return client;
  }
}

/// 浏览器 User-Agent（外部平台封面/CDN 用）。
const String _browserUserAgent =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

/// 后台连接预热——不阻塞首页渲染，静默验证缓存连接的可用性
void _warmupConnection() {
  final fnId = AppFnConnectionSettings.lastFnId;
  if (fnId == null || fnId.isEmpty) {
    _warmupDirectIpConnection();
    return;
  }

  final cache = AppFnConnectionSettings.cachedConnection;
  if (cache == null) return;

  String? lastUpgradeUrl;

  // 缓存命中后 P2P 在后台独立探测；成功时必须有回调应用新线路，
  // 否则启动预热只会验证缓存，P2P 即使建连成功也无法切换当前 API。
  Future<void> applyUpgradeRoute(ConnectionProbeResult route) async {
    final currentBase = FeiNiuApiClient.instance.baseUrl;
    if (AppFnConnectionSettings.lastFnId != fnId ||
        (currentBase != cache.url && currentBase != lastUpgradeUrl)) {
      return;
    }
    bool shouldApply() =>
        AppFnConnectionSettings.lastFnId == fnId &&
        (FeiNiuApiClient.instance.baseUrl == currentBase ||
            FeiNiuApiClient.instance.baseUrl == route.serverUrl);

    await AppFnConnectionSettings.saveProbeResult(
      fnId: fnId,
      url: route.serverUrl,
      method: route.probeMethod,
      isRelay: route.isRelay,
      isP2p: route.isP2p,
      fallbackUrl: route.fallbackUrl,
      fallbackIsRelay: route.fallbackIsRelay,
      shouldApply: shouldApply,
    );
    if (!shouldApply()) return;
    if (FeiNiuApiClient.instance.baseUrl != route.serverUrl) {
      await FeiNiuApiClient.instance.setBaseUrl(route.serverUrl);
    }
    if (!shouldApply()) return;
    FeiNiuApiClient.instance.setRelayMode(route.isRelay);
    final prefs = await SharedPreferences.getInstance();
    if (!shouldApply()) return;
    await prefs.setBool(
      'feiniu_relay_mode',
      route.isP2p ? route.fallbackIsRelay : route.isRelay,
    );
    if (!shouldApply()) return;
    lastUpgradeUrl = route.serverUrl;
    await AccountStore.instance.syncActiveAccountConnection(
      shouldApply: shouldApply,
    );
    debugPrint(
      '[FnProbe] 启动预热后台线路已升级: url=${route.serverUrl}, p2p=${route.isP2p}',
    );
  }

  // fire-and-forget：不 await，不抛异常到顶层
  FnConnectionProbeService.instance
      .probeSmart(
        cachedUrl: cache.url,
        cachedIsRelay: cache.isRelay,
        fnId: fnId,
        onRouteSelected: (route) async {
          if (route.serverUrl == cache.url) return;
          await applyUpgradeRoute(route);
        },
        onUpgradeRouteSelected: applyUpgradeRoute,
      )
      .then((result) async {
        // 缓存验证成功且 URL 没变：线路已通过探测，无需切换；
        // 但探测不等于 API 连接确认，成功状态由 API 响应监听器更新。
        if (result.serverUrl == cache.url ||
            lastUpgradeUrl == result.serverUrl) return;

        // 缓存失效且探测到了新 URL → 静默更新
        await AppFnConnectionSettings.saveProbeResult(
          fnId: fnId,
          url: result.serverUrl,
          method: result.probeMethod,
          isRelay: result.isRelay,
        );
        final currentBase = FeiNiuApiClient.instance.baseUrl;
        if (currentBase != result.serverUrl) {
          await FeiNiuApiClient.instance.setBaseUrl(result.serverUrl);
        }
        FeiNiuApiClient.instance.setRelayMode(result.isRelay);
        // 把探测得到的连接信息回写当前账号，保持账号列表与连接一致
        await AccountStore.instance.syncActiveAccountConnection();
      })
      .catchError((_) {
        // 后台预热失败不报错：标记服务器不可达让横幅显示，
        // 并立即触发自动重连（失败后保持周期重试直到恢复）
        FnAutoReconnectService.instance.onConnectionLost(reason: '启动预热连接失败');
      });
}

/// 直连 IP（非 FNID）连接的启动预热。
///
/// FNID 连接由 [_warmupConnection] 走完整探测；直连 IP 没有 FNID，启动时直接
/// 恢复持久化的 baseUrl，且 [FnAutoReconnectService] 只对 FNID 自动重连——
/// 一旦服务器开启「HTTP 强制跳转 HTTPS」，持久化的 HTTP 地址会一直停在 HTTP：
/// 封面/音频因重定向丢 Cookie 全部加载失败。
///
/// 这里对非 HTTPS 的直连 baseUrl 做一次轻量探测：服务器 302 强制跳 HTTPS 时
/// 把**内存中的活动连接**升级为 HTTPS（账号仍存用户填写的地址，HTTP/HTTPS
/// 各自独立，见 [FnConnectionProbeService.upgradeLiveConnectionToHttpsIfRedirects]）。
void _warmupDirectIpConnection() {
  // fire-and-forget：不 await，不抛异常到顶层
  unawaited(
    FnConnectionProbeService.instance.upgradeLiveConnectionToHttpsIfRedirects(),
  );
}

/// 上次进程异常退出（闪退/被系统结束）时，把原生侧记录的原因写入调试日志，
/// 并自动开启调试日志，方便用户在「版本信息」页复制给开发者。
Future<void> _recordLastExitReport() async {
  final report = await AndroidPlatformService.instance.takeLastExitReport();
  if (report == null || report.trim().isEmpty) return;
  final logs = DebugLogService.instance;
  if (!logs.enabled.value) await logs.setEnabled(true);
  logs.add('[上次异常退出]\n$report');
}
