import 'package:flutter/material.dart';

import '../../../app/theme/app_tokens.dart';

/// 压在封面上的播放键：全 App 只有这一种。
///
/// 实心浅色圆 + 深色三角，任何封面上都看得清；不随主题变化，因为它的
/// 背景永远是图片。不在图片上的播放键直接用图标，不加圆底。
class HomeGlassPlayButton extends StatelessWidget {
  final VoidCallback onPlay;
  final double size;

  const HomeGlassPlayButton({super.key, required this.onPlay, this.size = 44});

  @override
  Widget build(BuildContext context) {
    final shadow = Theme.of(context).shadowColor;
    return Tooltip(
      message: '播放',
      child: SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: shadow.withValues(alpha: 0.25),
                blurRadius: size * 0.2,
                offset: Offset(0, size * 0.04),
              ),
            ],
          ),
          child: Material(
            color: AppTokens.dark.textPrimary,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPlay,
              child: Icon(
                Icons.play_arrow_rounded,
                color: AppTokens.light.textPrimary,
                size: size * 0.6,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
