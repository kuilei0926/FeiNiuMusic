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
            final group = AppFnConnectionSettings.lastIsP2p
                ? ProbeCandidateGroup.p2p
                : AppFnConnectionSettings.lastIsRelay
                ? ProbeCandidateGroup.relay
                : ProbeCandidateGroup.internal;

            final Color statusColor;
            final String label;
            final String tooltip;
            final IconData statusIcon;
            if (probing && !connected) {
              statusColor = colors.primary;
              label = '连接中';
              tooltip = '正在探测服务器连接';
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
                  tooltip = '中继连接';
                  statusIcon = Icons.hub_rounded;
                case ProbeCandidateGroup.p2p:
                  statusColor = const Color(0xFF20A878);
                  label = 'P2P';
                  tooltip = 'P2P 点对点连接';
                  statusIcon = Icons.device_hub_rounded;
                default:
                  statusColor = colors.primary;
                  label = '直连';
                  tooltip = '直连';
                  statusIcon = Icons.router_rounded;
              }
            }

            final icon = probing && !connected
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
