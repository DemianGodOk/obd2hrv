import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bluetooth_serial/flutter_bluetooth_serial.dart';
import 'package:flutter_ringtone_player/flutter_ringtone_player.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import '../models/obd_data.dart';
import '../services/obd_service.dart';
import '../widgets/card_gauges.dart';
import '../widgets/cluster_view.dart';
import '../widgets/hud_view.dart';
import 'settings_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final ObdService _obd = ObdService();
  AppSettings _settings = AppSettings();
  ObdData _data = const ObdData();
  StreamSubscription<ObdData>? _sub;
  DateTime _lastBeep = DateTime.fromMillisecondsSinceEpoch(0);
  String _prevMode = 'valores';
  bool _autoConnectAttempted = false;

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable();
    _sub = _obd.dataStream.listen((d) {
      setState(() => _data = d);
      _checkAlarms(d);
    });
    _loadSettingsAndAutoConnect();
  }

  Future<void> _loadSettingsAndAutoConnect() async {
    final s = await AppSettings.load();
    if (!mounted) return;
    setState(() {
      _settings = s;
      if (s.viewMode == 'valores') _prevMode = 'valores';
    });

    if (_autoConnectAttempted) return;
    _autoConnectAttempted = true;

    final lastAddr = _settings.lastDeviceAddress;
    if (_settings.autoConnectEnabled && lastAddr != null && lastAddr.isNotEmpty) {
      final statuses = await [
        Permission.bluetoothConnect,
        Permission.bluetoothScan,
      ].request();
      final granted = (statuses[Permission.bluetoothConnect]?.isGranted ?? false) ||
          (statuses[Permission.bluetoothScan]?.isGranted ?? false);
      if (!granted || !mounted) return;
      await _obd.trySilentAutoConnect(lastAddr);
    }
  }

  void _playAlarmSound() {
    FlutterRingtonePlayer().play(
      android: AndroidSounds.notification,
      ios: IosSounds.glass,
      looping: false,
      volume: 1.0,
      asAlarm: true,
    );
  }

  void _checkAlarms(ObdData d) {
    if (!_settings.alarmsEnabled) return;
    if (!d.isConnected && !d.isSimulated) return;
    final liters = d.fuelLiters(_settings.tankCapacityLiters);
    final tempAlarm = d.coolantTempC >= _settings.maxTempC;
    final voltAlarm = d.voltageV > 5 && d.voltageV <= _settings.minVoltageV;
    final fuelAlarm = d.fuelPercent > 0 && liters <= _settings.minFuelLiters;

    if (tempAlarm || voltAlarm || fuelAlarm) {
      final now = DateTime.now();
      if (now.difference(_lastBeep).inMilliseconds >= 3500) {
        _lastBeep = now;
        _playAlarmSound();
      }
    }
  }

  Future<void> _connectBluetooth() async {
    await [
      Permission.bluetooth,
      Permission.bluetoothConnect,
      Permission.bluetoothScan,
      Permission.locationWhenInUse,
    ].request();

    try {
      final devices = await _obd.getPairedDevices();
      if (!mounted) return;
      if (devices.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No hay dispositivos Bluetooth emparejados.')),
        );
        return;
      }

      final selected = await showDialog<BluetoothDevice>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF1A1A1A),
          title: const Text('Seleccionar adaptador OBD2'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: devices.length,
              itemBuilder: (_, i) => ListTile(
                leading: const Icon(Icons.bluetooth, color: Colors.cyanAccent),
                title: Text(devices[i].name ?? 'Dispositivo'),
                subtitle: Text(devices[i].address),
                onTap: () => Navigator.pop(ctx, devices[i]),
              ),
            ),
          ),
        ),
      );

      if (selected != null) {
        _settings.lastDeviceAddress = selected.address;
        _settings.lastDeviceName = selected.name ?? 'Dispositivo';
        await _settings.save();
        await _obd.connect(selected);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error Bluetooth: $e')),
        );
      }
    }
  }

  void _setViewMode(String mode) {
    setState(() {
      if (_settings.viewMode == 'valores') _prevMode = 'valores';
      _settings.viewMode = mode;
    });
    _settings.save();
  }

  Future<void> _openSettings() async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => SettingsScreen(
          settings: _settings,
          obdService: _obd,
        ),
      ),
    );
    if (changed == true) {
      setState(() {});
    }
  }

  Color _tempBarColor(double temp) {
    if (temp <= 0) return Colors.white24;
    if (temp >= _settings.maxTempC) return const Color(0xFFFF1744);
    if (temp >= 94) return const Color(0xFFFFD600);
    return const Color(0xFF00E676);
  }

  Color _voltBarColor(double v) {
    if (v <= 5) return Colors.white24;
    if (v <= _settings.minVoltageV || v >= 15.0) return const Color(0xFFFF1744);
    if (v < 12.6 || v > 14.6) return const Color(0xFFFFD600);
    return const Color(0xFF00E676);
  }

  Color _intakeBarColor(double temp) {
    if (temp <= 0) return Colors.white24;
    if (temp >= 60) return const Color(0xFFFF1744);
    if (temp >= 45) return const Color(0xFFFFD600);
    return const Color(0xFF00E676);
  }

  Color _loadBarColor(double load) {
    if (load <= 0) return Colors.white24;
    if (load >= 85) return const Color(0xFFFF1744);
    if (load >= 65) return const Color(0xFFFFD600);
    return const Color(0xFF00E676);
  }

  @override
  void dispose() {
    _sub?.cancel();
    _obd.dispose();
    WakelockPlus.disable();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = Color(_settings.accentColorValue);

    if (_settings.viewMode == 'hud') {
      return HudView(
        speedKmh: _data.speedKmh,
        accentColor: accent,
        onExitHud: () => _setViewMode(_prevMode),
      );
    }

    if (_settings.viewMode == 'tablero') {
      return ClusterView(
        speedKmh: _data.speedKmh,
        rpm: _data.rpm,
        fuelPercent: _data.fuelPercent,
        fuelLiters: _data.fuelLiters(_settings.tankCapacityLiters),
        coolantTempC: _data.coolantTempC,
        maxTempC: _settings.maxTempC,
        voltageV: _data.voltageV,
        consumptionKmL: _data.consumptionKmL,
        autonomyKm: _data.rangeKm(
          _settings.tankCapacityLiters,
          _settings.avgConsumptionKmL,
        ),
        pedalPct: _data.effectivePedalPct,
        engineLoadPct: _data.engineLoadPct,
        clusterEco: _data.clusterEco,
        gear: _data.displayGear,
        cruiseMain: _data.cruiseMain,
        cruiseActive: _data.cruiseActive,
        showGear: _settings.showGear,
        showCruiseControl: _settings.showCruiseControl,
        accentColor: accent,
        isConnected: _data.isConnected,
        isSimulated: _data.isSimulated,
        onExit: () => _setViewMode('valores'),
      );
    }

    final statusColor = _data.isConnected
        ? (_data.isSimulated ? Colors.amber : Colors.greenAccent)
        : Colors.redAccent;
    final statusText = _data.isConnected
        ? (_data.isSimulated ? 'HR-V (DEMO)' : 'HR-V Conectado')
        : 'Desconectado';

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final salir = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: const Color(0xFF1A1A1A),
            title: const Text('Salir de ODBC_HRV'),
            content: const Text('Queres desconectar y cerrar la aplicacion?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancelar'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Salir', style: TextStyle(color: Colors.redAccent)),
              ),
            ],
          ),
        );
        if (salir == true) {
          _obd.stopSimulation();
          await _obd.disconnect();
          WakelockPlus.disable();
          SystemNavigator.pop();
        }
      },
      child: Builder(
        builder: (context) {
          final isLandscape = MediaQuery.of(context).orientation == Orientation.landscape;
          return Scaffold(
            backgroundColor: Colors.black,
            appBar: AppBar(
              backgroundColor: const Color(0xFF0E0E0E),
              toolbarHeight: isLandscape ? 42 : kToolbarHeight,
              titleSpacing: isLandscape ? 12 : NavigationToolbar.kMiddleSpacing,
          title: Row(
            children: [
              Icon(Icons.circle, size: 10, color: statusColor),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  statusText,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 16),
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              icon: Icon(
                _data.isSimulated ? Icons.stop_circle : Icons.play_circle_outline,
                color: _data.isSimulated ? Colors.amber : Colors.white70,
              ),
              tooltip: 'Modo Demo',
              onPressed: () {
                if (_data.isSimulated) {
                  _obd.stopSimulation();
                } else {
                  _obd.startSimulation();
                }
              },
            ),
            IconButton(
              icon: Icon(Icons.bluetooth, color: accent),
              tooltip: 'Conectar OBD2',
              onPressed: _connectBluetooth,
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.dashboard_customize, color: Colors.white70),
              tooltip: 'Cambiar modo',
              color: const Color(0xFF1E1E1E),
              onSelected: _setViewMode,
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'valores', child: Text('Modo Valores')),
                PopupMenuItem(value: 'tablero', child: Text('Modo Tablero')),
                PopupMenuItem(value: 'hud', child: Text('Modo HUD')),
              ],
            ),
            IconButton(
              icon: const Icon(Icons.settings, color: Colors.white70),
              tooltip: 'Configuracion',
              onPressed: _openSettings,
            ),
          ],
        ),
            body: SafeArea(top: false, child: _buildCardsGrid(accent)),
          );
        },
      ),
    );
  }

  Widget _buildCardsGrid(Color accent) {
    final visibleCards = _settings.cards.where((c) => c.visible).toList();
    return LayoutBuilder(
      builder: (context, constraints) {
        final isLandscape = constraints.maxWidth > constraints.maxHeight;
        final totalW = constraints.maxWidth - 20;

        if (!isLandscape) {
          final halfW = (totalW - 10) / 2;
          return SingleChildScrollView(
            padding: const EdgeInsets.all(10),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final card in visibleCards)
                  SizedBox(
                    width: card.span >= 2 ? totalW : halfW,
                    child: _buildCard(card, accent),
                  ),
              ],
            ),
          );
        }

        // Vista horizontal compacta de 2 filas (solo modo horizontal en Valores)
        final speedCard = visibleCards.where((c) => c.id == 'speed').toList();
        final rpmCard = visibleCards.where((c) => c.id == 'rpm').toList();
        final fuelCard = visibleCards.where((c) => c.id == 'fuel').toList();
        final smallCards = visibleCards
            .where((c) => c.id != 'speed' && c.id != 'rpm' && c.id != 'fuel')
            .toList();

        final topRowCards = <CardConfig>[
          ...speedCard,
          ...rpmCard,
          ...fuelCard,
        ];

        final hasTop = topRowCards.isNotEmpty;
        final hasBottom = smallCards.isNotEmpty;

        return Padding(
          padding: const EdgeInsets.fromLTRB(10, 2, 10, 6),
          child: Column(
            children: [
              if (hasTop)
                Expanded(
                  flex: hasBottom ? 52 : 100,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (int i = 0; i < topRowCards.length; i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(
                          flex: topRowCards[i].id == 'fuel' ? 12 : 10,
                          child: _buildCard(topRowCards[i], accent, compact: true),
                        ),
                      ],
                    ],
                  ),
                ),
              if (hasTop && hasBottom) const SizedBox(height: 6),
              if (hasBottom)
                Expanded(
                  flex: hasTop ? 48 : 100,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (int i = 0; i < smallCards.length; i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(
                          child: _buildCard(smallCards[i], accent, compact: true),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCard(CardConfig card, Color accent, {bool compact = false}) {
    final bool large = card.span == 3;
    final double numSize = large ? 54 : (card.span == 2 ? 44 : 36);

    switch (card.id) {
      case 'speed':
        final showCC = _settings.showCruiseControl && (_data.cruiseMain || _data.cruiseActive);
        final showGear = _settings.showGear;
        return _metricBox(
          title: 'VELOCIDAD',
          value: _data.speedKmh.round().toString(),
          unit: 'km/h',
          color: accent,
          numSize: compact ? 40 : numSize,
          compact: compact,
          badge: (!showCC && !showGear)
              ? null
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    if (showCC) _cruiseBadge(showBox: _data.cruiseActive),
                    if (showCC && showGear) const SizedBox(width: 6),
                    if (showGear) _gearBadge(_data.displayGear, isReal: _data.hasRealGear),
                  ],
                ),
          trailing: card.showGauge
              ? (compact
                  ? Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: SizedBox(
                        width: 80,
                        height: 25,
                        child: FittedBox(
                          fit: BoxFit.fill,
                          child: RisingBarGauge(value: _data.speedKmh, maxValue: 180),
                        ),
                      ),
                    )
                  : RisingBarGauge(value: _data.speedKmh, maxValue: 180))
              : null,
        );

      case 'rpm':
        return _metricBox(
          title: 'RPM',
          value: _data.rpm.round().toString(),
          unit: '',
          color: accent,
          numSize: compact ? 34 : numSize,
          compact: compact,
          trailing: card.showGauge
              ? (compact
                  ? Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: SizedBox(
                        width: 80,
                        height: 25,
                        child: FittedBox(
                          fit: BoxFit.fill,
                          child: RisingBarGauge(value: _data.rpm, maxValue: 7000),
                        ),
                      ),
                    )
                  : RisingBarGauge(value: _data.rpm, maxValue: 7000))
              : null,
        );

      case 'temp':
        final alarm = _settings.alarmsEnabled && _data.coolantTempC >= _settings.maxTempC;
        return _metricBox(
          title: 'TEMP MOTOR',
          value: _data.coolantTempC.round().toString(),
          unit: '\u00B0C',
          color: accent,
          numSize: numSize,
          alarm: alarm,
          trailing: card.showGauge
              ? VerticalBarGauge(
                  value: _data.coolantTempC,
                  minValue: 40,
                  maxValue: 115,
                  color: _tempBarColor(_data.coolantTempC),
                  thermometerStyle: true,
                )
              : null,
        );

      case 'volt':
        final alarm = _settings.alarmsEnabled &&
            _data.voltageV > 5 &&
            _data.voltageV <= _settings.minVoltageV;
        return _metricBox(
          title: 'VOLTAJE',
          value: _data.voltageV.toStringAsFixed(1),
          unit: 'V',
          color: accent,
          numSize: numSize,
          alarm: alarm,
          trailing: card.showGauge
              ? VerticalBarGauge(
                  value: _data.voltageV,
                  minValue: 11.0,
                  maxValue: 15.0,
                  color: _voltBarColor(_data.voltageV),
                )
              : null,
        );

      case 'fuel':
        final liters = _data.fuelLiters(_settings.tankCapacityLiters);
        final range = _data.rangeKm(_settings.tankCapacityLiters, _settings.avgConsumptionKmL);
        final alarm = _settings.alarmsEnabled &&
            _data.fuelPercent > 0 &&
            liters <= _settings.minFuelLiters;
        final titleFuel = compact
            ? 'CONSUMO'
            : (_data.hasRealRange ? 'CONSUMO / NAFTA (REAL)' : 'CONSUMO / NAFTA');
        return Container(
          padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 14, vertical: compact ? 10 : 14),
          decoration: BoxDecoration(
            color: alarm ? const Color(0xFF3A0D0D) : const Color(0xFF141414),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: alarm ? Colors.redAccent : Colors.white12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              SizedBox(
                height: compact ? 34 : null,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Text(
                      titleFuel,
                      style: const TextStyle(color: Colors.white54, fontSize: 12, letterSpacing: 1),
                    ),
                    if (card.showGauge)
                      SizedBox(
                        width: compact ? 30 : 38,
                        height: compact ? 30 : 38,
                        child: FittedBox(
                          fit: BoxFit.contain,
                          child: EcoRingGauge(
                            consumptionKmL: _data.consumptionKmL,
                            speedKmh: _data.speedKmh,
                            userColor: accent,
                            pedalPct: _data.effectivePedalPct,
                            engineLoadPct: _data.engineLoadPct,
                            rpm: _data.rpm,
                            clusterEco: _data.clusterEco,
                            size: compact ? 30 : 38,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (compact)
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          _inlineVal(_data.consumptionKmL.toStringAsFixed(1), 'km/L', accent, 30),
                          const SizedBox(width: 12),
                          _inlineVal(liters.toStringAsFixed(1), 'L', accent, 30),
                          const SizedBox(width: 12),
                          _inlineVal(range.round().toString(), 'km', accent, 30),
                        ],
                      ),
                    ),
                  ),
                )
              else ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 14,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.end,
                  children: [
                    _inlineVal(_data.consumptionKmL.toStringAsFixed(1), 'km/L', accent, 30),
                    _inlineVal(liters.toStringAsFixed(1), 'L', accent, 30),
                    _inlineVal(range.round().toString(), 'km', accent, 30),
                  ],
                ),
              ],
            ],
          ),
        );

      case 'intake':
        return _metricBox(
          title: 'AIRE ADMISION',
          value: _data.intakeTempC.round().toString(),
          unit: '\u00B0C',
          color: accent,
          numSize: numSize,
          bottomBar: card.showGauge
              ? SubtleBarGauge(
                  value: _data.intakeTempC,
                  minValue: 10,
                  maxValue: 75,
                  color: _intakeBarColor(_data.intakeTempC),
                )
              : null,
        );

      case 'load':
      default:
        return _metricBox(
          title: 'CARGA MOTOR',
          value: _data.engineLoadPct.round().toString(),
          unit: '%',
          color: accent,
          numSize: numSize,
          bottomBar: card.showGauge
              ? SubtleBarGauge(
                  value: _data.engineLoadPct,
                  minValue: 0,
                  maxValue: 100,
                  color: _loadBarColor(_data.engineLoadPct),
                )
              : null,
        );
    }
  }

  Widget _cruiseBadge({required bool showBox}) {
    const col = Color(0xFF00E676);
    return Container(
      width: 38,
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      alignment: Alignment.center,
      decoration: showBox
          ? BoxDecoration(
              color: col.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: col),
            )
          : null,
      child: const FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          'CC',
          style: TextStyle(
            color: col,
            fontWeight: FontWeight.w900,
            fontSize: 16,
            height: 1.0,
          ),
        ),
      ),
    );
  }

  Widget _gearBadge(String gear, {required bool isReal}) {
    final isPark = gear == 'P' || gear == 'N';
    final borderColor = !isReal
        ? Colors.white24
        : (isPark ? Colors.greenAccent : Colors.orangeAccent);
    final textColor = !isReal
        ? Colors.white38
        : (isPark ? Colors.greenAccent : Colors.orangeAccent);
    return Container(
      width: 38,
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: borderColor.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: borderColor),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          gear,
          style: TextStyle(
            color: textColor,
            fontWeight: FontWeight.w900,
            fontSize: 16,
            height: 1.0,
          ),
        ),
      ),
    );
  }

  Widget _inlineVal(String val, String unit, Color col, double size) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(val, style: TextStyle(color: col, fontSize: size, fontWeight: FontWeight.bold)),
        const SizedBox(width: 3),
        Text(unit, style: const TextStyle(color: Colors.white54, fontSize: 14)),
      ],
    );
  }

  Widget _metricBox({
    required String title,
    required String value,
    required String unit,
    required Color color,
    required double numSize,
    bool compact = false,
    bool alarm = false,
    Widget? badge,
    Widget? trailing,
    Widget? bottomBar,
  }) {
    final valueRow = Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: compact ? CrossAxisAlignment.end : CrossAxisAlignment.center,
      children: [
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: compact ? Alignment.bottomLeft : Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  value,
                  style: TextStyle(
                    color: color,
                    fontSize: numSize,
                    fontWeight: FontWeight.bold,
                    height: 1.0,
                  ),
                ),
                if (unit.isNotEmpty) ...[
                  const SizedBox(width: 4),
                  Text(unit, style: const TextStyle(color: Colors.white54, fontSize: 16)),
                ],
              ],
            ),
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 8),
          trailing,
        ],
      ],
    );

    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 14, vertical: compact ? 10 : 14),
      decoration: BoxDecoration(
        color: alarm ? const Color(0xFF3A0D0D) : const Color(0xFF141414),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: alarm ? Colors.redAccent : Colors.white12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: compact ? 34 : null,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text(title, style: const TextStyle(color: Colors.white54, fontSize: 12, letterSpacing: 1)),
                if (badge != null) badge,
              ],
            ),
          ),
          if (compact)
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: valueRow,
              ),
            )
          else ...[
            const SizedBox(height: 8),
            valueRow,
          ],
          if (bottomBar != null) ...[
            const SizedBox(height: 8),
            bottomBar,
          ],
        ],
      ),
    );
  }
}
