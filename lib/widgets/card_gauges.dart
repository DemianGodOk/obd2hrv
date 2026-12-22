import 'dart:math';
import 'package:flutter/material.dart';

class RisingBarGauge extends StatelessWidget {
  final double value;
  final double maxValue;
  final int segments;

  const RisingBarGauge({
    super.key,
    required this.value,
    required this.maxValue,
    this.segments = 16,
  });

  @override
  Widget build(BuildContext context) {
    final pct = (value / maxValue).clamp(0.0, 1.0);
    return SizedBox(
      width: 145,
      height: 44,
      child: CustomPaint(
        painter: _RisingBarPainter(progress: pct, segments: segments),
      ),
    );
  }
}

class _RisingBarPainter extends CustomPainter {
  final double progress;
  final int segments;

  _RisingBarPainter({required this.progress, required this.segments});

  Color _segmentColor(double t) {
    if (t < 0.55) {
      return const Color(0xFF00E676);
    } else if (t < 0.80) {
      final local = (t - 0.55) / 0.25;
      return Color.lerp(const Color(0xFF00E676), const Color(0xFFFFD600), local)!;
    } else {
      final local = (t - 0.80) / 0.20;
      return Color.lerp(const Color(0xFFFFAB00), const Color(0xFFFF1744), local)!;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final gap = 3.0;
    final segWidth = (size.width - gap * (segments - 1)) / segments;

    for (int i = 0; i < segments; i++) {
      final t = i / (segments - 1);
      final threshold = (i + 1) / segments;
      final isActive = progress > 0.005 && (progress >= threshold - (0.5 / segments));

      final heightFactor = 0.26 + 0.74 * pow(t, 1.25);
      final h = size.height * heightFactor;
      final left = i * (segWidth + gap);
      final top = size.height - h;

      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(left, top, segWidth, h),
        const Radius.circular(3),
      );

      final segColor = _segmentColor(t);
      if (isActive) {
        canvas.drawRRect(
          rect,
          Paint()
            ..color = segColor.withValues(alpha: 0.30)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
        );
        canvas.drawRRect(rect, Paint()..color = segColor);
      } else {
        canvas.drawRRect(
          rect,
          Paint()..color = segColor.withValues(alpha: 0.14),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _RisingBarPainter old) =>
      old.progress != progress || old.segments != segments;
}

class VerticalBarGauge extends StatelessWidget {
  final double value;
  final double minValue;
  final double maxValue;
  final Color color;
  final bool thermometerStyle;

  const VerticalBarGauge({
    super.key,
    required this.value,
    required this.minValue,
    required this.maxValue,
    required this.color,
    this.thermometerStyle = false,
  });

  @override
  Widget build(BuildContext context) {
    final pct = ((value - minValue) / (maxValue - minValue)).clamp(0.0, 1.0);
    return SizedBox(
      width: thermometerStyle ? 18 : 12,
      height: 54,
      child: CustomPaint(
        painter: _VerticalBarPainter(
          progress: pct,
          color: color,
          thermometerStyle: thermometerStyle,
        ),
      ),
    );
  }
}

class _VerticalBarPainter extends CustomPainter {
  final double progress;
  final Color color;
  final bool thermometerStyle;

  _VerticalBarPainter({
    required this.progress,
    required this.color,
    required this.thermometerStyle,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final barWidth = thermometerStyle ? 7.0 : 8.0;
    final barLeft = (size.width - barWidth) / 2;
    final bulbRadius = thermometerStyle ? 7.0 : 0.0;
    final barBottom = size.height - (thermometerStyle ? bulbRadius * 1.4 : 0);

    final bgRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(barLeft, 2, barWidth, barBottom - 2),
      const Radius.circular(6),
    );
    canvas.drawRRect(bgRect, Paint()..color = Colors.white12);

    final fillHeight = (barBottom - 2) * progress;
    if (fillHeight > 0.5) {
      final fgRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(barLeft, barBottom - fillHeight, barWidth, fillHeight),
        const Radius.circular(6),
      );
      canvas.drawRRect(fgRect, Paint()..color = color);
    }

    if (thermometerStyle) {
      canvas.drawCircle(
        Offset(size.width / 2, size.height - bulbRadius),
        bulbRadius,
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _VerticalBarPainter old) =>
      old.progress != progress || old.color != color;
}

class EcoRingGauge extends StatelessWidget {
  final double consumptionKmL;
  final double speedKmh;
  final Color userColor;
  final double? pedalPct;
  final double? engineLoadPct;
  final double? rpm;
  final bool? clusterEco;
  final double size;

  const EcoRingGauge({
    super.key,
    required this.consumptionKmL,
    required this.speedKmh,
    required this.userColor,
    this.pedalPct,
    this.engineLoadPct,
    this.rpm,
    this.clusterEco,
    this.size = 44,
  });

  static bool isEcoState(
    double consumptionKmL,
    double speedKmh, {
    double? pedalPct,
    double? engineLoadPct,
    double? rpm,
    bool? clusterEco,
  }) {
    if (speedKmh < 10.0) return false;
    if (rpm != null && rpm >= 2150.0) return false;

    if (pedalPct != null) {
      // Pie levantado / planeo (DFCO): verde inmediato si no viene acelerando en baja
      if (pedalPct <= 3.5 && speedKmh >= 12.0 && (consumptionKmL >= 9.0 || clusterEco == true)) {
        return true;
      }
      // Crucero suave real
      if (pedalPct <= 12.5 && consumptionKmL >= 10.5) {
        return true;
      }
      // Crucero moderado sostenido
      final highLoad = engineLoadPct != null && engineLoadPct >= 80.0;
      if (highLoad) return false;
      return pedalPct <= 16.0 && (consumptionKmL >= 12.0 || clusterEco == true);
    }

    if (clusterEco == true && speedKmh >= 12.0) return true;
    final highLoad = engineLoadPct != null && engineLoadPct >= 78.0;
    if (highLoad) return false;
    return consumptionKmL >= 11.0;
  }

  static Color computeEcoColor(
    double consumptionKmL,
    double speedKmh,
    Color userColor, {
    double? pedalPct,
    double? engineLoadPct,
    double? rpm,
    bool? clusterEco,
  }) {
    if (speedKmh < 10.0) return userColor;

    if (isEcoState(
      consumptionKmL,
      speedKmh,
      pedalPct: pedalPct,
      engineLoadPct: engineLoadPct,
      rpm: rpm,
      clusterEco: clusterEco,
    )) {
      return const Color(0xFF00E676);
    }

    return userColor;
  }

  @override
  Widget build(BuildContext context) {
    final ringColor = computeEcoColor(
      consumptionKmL,
      speedKmh,
      userColor,
      pedalPct: pedalPct,
      engineLoadPct: engineLoadPct,
      rpm: rpm,
      clusterEco: clusterEco,
    );
    final isEco = isEcoState(
      consumptionKmL,
      speedKmh,
      pedalPct: pedalPct,
      engineLoadPct: engineLoadPct,
      rpm: rpm,
      clusterEco: clusterEco,
    );

    return AnimatedContainer(
      duration: Duration(milliseconds: isEco ? 60 : 180),
      curve: Curves.easeOutCubic,
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: ringColor, width: 4.5),
        boxShadow: [
          BoxShadow(
            color: ringColor.withValues(alpha: 0.45),
            blurRadius: 10,
            spreadRadius: 1,
          ),
        ],
      ),
      child: Center(
        child: Text(
          isEco ? 'ECO' : '',
          style: TextStyle(
            color: ringColor,
            fontSize: 9,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.5,
          ),
        ),
      ),
    );
  }
}

class SubtleBarGauge extends StatelessWidget {
  final double value;
  final double minValue;
  final double maxValue;
  final Color color;

  const SubtleBarGauge({
    super.key,
    required this.value,
    required this.minValue,
    required this.maxValue,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final pct = ((value - minValue) / (maxValue - minValue)).clamp(0.0, 1.0);
    return Container(
      width: 64,
      height: 6,
      decoration: BoxDecoration(
        color: Colors.white12,
        borderRadius: BorderRadius.circular(4),
      ),
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: pct,
        child: Container(
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
      ),
    );
  }
}
