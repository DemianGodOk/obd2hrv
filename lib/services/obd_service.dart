import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter_bluetooth_serial/flutter_bluetooth_serial.dart';
import '../models/obd_data.dart';

class _ClusterSnapshot {
  final double? fuelPercent;
  final double? rangeKm;

  const _ClusterSnapshot({this.fuelPercent, this.rangeKm});
}

class _ClusterIndicators {
  final bool? cruiseMain;
  final bool? cruiseActive;
  final bool? clusterEco;

  const _ClusterIndicators({
    this.cruiseMain,
    this.cruiseActive,
    this.clusterEco,
  });
}

class ObdService {
  BluetoothConnection? _connection;
  final _dataController = StreamController<ObdData>.broadcast();
  Stream<ObdData> get dataStream => _dataController.stream;

  ObdData _current = const ObdData();
  ObdData get current => _current;

  bool get isRealConnected =>
      _connection != null && _connection!.isConnected && !_isSimulating;

  bool _isPolling = false;
  bool _isDiagnosticRunning = false;
  bool _isSimulating = false;
  Timer? _simTimer;
  double _simTick = 0;

  String _buffer = '';
  Completer<String>? _pendingResponse;
  StreamSubscription<Uint8List>? _btSub;

  bool _isMonitoring = false;
  String _monitorBuffer = '';
  Completer<void>? _monitorStopped;

  bool _supportsMaf = true;
  int _mafMisses = 0;
  bool _supportsPedal0149 = true;
  int _pedal0149Misses = 0;
  bool _supportsThrottle0111 = true;
  int _throttle0111Misses = 0;

  final List<double> _voltSamples = [];
  static const int _voltWindow = 6;

  void _emit(ObdData data) {
    _current = data;
    if (!_dataController.isClosed) {
      _dataController.add(data);
    }
  }

  Future<List<BluetoothDevice>> getPairedDevices() async {
    return await FlutterBluetoothSerial.instance.getBondedDevices();
  }

  Future<void> connect(BluetoothDevice device) async {
    stopSimulation();
    await disconnect();

    _supportsMaf = true;
    _mafMisses = 0;
    _supportsPedal0149 = true;
    _pedal0149Misses = 0;
    _supportsThrottle0111 = true;
    _throttle0111Misses = 0;
    _voltSamples.clear();

    _connection = await BluetoothConnection.toAddress(device.address);
    _buffer = '';
    _isMonitoring = false;
    _monitorBuffer = '';

    _btSub = _connection!.input!.listen(
      (Uint8List chunk) {
        final text = ascii.decode(chunk, allowInvalid: true);

        if (_isMonitoring) {
          if (_monitorBuffer.length < 6000) {
            _monitorBuffer += text;
          }
          if (text.contains('>')) {
            _isMonitoring = false;
            if (_monitorStopped != null && !_monitorStopped!.isCompleted) {
              _monitorStopped!.complete();
            }
          }
          return;
        }

        _buffer += text;
        if (_buffer.contains('>')) {
          final resp = _buffer.replaceAll('>', '').trim();
          _buffer = '';
          if (_pendingResponse != null && !_pendingResponse!.isCompleted) {
            _pendingResponse!.complete(resp);
          }
        }
      },
      onDone: () => disconnect(),
      onError: (_) => disconnect(),
    );

    await _initElmStandard();

    _emit(_current.copyWith(isConnected: true, isSimulated: false));
    _startPolling();
  }

  /// Intento silencioso de reconexion al ultimo dispositivo conocido.
  /// Si falla, no emite errores ni modifica el estado visible.
  Future<bool> trySilentAutoConnect(String address) async {
    if (address.trim().isEmpty || isRealConnected || _isSimulating) {
      return false;
    }
    try {
      final devices = await getPairedDevices();
      final match = devices.cast<BluetoothDevice?>().firstWhere(
            (d) => d?.address.toUpperCase() == address.toUpperCase(),
            orElse: () => null,
          );
      if (match == null) return false;
      await connect(match).timeout(const Duration(seconds: 6));
      return isRealConnected;
    } catch (_) {
      await _cleanupFailedConnect();
      return false;
    }
  }

  Future<void> _cleanupFailedConnect() async {
    _isPolling = false;
    _isMonitoring = false;
    _isDiagnosticRunning = false;
    await _btSub?.cancel();
    _btSub = null;
    try {
      await _connection?.close();
    } catch (_) {}
    _connection = null;
  }

  Future<void> _initElmStandard() async {
    await _sendCommand('ATZ', timeoutMs: 2000);
    await _sendCommand('ATE0');
    await _sendCommand('ATL0');
    await _sendCommand('ATS0');
    await _sendCommand('ATH0');
    await _sendCommand('ATSP7');
    await _sendCommand('ATCP18');
    await _sendCommand('ATCAF1');
    await _sendCommand('ATCFC1');
    await _sendCommand('ATCRA');
    await _sendCommand('ATAR');
    await _sendCommand('ATSHDB33F1');
  }

