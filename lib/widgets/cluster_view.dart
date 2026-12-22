import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'card_gauges.dart';

class ClusterView extends StatefulWidget {
  final double speedKmh;
  final double rpm;
  final double fuelPercent;
  final double fuelLiters;
  final double coolantTempC;
  final double maxTempC;
  final double voltageV;
  final double consumptionKmL;
  final double autonomyKm;
  final double? pedalPct;
  final double? engineLoadPct;
  final bool? clusterEco;
  final String gear;
  final bool cruiseMain;
  final bool cruiseActive;
  final bool showGear;
  final bool showCruiseControl;
  final Color accentColor;
  final bool isConnected;
  final bool isSimulated;
  final VoidCallback onExit;

  const ClusterView({
    super.key,
    required this.speedKmh,
    required this.rpm,
    required this.fuelPercent,
    required this.fuelLiters,
    required this.coolantTempC,
    required this.maxTempC,
    required this.voltageV,
    required this.consumptionKmL,
    required this.autonomyKm,
    this.pedalPct,
    this.engineLoadPct,
    this.clusterEco,
    required this.gear,
    this.cruiseMain = false,
    this.cruiseActive = false,
    this.showGear = true,
    this.showCruiseControl = true,
    required this.accentColor,
    required this.isConnected,
    required this.isSimulated,
    required this.onExit,
  });

  @override
  State<ClusterView> createState() => _ClusterViewState();
}

class _ClusterViewState extends State<ClusterView> {
  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ecoColor = EcoRingGauge.computeEcoColor(
      widget.consumptionKmL,
      widget.speedKmh,
      widget.accentColor,
      pedalPct: widget.pedalPct,
      engineLoadPct: widget.engineLoadPct,
      rpm: widget.rpm,
      clusterEco: widget.clusterEco,
    );
    final isEco = EcoRingGauge.isEcoState(
      widget.consumptionKmL,
      widget.speedKmh,
      pedalPct: widget.pedalPct,
      engineLoadPct: widget.engineLoadPct,
      rpm: widget.rpm,
      clusterEco: widget.clusterEco,
    );

