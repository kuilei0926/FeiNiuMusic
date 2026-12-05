import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../../app/state/settings_state.dart';
import '../../../app/theme/app_glass_theme.dart';
import '../../../app/theme/app_tokens.dart';
import '../../common/glass_gate.dart';

/// 底部悬浮胶囊的材质：圆角 = 高度一半，与内部元素同心。
///
/// 液体玻璃开启时走玻璃；否则是近不透明的 surface + 发丝描边 + 柔和投影，
/// 跟随全局「面板模糊」开关决定是否叠背景模糊。
class IslandSurface extends StatelessWidget {
  final Widget child;

  const IslandSurface({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final radius = constraints.hasBoundedHeight
            ? constraints.maxHeight / 2
            : 28.0;
        return GlassGate(
          original: ValueListenableBuilder<double>(
            valueListenable: AppBackgroundSettings.effectivePanelBlurValue,
            builder: (context, blur, _) =>
                _SolidCapsule(radius: radius, blur: blur, child: child),
          ),
          glass: ListenableBuilder(
            listenable: Listenable.merge([
              AppGlassSettings.glassBlurStrength,
              AppGlassSettings.glassThickness,
            ]),
            builder: (context, _) => GlassContainer(
              shape: LiquidRoundedRectangle(borderRadius: radius),
              clipBehavior: Clip.antiAlias,
              settings: kAppGlassSurfaceSettings.copyWith(
                blur: AppGlassSettings.glassBlurStrength.value,
                thickness: AppGlassSettings.glassThickness.value,
                glassColor: context.tokens.glassTint,
              ),
              useOwnLayer: true,
              quality: GlassQuality.standard,
              child: Material(type: MaterialType.transparency, child: child),
            ),
          ),
        );
      },
    );
  }
}

class _SolidCapsule extends StatelessWidget {
  final double radius;
  final double blur;
  final Widget child;

  const _SolidCapsule({
    required this.radius,
    required this.blur,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final borderRadius = BorderRadius.circular(radius);
    // 深色下比普通卡片略亮一档，浮在近黑背景上才有层次。
    final fill = dark
        ? Color.lerp(tokens.surface, tokens.surfaceHigh, 0.4)!
        : tokens.surface;
    Widget body = DecoratedBox(
      decoration: BoxDecoration(
        color: fill.withValues(alpha: blur > 0 ? 0.82 : 0.97),
        borderRadius: borderRadius,
        border: Border.all(color: tokens.separator, width: context.hairline),
      ),
      child: Material(type: MaterialType.transparency, child: child),
    );
    if (blur > 0) {
      body = BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: body,
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: [
          BoxShadow(
            color: Theme.of(
              context,
            ).shadowColor.withValues(alpha: dark ? 0.36 : 0.07),
            blurRadius: 20,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: RepaintBoundary(child: body),
      ),
    );
  }
}