  Future<void> _restoreStandardObd() async {
    await _sendCommand('ATCSM0');
    await _sendCommand('ATCRA');
    await _sendCommand('ATAR');
    await _sendCommand('ATE0');
    await _sendCommand('ATL0');
    await _sendCommand('ATS0');
    await _sendCommand('ATH0');
    await _sendCommand('ATSP7');
    await _sendCommand('ATCP18');
    await _sendCommand('ATCAF1');
    await _sendCommand('ATCFC1');
    await _sendCommand('ATSHDB33F1');
  }

  Future<String> _sendCommand(String cmd, {int timeoutMs = 800}) async {
    if (_connection == null || !_connection!.isConnected) return '';
    _pendingResponse = Completer<String>();
    _buffer = '';
    _connection!.output.add(ascii.encode('$cmd\r'));
    await _connection!.output.allSent;

    try {
      return await _pendingResponse!.future.timeout(
        Duration(milliseconds: timeoutMs),
        onTimeout: () => '',
      );
    } catch (_) {
      return '';
    }
  }

  Future<String> _monitorPassive(int durationMs) async {
    if (_connection == null || !_connection!.isConnected) return '';
    _monitorBuffer = '';
    _monitorStopped = Completer<void>();
    _isMonitoring = true;

    _connection!.output.add(ascii.encode('ATMA\r'));
    await _connection!.output.allSent;

    await Future.any([
      _monitorStopped!.future,
      Future.delayed(Duration(milliseconds: durationMs)),
    ]);

    if (_isMonitoring) {
      _connection!.output.add(ascii.encode('\r'));
      await _connection!.output.allSent;
      try {
        await _monitorStopped!.future.timeout(const Duration(milliseconds: 700));
      } catch (_) {
        _isMonitoring = false;
      }
    }

    final captured = _monitorBuffer;
    _monitorBuffer = '';
    await _sendCommand('AT', timeoutMs: 400);
    return captured;
  }

  bool _isNoData(String resp) {
    final up = resp.toUpperCase();
    return up.contains('NO DATA') ||
        up.contains('ERROR') ||
        up.contains('UNABLE') ||
        up.contains('?') ||
        up.contains('7F2231');
  }

  double _smoothVoltage(double newVolt) {
    _voltSamples.add(newVolt);
    if (_voltSamples.length > _voltWindow) {
      _voltSamples.removeAt(0);
    }
    final sum = _voltSamples.reduce((a, b) => a + b);
    return sum / _voltSamples.length;
  }

  String _cleanIsoTpHex(String raw) {
    final noFrames = raw.replaceAll(RegExp(r'[0-9A-Fa-f]:'), '');
    return noFrames.replaceAll(RegExp(r'[^0-9A-Fa-f]'), '').toUpperCase();
  }

  double? _parseHondaFuel227029(String raw) {
    if (raw.isEmpty || _isNoData(raw)) return null;
    final clean = _cleanIsoTpHex(raw);
    final idx = clean.indexOf('627029');
    if (idx == -1) return null;

    final start = idx + 6 + 20;
    if (clean.length < start + 4) return null;

    final rawVal = int.tryParse(clean.substring(start, start + 4), radix: 16);
    if (rawVal == null) return null;

    final liters = rawVal / 100.0;
    if (liters < 0 || liters > 60) return null;

    return ((liters / 50.0) * 100.0).clamp(0.0, 100.0);
  }

  double? _parseHondaRange22702A(String raw) {
    if (raw.isEmpty || _isNoData(raw)) return null;
    final clean = _cleanIsoTpHex(raw);
    final idx = clean.indexOf('62702A');
    if (idx == -1) return null;

    final payload = clean.substring(idx + 6);
    for (final byteOffset in const [12, 10, 11]) {
      final start = byteOffset * 2;
      if (payload.length < start + 4) continue;
      final val = int.tryParse(payload.substring(start, start + 4), radix: 16);
      if (val != null && val > 5 && val < 1500) {
        return val.toDouble();
      }
    }
    return null;
  }