    final statusColor = widget.isConnected
        ? (widget.isSimulated ? Colors.amber : Colors.greenAccent)
        : Colors.redAccent;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: Column(
              children: [
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final w = constraints.maxWidth;
                      final h = constraints.maxHeight;
                      final isPortrait = h > w;

                      final radius = isPortrait
                          ? min(w * 0.32, h * 0.34)
                          : min(w * 0.28, h * 0.43);
                      final sideRadius = radius + 34.0;
                      final centerY = h * 0.56;

                      final double iconTop = isPortrait
                          ? max(44.0, centerY - sideRadius - 30)
                          : centerY - 24;
                      final double iconSideOffset = isPortrait
                          ? 22.0
                          : max(16.0, (w / 2) - sideRadius - 82);

                      final double speedFont = (radius * 0.64).clamp(50.0, 96.0);
                      final double gearFont = (radius * 0.22).clamp(20.0, 34.0);
                      final double rpmValueFont = (radius * 0.14).clamp(15.0, 22.0);

                      return Stack(
                        children: [
                          CustomPaint(
                            size: Size(w, h),
                            painter: _ClusterPainter(
                              rpmPct: (widget.rpm / 7000.0).clamp(0.0, 1.0),
                              fuelPct: (widget.fuelPercent / 100.0).clamp(0.0, 1.0),
                              tempPct: ((widget.coolantTempC - 40.0) / 80.0).clamp(0.0, 1.0),
                              ecoColor: ecoColor,
                              radius: radius,
                              sideRadius: sideRadius,
                              centerY: centerY,
                            ),
                          ),

                          Positioned(
                            left: iconSideOffset,
                            top: iconTop,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.local_gas_station,
                                  color: widget.fuelPercent > 0 && widget.fuelPercent <= 18
                                      ? Colors.redAccent
                                      : Colors.white70,
                                  size: 20,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${widget.fuelLiters.toStringAsFixed(1)} L',
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),

                          Positioned(
                            right: iconSideOffset,
                            top: iconTop,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.thermostat,
                                  color: widget.coolantTempC >= widget.maxTempC
                                      ? Colors.redAccent
                                      : Colors.white70,
                                  size: 20,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${widget.coolantTempC.round()}°C',
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),

                          Positioned(
                            left: 0,
                            right: 0,
                            top: centerY - (radius * 0.44) - 23,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  height: 22,
                                  child: Center(
                                    child: AnimatedOpacity(
                                      opacity: isEco ? 1.0 : 0.0,
                                      duration: Duration(milliseconds: isEco ? 80 : 200),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF00E676).withValues(alpha: 0.18),
                                          borderRadius: BorderRadius.circular(10),
                                          border: Border.all(color: const Color(0xFF00E676)),
                                        ),
                                        child: const Text(
                                          'ECO',
                                          style: TextStyle(
                                            color: Color(0xFF00E676),
                                            fontSize: 9,
                                            fontWeight: FontWeight.bold,
                                            letterSpacing: 1.2,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  widget.speedKmh.round().toString(),
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: speedFont,
                                    fontWeight: FontWeight.w900,
                                    fontStyle: FontStyle.italic,
                                    height: 0.95,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                const Text(
                                  'km/h',
                                  style: TextStyle(
                                    color: Colors.white54,
                                    fontSize: 12,
                                    letterSpacing: 1,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  widget.rpm.round().toString(),
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: rpmValueFont,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const Text(
                                  'RPM',
                                  style: TextStyle(
                                    color: Colors.white54,
                                    fontSize: 12,
                                    letterSpacing: 1,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Builder(
                                  builder: (context) {
                                    final gearStyle = TextStyle(
                                      color: widget.gear == '--'
                                          ? Colors.white38
                                          : (widget.gear == 'N' || widget.gear == 'P'
                                              ? const Color(0xFF00E676)
                                              : const Color(0xFFFF9100)),
                                      fontSize: gearFont,
                                      fontWeight: FontWeight.w900,
                                      height: 1.0,
                                    );
                                    final textScaler = MediaQuery.textScalerOf(context);
                                    final scaledGearFont = textScaler.scale(gearFont);
                                    final gearTp = TextPainter(
                                      text: TextSpan(text: 'D', style: gearStyle),
                                      textDirection: TextDirection.ltr,
                                      textScaler: textScaler,
                                    )..layout();
                                    final baseline = gearTp.computeDistanceToActualBaseline(TextBaseline.alphabetic);

                                    // Centro vertical exacto de la letra mayuscula de cambio (P/R/N/D/S)
                                    final capHeight = scaledGearFont * 0.712;
                                    final letterCenterY = baseline - (capHeight / 2.0);

                                    // Grilla fija para que ni 'CC' ni la letra del cambio se muevan 1 px
                                    final layoutH = scaledGearFont * 1.06;
                                    final boxW = layoutH * 1.52;
                                    final rowH = max(gearTp.height, layoutH + 4.0);
                                    final gearTop = (rowH / 2.0) - letterCenterY;
                                    final boxTop = (rowH - layoutH) / 2.0;

                                    // Recuadro proporcionado (misma relacion alto/ancho que en Valores y aire igual en los 4 lados de CC)
                                    final rectH = scaledGearFont * 0.88;
                                    final rectTopInBox = ((layoutH - rectH) / 2.0) + (scaledGearFont * 0.030);
                                    final rectSideInset = scaledGearFont * 0.16;

                                    final showCC = widget.showCruiseControl && (widget.cruiseMain || widget.cruiseActive);
                                    final showBox = widget.cruiseActive;

                                    Widget buildCcBox() {
                                      const col = Color(0xFF00E676);
                                      const ccFontFactor = 0.76;
                                      final ccFont = gearFont * ccFontFactor;
                                      final ccStyle = TextStyle(
                                        color: col,
                                        fontSize: ccFont,
                                        fontWeight: FontWeight.w900,
                                        height: 1.0,
                                      );
                                      final ccTp = TextPainter(
                                        text: TextSpan(text: 'CC', style: ccStyle),
                                        textDirection: TextDirection.ltr,
                                        textScaler: textScaler,
                                      )..layout();
                                      final ccBaseline = ccTp.computeDistanceToActualBaseline(TextBaseline.alphabetic);
                                      final ccCapH = textScaler.scale(ccFont) * 0.712;
                                      final ccGlyphCenterY = ccBaseline - (ccCapH / 2.0);
                                      final ccDy = (ccTp.height / 2.0) - ccGlyphCenterY;

                                      return SizedBox(
                                        width: boxW,
                                        height: layoutH,
                                        child: Stack(
                                          alignment: Alignment.center,
                                          children: [
                                            if (showBox)
                                              Positioned(
                                                top: rectTopInBox,
                                                left: rectSideInset,
                                                right: rectSideInset,
                                                height: rectH,
                                                child: Container(
                                                  decoration: BoxDecoration(
                                                    color: col.withValues(alpha: 0.14),
                                                    borderRadius: BorderRadius.circular(7),
                                                    border: Border.all(color: col, width: 1.4),
                                                  ),
                                                ),
                                              ),
                                            Transform.translate(
                                              offset: Offset(0, ccDy),
                                              child: Text('CC', style: ccStyle),
                                            ),
                                          ],
                                        ),
                                      );
                                    }

                                    if (!widget.showGear) {
                                      return SizedBox(
                                        height: rowH,
                                        child: Center(
                                          child: showCC ? buildCcBox() : const SizedBox.shrink(),
                                        ),
                                      );
                                    }

                                    final slotW = boxW + 10.0;
                                    return SizedBox(
                                      height: rowH,
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          SizedBox(
                                            width: slotW,
                                            height: rowH,
                                            child: Stack(
                                              children: [
                                                Positioned(
                                                  top: boxTop,
                                                  right: 10.0,
                                                  child: AnimatedOpacity(
                                                    opacity: showCC ? 1.0 : 0.0,
                                                    duration: const Duration(milliseconds: 140),
                                                    child: buildCcBox(),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          Padding(
                                            padding: EdgeInsets.only(top: max(0.0, gearTop)),
                                            child: Text(widget.gear, style: gearStyle),
                                          ),
                                          SizedBox(width: slotW),
                                        ],
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),

                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                  decoration: const BoxDecoration(
                    color: Color(0xFF0B0B0B),
                    border: Border(top: BorderSide(color: Colors.white12)),
                  ),
                  child: Wrap(
                    alignment: WrapAlignment.spaceEvenly,
                    spacing: 18,
                    runSpacing: 6,
                    children: [
                      _bottomStat(
                        'CONSUMO',
                        '${widget.consumptionKmL.toStringAsFixed(1)} km/L',
                        widget.accentColor,
                      ),
                      _bottomStat(
                        'NAFTA',
                        '${widget.fuelLiters.toStringAsFixed(1)} L',
                        widget.accentColor,
                      ),
                      _bottomStat(
                        'AUTONOMIA',
                        '${widget.autonomyKm.round()} km',
                        widget.accentColor,
                      ),
                      _bottomStat(
                        'BATERIA',
                        '${widget.voltageV.toStringAsFixed(1)} V',
                        widget.accentColor,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          Positioned(
            top: 14,
            left: 16,
            child: Row(
              children: [
                Icon(Icons.circle, size: 9, color: statusColor),
                const SizedBox(width: 6),
                Text(
                  widget.isSimulated ? 'DEMO' : (widget.isConnected ? 'HR-V' : 'OFF'),
                  style: const TextStyle(color: Colors.white38, fontSize: 11),
                ),
              ],
            ),
          ),

          Positioned(
            top: 8,
            right: 10,
            child: IconButton(
              icon: const Icon(Icons.close_fullscreen, color: Colors.white38, size: 24),
              tooltip: 'Salir de Modo Tablero',
              onPressed: widget.onExit,
            ),
          ),
        ],
      ),
    );
  }

  Widget _bottomStat(String label, String value, Color valueColor) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label: ',
          style: const TextStyle(color: Colors.white38, fontSize: 11, letterSpacing: 0.6),
        ),
        Text(
          value,
          style: TextStyle(color: valueColor, fontSize: 14, fontWeight: FontWeight.bold),
        ),
      ],
    );
  }
}

class _ClusterPainter extends CustomPainter {
  final double rpmPct;
  final double fuelPct;
  final double tempPct;
  final Color ecoColor;
  final double radius;
  final double sideRadius;
  final double centerY;

  _ClusterPainter({
    required this.rpmPct,
    required this.fuelPct,
    required this.tempPct,
    required this.ecoColor,
    required this.radius,
    required this.sideRadius,
    required this.centerY,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, centerY);

    final ecoRect = Rect.fromCircle(center: center, radius: radius + 15);
    canvas.drawArc(
      ecoRect,
      pi * 0.78,
      pi * 1.44,
      false,
      Paint()
        ..color = ecoColor.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    canvas.drawArc(
      ecoRect,
      pi * 0.78,
      pi * 1.44,
      false,
      Paint()
        ..color = ecoColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.5
        ..strokeCap = StrokeCap.round,
    );

    const totalSegs = 28;
    const startAngle = pi * 0.80;
    const sweepTotal = pi * 1.40;
    final step = sweepTotal / totalSegs;
    final segSweep = step * 0.72;

    for (int i = 0; i < totalSegs; i++) {
      final frac = (i + 1) / totalSegs;
      final isActive = rpmPct > 0.005 && frac <= rpmPct + (0.4 / totalSegs);
      final isRedZone = i >= 22;
      final isAmberZone = i >= 18 && i < 22;

      Color activeColor = Colors.white;
      if (isRedZone) {
        activeColor = const Color(0xFFFF1744);
      } else if (isAmberZone) {
        activeColor = const Color(0xFFFFD600);
      }

      final color = isActive
          ? activeColor
          : (isRedZone ? Colors.red.withValues(alpha: 0.22) : Colors.white12);

      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle + i * step,
        segSweep,
        false,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = (radius * 0.11).clamp(9.0, 16.0),
      );
    }

    for (int n = 0; n <= 7; n++) {
      final angle = startAngle + (n / 7.0) * sweepTotal;
      final labelRadius = radius - (radius * 0.16).clamp(15.0, 24.0);
      final pos = Offset(
        center.dx + labelRadius * cos(angle),
        center.dy + labelRadius * sin(angle),
      );
      _drawText(
        canvas,
        '$n',
        pos,
        TextStyle(
          color: n >= 6 ? Colors.redAccent : Colors.white54,
          fontSize: (radius * 0.095).clamp(10.0, 13.0),
          fontWeight: FontWeight.bold,
        ),
      );
    }

    _drawSideBar(
      canvas: canvas,
      center: center,
      radius: sideRadius,
      startAngle: pi * 0.78,
      sweepAngle: pi * 0.44,
      pct: fuelPct,
      isFuel: true,
    );
    _drawText(
      canvas,
      'E',
      Offset(
        center.dx + (sideRadius + 14) * cos(pi * 0.76),
        center.dy + (sideRadius + 14) * sin(pi * 0.76),
      ),
      const TextStyle(color: Colors.redAccent, fontSize: 12, fontWeight: FontWeight.bold),
    );
    _drawText(
      canvas,
      'F',
      Offset(
        center.dx + (sideRadius + 14) * cos(pi * 1.24),
        center.dy + (sideRadius + 14) * sin(pi * 1.24),
      ),
      const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.bold),
    );

    _drawSideBar(
      canvas: canvas,
      center: center,
      radius: sideRadius,
      startAngle: pi * 0.22,
      sweepAngle: -pi * 0.44,
      pct: tempPct,
      isFuel: false,
    );
    _drawText(
      canvas,
      'C',
      Offset(
        center.dx + (sideRadius + 14) * cos(pi * 0.24),
        center.dy + (sideRadius + 14) * sin(pi * 0.24),
      ),
      const TextStyle(color: Colors.lightBlueAccent, fontSize: 12, fontWeight: FontWeight.bold),
    );
    _drawText(
      canvas,
      'H',
      Offset(
        center.dx + (sideRadius + 14) * cos(-pi * 0.24),
        center.dy + (sideRadius + 14) * sin(-pi * 0.24),
      ),
      const TextStyle(color: Colors.redAccent, fontSize: 12, fontWeight: FontWeight.bold),
    );
  }

  void _drawSideBar({
    required Canvas canvas,
    required Offset center,
    required double radius,
    required double startAngle,
    required double sweepAngle,
    required double pct,
    required bool isFuel,
  }) {
    const segs = 10;
    final step = sweepAngle / segs;
    for (int i = 0; i < segs; i++) {
      final frac = (i + 1) / segs;
      final active = pct > 0.005 && frac <= pct + 0.05;

      Color activeColor;
      if (isFuel) {
        if (i <= 1) {
          activeColor = const Color(0xFFFF1744);
        } else if (i <= 3) {
          activeColor = const Color(0xFFFFD600);
        } else {
          activeColor = const Color(0xFF00E676);
        }
      } else {
        if (i >= 8) {
          activeColor = const Color(0xFFFF1744);
        } else if (i >= 6) {
          activeColor = const Color(0xFFFFD600);
        } else {
          activeColor = const Color(0xFF00E676);
        }
      }

      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle + i * step,
        step * 0.72,
        false,
        Paint()
          ..color = active ? activeColor : Colors.white12
          ..style = PaintingStyle.stroke
          ..strokeWidth = 10,
      );
    }
  }

  void _drawText(Canvas canvas, String text, Offset center, TextStyle style) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(center.dx - tp.width / 2, center.dy - tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant _ClusterPainter old) =>
      old.rpmPct != rpmPct ||
      old.fuelPct != fuelPct ||
      old.tempPct != tempPct ||
      old.ecoColor != ecoColor ||
      old.radius != radius ||
      old.centerY != centerY;
}
