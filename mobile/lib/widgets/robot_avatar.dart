import 'dart:math' as math;

import 'package:flutter/material.dart';

enum RobotState { idle, listening, thinking, speaking, paused, happy, error }

class RobotAvatar extends StatefulWidget {
  const RobotAvatar({super.key, required this.state});

  final RobotState state;

  @override
  State<RobotAvatar> createState() => _RobotAvatarState();
}

class _RobotAvatarState extends State<RobotAvatar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3200),
  )..repeat();

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _motion,
        builder: (context, child) => CustomPaint(
          painter: _RobotPainter(
            phase: _motion.value,
            state: widget.state,
          ),
          child: const SizedBox.expand(),
        ),
      );
}

class _RobotPainter extends CustomPainter {
  const _RobotPainter({required this.phase, required this.state});

  final double phase;
  final RobotState state;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.min(size.width / 320, size.height / 370);
    canvas.save();
    canvas.translate(
        (size.width - 320 * scale) / 2, (size.height - 370 * scale) / 2);
    canvas.scale(scale);

    final breath = math.sin(phase * math.pi * 2) * 3;
    final glow = Paint()
      ..shader = const RadialGradient(
        colors: [Color(0x5537B7FF), Color(0x0037B7FF)],
      ).createShader(
        Rect.fromCircle(
          center: const Offset(160, 188),
          radius: 145,
        ),
      );
    canvas.drawCircle(const Offset(160, 188), 145, glow);

    if (state == RobotState.listening || state == RobotState.thinking) {
      final ringPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const Color(0x664BBEFF).withValues(
          alpha: .45 + .4 * math.sin(phase * math.pi * 2).abs(),
        );
      canvas.drawCircle(const Offset(160, 170),
          128 + 5 * math.sin(phase * math.pi * 2), ringPaint);
    }

    final metal = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFFFFFFF), Color(0xFFD7E3F1), Color(0xFF9FB5CC)],
      ).createShader(const Rect.fromLTWH(40, 38, 240, 280));
    final shadow = Paint()
      ..color = const Color(0xFF020A15).withValues(alpha: .45);
    final blue = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFF8BE5FF), Color(0xFF168BFF)],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      ).createShader(const Rect.fromLTWH(80, 100, 160, 160));

    canvas.drawOval(const Rect.fromLTWH(62, 304, 196, 22), shadow);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(105, 238 + breath * .45, 110, 76),
        const Radius.circular(34),
      ),
      metal,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(129, 250 + breath * .45, 62, 12),
        const Radius.circular(8),
      ),
      blue,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(76, 252 + breath * .45, 35, 54),
        const Radius.circular(16),
      ),
      metal,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(209, 252 + breath * .45, 35, 54),
        const Radius.circular(16),
      ),
      metal,
    );

    final headTop = 48 + breath;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(52, headTop, 216, 192),
        const Radius.circular(72),
      ),
      shadow,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(48, headTop - 4, 216, 192),
        const Radius.circular(72),
      ),
      metal,
    );

    final earPaint = Paint()..color = const Color(0xFF9EB7D0);
    for (final x in [43.0, 269.0]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, headTop + 64, 20, 58),
          const Radius.circular(10),
        ),
        earPaint,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x + 5, headTop + 73, 10, 40),
          const Radius.circular(5),
        ),
        blue,
      );
    }

    final face = Paint()..color = const Color(0xFF07172B);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(68, headTop + 35, 176, 110),
        const Radius.circular(45),
      ),
      face,
    );
    final blink = phase > .45 && phase < .50
        ? math.max(.1, 1 - (phase - .45) / .05)
        : 1.0;
    final eyeHeight =
        ((state == RobotState.happy ? 27.0 : 35.0) * blink).toDouble();
    final eyePaint = Paint()
      ..shader = const RadialGradient(
        colors: [Color(0xFFC9F5FF), Color(0xFF48C8FF), Color(0xFF1689F4)],
      ).createShader(const Rect.fromLTWH(96, 91, 120, 50));
    for (final x in [112.0, 208.0]) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(x, headTop + 90),
          width: state == RobotState.thinking ? 26 : 36,
          height: eyeHeight,
        ),
        eyePaint,
      );
    }

    final mouthPaint = Paint()
      ..color = state == RobotState.error
          ? const Color(0xFFFF9AA4)
          : const Color(0xFF4CCBFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    if (state == RobotState.speaking && (phase * 7).floor().isEven) {
      canvas.drawOval(
        Rect.fromCenter(
            center: Offset(156, headTop + 126), width: 27, height: 15),
        Paint()..color = const Color(0xFF4CCBFF),
      );
    } else {
      final smile = Path()..moveTo(135, headTop + 131);
      if (state == RobotState.error) {
        smile.quadraticBezierTo(156, headTop + 117, 177, headTop + 131);
      } else {
        smile.quadraticBezierTo(
          156,
          headTop + (state == RobotState.happy ? 146 : 138),
          177,
          headTop + 126,
        );
      }
      canvas.drawPath(smile, mouthPaint);
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(144, headTop - 17, 26, 8),
        const Radius.circular(5),
      ),
      blue,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _RobotPainter oldDelegate) =>
      oldDelegate.phase != phase || oldDelegate.state != state;
}