  /// Decodifica testigos reales del tablero DA60 -> 227020:
  /// - Byte 27 bit 6 (0x40): CRUISE MAIN habilitado
  /// - Byte 27 bit 7 (0x80): CRUISE CONTROL establecido (SET)
  ({bool cruiseMain, bool cruiseActive})? _parseHonda227020(String raw) {
    if (raw.isEmpty || _isNoData(raw)) return null;
    final clean = _cleanIsoTpHex(raw);
    final idx = clean.indexOf('627020');
    if (idx == -1) return null;

    final payload = clean.substring(idx + 6);
    int? b27;
    final anchored = RegExp(r'20[0-9A-F]{2}0000C0([0-9A-F]{2})00000000').firstMatch(payload);
    if (anchored != null) {
      b27 = int.tryParse(anchored.group(1)!, radix: 16);
    } else if (payload.length >= 56 && payload.substring(52, 54) == 'C0') {
      b27 = int.tryParse(payload.substring(54, 56), radix: 16);
    } else {
      final fallback = RegExp(r'00C0(00|40|80|C0)000000').firstMatch(payload);
      if (fallback != null) {
        b27 = int.tryParse(fallback.group(1)!, radix: 16);
      }
    }
    if (b27 == null) return null;

    final setOn = (b27 & 0x80) != 0;
    final mainOn = (b27 & 0x40) != 0 || setOn;
    return (
      cruiseMain: mainOn,
      cruiseActive: setOn,
    );
  }

  /// Decodifica estado ECO del tablero DA60 -> 22702B:
  /// - Byte 6 == 0x03 (corte/desaceleracion eficiente 01F4)
  /// - Byte 6 == 0x04 con consumo instantaneo del tablero >= 14.0 km/L (Bytes 10..11 >= 140)
  bool? _parseHondaClusterEco22702B(String raw) {
    if (raw.isEmpty || _isNoData(raw)) return null;
    final clean = _cleanIsoTpHex(raw);
    final idx = clean.indexOf('62702B');
    if (idx == -1) return null;
    final payload = clean.substring(idx + 6);
    if (payload.length < 24 || !payload.startsWith('CC')) return null;
    final b6 = int.tryParse(payload.substring(12, 14), radix: 16);
    if (b6 == null) return null;
    if (b6 == 0x03) return true;
    if (b6 == 0x04) {
      final rawKml10 = int.tryParse(payload.substring(20, 24), radix: 16);
      if (rawKml10 != null) return rawKml10 >= 140;
    }
    return false;
  }

  Future<_ClusterIndicators> _readHondaClusterIndicators({bool includeEco = false}) async {
    await _sendCommand('ATSHDA60F1');
    await _sendCommand('ATCRA18DAF160');
    await _sendCommand('ATCAF1');
    await _sendCommand('ATCFC1');

    final raw7020 = await _sendCommand('227020', timeoutMs: 1100);
    String raw702B = '';
    if (includeEco) {
      raw702B = await _sendCommand('22702B', timeoutMs: 1100);
    }

    await _sendCommand('ATCRA');
    await _sendCommand('ATAR');
    await _sendCommand('ATSHDB33F1');

    final p20 = _parseHonda227020(raw7020);
    final pEco = includeEco ? _parseHondaClusterEco22702B(raw702B) : null;
    return _ClusterIndicators(
      cruiseMain: p20?.cruiseMain,
      cruiseActive: p20?.cruiseActive,
      clusterEco: pEco,
    );
  }

  Future<_ClusterSnapshot> _readHondaClusterData() async {
    await _sendCommand('ATSHDA60F1');
    await _sendCommand('ATCRA18DAF160');
    await _sendCommand('ATCAF1');
    await _sendCommand('ATCFC1');

    final rawFuel = await _sendCommand('227029', timeoutMs: 1500);
    final rawRange = await _sendCommand('22702A', timeoutMs: 1500);

    await _sendCommand('ATCRA');
    await _sendCommand('ATAR');
    await _sendCommand('ATSHDB33F1');

    return _ClusterSnapshot(
      fuelPercent: _parseHondaFuel227029(rawFuel),
      rangeKm: _parseHondaRange22702A(rawRange),
    );
  }

  static String? decodeHondaGear0x191(List<int> data) {
    if (data.length != 8) return null;
    final selector = data[5] & 0x1F;
    switch (selector) {
      case 0x01:
        return 'P';
      case 0x02:
        return 'R';
      case 0x03:
        return 'N';
      case 0x04:
        return 'D';
      case 0x07:
        return 'L';
      case 0x0A:
        return 'S';
      case 0x0B:
        return 'B';
      default:
        return null;
    }
  }

