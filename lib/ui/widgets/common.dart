import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme.dart';

/// Clean obsidian/alabaster canvas with whisper-soft neutral depth diffusion.
class AarogyaBackdrop extends StatelessWidget {
  final Widget child;
  const AarogyaBackdrop({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final dark = Mq.isDark(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(
          color: dark ? const Color(0xFF000000) : const Color(0xFFF6F6F7),
        ),
        // Subtle monochrome top vignette so glass cards lift off the surface
        Positioned(
          top: -160,
          left: -80,
          right: -80,
          height: 360,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0.0, -0.3),
                  radius: 0.9,
                  colors: [
                    dark
                        ? Colors.white.withAlpha(16)
                        : Colors.black.withAlpha(12),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// Smoked frosted-glass container: matte neutral surface + 1px hairline edge.
class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final Color? color;
  final VoidCallback? onTap;
  final double radius;
  final double blur;
  final Color? borderColor;
  final Gradient? gradient;

  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.color,
    this.onTap,
    this.radius = 20,
    this.blur = 14,
    this.borderColor,
    this.gradient,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Mq.isDark(context);
    final bgColor = color ??
        (dark ? const Color(0xFF0E0E11).withAlpha(225) : Colors.white.withAlpha(235));
    final resolvedBorder = borderColor ?? Mq.glassBorder(context, tint: color);

    final inner = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: gradient == null ? bgColor : null,
        gradient: gradient,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: resolvedBorder, width: 1),
      ),
      child: child,
    );

    final frosted = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: blur > 0
          ? BackdropFilter(
              filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
              child: inner,
            )
          : inner,
    );

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: dark ? Colors.black.withAlpha(65) : const Color(0xFF0F172A).withAlpha(11),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: onTap == null
          ? frosted
          : Material(
              type: MaterialType.transparency,
              borderRadius: BorderRadius.circular(radius),
              child: InkWell(
                borderRadius: BorderRadius.circular(radius),
                splashColor: Theme.of(context).colorScheme.onSurface.withAlpha(16),
                highlightColor: Theme.of(context).colorScheme.onSurface.withAlpha(8),
                onTap: onTap,
                child: frosted,
              ),
            ),
    );
  }
}

/// Editorial micro-section header.
class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const SectionTitle(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text.toUpperCase(),
              style: tt.labelMedium?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: 0.9,
                color: Theme.of(context).hintColor,
              ),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Clean translucent tag pill.
class Pill extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;
  const Pill(this.text, this.color, {super.key, this.icon});

  @override
  Widget build(BuildContext context) {
    final dark = Mq.isDark(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withAlpha(dark ? 28 : 20),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withAlpha(dark ? 70 : 60), width: 0.9),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            text,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w700,
              fontSize: 11,
              letterSpacing: 0.15,
            ),
          ),
        ],
      ),
    );
  }
}

/// Precision flat-arc circular gauge (no neon blur).
class CalorieRing extends StatelessWidget {
  final double eaten;
  final double? budget;
  final double? target;
  final Color? color;
  final double size;
  const CalorieRing({
    super.key,
    required this.eaten,
    this.budget,
    this.target,
    this.color,
    this.size = 114,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Mq.isDark(context);
    final goal = budget ?? target ?? 2000;
    final pct = goal <= 0 ? 0.0 : (eaten / goal).clamp(0.0, 1.0);
    final remaining = goal - eaten;
    final ringColor =
        color ?? (remaining < -80 ? Mq.bad : (eaten > goal ? Mq.ok : Mq.accent(context)));

    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _RingPainter(
          pct: pct,
          color: ringColor,
          trackColor: dark ? Colors.white.withAlpha(20) : Colors.black.withAlpha(14),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${(pct * 100).round()}%',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.5,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
              Text(
                'of goal',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: Theme.of(context).hintColor,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double pct;
  final Color color;
  final Color trackColor;
  _RingPainter({required this.pct, required this.color, required this.trackColor});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 8;
    const stroke = 9.0;

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = trackColor,
    );

    if (pct <= 0.005) return;

    final rect = Rect.fromCircle(center: center, radius: radius);
    const startAngle = -math.pi / 2;
    final sweep = 2 * math.pi * pct;

    canvas.drawArc(
      rect,
      startAngle,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.pct != pct || old.color != color || old.trackColor != trackColor;
}

class QualityBar extends StatelessWidget {
  final double good;
  final double ok;
  final double bad;
  const QualityBar({super.key, required this.good, required this.ok, required this.bad});

  @override
  Widget build(BuildContext context) {
    final dark = Mq.isDark(context);
    final total = good + ok + bad;
    if (total <= 0) {
      return Container(
        height: 8,
        decoration: BoxDecoration(
          color: dark ? Colors.white.withAlpha(16) : Colors.black.withAlpha(12),
          borderRadius: BorderRadius.circular(6),
        ),
      );
    }
    int flex(double v) => math.max(0, (v / total * 1000).round());
    final g = flex(good);
    final o = flex(ok);
    final b = flex(bad);
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        height: 8,
        child: Row(children: [
          if (g > 0) Expanded(flex: g, child: Container(color: Mq.good)),
          if (o > 0) Expanded(flex: o, child: Container(color: Mq.ok)),
          if (b > 0) Expanded(flex: b, child: Container(color: Mq.bad)),
        ]),
      ),
    );
  }
}

class LegendDot extends StatelessWidget {
  final Color color;
  final String text;
  const LegendDot({super.key, required this.color, required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(
        width: 7,
        height: 7,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 6),
      Text(
        text,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w600,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
      ),
    ]);
  }
}

/// Custom minimalist Lotus Aura vector emblem representing AarogyaCharya AI.
class AarogyaAiMark extends StatelessWidget {
  final double size;
  final Color? color;
  const AarogyaAiMark({super.key, this.size = 22, this.color});

  @override
  Widget build(BuildContext context) {
    final fg = color ?? Theme.of(context).colorScheme.onSurface;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _LotusMarkPainter(fg)),
    );
  }
}

class _LotusMarkPainter extends CustomPainter {
  final Color color;
  _LotusMarkPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = (w * 0.08).clamp(1.5, 3.6)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Center lotus petal bud
    final centerPetal = Path()
      ..moveTo(w * 0.435, h * 0.70)
      ..cubicTo(w * 0.365, h * 0.52, w * 0.385, h * 0.33, w * 0.50, h * 0.19)
      ..cubicTo(w * 0.615, h * 0.33, w * 0.635, h * 0.52, w * 0.565, h * 0.70);
    canvas.drawPath(centerPetal, stroke);

    // Left outer lotus petal
    final leftPetal = Path()
      ..moveTo(w * 0.33, h * 0.44)
      ..quadraticBezierTo(w * 0.24, h * 0.39, w * 0.145, h * 0.395)
      ..cubicTo(w * 0.15, h * 0.58, w * 0.24, h * 0.72, w * 0.385, h * 0.77);
    canvas.drawPath(leftPetal, stroke);

    // Right outer lotus petal (symmetrical mirror)
    final rightPetal = Path()
      ..moveTo(w * 0.67, h * 0.44)
      ..quadraticBezierTo(w * 0.76, h * 0.39, w * 0.855, h * 0.395)
      ..cubicTo(w * 0.85, h * 0.58, w * 0.76, h * 0.72, w * 0.615, h * 0.77);
    canvas.drawPath(rightPetal, stroke);

    // Center grounding dot (bindu)
    canvas.drawCircle(
      Offset(w * 0.50, h * 0.79),
      (w * 0.056).clamp(1.3, 4.4),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _LotusMarkPainter old) => old.color != color;
}
