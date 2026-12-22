import 'package:flutter/material.dart';
import '../models/obd_data.dart';
import '../services/obd_service.dart';
import '../app_version.dart';

class SettingsScreen extends StatefulWidget {
  final AppSettings settings;
  final ObdService? obdService;

  const SettingsScreen({
    super.key,
    required this.settings,
    this.obdService,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late AppSettings _s;
  late TextEditingController _tempCtrl;
  late TextEditingController _voltCtrl;
  late TextEditingController _fuelCtrl;
  late TextEditingController _tankCtrl;
  late TextEditingController _avgCtrl;

  static const List<int> _palette = [
    0xFF18FFFF, // Cyan
    0xFF40C4FF, // Celeste Honda
    0xFF7C4DFF, // Violeta
    0xFFFF9100, // Naranja
    0xFFFF5252, // Rojo
    0xFFFFFFFF, // Blanco
  ];

  @override
  void initState() {
    super.initState();
    _s = widget.settings;
    _tempCtrl = TextEditingController(text: _s.maxTempC.toStringAsFixed(0));
    _voltCtrl = TextEditingController(text: _s.minVoltageV.toStringAsFixed(1));
    _fuelCtrl = TextEditingController(text: _s.minFuelLiters.toStringAsFixed(0));
    _tankCtrl = TextEditingController(text: _s.tankCapacityLiters.toStringAsFixed(0));
    _avgCtrl = TextEditingController(text: _s.avgConsumptionKmL.toStringAsFixed(1));
  }

  @override
  void dispose() {
    _tempCtrl.dispose();
    _voltCtrl.dispose();
    _fuelCtrl.dispose();
    _tankCtrl.dispose();
    _avgCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveAndClose() async {
    _s.maxTempC = double.tryParse(_tempCtrl.text) ?? _s.maxTempC;
    _s.minVoltageV = double.tryParse(_voltCtrl.text) ?? _s.minVoltageV;
    _s.minFuelLiters = double.tryParse(_fuelCtrl.text) ?? _s.minFuelLiters;
    _s.tankCapacityLiters = double.tryParse(_tankCtrl.text) ?? _s.tankCapacityLiters;
    _s.avgConsumptionKmL = double.tryParse(_avgCtrl.text) ?? _s.avgConsumptionKmL;
    await _s.save();
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final accent = Color(_s.accentColorValue);
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: const Color(0xFF111111),
        title: const Text('Configuracion'),
        actions: [
          TextButton.icon(
            onPressed: _saveAndClose,
            icon: const Icon(Icons.save, color: Colors.greenAccent),
            label: const Text('Guardar', style: TextStyle(color: Colors.greenAccent)),
          ),
        ],
      ),
      body: SafeArea(
        bottom: true,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 36),
          children: [
            Text(
              'Modo de Visualizacion',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: accent),
            ),
            const SizedBox(height: 10),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'valores', label: Text('Valores'), icon: Icon(Icons.grid_view)),
                ButtonSegment(value: 'tablero', label: Text('Tablero'), icon: Icon(Icons.speed)),
                ButtonSegment(value: 'hud', label: Text('HUD'), icon: Icon(Icons.flip)),
              ],
              selected: {_s.viewMode},
              onSelectionChanged: (sel) => setState(() => _s.viewMode = sel.first),
            ),
            const SizedBox(height: 16),
            const Text('Color principal / Aro Eco', style: TextStyle(color: Colors.white70)),
            const SizedBox(height: 8),
            Row(
              children: [
                for (final hex in _palette)
                  GestureDetector(
                    onTap: () => setState(() => _s.accentColorValue = hex),
                    child: Container(
                      margin: const EdgeInsets.only(right: 12),
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: Color(hex),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _s.accentColorValue == hex ? Colors.white : Colors.transparent,
                          width: 3,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const Divider(height: 32, color: Colors.white24),
            Text(
              'Conexion y Alarmas',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: accent),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              title: const Text('Autoconectar ultimo dispositivo'),
              subtitle: Text(
                _s.lastDeviceAddress != null
                    ? '${_s.lastDeviceName ?? 'OBD2'} (${_s.lastDeviceAddress})'
                    : 'Sin dispositivo guardado aun',
                style: const TextStyle(color: Colors.white54, fontSize: 12),
              ),
              value: _s.autoConnectEnabled,
              activeThumbColor: accent,
              onChanged: (v) => setState(() => _s.autoConnectEnabled = v),
            ),
            SwitchListTile(
              title: const Text('Alarmas sonoras y visuales'),
              value: _s.alarmsEnabled,
              activeThumbColor: accent,
              onChanged: (v) => setState(() => _s.alarmsEnabled = v),
            ),
            SwitchListTile(
              title: const Text('Mostrar Control de Crucero'),
              value: _s.showCruiseControl,
              activeThumbColor: accent,
              onChanged: (v) => setState(() => _s.showCruiseControl = v),
            ),
            SwitchListTile(
              title: const Text('Mostrar Cambio'),
              value: _s.showGear,
              activeThumbColor: accent,
              onChanged: (v) => setState(() => _s.showGear = v),
            ),
            const SizedBox(height: 8),
            _numField('Temperatura maxima (C)', _tempCtrl),
            _numField('Voltaje minimo (V)', _voltCtrl),
            _numField('Reserva minima de nafta (L)', _fuelCtrl),
            _numField('Capacidad del tanque (L)', _tankCtrl),
            _numField('Consumo promedio respaldo (km/L)', _avgCtrl),
            const Divider(height: 32, color: Colors.white24),
            Text(
              'Tarjetas (arrastra para ordenar)',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: accent),
            ),
            const SizedBox(height: 8),
            ReorderableListView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              onReorder: (oldIndex, newIndex) {
                setState(() {
                  if (newIndex > oldIndex) newIndex--;
                  final item = _s.cards.removeAt(oldIndex);
                  _s.cards.insert(newIndex, item);
                });
              },
              children: [
                for (final card in _s.cards)
                  Card(
                    key: ValueKey(card.id),
                    color: const Color(0xFF1A1A1A),
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    child: ListTile(
                      leading: const Icon(Icons.drag_handle, color: Colors.white54),
                      title: Text(card.title),
                      subtitle: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text('Tamano: ', style: TextStyle(color: Colors.white54, fontSize: 12)),
                              DropdownButton<int>(
                                value: card.span,
                                dropdownColor: const Color(0xFF222222),
                                items: const [
                                  DropdownMenuItem(value: 1, child: Text('Chica')),
                                  DropdownMenuItem(value: 2, child: Text('Mediana')),
                                  DropdownMenuItem(value: 3, child: Text('Grande')),
                                ],
                                onChanged: (v) {
                                  if (v != null) setState(() => card.span = v);
                                },
                              ),
                            ],
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Checkbox(
                                value: card.showGauge,
                                activeColor: accent,
                                onChanged: (v) => setState(() => card.showGauge = v ?? true),
                              ),
                              const Text('Animacion', style: TextStyle(color: Colors.white70, fontSize: 12)),
                            ],
                          ),
                        ],
                      ),
                      trailing: Switch(
                        value: card.visible,
                        activeThumbColor: accent,
                        onChanged: (v) => setState(() => card.visible = v),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 22),
            const Center(
              child: Text(
                'v${AppVersion.version}',
                style: TextStyle(color: Colors.white30, fontSize: 11),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _numField(String label, TextEditingController ctrl) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: TextField(
        controller: ctrl,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: label,
          filled: true,
          fillColor: const Color(0xFF181818),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
    );
  }
}