  Future<String> runOneClickDiagnostic({
    void Function(String step)? onProgress,
  }) async {
    if (!isRealConnected) {
      return 'ERROR: Conecta primero el adaptador Bluetooth OBD2 al auto (no funciona en Modo Demo).';
    }
    if (_isDiagnosticRunning) {
      return 'Ya hay un diagnostico en ejecucion.';
    }

    _isDiagnosticRunning = true;
    final sb = StringBuffer();
    sb.writeln('=== DIAGNOSTICO HR-V 2016 (1 CLIC) ===');
    sb.writeln('Fecha: ${DateTime.now().toIso8601String()}');

    try {
      onProgress?.call('Pausando polling en vivo...');
      await Future.delayed(const Duration(milliseconds: 450));

      onProgress?.call('1/4 Probando pedal (0149 / 014A / 0111)...');
      await _sendCommand('ATSHDB33F1');
      final r49 = await _sendCommand('0149', timeoutMs: 1000);
      final p49 = _parseBytes(r49, '4149', 1);
      final r4A = await _sendCommand('014A', timeoutMs: 1000);
      final p4A = _parseBytes(r4A, '414A', 1);
      final r11 = await _sendCommand('0111', timeoutMs: 1000);
      final p11 = _parseBytes(r11, '4111', 1);

      sb.writeln('\n[1. PEDAL ACELERADOR / MARIPOSA (DB33)]');
      sb.writeln(
          '0149 (Pedal D): raw="$r49" -> ${p49 != null ? "${(p49[0] * 100.0 / 255.0).toStringAsFixed(1)}%" : "NO SOPORTADO"}');
      sb.writeln(
          '014A (Pedal E): raw="$r4A" -> ${p4A != null ? "${(p4A[0] * 100.0 / 255.0).toStringAsFixed(1)}%" : "NO SOPORTADO"}');
      sb.writeln(
          '0111 (Mariposa): raw="$r11" -> ${p11 != null ? "${(p11[0] * 100.0 / 255.0).toStringAsFixed(1)}%" : "NO SOPORTADO"}');

      onProgress?.call('2/4 Leyendo autonomia tablero (22702A)...');
      await _sendCommand('ATSHDA60F1');
      await _sendCommand('ATCAF1');
      final r2A = await _sendCommand('22702A', timeoutMs: 1600);
      final clean2A = _cleanIsoTpHex(r2A);
      sb.writeln('\n[2. TABLERO DA60 -> 22702A (AUTONOMIA)]');
      final idx2A = clean2A.indexOf('62702A');
      if (idx2A != -1) {
        final pay = clean2A.substring(idx2A + 6);
        final preview = pay.length > 64 ? pay.substring(0, 64) : pay;
        sb.writeln('Payload tras 62702A: $preview');
        for (final off in const [6, 8, 10, 11, 12, 13, 14]) {
          final pos = off * 2;
          if (pay.length >= pos + 4) {
            final hex2 = pay.substring(pos, pos + 4);
            final val = int.tryParse(hex2, radix: 16);
            sb.writeln('  B$off-B${off + 1}: 0x$hex2 = $val');
          }
        }
        sb.writeln('Parser actual: ${_parseHondaRange22702A(r2A) ?? "null"} km');
      } else {
        sb.writeln('Sin respuesta valida: raw="$r2A"');
      }

      onProgress?.call('3/4 Probando modulo transmision DA1E...');
      await _sendCommand('ATSHDA1EF1');
      await _sendCommand('ATCAF1');
      final rGearUds = await _sendCommand('223086', timeoutMs: 1200);
      final rAtfUds = await _sendCommand('222201', timeoutMs: 1200);
      sb.writeln('\n[3. TRANSMISION UDS (ATSHDA1EF1)]');
      sb.writeln('223086 (Gear): raw="$rGearUds"');
      sb.writeln('222201 (ATF Temp): raw="$rAtfUds"');

      onProgress?.call('4/4 Probando modo silencioso + F-CAN 0x191...');
      sb.writeln('\n[4. F-CAN PASIVO 0x191 (GEARBOX_CVT)]');
      final rH1 = await _sendCommand('ATH1');
      final rSp6 = await _sendCommand('ATSP6');
      final rCaf0 = await _sendCommand('ATCAF0');
      final rCsm = await _sendCommand('ATCSM1');
      sb.writeln('Config: ATH1=$rH1 | ATSP6=$rSp6 | ATCAF0=$rCaf0 | ATCSM1=$rCsm');

      if (!rCsm.toUpperCase().contains('OK')) {
        sb.writeln(
            'ABORTADO POR SEGURIDAD: el adaptador no acepto ATCSM1 (modo silencioso). No se ejecuto ATMA.');
      } else {
        final rCra = await _sendCommand('ATCRA191');
        sb.writeln('Filtro ATCRA191=$rCra');
        final monRaw = await _monitorPassive(2500);
        final lines = monRaw
            .split(RegExp(r'[\r\n]+'))
            .map((l) => l.trim())
            .where((l) => l.isNotEmpty)
            .toList();

        if (lines.isEmpty) {
          sb.writeln('Resultado ATMA (2.5s): SIN TRAMAS 0x191 capturadas.');
        } else {
          sb.writeln('Tramas capturadas (${lines.length}, mostrando hasta 6):');
          for (final line in lines.take(6)) {
            final cleanLine = line.replaceAll(RegExp(r'[^0-9A-Fa-f]'), '').toUpperCase();
            String decodedNote = '';
            if (cleanLine.startsWith('191') && cleanLine.length >= 19) {
              final dataHex = cleanLine.substring(3, 19);
              final bytes = <int>[];
              for (int i = 0; i < 8; i++) {
                bytes.add(int.parse(dataHex.substring(i * 2, i * 2 + 2), radix: 16));
              }
              final gear = decodeHondaGear0x191(bytes);
              final b0Flags = bytes[0] & 0x0F;
              final b5Sel = bytes[5] & 0x1F;
              decodedNote =
                  ' -> B0&0F=0x${b0Flags.toRadixString(16)}, B5&1F=0x${b5Sel.toRadixString(16)} (${gear ?? "?"})';
            }
            sb.writeln('  $line$decodedNote');
          }
        }
      }
    } catch (e) {
      sb.writeln('\nEXCEPCION durante diagnostico: $e');
    } finally {
      onProgress?.call('Restaurando protocolo OBD2 29-bit...');
      await _restoreStandardObd();
      _isDiagnosticRunning = false;
    }

    sb.writeln('\n=== FIN DIAGNOSTICO ===');
    return sb.toString();
  }

