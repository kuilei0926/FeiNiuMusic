import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/services/player_service.dart';

class PlayerSpectrum extends StatelessWidget {
  const PlayerSpectrum({super.key});

  static const EventChannel _channel = EventChannel(
    'com.feiniu.music/player_spectrum',
  );

  @override
  Widget build(BuildContext context) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const SizedBox.shrink();
    }
    return ValueListenableBuilder<bool>(
      valueListenable: PlayerService.instance.isPlaying,
      builder: (context, playing, _) {
        if (!playing) return const _SpectrumTrace();
        return StreamBuilder<int?>(
          stream: PlayerService.instance.androidAudioSessionIds,
          builder: (context, sessionSnapshot) {
            final session = sessionSnapshot.data ?? 0;
            if (session < 0) return const _SpectrumTrace();
            return StreamBuilder<dynamic>(
              stream: _channel.receiveBroadcastStream(session),
              builder: (context, snapshot) {
                final raw = snapshot.data;
                final bands = raw is List
                    ? raw.map((value) => (value as num).toDouble().clamp(0.0, 1.0)).toList()
                    : null;
                return _SpectrumTrace(bands: bands);
              },
            );
          },
        );
      },
    );
  }
}

class _SpectrumTrace extends StatelessWidget {
  const _SpectrumTrace({this.bands});

  final List<double>? bands;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: 168,
        height: 20,
        child: CustomPaint(
          painter: _SpectrumPainter(
            Theme.of(context).colorScheme.onSurface,
            bands,
          ),
        ),
      ),
    );
  }
}

class _SpectrumPainter extends CustomPainter {
  const _SpectrumPainter(this.color, this.bands);

  final Color color;
  final List<double>? bands;

  @override
  void paint(Canvas canvas, Size size) {
    final values = bands;
    final center = size.center(Offset.zero);
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2;
    if (values == null || values.isEmpty) {
      canvas.drawLine(
        center.translate(-size.width * .12, 0),
        center.translate(size.width * .12, 0),
        paint..color = color.withValues(alpha: .42),
      );
      return;
    }
    final step = center.dx / values.length;
    for (var index = 0; index < values.length; index++) {
      final amplitude = values[index].clamp(0.0, 1.0);
      final half = amplitude * (center.dy - paint.strokeWidth);
      paint.color = color.withValues(alpha: .35 + .65 * amplitude);
      for (final direction in const [-1, 1]) {
        final offset = step * (index + .5) * direction;
        canvas.drawLine(
          center.translate(offset, -half),
          center.translate(offset, half),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_SpectrumPainter oldDelegate) =>
      oldDelegate.bands != bands || oldDelegate.color != color;
}
