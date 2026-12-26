import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../components/common/app_primary_button.dart';
import '../../app/services/external_url_service.dart';
import '../../app/services/fn_auto_reconnect_service.dart';
import '../../app/services/feiniu/api_client.dart';
import '../../app/services/feiniu/fn_connection_probe_service.dart';
import '../../app/services/feiniu/fn_models.dart';
import '../../app/services/p2p/p2p_connect_service.dart';
import '../../app/services/p2p/p2p_runtime.dart';
import '../../app/state/settings_fn_state.dart';
import '../../components/index.dart';

/// FN Connect 连接设置页
///
/// 展示当前连接详情、连接偏好、以及本次 FNID 返回的所有候选链路及其状态，
/// 允许用户手动选中任意可用链路进行切换。
class FnConnectSettingsPage extends StatefulWidget {
  const FnConnectSettingsPage({super.key});

  @override
  State<FnConnectSettingsPage> createState() => _FnConnectSettingsPageState();
}

class _FnConnectSettingsPageState extends State<FnConnectSettingsPage> {
  bool _probing = false;
  bool _probingP2p = false;
  Timer? _p2pStatusTimer;

  /// 已展开不可用连接的分组
  final Set<ProbeCandidateGroup> _expandedUnreachableGroups = {};

  @override
  void initState() {
    super.initState();
    _p2pStatusTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      final state = P2pConnectService.instance.state.value;
      if (const {'connecting', 'connected', 'reconnecting'}.contains(state)) {
        unawaited(
          P2pConnectService.instance.refreshStatus().then<void>((_) {}),
        );
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(
          P2pConnectService.instance.refreshStatus().then<void>((_) {}),
        );
        _startFullProbe();
      }
    });
  }

  @override
  void dispose() {
    _p2pStatusTimer?.cancel();
    // P2P 是 FN Connect 页面级诊断连接：页面打开期间保留，离开页面时统一释放。
    FnConnectionProbeService.instance.cancel();
    unawaited(P2pConnectService.instance.stop(preserveDiagnostics: true));
    super.dispose();
  }

  /// 执行全量探测
  Future<void> _startFullProbe({
    List<ProbeCandidateGroup>? overrideOrder,
    bool forceDisabledGroups = false,
    bool forceP2p = false,
    bool manualP2p = false,
  }) async {
    if (manualP2p ? _probingP2p : _probing) return;
    setState(() {
      if (manualP2p) {
        _probingP2p = true;
      } else {
        _probing = true;
      }
    });

    final autoReconnect = FnAutoReconnectService.instance;
    autoReconnect.beginForegroundProbe();
    FnConnectionProbeService.instance.cancel();
    if (!manualP2p) {
      final existing = AppFnConnectionSettings.currentCandidateResults.value ??
          <ProbeCandidateResult>[];
      AppFnConnectionSettings.currentCandidateResults.value =
          overrideOrder == null
              ? <ProbeCandidateResult>[]
              : existing
                  .where((candidate) => !overrideOrder.contains(candidate.group))
                  .toList();
    }
    try {
      await AppFnConnectionSettings.ensureLoaded();
      if (!mounted) return;
      while (FnConnectionProbeService.instance.isProbing.value) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        if (!mounted) return;
      }
      final fnId = AppFnConnectionSettings.lastFnId;
      if (fnId == null || fnId.isEmpty) {
        AppToast.show(
          context,
          '没有可用的 FNID，请先使用 FNID 登录',
          type: ToastType.error,
        );
        return;
      }
      final result = await FnConnectionProbeService.instance.probeAllCandidates(
        fnId: fnId,
        order: overrideOrder,
        forceDisabledGroups: forceDisabledGroups,
        forceP2p: forceP2p,
        manual: true,
        preserveP2pConnection: true,
        onCandidateCompleted: (candidate) {
          if (!mounted) return;
          final current =
              AppFnConnectionSettings.currentCandidateResults.value ??
                  <ProbeCandidateResult>[];
          final next = [
            for (final item in current)
              if (item.address != candidate.address) item,
            candidate,
          ];
          AppFnConnectionSettings.currentCandidateResults.value = next;
        },
        onRouteSelected: (route) async {
          // 手动 P2P 按钮只验证并维持 P2P 隧道，不应抢占当前 IPv6/IPv4 业务线路。
          if (manualP2p || !mounted) return;
          await FeiNiuApiClient.instance.setBaseUrl(route.serverUrl);
          FeiNiuApiClient.instance.setRelayMode(route.isRelay);
          await AppFnConnectionSettings.saveProbeResult(
            fnId: fnId,
            url: route.serverUrl,
            method: route.probeMethod,
            isRelay: route.isRelay,
            isP2p: route.isP2p,
            fallbackUrl: route.fallbackUrl,
            fallbackIsRelay: route.fallbackIsRelay,
          );
        },
      );

      if (!mounted) return;

      final candidates = overrideOrder == null
          ? result.candidates
          : [
              for (final candidate
                  in AppFnConnectionSettings.currentCandidateResults.value ??
                      <ProbeCandidateResult>[])
                if (!overrideOrder.contains(candidate.group)) candidate,
              ...result.candidates,
            ];
      if (!manualP2p) {
        AppFnConnectionSettings.currentCandidateResults.value = candidates;
      }
      final currentAddress = FeiNiuApiClient.instance.baseUrl;
      final selected = selectProbeCandidateAfterTest(
        results: result.candidates,
        currentAddress: currentAddress,
      );
      if (selected != null && manualP2p) {
        // 手动 P2P 探测只建立页面级隧道，业务 API 继续使用原线路。
        AppToast.show(
          context,
          selected.group == ProbeCandidateGroup.p2p
              ? 'P2P 已建立，当前业务线路保持不变'
              : 'P2P 探测完成',
          type: ToastType.success,
        );
      } else if (selected != null) {
        // 最优候选可能已在探测过程中即时应用；此处补齐完整诊断结果，
        // 仅当地址确实不同才再次切换，避免重复重建 API 客户端。
        if (FeiNiuApiClient.instance.baseUrl != selected.address) {
          await FeiNiuApiClient.instance.setBaseUrl(selected.address);
          FeiNiuApiClient.instance.setRelayMode(selected.isRelay);
        }
        await AppFnConnectionSettings.saveProbeResult(
          fnId: fnId,
          url: selected.address,
          method: selected.description,
          candidateResults: manualP2p ? null : candidates,
          isRelay: selected.isRelay,
          isP2p: selected.group == ProbeCandidateGroup.p2p,
          fallbackUrl: result.firstSuccess?.fallbackUrl,
          fallbackIsRelay: result.firstSuccess?.fallbackIsRelay ?? false,
        );
        if (mounted) {
          AppToast.show(
            context,
            '已选择: ${selected.description}',
            type: ToastType.success,
          );
        }
      } else {
        if (mounted) {
          AppToast.show(context, '所有链路均无法连接', type: ToastType.error);
        }
      }
    } catch (e) {
      if (!mounted) return;
      AppToast.show(
        context,
        e.toString().replaceFirst('Exception: ', ''),
        type: ToastType.error,
      );
    } finally {
      autoReconnect.endForegroundProbe();
      if (mounted) {
        setState(() {
          if (manualP2p) {
            _probingP2p = false;
          } else {
            _probing = false;
          }
        });
      }
    }
  }

  /// 切换到指定候选地址
  Future<void> _switchToCandidate(ProbeCandidateResult candidate) async {
    final fnId = AppFnConnectionSettings.lastFnId;
    if (fnId == null || fnId.isEmpty) return;

    try {
      final isP2p = candidate.group == ProbeCandidateGroup.p2p;
      final address = isP2p
          ? await P2pConnectService.instance.connect(fnId, force: true)
          : candidate.address;
      await FeiNiuApiClient.instance.setBaseUrl(address);
      FeiNiuApiClient.instance.setRelayMode(candidate.isRelay);
      await AppFnConnectionSettings.saveProbeResult(
        fnId: fnId,
        url: address,
        method: candidate.description,
        isRelay: candidate.isRelay,
        isP2p: isP2p,
      );

      if (!mounted) return;
      AppToast.show(
        context,
        '已切换至: ${candidate.description}',
        type: ToastType.success,
      );
    } catch (e) {
      if (!mounted) return;
      AppToast.show(context, '切换失败: $e', type: ToastType.error);
    }
  }

  Future<void> _copyP2pLogs(List<P2pRuntimeEvent> events) async {
    final text = events.reversed
        .map(
          (event) =>
              '${event.localTimeText}  ${_p2pStageLabel(event.stage)}\n${_p2pEventMessage(event)}',
        )
        .join('\n\n');
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) AppToast.show(context, 'P2P 日志已复制');
  }

  Widget _buildP2pSection(ThemeData theme) {
    final service = P2pConnectService.instance;
    return AppSettingSection(
      title: 'P2P 直连',
      children: [
        ValueListenableBuilder<P2pRuntimeStatus>(
          valueListenable: service.diagnostics,
          builder: (context, status, _) {
            final connected =
                status.connected || service.state.value == 'connected';
            final isConnecting =
                service.state.value == 'connecting' ||
                const {
                  'visit/info',
                  'stun',
                  'quic',
                  'login',
                  'nat_hole_resp',
                  'hole_ok',
                  'peer_quic',
                }.contains(status.stage);
            final title = status.stage == 'failed'
                ? 'P2P 探测失败'
                : status.stage == 'reconnecting'
                ? 'P2P 直连中断，正在重连'
                : connected
                ? 'P2P 直连已建立'
                : isConnecting
                ? 'P2P 探测中：${_p2pStageLabel(status.stage)}'
                : 'P2P 尚未连接';
            final color = status.stage == 'failed'
                ? theme.colorScheme.error
                : connected
                ? Colors.green
                : theme.colorScheme.onSurfaceVariant;
            final localUrl = connected ? (service.localUrl ?? status.url) : null;
            final events = status.events.reversed.take(20).toList();
            final isProbeRunning = _probingP2p || _probing;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                  leading: Icon(
                    connected ? Icons.link_rounded : Icons.radar_rounded,
                    color: color,
                  ),
                  title: Text(title),
                ),
                if (localUrl != null)
                  _P2pInfoLine(
                    label: '本地代理',
                    value: localUrl,
                    valueColor: theme.colorScheme.primary,
                    onTap: () => ExternalUrlService.open(context, localUrl),                  ),
                if (status.remote != null)
                  _P2pInfoLine(
                    label: 'P2P 对端',
                    value: status.remote!,
                    valueColor: connected ? Colors.green : null,
                  ),
                if (status.error != null && status.error!.isNotEmpty)
                  _P2pInfoLine(
                    label: '错误',
                    value: status.error!,
                    valueColor: theme.colorScheme.error,
                  ),
                if (events.isNotEmpty)
                  ExpansionTile(
                    tilePadding: const EdgeInsets.symmetric(horizontal: 16),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    title: Row(
                      children: [
                        Expanded(child: Text('探测日志（${status.events.length}）')),
                        IconButton(
                          tooltip: '复制 P2P 日志',
                          onPressed: () => _copyP2pLogs(status.events),
                          icon: const Icon(Icons.copy_rounded, size: 20),
                        ),
                      ],
                    ),
                    children: [
                      for (final event in events)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: SelectableText(
                              '${event.localTimeText}  ${_p2pStageLabel(event.stage)}\n${_p2pEventMessage(event)}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(44),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 12,
                            ),
                            foregroundColor: isProbeRunning
                                ? theme.colorScheme.error
                                : null,
                            side: isProbeRunning
                                ? BorderSide(color: theme.colorScheme.error)
                                : null,
                          ),
                          onPressed: isProbeRunning
                              ? () => FnConnectionProbeService.instance.cancel()
                              : () => _startFullProbe(
                                  overrideOrder: const [
                                    ProbeCandidateGroup.p2p,
                                  ],
                                  forceDisabledGroups: true,
                                  forceP2p: true,
                                  manualP2p: true,
                                ),
                          icon: isProbeRunning
                              ? const Icon(Icons.stop_rounded, size: 18)
                              : const Icon(Icons.radar_rounded, size: 18),
                          label: Text(isProbeRunning ? '停止探测' : '手动探测 P2P'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  String _p2pEventMessage(P2pRuntimeEvent event) {
    if (event.stage != 'hole_ok') return event.message;
    return event.message
        .replaceAll('UDP 打洞成功', 'UDP 打洞阶段完成')
        .replaceAll('UDP打洞成功', 'UDP 打洞阶段完成');
  }

  String _p2pStageLabel(String stage) => switch (stage) {
    'connecting' => '开始连接',
    'connected' => '已连接',
    'failed' => '探测失败，本轮已结束',
    'stopped' => '已停止',
    'visit/info' => '获取连接参数',
    'assisted_addrs_fallback' => '探测本机地址',
    'assisted_addrs_unavailable' => '本机地址不可用',
    'stun' => 'STUN 公网映射',
    'quic' => '连接协调服务器',
    'login' => '设备认证',
    'nat_hole_resp' => '打洞协商',
    'sid_timeout' => '打洞超时',
    'sid_send_error' => '发送探测包失败',
    'tnh1_receive' => '收到对端握手',
    'hole_ok' => 'UDP 打洞阶段完成（等待 P2P 直连）',
    'peer_quic' => '建立 P2P QUIC 直连',
    'peer_http' => '验证 NAS 数据通道',
    'reconnecting' => '重连',
    _ => stage,
  };

  /// 根据当前实际连接地址区分五种连接类型。
  String _connectionTypeLabel(String address) {
    // P2P 本地代理可能沿用中继作为回退线路；显示类型必须以实际传输方式为准。
    if (AppFnConnectionSettings.lastIsP2p ||
        P2pConnectService.instance.ownsUrl(address)) {
      return 'P2P';
    }
    if (AppFnConnectionSettings.lastIsRelay) return '中继';
    final host = Uri.tryParse(address)?.host ?? '';
    final ip = InternetAddress.tryParse(host);
    if (ip?.type == InternetAddressType.IPv6) return 'IPv6';
    if (ip?.type == InternetAddressType.IPv4) {
      final octets = host.split('.').map(int.tryParse).toList();
      if (octets.length == 4 && octets.every((value) => value != null)) {
        final a = octets[0]!;
        final b = octets[1]!;
        final isPrivateOrLocal =
            a == 10 ||
            a == 127 ||
            (a == 172 && b >= 16 && b <= 31) ||
            (a == 192 && b == 168) ||
            (a == 169 && b == 254);
        return isPrivateOrLocal ? '局域网' : '公网';
      }
    }
    return '公网';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomPadding = AppPageScaffold.scrollableBottomPadding(
      context,
      showMiniPlayer: false,
    );

    return AppPageScaffold(
      settingsLayout: true,
      extendBodyBehindAppBar: true,
      appBar: const AppTopBar(
        title: 'FN Connect',
        backgroundColor: Colors.transparent,
        elevation: 0,
        // 本页即连接修复页：隐藏 wifi_off 入口，防止无限套娃压栈
        hideConnectionFailedAction: true,
      ),
      showMiniPlayer: false,
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 12, 16, bottomPadding),
        children: [
          // === 当前连接 ===
          ValueListenableBuilder<String?>(
            valueListenable: AppFnConnectionSettings.currentConnectionUrl,
            builder: (context, url, _) {
              final displayUrl = (url != null && url.isNotEmpty)
                  ? url
                  : FeiNiuApiClient.instance.baseUrl;
              if (displayUrl.isEmpty) {
                return const SizedBox.shrink();
              }
              return ValueListenableBuilder<String?>(
                valueListenable:
                    AppFnConnectionSettings.currentConnectionMethod,
                builder: (context, _, _) {
                  final connectionType = _connectionTypeLabel(displayUrl);
                  final isRelay = connectionType == '中继';
                  final isP2p = connectionType == 'P2P';
                  final isLan = connectionType == '局域网';
                  final typeColor = isRelay
                      ? Colors.orange
                      : isP2p
                      ? Colors.deepPurple
                      : isLan
                      ? Colors.teal
                      : Colors.green;
                  return Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          isRelay
                              ? Icons.swap_horiz_rounded
                              : isP2p
                              ? Icons.radar_rounded
                              : isLan
                              ? Icons.wifi_rounded
                              : Icons.link_rounded,
                          size: 22,
                          color: typeColor,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    isRelay
                                        ? '中继连接'
                                        : isP2p
                                        ? 'P2P 直连'
                                        : isLan
                                        ? '局域网连接'
                                        : connectionType == 'IPv6'
                                        ? 'IPv6 直连'
                                        : '公网直连',
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: typeColor.withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      connectionType,
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                        color: typeColor,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                displayUrl,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
          const SizedBox(height: 16),

          // === 连接优先级 ===
          AppSettingSection(
            title: '连接优先级',
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
                child: Text(
                  '拖拽调整自动连接顺序；重新探测时，P2P 可用则优先选择',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              ValueListenableBuilder<List<ProbeCandidateGroup>>(
                valueListenable: AppFnConnectionSettings.connectionOrder,
                builder: (context, order, _) {
                  return ReorderableListView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    buildDefaultDragHandles: false,
                    onReorderItem: (oldIndex, newIndex) {
                      final next = List<ProbeCandidateGroup>.from(order);
                      final item = next.removeAt(oldIndex);
                      next.insert(newIndex, item);
                      _setConnectionOrder(next);
                    },
                    itemCount: order.length,                    itemBuilder: (context, index) {
                      final group = order[index];
                      // ReorderableListView 要求每个 item 的**顶层 widget 带唯一
                      // key**（拖动重排/渲染识别依据）。disabledGroups 的
                      // ValueListenableBuilder 放在 item 内部（只包 Switch），
                      // 避免把 key 埋进内部导致列表渲染异常。
                      return AppSettingTile(
                        key: ValueKey('conn_order_${group.name}'),
                        title: group.title,
                        subtitle: group.subtitle,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ValueListenableBuilder<Set<ProbeCandidateGroup>>(
                              valueListenable:
                                  AppFnConnectionSettings.disabledGroups,
                              builder: (context, disabled, _) {
                                final isDisabled = disabled.contains(group);
                                return AppSettingSwitch(
                                  value: !isDisabled,
                                  onChanged: (value) {
                                    if (FnConnectionProbeService
                                        .instance
                                        .isProbing
                                        .value) {
                                      FnConnectionProbeService.instance
                                          .cancel();
                                    }
                                    AppFnConnectionSettings.setGroupDisabled(
                                      group,
                                      !value,
                                    );
                                  },
                                );
                              },
                            ),
                            ReorderableDragStartListener(
                              index: index,
                              child: const Padding(
                                padding: EdgeInsets.only(left: 8),
                                child: Icon(Icons.drag_handle_rounded),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 16),

          // === 忽略 SSL 证书校验 ===
          AppSettingSection(
            title: '安全',
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: AppFnConnectionSettings.ignoreSsl,
                builder: (context, ignoreSsl, _) {
                  return AppSettingSwitchTile(
                    title: '忽略 SSL 证书校验',
                    subtitle: '自签名证书或 IP 直连时开启',
                    value: ignoreSsl,
                    onChanged: (value) {
                      AppFnConnectionSettings.setIgnoreSsl(value);
                    },
                  );
                },
              ),
              ValueListenableBuilder<bool>(
                valueListenable: AppFnConnectionSettings.p2pAllowLanAccess,
                builder: (context, allowLanAccess, _) {
                  return AppSettingSwitchTile(
                    leading: const Icon(Icons.lan_rounded),
                    title: '允许局域网访问 P2P 代理',
                    subtitle: '开启后P2P端口监听所有网卡，局域网设备可通过本机IP和端口访问；重新连接后生效。',
                    value: allowLanAccess,
                    onChanged: AppFnConnectionSettings.setP2pAllowLanAccess,
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 16),

          // === P2P 状态与手动诊断 ===
          _buildP2pSection(theme),
          const SizedBox(height: 16),

          // === 候选链路列表 ===
          AppSettingSection(
            title: '候选链路',
            children: [
              ValueListenableBuilder<List<ProbeCandidateResult>?>(
                valueListenable:
                    AppFnConnectionSettings.currentCandidateResults,
                builder: (context, results, _) {
                  if (results == null || results.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: SizedBox(
                        width: double.infinity,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // 柔和圆形底 + 雷达图标，与页面结构化的设置项呼应
                            Container(
                              width: 48,
                              height: 48,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: theme.colorScheme.primary.withValues(
                                  alpha: 0.08,
                                ),
                                shape: BoxShape.circle,
                              ),
                              child: (_probing || _probingP2p)
                                  ? const _ProbeRadarLoadingIcon()
                                  : Icon(
                                      Icons.radar_rounded,
                                      size: 24,
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              (_probing || _probingP2p) ? '正在探测中' : '尚未开始探测',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: (_probing || _probingP2p)
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.onSurfaceVariant,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              (_probing || _probingP2p)
                                  ? '正在检测可用连接，请稍候'
                                  : '点击下方按钮开始全量探测',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant
                                    .withValues(alpha: 0.75),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  // 按分组排序并分组显示（可达组在前，组间按用户优先级排序）。
                  // 已禁用分组整体隐藏（即使探测结果里还有残留条目）。
                  final userOrder =
                      AppFnConnectionSettings.connectionOrder.value;
                  final disabled = AppFnConnectionSettings.disabledGroups.value;
                  final grouped =
                      <ProbeCandidateGroup, List<ProbeCandidateResult>>{};
                  for (final r in results) {
                    if (disabled.contains(r.group)) continue;
                    grouped.putIfAbsent(r.group, () => []).add(r);
                  }
                  final sortedGroups = grouped.entries.toList()
                    ..sort((a, b) {
                      final aReachable = a.value.any((r) => r.isReachable)
                          ? 0
                          : 1;
                      final bReachable = b.value.any((r) => r.isReachable)
                          ? 0
                          : 1;
                      if (aReachable != bReachable) {
                        return aReachable.compareTo(bReachable);
                      }
                      if (aReachable == 0) {
                        if (a.key == ProbeCandidateGroup.p2p &&
                            b.key != ProbeCandidateGroup.p2p) {
                          return -1;
                        }
                        if (b.key == ProbeCandidateGroup.p2p &&
                            a.key != ProbeCandidateGroup.p2p) {
                          return 1;
                        }
                      }
                      final aOrder = userOrder.indexWhere((g) => g == a.key);
                      final bOrder = userOrder.indexWhere((g) => g == b.key);
                      if (aOrder != bOrder) return aOrder.compareTo(bOrder);
                      return a.value.first.groupOrder.compareTo(
                        b.value.first.groupOrder,
                      );
                    });

                  return ValueListenableBuilder<String?>(
                    valueListenable:
                        AppFnConnectionSettings.currentConnectionUrl,
                    builder: (context, currentUrl, _) {
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: sortedGroups.expand((entry) {
                          final items = <Widget>[];

                          // 组标题
                          items.add(
                            Padding(
                              padding: const EdgeInsets.fromLTRB(4, 12, 0, 6),
                              child: Text(
                                entry.value.first.groupTitle,
                                style: theme.textTheme.labelLarge?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          );

                          // 可用连接直接展示
                          final reachable = entry.value
                              .where((r) => r.isReachable)
                              .toList();
                          items.addAll(
                            _buildCandidateTiles(reachable, currentUrl),
                          );

                          // 不可用连接默认折叠
                          final unreachable = entry.value
                              .where((r) => !r.isReachable)
                              .toList();
                          if (unreachable.isNotEmpty) {
                            final expanded = _expandedUnreachableGroups
                                .contains(entry.key);
                            items.add(
                              _UnreachableToggle(
                                count: unreachable.length,
                                expanded: expanded,
                                onTap: () => _toggleUnreachableGroup(entry.key),
                              ),
                            );
                            if (expanded) {
                              items.addAll(
                                _buildCandidateTiles(unreachable, currentUrl),
                              );
                            }
                          }
                          return items;
                        }).toList(),
                      );
                    },
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 16),

          // === 重新探测按钮 ===
          SizedBox(
            width: double.infinity,
            child: AppPrimaryButton.icon(
              onPressed: _probing
                  ? () => FnConnectionProbeService.instance.cancel()
                  : _probingP2p
                  ? null
                  : _startFullProbe,
              icon: SizedBox(
                width: 18,
                height: 18,
                child: Center(
                  child: _probing
                      ? const Icon(Icons.stop_rounded, size: 18)
                      : const Icon(Icons.refresh_rounded, size: 18),
                ),
              ),
              label: Text(_probing ? '停止探测' : '重新探测'),
              style: FilledButton.styleFrom(
                foregroundColor: _probing ? Colors.white : null,
                backgroundColor: _probing
                    ? theme.colorScheme.error
                    : null,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),

            ),
          ),
          const SizedBox(height: 16),

          // === FNID 信息（非交互，仅供参考） ===
          if (AppFnConnectionSettings.lastFnId != null)
            Center(
              child: Text(
                'FNID: ${AppFnConnectionSettings.lastFnId}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _setConnectionOrder(List<ProbeCandidateGroup> order) {
    if (FnConnectionProbeService.instance.isProbing.value) {
      FnConnectionProbeService.instance.cancel();
    }
    // 保存顺序，下次连接（启动 / 登录 / 自动重连）时按新顺序生效
    AppFnConnectionSettings.setConnectionOrder(order);
  }

  void _toggleUnreachableGroup(ProbeCandidateGroup group) {
    setState(() {      if (!_expandedUnreachableGroups.remove(group)) {
        _expandedUnreachableGroups.add(group);
      }
    });
  }

  /// 将一组候选链路按 ipLabel 分组渲染（组间加分隔线）
  List<Widget> _buildCandidateTiles(
    List<ProbeCandidateResult> candidates,
    String? currentUrl,
  ) {
    final theme = Theme.of(context);
    final byIp = <String?, List<ProbeCandidateResult>>{};
    for (final r in candidates) {
      byIp.putIfAbsent(r.ipLabel, () => []).add(r);
    }
    final ipEntries = byIp.entries.toList();
    final items = <Widget>[];
    for (var i = 0; i < ipEntries.length; i++) {
      final ipEntry = ipEntries[i];
      // IP 分割线（中继无 ipLabel，不加）
      if (i > 0) {
        items.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Divider(
              height: 4,
              indent: 32,
              endIndent: 32,
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.3),
            ),
          ),
        );
      }
      items.addAll(
        ipEntry.value.map((candidate) {
          final isActive = candidate.address == currentUrl;
          return _CandidateTile(
            candidate: candidate,
            isActive: isActive,
            onTap: (candidate.isReachable && !isActive)
                ? () => _switchToCandidate(candidate)
                : null,
          );
        }),
      );
    }
    return items;
  }
}

/// 单条候选链路 Tile
class _CandidateTile extends StatelessWidget {
  final ProbeCandidateResult candidate;
  final bool isActive;
  final VoidCallback? onTap;

  const _CandidateTile({
    required this.candidate,
    this.isActive = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isReachable = candidate.isReachable;

    return Opacity(
      opacity: isReachable ? 1.0 : 0.55,
      child: AppSettingTile(
        title: candidate.description,
        subtitle: isReachable
            ? isActive && candidate.group == ProbeCandidateGroup.p2p
                  ? '当前使用 · P2P 直连'
                  : '可连接'
            : candidate.error ?? '不可达',
        leading: Icon(
          isReachable ? Icons.check_circle_rounded : Icons.cancel_rounded,
          size: 20,
          color: isReachable ? Colors.green : theme.colorScheme.error,
        ),
        trailing: isActive
            ? Icon(
                Icons.check_rounded,
                size: 20,
                color: theme.colorScheme.primary,
              )
            : (isReachable
                  ? const Icon(Icons.swap_horiz_rounded, size: 18)
                  : null),
        onTap: onTap,
      ),
    );
  }
}

class _P2pInfoLine extends StatelessWidget {
  const _P2pInfoLine({
    required this.label,
    required this.value,
    this.valueColor,
    this.onTap,
  });

  final String label;
  final String value;
  final Color? valueColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: onTap == null
                ? SelectableText(
                    value,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: valueColor,
                    ),
                  )
                : Semantics(
                    link: true,
                    child: InkWell(
                      onTap: onTap,
                      child: Text(
                        value,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: valueColor,
                          decoration: TextDecoration.underline,
                          decorationColor: valueColor,
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// 展开/折叠不可用连接的切换行
class _ProbeRadarLoadingIcon extends StatefulWidget {
  const _ProbeRadarLoadingIcon();

  @override
  State<_ProbeRadarLoadingIcon> createState() => _ProbeRadarLoadingIconState();
}

class _ProbeRadarLoadingIconState extends State<_ProbeRadarLoadingIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RotationTransition(
      turns: _controller,
      child: Icon(
        Icons.radar_rounded,
        size: 24,
        color: Theme.of(context).colorScheme.primary,
      ),
    );
  }
}

class _UnreachableToggle extends StatelessWidget {
  final int count;
  final bool expanded;
  final VoidCallback onTap;

  const _UnreachableToggle({
    required this.count,
    required this.expanded,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppSettingTile(
      title: expanded ? '收起不可用连接' : '展开 $count 个不可用连接',
      leading: Icon(
        expanded ? Icons.unfold_less_rounded : Icons.unfold_more_rounded,
        size: 20,
        color: theme.colorScheme.onSurfaceVariant,
      ),
      trailing: Icon(
        expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
        size: 18,
        color: theme.colorScheme.onSurfaceVariant,
      ),
      onTap: onTap,
    );
  }
}