  void _startPolling() {
    _isPolling = true;
    int fastTick = 0;
    int slowCounter = 0;
    int clusterCounter = 0;

    Future.doWhile(() async {
      if (!_isPolling || _connection == null || !_connection!.isConnected) {
        return false;
      }

      if (_isDiagnosticRunning) {
        await Future.delayed(const Duration(milliseconds: 200));
        return _isPolling;
      }

      double speed = _current.speedKmh;
      double rpm = _current.rpm;
      double coolant = _current.coolantTempC;
      double volt = _current.voltageV;
      double kmL = _current.consumptionKmL;
      double fuelPct = _current.fuelPercent;
      double intake = _current.intakeTempC;
      double loadPct = _current.engineLoadPct;
      double? clusterRange = _current.clusterRangeKm;
      double? pedalPct = _current.pedalPct;
      double? throttlePct = _current.throttlePct;
      bool cruiseMain = _current.cruiseMain;
      bool cruiseActive = _current.cruiseActive;
      bool? clusterEco = _current.clusterEco;

      final rRpm = await _sendCommand('010C');
      final pRpm = _parseBytes(rRpm, '410C', 2);
      if (pRpm != null) rpm = ((pRpm[0] * 256) + pRpm[1]) / 4.0;

      final rSpd = await _sendCommand('010D');
      final pSpd = _parseBytes(rSpd, '410D', 1);
      if (pSpd != null) speed = pSpd[0].toDouble();

      if (speed < 32.0 && cruiseActive) {
        cruiseActive = false;
      }

      if (_supportsMaf && speed > 3) {
        final rMaf = await _sendCommand('0110');
        final pMaf = _parseBytes(rMaf, '4110', 2);
        if (pMaf != null) {
          _mafMisses = 0;
          final maf = ((pMaf[0] * 256) + pMaf[1]) / 100.0;
          if (maf > 0.2) {
            final lph = (maf * 3600.0) / (14.7 * 745.0);
            if (lph > 0.1) kmL = (speed / lph).clamp(0.0, 40.0);
          }
        } else if (_isNoData(rMaf)) {
          _mafMisses++;
          if (_mafMisses >= 6) _supportsMaf = false;
        }
      } else if (speed <= 3) {
        kmL = 0;
      }

      // Lectura rapida del pedal 0149 normalizado desde su piso real en reposo (0x31 = 49 -> 0%)
      // para eliminar el delay del aro verde ECO.
      if (_supportsPedal0149) {
        final rPedal = await _sendCommand('0149');
        final pPedal = _parseBytes(rPedal, '4149', 1);
        if (pPedal != null) {
          _pedal0149Misses = 0;
          pedalPct = (((pPedal[0] - 49) * 100.0) / (208 - 49)).clamp(0.0, 100.0);
        } else if (_isNoData(rPedal)) {
          _pedal0149Misses++;
          if (_pedal0149Misses >= 15) _supportsPedal0149 = false;
        }
      } else if (_supportsThrottle0111) {
        final rThr = await _sendCommand('0111');
        final pThr = _parseBytes(rThr, '4111', 1);
        if (pThr != null) {
          _throttle0111Misses = 0;
          throttlePct = (((pThr[0] - 39) * 100.0) / (210 - 39)).clamp(0.0, 100.0);
        } else if (_isNoData(rThr)) {
          _throttle0111Misses++;
          if (_throttle0111Misses >= 15) _supportsThrottle0111 = false;
        }
      }

      if (slowCounter == 0 && !_isDiagnosticRunning) {
        final rTmp = await _sendCommand('0105');
        final pTmp = _parseBytes(rTmp, '4105', 1);
        if (pTmp != null) coolant = (pTmp[0] - 40).toDouble();

        final rVolt = await _sendCommand('ATRV');
        final vMatch = RegExp(r'(\d+\.\d+)').firstMatch(rVolt);
        if (vMatch != null) {
          final parsedV = double.tryParse(vMatch.group(1)!);
          if (parsedV != null && parsedV > 5.0 && parsedV < 20.0) {
            volt = _smoothVoltage(parsedV);
          }
        }

        final rInt = await _sendCommand('010F');
        final pInt = _parseBytes(rInt, '410F', 1);
        if (pInt != null) intake = (pInt[0] - 40).toDouble();

        final rLoad = await _sendCommand('0104');
        final pLoad = _parseBytes(rLoad, '4104', 1);
        if (pLoad != null) loadPct = (pLoad[0] * 100.0) / 255.0;
      }

      // Lectura frecuente de testigos reales del tablero DA60 (CRUISE MAIN 0x40 + SET 0x80 + ECO 22702B)
      if (fastTick % 4 == 1 && !_isDiagnosticRunning) {
        final ind = await _readHondaClusterIndicators(includeEco: fastTick % 8 == 1);
        if (ind.cruiseMain != null) cruiseMain = ind.cruiseMain!;
        if (ind.cruiseActive != null) {
          cruiseActive = speed >= 32.0 ? ind.cruiseActive! : false;
        }
        if (ind.clusterEco != null) clusterEco = ind.clusterEco;
      }

      if (clusterCounter == 0 && !_isDiagnosticRunning) {
        final snap = await _readHondaClusterData();
        if (snap.fuelPercent != null) {
          final candidate = snap.fuelPercent!;
          if (_current.fuelPercent <= 0 || (candidate - _current.fuelPercent).abs() <= 12.0) {
            fuelPct = candidate;
          }
        }
        if (snap.rangeKm != null) clusterRange = snap.rangeKm;
      }

      fastTick = (fastTick + 1) % 1000;
      slowCounter = (slowCounter + 1) % 10;
      clusterCounter = (clusterCounter + 1) % 60;

      if (!_isDiagnosticRunning) {
        _emit(ObdData(
          speedKmh: speed,
          rpm: rpm,
          coolantTempC: coolant,
          voltageV: volt,
          consumptionKmL: kmL,
          fuelPercent: fuelPct,
          intakeTempC: intake,
          engineLoadPct: loadPct,
          clusterRangeKm: clusterRange,
          pedalPct: pedalPct,
          throttlePct: throttlePct,
          realGear: _current.realGear,
          cruiseMain: cruiseMain,
          cruiseActive: cruiseActive,
          clusterEco: clusterEco,
          isConnected: true,
          isSimulated: false,
        ));
      }

      await Future.delayed(const Duration(milliseconds: 50));
      return _isPolling;
    });
  }

