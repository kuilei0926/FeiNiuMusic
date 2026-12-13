import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/state/settings_performance_state.dart';
import '../../app/theme/app_tokens.dart';

/// Three compact bars that animate while audio is playing and remain static
/// while the current source is paused.
class PlayingBars extends StatefulWidget {
  final Color color;
  final bool animating;

  const PlayingBars({super.key, required this.color, required this.animating});

  @override
  State<PlayingBars> createState() => _PlayingBarsState();
}

class _PlayingBarsState extends State<PlayingBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 820),
    );
    if (widget.animating) _controller.repeat();
  }

  @override
  void didUpdateWidget(covariant PlayingBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animating && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.animating && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 16,
      height: 16,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final value = _controller.value;
          return Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: List.generate(3, (index) {
              final double height;
              if (widget.animating) {
                final phase = (value + index / 3) % 1.0;
                final scale = 0.5 - 0.5 * math.cos(2 * math.pi * phase);
                height = 4 + 10 * scale;
              } else {
                height = 8;
              }
              return Container(
                width: 3,
                height: height,
                margin: const EdgeInsets.symmetric(horizontal: 1),
                decoration: BoxDecoration(
                  color: widget.color,
                  borderRadius: BorderRadius.circular(1.5),
                ),
              );
            }),
          );
        },
      ),
    );
  }
}

/// 当前播放行的封面：压暗封面，中央放频谱条；暂停或流畅模式下频谱条静止。
class NowPlayingCover extends StatelessWidget {
  const NowPlayingCover({
    super.key,
    required this.borderRadius,
    required this.playing,
    required this.child,
  });

  final double borderRadius;
  final bool playing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final animating = playing && !AppPerformanceSettings.streamlinedMode.value;
    return Stack(
      alignment: Alignment.center,
      children: [
        child,
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.scrim.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(borderRadius),
            ),
          ),
        ),
        // 蒙层恒为暗底，频谱条取暗色主题的主文字色。
        PlayingBars(color: AppTokens.dark.textPrimary, animating: animating),
      ],
    );
  }
}
