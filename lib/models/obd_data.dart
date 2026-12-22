import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

/// Datos en tiempo real leidos de la ECU y tablero de la Honda HR-V 2016
class ObdData {
  final double speedKmh;        // Velocidad real (km/h) - PID 010D
  final double rpm;             // Revoluciones por minuto - PID 010C
  final double coolantTempC;    // Temperatura del refrigerante (C) - PID 0105
  final double voltageV;        // Voltaje de bateria / alternador (V) - ATRV
  final double consumptionKmL;  // Consumo instantaneo (km/L) - calculado via MAF 0110
  final double fuelPercent;     // Nivel de combustible (%) - UDS DA60 227029
  final double intakeTempC;     // Temperatura aire de admision (C) - PID 010F
  final double engineLoadPct;   // Carga del motor (%) - PID 0104
  final double? clusterRangeKm; // Autonomia real del tablero (km) - UDS DA60 22702A
  final double? pedalPct;       // Posicion pedal acelerador D (%) - PID 0149
  final double? throttlePct;    // Posicion mariposa (%) - PID 0111 (respaldo)
  final String? realGear;       // Posicion del selector (P/R/N/D/S)
  final bool cruiseMain;        // Testigo CRUISE MAIN (DA60 227020 B27 bit 6)
  final bool cruiseActive;      // Testigo CRUISE CONTROL activo/SET (DA60 227020 B27 bit 7)
  final bool? clusterEco;       // Estado ECO nativo del tablero (DA60 22702B B6 == 03)
  final bool isConnected;
  final bool isSimulated;

  const ObdData({
    this.speedKmh = 0,
    this.rpm = 0,
    this.coolantTempC = 0,
    this.voltageV = 0,
    this.consumptionKmL = 0,
    this.fuelPercent = 0,
    this.intakeTempC = 0,
    this.engineLoadPct = 0,
    this.clusterRangeKm,
    this.pedalPct,
    this.throttlePct,
    this.realGear,
    this.cruiseMain = false,
    this.cruiseActive = false,
    this.clusterEco,
    this.isConnected = false,
    this.isSimulated = false,
  });

  double fuelLiters(double tankCapacity) => (fuelPercent / 100.0) * tankCapacity;

  bool get hasRealRange => clusterRangeKm != null && clusterRangeKm! > 0;

  bool get hasRealGear => realGear != null && realGear!.isNotEmpty;

  /// Devuelve la autonomia real del tablero (22702A) si esta disponible;
  /// de lo contrario calcula un respaldo usando litros * consumo sin caer a 0 si hay nafta.
  double rangeKm(double tankCapacity, double fallbackAvgKmL) {
    if (clusterRangeKm != null && clusterRangeKm! > 0 && clusterRangeKm! < 1500) {
      return clusterRangeKm!;
    }
    final liters = fuelLiters(tankCapacity);
    if (liters <= 0) return 0;
    final avg = (consumptionKmL > 2 && consumptionKmL < 30)
        ? consumptionKmL
        : fallbackAvgKmL;
    return liters * avg;
  }

  /// Acelerador efectivo para estimar el Aro ECO: prioriza pedal fisico (0149)
  /// y usa mariposa (0111) como respaldo.
  double? get effectivePedalPct => pedalPct ?? throttlePct;

  /// Solo devuelve letra si vino de lectura CAN real (o simulacion activa);
  /// si no, '--' para no simular sobre datos reales.
  String get displayGear => hasRealGear ? realGear! : '--';

  ObdData copyWith({
    double? speedKmh,
    double? rpm,
    double? coolantTempC,
    double? voltageV,
    double? consumptionKmL,
    double? fuelPercent,
    double? intakeTempC,
    double? engineLoadPct,
    double? clusterRangeKm,
    double? pedalPct,
    double? throttlePct,
    String? realGear,
    bool? cruiseMain,
    bool? cruiseActive,
    bool? clusterEco,
    bool? isConnected,
    bool? isSimulated,
  }) {
    return ObdData(
      speedKmh: speedKmh ?? this.speedKmh,
      rpm: rpm ?? this.rpm,
      coolantTempC: coolantTempC ?? this.coolantTempC,
      voltageV: voltageV ?? this.voltageV,
      consumptionKmL: consumptionKmL ?? this.consumptionKmL,
      fuelPercent: fuelPercent ?? this.fuelPercent,
      intakeTempC: intakeTempC ?? this.intakeTempC,
      engineLoadPct: engineLoadPct ?? this.engineLoadPct,
      clusterRangeKm: clusterRangeKm ?? this.clusterRangeKm,
      pedalPct: pedalPct ?? this.pedalPct,
      throttlePct: throttlePct ?? this.throttlePct,
      realGear: realGear ?? this.realGear,
      cruiseMain: cruiseMain ?? this.cruiseMain,
      cruiseActive: cruiseActive ?? this.cruiseActive,
      clusterEco: clusterEco ?? this.clusterEco,
      isConnected: isConnected ?? this.isConnected,
      isSimulated: isSimulated ?? this.isSimulated,
    );
  }
}

class CardConfig {
  final String id;
  final String title;
  int span;
  bool visible;
  bool showGauge;

