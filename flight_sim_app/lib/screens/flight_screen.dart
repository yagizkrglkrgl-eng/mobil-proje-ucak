import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../engine/city_map.dart';
import '../engine/flight_physics.dart';
import '../engine/renderer_3d.dart';
import '../models/flight_state.dart';
import '../services/esp32_ws_service.dart';
import '../services/phone_sensor_service.dart';
import '../widgets/attitude_indicator.dart';
import '../widgets/mini_radar.dart';
import '../widgets/telemetry_bar.dart';

enum TiltSource {
  phoneSensor,
  esp32Sensor,
  manualSim,
}

/// Tam ekran 60 FPS 3D Ucus Simulasyonu ekrani.
/// Hem ESP32-S3 (ADXL345 + Gaz butonu) hem de dokunmatik/klavye simulasyonunu destekler.
class FlightScreen extends StatefulWidget {
  const FlightScreen({
    super.key,
    required this.wsService,
    required this.initialSimulationMode,
  });

  final Esp32WsService wsService;
  final bool initialSimulationMode;

  @override
  State<FlightScreen> createState() => _FlightScreenState();
}

class _FlightScreenState extends State<FlightScreen>
    with SingleTickerProviderStateMixin {
  late final CityMap _map;
  late final FlightPhysicsEngine _physics;
  late final PhoneSensorService _phoneSensor;
  late final Ticker _ticker;
  final FocusNode _keyboardFocus = FocusNode();

  Duration _lastTick = Duration.zero;
  double _animTime = 0.0;
  CameraMode _cameraMode = CameraMode.chase;
  late TiltSource _tiltSource;

  // Simulasyon modu (dokunmatik joystick + klavye) durumlari
  Offset _touchStick = Offset.zero; // dx: roll (-1..1), dy: pitch (-1..1)
  bool _touchGas = false;
  bool _touchFire = false;
  final Set<LogicalKeyboardKey> _pressedKeys = <LogicalKeyboardKey>{};

  // Aktif gosterilen hedef aci/gaz/ates degerleri (HUD icin)
  double _activePitchDeg = 0.0;
  double _activeRollDeg = 0.0;
  bool _activeGas = false;
  bool _activeFire = false;

  @override
  void initState() {
    super.initState();
    _map = CityMap.generate(seed: 42);
    _physics = FlightPhysicsEngine(map: _map);
    _phoneSensor = PhoneSensorService()..start();

    if (widget.initialSimulationMode) {
      _tiltSource = TiltSource.manualSim;
    } else if (widget.wsService.isConnected && widget.wsService.telemetry.sensorOk) {
      _tiltSource = TiltSource.esp32Sensor;
    } else {
      // ADXL345 takili/lehimli degilse telefonun kendi ivmeolceriyle ucus!
      _tiltSource = TiltSource.phoneSensor;
    }

    _ticker = createTicker(_onTick)..start();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _keyboardFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    _phoneSensor.dispose();
    _keyboardFocus.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    if (_lastTick == Duration.zero) {
      _lastTick = elapsed;
      return;
    }

    final double dt = (elapsed - _lastTick).inMicroseconds / 1000000.0;
    _lastTick = elapsed;
    _animTime += dt;

    // 1. Kontrol girdisini belirle (Telefon Ivmeolceri / ESP32 ADXL345 / Manuel Simulasyon)
    final ws = widget.wsService;
    double kbPitch = 0.0;
    double kbRoll = 0.0;
    if (_pressedKeys.contains(LogicalKeyboardKey.keyW) ||
        _pressedKeys.contains(LogicalKeyboardKey.arrowUp)) {
      kbPitch -= 32.0;
    }
    if (_pressedKeys.contains(LogicalKeyboardKey.keyS) ||
        _pressedKeys.contains(LogicalKeyboardKey.arrowDown)) {
      kbPitch += 32.0;
    }
    if (_pressedKeys.contains(LogicalKeyboardKey.keyA) ||
        _pressedKeys.contains(LogicalKeyboardKey.arrowLeft)) {
      kbRoll -= 42.0;
    }
    if (_pressedKeys.contains(LogicalKeyboardKey.keyD) ||
        _pressedKeys.contains(LogicalKeyboardKey.arrowRight)) {
      kbRoll += 42.0;
    }

    if (_tiltSource == TiltSource.esp32Sensor && ws.isConnected) {
      _activePitchDeg = ws.effectivePitchDeg;
      _activeRollDeg = ws.effectiveRollDeg;
    } else if (_tiltSource == TiltSource.phoneSensor && _phoneSensor.hasReading) {
      _activePitchDeg = _phoneSensor.getEffectivePitchDeg(
        sensitivity: ws.sensitivity,
        invert: ws.invertPitch,
      );
      _activeRollDeg = _phoneSensor.getEffectiveRollDeg(
        sensitivity: ws.sensitivity,
        invert: ws.invertRoll,
      );
    } else {
      _activePitchDeg = (_touchStick.dy * 38.0 + kbPitch).clamp(-48.0, 48.0);
      _activeRollDeg = (_touchStick.dx * 50.0 + kbRoll).clamp(-58.0, 58.0);
    }

    // Gaz & Ates: ESP32 bagliysa fiziksel butonlar HER ZAMAN aktiftir (dokunmatik/klavye ile de tetiklenebilir)
    _activeGas = (ws.isConnected && ws.gasPressed) ||
        _touchGas ||
        _pressedKeys.contains(LogicalKeyboardKey.space);
    _activeFire = (ws.isConnected && ws.firePressed) ||
        _touchFire ||
        _pressedKeys.contains(LogicalKeyboardKey.keyF);

    // 2. Fizik adimini islet
    final result = _physics.step(
      dt: dt,
      targetPitchDeg: _activePitchDeg,
      targetRollDeg: _activeRollDeg,
      gasPressed: _activeGas,
      firePressed: _activeFire,
    );

    if (result.justCrashed) {
      widget.wsService.sendCrashAlert();
    }

    if (mounted) {
      setState(() {});
    }
  }

  void _restartFlight() {
    setState(() {
      _physics.reset();
      _touchStick = Offset.zero;
      _touchGas = false;
      _touchFire = false;
    });
  }

  void _cycleTiltSource() {
    setState(() {
      _tiltSource = switch (_tiltSource) {
        TiltSource.phoneSensor => TiltSource.manualSim,
        TiltSource.manualSim => widget.wsService.isConnected
            ? TiltSource.esp32Sensor
            : TiltSource.phoneSensor,
        TiltSource.esp32Sensor => TiltSource.phoneSensor,
      };
    });
  }

  String get _tiltSourceLabel => switch (_tiltSource) {
        TiltSource.phoneSensor =>
          _phoneSensor.hasReading ? 'TEL SENSÖR' : 'TEL/KLAVYE',
        TiltSource.esp32Sensor => 'ESP32 ADXL345',
        TiltSource.manualSim => 'DOKUNMATİK',
      };

  void _toggleCamera() {
    setState(() {
      _cameraMode = _cameraMode == CameraMode.chase
          ? CameraMode.cockpit
          : CameraMode.chase;
    });
  }

  void _calibrateSensor() {
    _phoneSensor.calibrate();
    widget.wsService.calibrate();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Telefon ve ESP32 sensörü düz uçuş olarak kalibre edildi!'),
        duration: Duration(milliseconds: 1400),
      ),
    );
  }

  void _openSettingsSheet() {
    final ipController = TextEditingController(text: widget.wsService.url);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final ws = widget.wsService;
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 26),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text(
                    'Sensör ve Bağlantı Ayarları',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: TextField(
                          controller: ipController,
                          style: const TextStyle(color: Colors.white, fontSize: 13.5),
                          decoration: InputDecoration(
                            labelText: 'ESP32 WebSocket URL',
                            labelStyle: const TextStyle(color: Color(0xFF94A3B8)),
                            filled: true,
                            fillColor: const Color(0xFF1E293B),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () async {
                          await ws.connect(ipController.text);
                          if (ws.isConnected && mounted) {
                            setState(() {
                              _tiltSource = ws.telemetry.sensorOk
                                  ? TiltSource.esp32Sensor
                                  : TiltSource.phoneSensor;
                            });
                          }
                          setModalState(() {});
                        },
                        child: const Text('Bağlan'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Pitch Ekseni Ters Çevir',
                      style: TextStyle(color: Colors.white, fontSize: 14),
                    ),
                    subtitle: const Text(
                      'Kartı ters tutuyorsanız açın',
                      style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                    ),
                    value: ws.invertPitch,
                    onChanged: (v) {
                      ws.setInvertPitch(v);
                      setModalState(() {});
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Roll Ekseni Ters Çevir',
                      style: TextStyle(color: Colors.white, fontSize: 14),
                    ),
                    value: ws.invertRoll,
                    onChanged: (v) {
                      ws.setInvertRoll(v);
                      setModalState(() {});
                    },
                  ),
                  Row(
                    children: <Widget>[
                      const Text(
                        'Sensör Hassasiyeti:',
                        style: TextStyle(color: Colors.white, fontSize: 13.5),
                      ),
                      Expanded(
                        child: Slider(
                          value: ws.sensitivity,
                          min: 0.5,
                          max: 2.2,
                          divisions: 17,
                          label: '${ws.sensitivity.toStringAsFixed(1)}x',
                          onChanged: (v) {
                            ws.setSensitivity(v);
                            setModalState(() {});
                          },
                        ),
                      ),
                      Text(
                        '${ws.sensitivity.toStringAsFixed(1)}x',
                        style: const TextStyle(color: Color(0xFF7DD3FC)),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    ).whenComplete(ipController.dispose);
  }

  @override
  Widget build(BuildContext context) {
    final st = _physics.state;
    final bool showTouchStick =
        _tiltSource == TiltSource.manualSim ||
        (_tiltSource == TiltSource.phoneSensor && !_phoneSensor.hasReading);
    final bool showTouchButtons = !widget.wsService.isConnected;

    return KeyboardListener(
      focusNode: _keyboardFocus,
      autofocus: true,
      onKeyEvent: (KeyEvent event) {
        if (event is KeyDownEvent) {
          _pressedKeys.add(event.logicalKey);
          if (event.logicalKey == LogicalKeyboardKey.keyR) {
            _restartFlight();
          } else if (event.logicalKey == LogicalKeyboardKey.keyC) {
            _toggleCamera();
          }
        } else if (event is KeyUpEvent) {
          _pressedKeys.remove(event.logicalKey);
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0A1120),
        body: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            // 1. 3D Ucus Sahnesi
            RepaintBoundary(
              child: CustomPaint(
                painter: FlightScenePainter(
                  state: st,
                  map: _map,
                  cameraMode: _cameraMode,
                  animTime: _animTime,
                ),
                size: Size.infinite,
              ),
            ),

            // 2. Kokpit nisangahi (yalnizca kokpit kamerasinda)
            if (_cameraMode == CameraMode.cockpit && !st.crashed)
              Center(
                child: IgnorePointer(
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: const Color(0xAA22D3EE),
                        width: 1.5,
                      ),
                    ),
                    child: const Center(
                      child: Icon(Icons.add, size: 14, color: Color(0xCC22D3EE)),
                    ),
                  ),
                ),
              ),

            // 3. Ust Telemetri & HUD Katmani
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  children: <Widget>[
                    TelemetryBar(
                      wsService: widget.wsService,
                      controlLabel: _tiltSourceLabel,
                      simulationMode: !widget.wsService.isConnected,
                      activePitchDeg: _activePitchDeg,
                      activeRollDeg: _activeRollDeg,
                      gasActive: st.gasActive,
                      fireActive: st.fireActive,
                      score: st.score,
                      onBack: () => Navigator.of(context).pop(),
                      onSettings: _openSettingsSheet,
                    ),
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        _buildFlightGauges(st),
                        const Spacer(),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: <Widget>[
                            MiniRadar(state: st, map: _map, size: 102),
                            const SizedBox(height: 8),
                            AttitudeIndicator(
                              pitchRad: st.pitch,
                              rollRad: st.roll,
                              size: 64,
                            ),
                          ],
                        ),
                      ],
                    ),
                    const Spacer(),

                    // 3b. Pistte kalkis yonlendirmesi
                    if (st.onGround && !st.crashed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xCC0B1320),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: st.speed >= FlightPhysicsEngine.takeoffSpeed
                                  ? const Color(0xFF22C55E)
                                  : const Color(0xFFF97316),
                              width: 1.4,
                            ),
                          ),
                          child: Text(
                            st.speed >= FlightPhysicsEngine.takeoffSpeed
                                ? 'KALKIŞ HIZI! Burnu yukarı kaldır'
                                : 'PİSTTE HAZIR • Kalkış için GAZ butonuna basılı tut',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: st.speed >= FlightPhysicsEngine.takeoffSpeed
                                  ? const Color(0xFF86EFAC)
                                  : const Color(0xFFFDBA74),
                              fontSize: 12.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),

                    // 4. Dokunmatik Kontroller (Simulasyon veya sensörsüz cihazda)
                    if ((showTouchStick || showTouchButtons) && !st.crashed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: <Widget>[
                            if (showTouchStick)
                              _buildTouchJoystick()
                            else
                              const SizedBox(width: 10),
                            if (showTouchButtons)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  _buildTouchFireButton(),
                                  const SizedBox(width: 10),
                                  _buildTouchGasButton(),
                                ],
                              ),
                          ],
                        ),
                      ),

                    // 5. Alt Hizli Aksiyon Cubugu
                    _buildBottomActionBar(),
                  ],
                ),
              ),
            ),

            // 6. Kaza Ekrani
            if (st.crashed) _buildCrashOverlay(st),
          ],
        ),
      ),
    );
  }

  Widget _buildFlightGauges(FlightState st) {
    final double throttlePct = (st.throttle * 100).clamp(0, 100);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xBC0B1320),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: st.gasActive
              ? const Color(0xFFF97316).withValues(alpha: 0.8)
              : const Color(0xFF334155),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _gaugeRow('HIZ', '${st.airspeedKnots.toStringAsFixed(0)} KT', const Color(0xFF38BDF8)),
          const SizedBox(height: 3),
          _gaugeRow('İRTİFA', '${st.altitude.toStringAsFixed(0)} m', const Color(0xFF4ADE80)),
          const SizedBox(height: 3),
          _gaugeRow('YÖN', '${st.headingDegrees.toStringAsFixed(0)}°', const Color(0xFFE2E8F0)),
          const SizedBox(height: 6),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                st.gasActive ? 'GAZ AÇIK' : 'SÜZÜLME',
                style: TextStyle(
                  color: st.gasActive
                      ? const Color(0xFFFB923C)
                      : const Color(0xFF94A3B8),
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(width: 6),
              SizedBox(
                width: 58,
                height: 6,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: throttlePct / 100.0,
                    backgroundColor: const Color(0xFF1E293B),
                    color: st.gasActive
                        ? const Color(0xFFF97316)
                        : const Color(0xFF38BDF8),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _gaugeRow(String label, String val, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        SizedBox(
          width: 46,
          child: Text(
            label,
            style: const TextStyle(
              color: Color(0xFF94A3B8),
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Text(
          val,
          style: TextStyle(
            color: color,
            fontSize: 13.5,
            fontWeight: FontWeight.bold,
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  Widget _buildTouchJoystick() {
    const double padSize = 118.0;
    const double knobSize = 44.0;
    const double maxOffset = (padSize - knobSize) * 0.5;

    return GestureDetector(
      onPanUpdate: (details) {
        final local = details.localPosition - const Offset(padSize * 0.5, padSize * 0.5);
        final clamped = Offset(
          (local.dx / maxOffset).clamp(-1.0, 1.0),
          (local.dy / maxOffset).clamp(-1.0, 1.0),
        );
        setState(() => _touchStick = clamped);
      },
      onPanEnd: (_) => setState(() => _touchStick = Offset.zero),
      onPanCancel: () => setState(() => _touchStick = Offset.zero),
      child: Container(
        width: padSize,
        height: padSize,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0x880B1320),
          border: Border.all(
            color: const Color(0xFF38BDF8).withValues(alpha: 0.55),
            width: 1.5,
          ),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            const Text(
              'EĞİM',
              style: TextStyle(
                color: Color(0x66FFFFFF),
                fontSize: 10,
                fontWeight: FontWeight.bold,
              ),
            ),
            Transform.translate(
              offset: Offset(_touchStick.dx * maxOffset, _touchStick.dy * maxOffset),
              child: Container(
                width: knobSize,
                height: knobSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xCC38BDF8),
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTouchFireButton() {
    return GestureDetector(
      onTapDown: (_) => setState(() => _touchFire = true),
      onTapUp: (_) => setState(() => _touchFire = false),
      onTapCancel: () => setState(() => _touchFire = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 90),
        width: 76,
        height: 76,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: _touchFire
              ? const Color(0xEEEF4444)
              : const Color(0xAA0B1320),
          border: Border.all(
            color: _touchFire ? const Color(0xFFFEF08A) : const Color(0xFFEF4444),
            width: 2.0,
          ),
          boxShadow: _touchFire
              ? const <BoxShadow>[
                  BoxShadow(color: Color(0x99EF4444), blurRadius: 16),
                ]
              : const <BoxShadow>[],
        ),
        child: const Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(Icons.bolt_rounded, color: Colors.white, size: 24),
            Text(
              'ATEŞ',
              style: TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTouchGasButton() {
    return GestureDetector(
      onTapDown: (_) => setState(() => _touchGas = true),
      onTapUp: (_) => setState(() => _touchGas = false),
      onTapCancel: () => setState(() => _touchGas = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 90),
        width: 88,
        height: 88,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: _touchGas
              ? const Color(0xEEF97316)
              : const Color(0xAA0B1320),
          border: Border.all(
            color: _touchGas ? const Color(0xFFFDE047) : const Color(0xFFF97316),
            width: 2.2,
          ),
          boxShadow: _touchGas
              ? const <BoxShadow>[
                  BoxShadow(color: Color(0x99F97316), blurRadius: 16),
                ]
              : const <BoxShadow>[],
        ),
        child: const Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(Icons.local_fire_department_rounded, color: Colors.white, size: 26),
            Text(
              'GAZ',
              style: TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomActionBar() {
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      alignment: WrapAlignment.center,
      children: <Widget>[
        _hudPill(
          icon: Icons.center_focus_strong_rounded,
          label: 'Kalibre Et',
          onTap: _calibrateSensor,
        ),
        _hudPill(
          icon: Icons.videocam_rounded,
          label: _cameraMode == CameraMode.chase ? '3. Şahıs' : 'Kokpit',
          onTap: _toggleCamera,
        ),
        _hudPill(
          icon: Icons.screen_rotation_rounded,
          label: _tiltSourceLabel,
          onTap: _cycleTiltSource,
        ),
        _hudPill(
          icon: Icons.refresh_rounded,
          label: 'Sıfırla',
          onTap: _restartFlight,
        ),
      ],
    );
  }

  Widget _hudPill({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Material(
      color: const Color(0xC80B1320),
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: const Color(0xFF334155)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 15, color: const Color(0xFF7DD3FC)),
              const SizedBox(width: 5),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCrashOverlay(FlightState st) {
    return Container(
      color: const Color(0x99000000),
      child: Center(
        child: Container(
          width: 310,
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFEF4444), width: 1.8),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(
                Icons.warning_amber_rounded,
                color: Color(0xFFEF4444),
                size: 46,
              ),
              const SizedBox(height: 8),
              const Text(
                'KAZA!',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                st.crashReason,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFFFCA5A5), fontSize: 14),
              ),
              const SizedBox(height: 14),
              Text(
                'Skor: ${st.score}  •  Halka: ${st.ringsCollected}\n'
                'Süre: ${st.flightSeconds.toStringAsFixed(1)} sn  •  Mesafe: ${st.distanceTraveled.toStringAsFixed(0)} m',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 13),
              ),
              if (widget.wsService.isConnected) ...<Widget>[
                const SizedBox(height: 8),
                const Text(
                  'ESP32-S3 LED kaza uyarısı gönderildi',
                  style: TextStyle(color: Color(0xFF86EFAC), fontSize: 11.5),
                ),
              ],
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _restartFlight,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF0284C7),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  icon: const Icon(Icons.replay_rounded),
                  label: const Text(
                    'Yeniden Başlat (R)',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