  List<int>? _parseBytes(String raw, String header, int count) {
    final clean = raw.replaceAll(RegExp(r'[^0-9A-Fa-f]'), '').toUpperCase();
    final idx = clean.indexOf(header);
    if (idx == -1) return null;
    final start = idx + header.length;
    if (clean.length < start + count * 2) return null;
    final bytes = <int>[];
    for (int i = 0; i < count; i++) {
      final b = int.tryParse(clean.substring(start + i * 2, start + i * 2 + 2), radix: 16);
      if (b == null) return null;
      bytes.add(b);
    }
    return bytes;
  }

  Future<void> disconnect() async {
    _isPolling = false;
    _isMonitoring = false;
    _isDiagnosticRunning = false;
    await _btSub?.cancel();
    _btSub = null;
    await _connection?.close();
    _connection = null;
    if (!_isSimulating) {
      _emit(_current.copyWith(isConnected: false, isSimulated: false));
    }
  }

  void startSimulation() {
    disconnect();
    _isSimulating = true;
    _simTick = 0;
    _simTimer?.cancel();
    const simSequence = ['P', 'R', 'N', 'D', 'S'];
    _simTimer = Timer.periodic(const Duration(milliseconds: 400), (_) {
      _simTick += 0.15;
      final phase = (_simTick / 3.2).floor();
      final simGear = simSequence[phase % simSequence.length];

      double speed;
      double rpm;
      double kmL;
      double pedalPct;

      switch (simGear) {
        case 'P':
        case 'N':
          speed = 0.0;
          rpm = 760.0 + 40.0 * sin(_simTick * 1.4);
          kmL = 0.0;
          pedalPct = 0.0;
          break;
        case 'R':
          speed = (8.0 + 5.0 * sin(_simTick * 0.9)).clamp(0.0, 16.0);
          rpm = 1150.0 + 180.0 * sin(_simTick * 1.2);
          kmL = 6.2;
          pedalPct = 18.0;
          break;
        case 'S':
          speed = (95.0 + 25.0 * sin(_simTick * 0.7)).clamp(60.0, 135.0);
          rpm = (4200.0 + 900.0 * sin(_simTick * 1.4)).clamp(3200.0, 5800.0);
          kmL = 8.4;
          pedalPct = 52.0;
          break;
        case 'D':
        default:
          speed = (52.0 + 22.0 * sin(_simTick * 0.7)).clamp(20.0, 90.0);
          rpm = (1650.0 + 350.0 * sin(_simTick * 1.2)).clamp(1200.0, 2600.0);
          kmL = (13.5 + 3.0 * cos(_simTick * 0.6)).clamp(10.0, 18.5);
          pedalPct = 14.0;
          break;
      }

      final coolant = (90 + 14 * max(0.0, sin(_simTick * 0.25))).toDouble();
      final volt = 13.8 - 1.9 * (sin(_simTick * 0.18) > 0.85 ? 1.0 : 0.0);
      final fuelPct = (45 + 10 * sin(_simTick * 0.2)).clamp(10.0, 90.0);
      final intake = 32 + 6 * sin(_simTick * 0.3);
      final loadPct = (20 + 55 * (rpm / 6200.0)).clamp(10.0, 98.0);
      final simRange = (fuelPct / 100.0) * 50.0 * 11.2;

      final simCruiseMain = simGear == 'D' || simGear == 'S';
      final simCruiseActive = simGear == 'D' && speed >= 55.0;

      _emit(ObdData(
        speedKmh: speed,
        rpm: rpm,
        coolantTempC: coolant,
        voltageV: volt,
        consumptionKmL: kmL,
        fuelPercent: fuelPct,
        intakeTempC: intake,
        engineLoadPct: loadPct,
        clusterRangeKm: simRange,
        pedalPct: simCruiseActive ? 0.0 : pedalPct,
        realGear: simGear,
        cruiseMain: simCruiseMain,
        cruiseActive: simCruiseActive,
        isConnected: true,
        isSimulated: true,
      ));
    });
  }

