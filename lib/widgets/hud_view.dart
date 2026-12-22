import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class HudView extends StatefulWidget {
  final double speedKmh;
  final Color accentColor;
  final VoidCallback onExitHud;

  const HudView({
    super.key,
    required this.speedKmh,
    required this.accentColor,
    required this.onExitHud,
  });

  @override
  State<HudView> createState() => _HudViewState();
}

class _HudViewState extends State<HudView> {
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
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Center(
            child: Transform(
              alignment: Alignment.center,
              transform: Matrix4.diagonal3Values(-1.0, 1.0, 1.0),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(
                    widget.speedKmh.round().toString(),
                    style: TextStyle(
                      color: widget.accentColor,
                      fontSize: 220,
                      fontWeight: FontWeight.w900,
                      height: 1.0,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 20,
            right: 20,
            child: IconButton(
              icon: const Icon(Icons.close_fullscreen, color: Colors.white38, size: 28),
              tooltip: 'Salir de HUD',
              onPressed: widget.onExitHud,
            ),
          ),
        ],
      ),
    );
  }
}