  CardConfig({
    required this.id,
    required this.title,
    this.span = 1,
    this.visible = true,
    this.showGauge = true,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'span': span,
        'visible': visible,
        'showGauge': showGauge,
      };

  factory CardConfig.fromJson(Map<String, dynamic> json) => CardConfig(
        id: json['id'] as String,
        title: json['title'] as String,
        span: (json['span'] as num?)?.toInt() ?? 1,
        visible: json['visible'] as bool? ?? true,
        showGauge: json['showGauge'] as bool? ?? true,
      );
}

class AppSettings {
  double maxTempC;
  double minVoltageV;
  double minFuelLiters;
  double tankCapacityLiters;
  double avgConsumptionKmL;
  bool alarmsEnabled;
  bool autoConnectEnabled;
  bool showCruiseControl;
  bool showGear;
  String? lastDeviceAddress;
  String? lastDeviceName;
  String viewMode; // 'valores', 'tablero', 'hud'
  int accentColorValue;
  List<CardConfig> cards;

  AppSettings({
    this.maxTempC = 102.0,
    this.minVoltageV = 12.2,
    this.minFuelLiters = 8.0,
    this.tankCapacityLiters = 50.0,
    this.avgConsumptionKmL = 11.5,
    this.alarmsEnabled = true,
    this.autoConnectEnabled = false,
    this.showCruiseControl = true,
    this.showGear = true,
    this.lastDeviceAddress,
    this.lastDeviceName,
    this.viewMode = 'valores',
    this.accentColorValue = 0xFF18FFFF,
    List<CardConfig>? cards,
  }) : cards = cards ?? defaultCards();

  static List<CardConfig> defaultCards() => [
        CardConfig(id: 'speed', title: 'Velocidad (km/h)', span: 2),
        CardConfig(id: 'rpm', title: 'RPM', span: 2),
        CardConfig(id: 'temp', title: 'Temp. Motor (C)', span: 1),
        CardConfig(id: 'volt', title: 'Voltaje (V)', span: 1),
        CardConfig(id: 'fuel', title: 'Consumo / Nafta / Autonomia', span: 2),
        CardConfig(id: 'intake', title: 'Aire Admision (C)', span: 1),
        CardConfig(id: 'load', title: 'Carga Motor (%)', span: 1),
      ];

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('maxTempC', maxTempC);
    await prefs.setDouble('minVoltageV', minVoltageV);
    await prefs.setDouble('minFuelLiters', minFuelLiters);
    await prefs.setDouble('tankCapacityLiters', tankCapacityLiters);
    await prefs.setDouble('avgConsumptionKmL', avgConsumptionKmL);
    await prefs.setBool('alarmsEnabled', alarmsEnabled);
    await prefs.setBool('autoConnectEnabled', autoConnectEnabled);
    await prefs.setBool('showCruiseControl', showCruiseControl);
    await prefs.setBool('showGear', showGear);
    if (lastDeviceAddress != null) {
      await prefs.setString('lastDeviceAddress', lastDeviceAddress!);
    } else {
      await prefs.remove('lastDeviceAddress');
    }
    if (lastDeviceName != null) {
      await prefs.setString('lastDeviceName', lastDeviceName!);
    } else {
      await prefs.remove('lastDeviceName');
    }
    await prefs.setString('viewMode', viewMode);
    await prefs.setInt('accentColorValue', accentColorValue);
    await prefs.setString(
      'cards',
      jsonEncode(cards.map((c) => c.toJson()).toList()),
    );
  }

  static Future<AppSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final cardsStr = prefs.getString('cards');
    List<CardConfig>? loadedCards;
    if (cardsStr != null && cardsStr.isNotEmpty) {
      try {
        final List<dynamic> decoded = jsonDecode(cardsStr);
        loadedCards = decoded
            .map((e) => CardConfig.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (_) {
        loadedCards = defaultCards();
      }
    }
    final list = loadedCards ?? defaultCards();
    if (!list.any((c) => c.id == 'load')) {
      list.add(CardConfig(id: 'load', title: 'Carga Motor (%)', span: 1));
    }
    return AppSettings(
      maxTempC: prefs.getDouble('maxTempC') ?? 102.0,
      minVoltageV: prefs.getDouble('minVoltageV') ?? 12.2,
      minFuelLiters: prefs.getDouble('minFuelLiters') ?? 8.0,
      tankCapacityLiters: prefs.getDouble('tankCapacityLiters') ?? 50.0,
      avgConsumptionKmL: prefs.getDouble('avgConsumptionKmL') ?? 11.5,
      alarmsEnabled: prefs.getBool('alarmsEnabled') ?? true,
      autoConnectEnabled: prefs.getBool('autoConnectEnabled') ?? false,
      showCruiseControl: prefs.getBool('showCruiseControl') ?? true,
      showGear: prefs.getBool('showGear') ?? true,
      lastDeviceAddress: prefs.getString('lastDeviceAddress'),
      lastDeviceName: prefs.getString('lastDeviceName'),
      viewMode: prefs.getString('viewMode') ?? 'valores',
      accentColorValue: prefs.getInt('accentColorValue') ?? 0xFF18FFFF,
      cards: list,
    );
  }
}
