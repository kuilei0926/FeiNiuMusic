import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/router/app_router.dart';
import '../../../app/services/feiniu/fn_connection_probe_service.dart';
import '../../../app/services/feiniu/fn_models.dart';
import '../../../app/state/settings_fn_state.dart';
import '../../../app/state/settings_theme_state.dart';
import '../../../app/theme/app_fonts.dart';

class AppTopBar extends StatelessWidget implements PreferredSizeWidget {
  final String? title;
  final Widget? titleWidget;
  final Widget? leading;
  final List<Widget>? actions;
  final bool? centerTitle;
  final bool showBackButton;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final double elevation;
  final double? height;
  final PreferredSizeWidget? bottom;

  /// 隐藏连接失败（wifi_off）入口。用于 FN Connect 设置页自身：
  /// 该页就是修复连接的地方，再显示入口会无限套娃压栈。
  final bool hideConnectionFailedAction;

  /// 仅指定页面展示当前连接方式。
  final bool showConnectionType;

  const AppTopBar({
    super.key,
    this.title,
    this.titleWidget,
    this.leading,
    this.actions,
    this.centerTitle,
    this.showBackButton = true,
    this.backgroundColor,
    this.foregroundColor,
    this.elevation = 0,
    this.height,
    this.bottom,
    this.hideConnectionFailedAction = false,
    this.showConnectionType = false,
  });

  @override
  Size get preferredSize => Size.fromHeight(
    (height ??
            (AppThemeSettings.visualStyle.value == AppVisualStyle.miuix
                ? 56
                : 48)) +
        (bottom?.preferredSize.height ?? 0),
  );

  @override
  Widget build(BuildContext context) {
    final miuix = AppThemeSettings.visualStyle.value == AppVisualStyle.miuix;
    final resolvedHeight = height ?? (miuix ? 56 : 48);
    final titleStyle = AppFonts.topBarTitleStyle(Theme.of(context).textTheme)
        .copyWith(
          fontSize: miuix ? 22 : null,
          fontWeight: miuix ? FontWeight.w700 : null,
          letterSpacing: miuix ? 0 : null,
        );
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final overlayStyle = SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
    );
    final resolvedActions = <Widget>[...(actions ?? const [])];
    if (showConnectionType && !hideConnectionFailedAction) {
      resolvedActions.insert(0, const _ConnectionTypeAction());
    }
    return AppBar(
      title:
          titleWidget ??
          (title != null ? Text(title!, style: titleStyle) : null),
      leading: leading,
      actions: resolvedActions,
      centerTitle: centerTitle ?? !miuix,
      automaticallyImplyLeading: showBackButton,
      backgroundColor: backgroundColor,
      foregroundColor: foregroundColor,
      elevation: elevation,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      toolbarHeight: resolvedHeight,
      bottom: bottom,
      systemOverlayStyle: overlayStyle,
    );
  }
}

/// 根据当前实际连接地址区分连接类型。
///
/// P2P / 中继优先使用连接状态标记；其余地址只区分 IPv4 / IPv6。
ProbeCandidateGroup _currentConnectionGroup() {
  if (AppFnConnectionSettings.lastIsP2p) return ProbeCandidateGroup.p2p;
  if (AppFnConnectionSettings.lastIsRelay) return ProbeCandidateGroup.relay;

  final rawUrl = AppFnConnectionSettings.currentConnectionUrl.value ?? '';
  final uri = Uri.tryParse(rawUrl);
  final host = (uri?.host ?? '').replaceAll('[', '').replaceAll(']', '');
  if (host.contains(':')) return ProbeCandidateGroup.publicIPv6;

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
    return isPrivateOrLocal
        ? ProbeCandidateGroup.internal
        : ProbeCandidateGroup.publicIPv4;
  }

  // 地址暂不可解析时，优先参考最近一次探测描述。
  final method = AppFnConnectionSettings.currentConnectionMethod.value ?? '';
  if (method.contains('IPv6')) return ProbeCandidateGroup.publicIPv6;
  if (method.contains('公网') || method.contains('public')) {
    return ProbeCandidateGroup.publicIPv4;
  }
  return ProbeCandidateGroup.internal;
}

/// 首页连接方式状态胶囊。
///
/// 仅由首页显式启用，避免在其他页面重复占用 AppBar 空间。
class _ConnectionTypeAction extends StatefulWidget {
  const _ConnectionTypeAction();

  @override
  State<_ConnectionTypeAction> createState() => _ConnectionTypeActionState();
}