  void stopSimulation() {
    _isSimulating = false;
    _simTimer?.cancel();
    _simTimer = null;
    if (_connection == null || !_connection!.isConnected) {
      _emit(_current.copyWith(isConnected: false, isSimulated: false));
    }
  }


  // === GRABADOR DE VIAJE (LOG COMPLETO PARA ANALISIS) ===
  bool _isTripRecording = false;
  bool get isTripRecording => _isTripRecording;
  int _tripSampleCount = 0;
  int get tripSampleCount => _tripSampleCount;
  String _lastTripLog = '';
  String get lastTripLog => _lastTripLog;
  String _lastTripFilePath = '';
  String get lastTripFilePath => _lastTripFilePath;
  final List<String> _tripLines = [];
  Timer? _tripTimer;
  void Function(int samples, String status)? _onTripUpdate;

  void attachTripListener(void Function(int samples, String status)? onUpdate) {
    _onTripUpdate = onUpdate;
  }

  void detachTripListener() {
    _onTripUpdate = null;
  }

  Future<void> startTripRecorder({
    void Function(int samples, String status)? onUpdate,
    Duration interval = const Duration(seconds: 3),
  }) async {
    if (!isRealConnected) {
      onUpdate?.call(0, 'Conecta el adaptador Bluetooth OBD2 al auto primero.');
      return;
    }
    if (_isTripRecording) return;

    _isTripRecording = true;
    _tripSampleCount = 0;
    _tripLines.clear();
    _onTripUpdate = onUpdate;

    _tripLines.add('=== HR-V 2016 TRIP LOG ===');
    _tripLines.add('Start: ${DateTime.now().toIso8601String()}');
    _tripLines.add('Format: timestamp | speed | rpm | maf_kmL | pedal0149 | thr0111 | load | cool | volt | fuelPct | range22702A | raw_da60_7020_7021_7028_702B | raw_da0e_2612 | can_191_check | cruise_probe');

    _onTripUpdate?.call(0, 'Grabacion activa (cada ${interval.inSeconds}s)...');

    // Ejecutar una captura inicial y luego en intervalo mientras dure el viaje
    await _captureTripSnapshot(includeHeavyAudit: true);

    _tripTimer = Timer.periodic(interval, (_) async {
      if (!_isTripRecording) return;
      if (!isRealConnected) {
        _tripLines.add('${DateTime.now().toIso8601String()} | PAUSED_BT_DISCONNECTED');
        _lastTripLog = _tripLines.join('\n');
        _onTripUpdate?.call(_tripSampleCount, 'En espera de Bluetooth ($_tripSampleCount muestras)...');
        return;
      }
      await _captureTripSnapshot(includeHeavyAudit: (_tripSampleCount % 10 == 0));
    });
  }