class _ConnectionTypeActionState extends State<_ConnectionTypeAction>
    with SingleTickerProviderStateMixin {
  late final AnimationController _wifiController;

  @override
  void initState() {
    super.initState();
    _wifiController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat();
  }

  @override
  void dispose() {
    _wifiController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isFnId = (AppFnConnectionSettings.lastFnId ?? '').isNotEmpty;
    return ValueListenableBuilder<bool>(
      valueListenable: AppFnConnectionSettings.serverConnected,
      builder: (context, connected, _) {
        return ValueListenableBuilder<bool>(
          valueListenable: FnConnectionProbeService.instance.isProbing,
          builder: (context, probing, _) {
            // FNID 连接尚未确认成功时，即使当前探测阶段已结束、正在等待
            // 自动重试，也继续显示连接中，不能提前显示未连接或旧线路。
            final connecting = !probing && !connected && isFnId;
            final group = _currentConnectionGroup();

            final Color statusColor;
            final String label;
            final String tooltip;
            final IconData statusIcon;
            if (probing) {
              // 探测中与连接中使用不同语义和颜色，避免把线路探测误认为正在连接。
              statusColor = colors.tertiary;
              label = switch (group) {
                ProbeCandidateGroup.relay => '探测中继中',
                ProbeCandidateGroup.p2p => '探测P2P中',
                ProbeCandidateGroup.publicIPv6 => '探测IPv6中',
                ProbeCandidateGroup.publicIPv4 => '探测公网中',
                ProbeCandidateGroup.internal => '探测局域网中',
              };
              tooltip = '正在探测${label.substring(2)}';
              statusIcon = Icons.radar_rounded;
            } else if (connecting) {
              statusColor = colors.primary;
              label = switch (group) {
                ProbeCandidateGroup.relay => '连接中继中',
                ProbeCandidateGroup.p2p => '连接P2P中',
                ProbeCandidateGroup.publicIPv6 => '连接IPv6中',
                ProbeCandidateGroup.publicIPv4 => '连接公网中',
                ProbeCandidateGroup.internal => '连接局域网中',
              };
              tooltip = '正在尝试${label.substring(2)}';
              statusIcon = Icons.wifi_tethering_rounded;
            } else if (!connected) {
              statusColor = colors.error;
              label = '未连接';
              tooltip = '服务器连接失败，点击处理';
              statusIcon = Icons.wifi_off_rounded;
            } else {
              switch (group) {
                case ProbeCandidateGroup.relay:
                  statusColor = const Color(0xFFE59A36);
                  label = '中继';
                  tooltip = '通过飞牛中继转发';
                  statusIcon = Icons.hub_rounded;
                case ProbeCandidateGroup.p2p:
                  statusColor = const Color(0xFF20A878);
                  label = 'P2P';
                  tooltip = 'P2P UDP 打洞直连';
                  statusIcon = Icons.device_hub_rounded;
                case ProbeCandidateGroup.publicIPv6:
                  statusColor = const Color(0xFF3989D8);
                  label = 'IPv6';
                  tooltip = 'IPv6 地址直连';
                  statusIcon = Icons.public_rounded;
                case ProbeCandidateGroup.publicIPv4:
                  statusColor = const Color(0xFF3989D8);
                  label = '公网';
                  tooltip = '公网 IPv4 地址直连';
                  statusIcon = Icons.public_rounded;
                case ProbeCandidateGroup.internal:
                  statusColor = colors.primary;
                  label = '局域网';
                  tooltip = '局域网 IPv4 地址直连';
                  statusIcon = Icons.router_rounded;
              }
            }

            final icon = connecting
                ? AnimatedBuilder(
                    animation: _wifiController,
                    builder: (context, _) => Transform.rotate(
                      angle: _wifiController.value * 6.28318,
                      child: Icon(statusIcon, size: 14, color: statusColor),
                    ),
                  )
                : Icon(statusIcon, size: 14, color: statusColor);

            return Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: Center(
                child: Tooltip(
                  message: tooltip,
                  child: Material(
                    color: colors.surfaceContainerHighest.withValues(
                      alpha: theme.brightness == Brightness.dark ? 0.72 : 0.82,
                    ),
                    shape: StadiumBorder(
                      side: BorderSide(
                        color: statusColor.withValues(alpha: 0.28),
                        width: 1,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => Navigator.pushNamed(
                        context,
                        isFnId ? AppRoutes.fnConnectSettings : AppRoutes.settings,
                      ),
                      customBorder: const StadiumBorder(),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            icon,
                            const SizedBox(width: 5),
                            Text(
                              label,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: statusColor,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.1,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}