  Future<void> _captureTripSnapshot({bool includeHeavyAudit = false}) async {
    if (_isDiagnosticRunning || !isRealConnected) return;
    _isDiagnosticRunning = true;
    final ts = DateTime.now().toIso8601String();
    try {
      await _sendCommand('ATSHDB33F1');
      final r49 = await _sendCommand('0149', timeoutMs: 700);
      final r4A = await _sendCommand('014A', timeoutMs: 700);
      final r11 = await _sendCommand('0111', timeoutMs: 700);
      String da60Summary = '';
      String da0eSummary = '';
      String can191Summary = '';
      String cruiseProbe = '';

      if (includeHeavyAudit) {
        await _sendCommand('ATSHDA60F1');
        await _sendCommand('ATCAF1');
        final r7020 = await _sendCommand('227020', timeoutMs: 1100);
        final r7021 = await _sendCommand('227021', timeoutMs: 1100);
        final r7028 = await _sendCommand('227028', timeoutMs: 1100);
        final r702B = await _sendCommand('22702B', timeoutMs: 1100);
        da60Summary = '7020=${_cleanIsoTpHex(r7020)}|7021=${_cleanIsoTpHex(r7021)}|7028=${_cleanIsoTpHex(r7028)}|702B=${_cleanIsoTpHex(r702B)}';

        await _sendCommand('ATSHDA0EF1');
        final r2612 = await _sendCommand('222612', timeoutMs: 1100);
        da0eSummary = '2612=${_cleanIsoTpHex(r2612)}';

        await _sendCommand('ATSH7E0F1');
        final rCruise7E0 = await _sendCommand('220110', timeoutMs: 900);
        final p49 = _cleanIsoTpHex(r49);
        final p11 = _cleanIsoTpHex(r11);
        final cruiseHint = (_current.speedKmh > 35 && p49.isNotEmpty && p11.isNotEmpty)
            ? 'SPD_CRUISE_CAND'
            : 'IDLE_OR_LOW';
        cruiseProbe = '7E0_220110=${_cleanIsoTpHex(rCruise7E0)}|HINT=$cruiseHint';

        final rH1 = await _sendCommand('ATH1');
        final rSp6 = await _sendCommand('ATSP6');
        final rCaf0 = await _sendCommand('ATCAF0');
        final rCsm = await _sendCommand('ATCSM1');
        if (rCsm.toUpperCase().contains('OK')) {
          await _sendCommand('ATCRA191');
          final mon = await _monitorPassive(900);
          final lines = mon.split(RegExp(r'[\r\n]+')).map((e) => e.trim()).where((e) => e.isNotEmpty).take(3).join(';');
          can191Summary = 'CSM=OK|191=$lines';
        } else {
          can191Summary = 'CSM=$rCsm';
        }
        await _restoreStandardObd();
      }

      final c = _current;
      final line = '$ts | spd=${c.speedKmh.toStringAsFixed(1)} | rpm=${c.rpm.toStringAsFixed(0)} | kmL=${c.consumptionKmL.toStringAsFixed(2)} | load=${c.engineLoadPct.toStringAsFixed(1)} | cool=${c.coolantTempC.toStringAsFixed(0)} | volt=${c.voltageV.toStringAsFixed(2)} | fuel=${c.fuelPercent.toStringAsFixed(1)} | rng=${c.clusterRangeKm?.toStringAsFixed(0) ?? "-"} | 0149=${_cleanIsoTpHex(r49)} | 014A=${_cleanIsoTpHex(r4A)} | 0111=${_cleanIsoTpHex(r11)} | $da60Summary | $da0eSummary | $can191Summary | $cruiseProbe';
      _tripLines.add(line);
      _tripSampleCount++;
      _lastTripLog = _tripLines.join('\n');
      _onTripUpdate?.call(_tripSampleCount, 'Grabando... $_tripSampleCount muestras');
    } catch (e) {
      _tripLines.add('$ts | ERR=$e');
      _lastTripLog = _tripLines.join('\n');
    } finally {
      _isDiagnosticRunning = false;
    }
  }

  Future<String> _persistTripLogFile() async {
    final stamp = DateTime.now().toIso8601String().replaceAll(':', '-').replaceAll('.', '-');
    final candidates = <Directory>[
      Directory('/storage/emulated/0/Download'),
      Directory.systemTemp,
    ];
    for (final dir in candidates) {
      try {
        if (!await dir.exists()) continue;
        final file = File('${dir.path}/hrv_trip_$stamp.log');
        await file.writeAsString(_lastTripLog, flush: true);
        return file.path;
      } catch (_) {}
    }
    return '';
  }

  Future<String> stopTripRecorder() async {
    _tripTimer?.cancel();
    _tripTimer = null;
    _isTripRecording = false;
    _tripLines.add('End: ${DateTime.now().toIso8601String()} | Total samples: $_tripSampleCount');
    _lastTripLog = _tripLines.join('\n');
    _lastTripFilePath = await _persistTripLogFile();
    await _restoreStandardObd();
    final suffix = _lastTripFilePath.isNotEmpty ? ' -> $_lastTripFilePath' : '';
    _onTripUpdate?.call(_tripSampleCount, 'Grabacion detenida ($_tripSampleCount muestras)$suffix');
    return _lastTripLog;
  }

  void dispose() {
    stopSimulation();
    disconnect();
    _dataController.close();
  }
}
