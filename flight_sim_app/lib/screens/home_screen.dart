import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../models/telemetry_data.dart';
import '../services/esp32_ws_service.dart';
import '../widgets/attitude_indicator.dart';
import 'flight_screen.dart';

/// Ana menu ve ESP32-S3 Wi-Fi WebSocket baglanti / canli sensor test ekrani.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.wsService});

  final Esp32WsService wsService;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final TextEditingController _urlController;

  @override
  void initState() {
    super.initState();
    final initialUrl = (kIsWeb && Uri.base.scheme == 'https')
        ? 'wss://${Uri.base.host}:${Uri.base.port}'
        : widget.wsService.url;
    _urlController = TextEditingController(text: initialUrl);
    widget.wsService.addListener(_onWsUpdate);
  }

  @override
  void dispose() {
    widget.wsService.removeListener(_onWsUpdate);
    _urlController.dispose();
    super.dispose();
  }

  void _onWsUpdate() {
    if (mounted) setState(() {});
  }

  Future<void> _connectAndOptionallyFly({bool autoLaunch = false}) async {
    await widget.wsService.connect(_urlController.text);
    if (autoLaunch && widget.wsService.isConnected && mounted) {
      _openFlight(simulationMode: false);
    }
  }

  void _openFlight({required bool simulationMode}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FlightScreen(
          wsService: widget.wsService,
          initialSimulationMode: simulationMode,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ws = widget.wsService;
    final bool isConnected = ws.isConnected;
    final bool isConnecting = ws.status == ConnectionStatus.connecting;

    return Scaffold(
      backgroundColor: const Color(0xFF0A1120),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
              children: <Widget>[
                _buildHeader(),
                const SizedBox(height: 20),
                _buildConnectionCard(ws, isConnected, isConnecting),
                const SizedBox(height: 16),
                if (isConnected) ...<Widget>[
                  _buildLiveSensorCard(ws),
                  const SizedBox(height: 16),
                ],
                _buildLaunchButtons(isConnected, isConnecting),
                const SizedBox(height: 18),
                _buildQuickSetupCard(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: <Color>[Color(0xFF132444), Color(0xFF0F172A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: const Color(0xFF38BDF8).withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              color: const Color(0xFF0284C7).withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFF38BDF8)),
            ),
            child: const Icon(
              Icons.flight_takeoff_rounded,
              color: Color(0xFF38BDF8),
              size: 30,
            ),
          ),
          const SizedBox(width: 14),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '3D Uçuş Simülatörü',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 21,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                SizedBox(height: 3),
                Text(
                  'ESP32-S3 • ADXL345 • Wi-Fi WebSocket',
                  style: TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 12.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConnectionCard(
    Esp32WsService ws,
    bool isConnected,
    bool isConnecting,
  ) {
    final Color badgeColor = switch (ws.status) {
      ConnectionStatus.connected => const Color(0xFF22C55E),
      ConnectionStatus.connecting => const Color(0xFF38BDF8),
      ConnectionStatus.error => const Color(0xFFEF4444),
      ConnectionStatus.disconnected => const Color(0xFF64748B),
    };

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF111C31),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF1E293B)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.wifi_rounded, color: Color(0xFF38BDF8), size: 20),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'ESP32-S3 Kablosuz Bağlantı',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: badgeColor.withValues(alpha: 0.65)),
                ),
                child: Text(
                  isConnected
                      ? 'BAĞLI'
                      : (isConnecting ? 'BAĞLANIYOR' : 'BEKLEMEDE'),
                  style: TextStyle(
                    color: badgeColor,
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _urlController,
            style: const TextStyle(color: Colors.white, fontSize: 14),
            decoration: InputDecoration(
              labelText: 'WebSocket Adresi',
              labelStyle: const TextStyle(color: Color(0xFF94A3B8)),
              hintText: 'ws://192.168.4.1:81',
              hintStyle: const TextStyle(color: Color(0xFF475569)),
              filled: true,
              fillColor: const Color(0xFF0A1120),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 12,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Color(0xFF334155)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Color(0xFF334155)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Color(0xFF38BDF8)),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: <Widget>[
              _quickAddressChip('PC Köprü (HTTPS)', 'wss://192.168.1.100:8080'),
              _quickAddressChip('ESP32 AP', 'ws://192.168.4.1:81'),
              _quickAddressChip('PC Mock Test', 'ws://127.0.0.1:81'),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                child: FilledButton.icon(
                  onPressed: isConnecting
                      ? null
                      : () {
                          if (isConnected) {
                            ws.disconnect();
                          } else {
                            _connectAndOptionallyFly(autoLaunch: false);
                          }
                        },
                  style: FilledButton.styleFrom(
                    backgroundColor: isConnected
                        ? const Color(0xFFDC2626)
                        : const Color(0xFF0284C7),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: isConnecting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Icon(
                          isConnected ? Icons.link_off_rounded : Icons.link_rounded,
                        ),
                  label: Text(
                    isConnected
                        ? 'Bağlantıyı Kes'
                        : (isConnecting ? 'Bağlanılıyor...' : 'ESP32\'ye Bağlan'),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            ws.statusMessage,
            style: TextStyle(
              color: ws.status == ConnectionStatus.error
                  ? const Color(0xFFFCA5A5)
                  : const Color(0xFF94A3B8),
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  Widget _quickAddressChip(String label, String address) {
    final bool selected = _urlController.text.trim() == address;
    return InkWell(
      onTap: () => setState(() => _urlController.text = address),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFF0284C7).withValues(alpha: 0.28)
              : const Color(0xFF1E293B),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? const Color(0xFF38BDF8) : const Color(0xFF334155),
          ),
        ),
        child: Text(
          '$label ($address)',
          style: TextStyle(
            color: selected ? const Color(0xFF7DD3FC) : const Color(0xFFCBD5E1),
            fontSize: 11,
          ),
        ),
      ),
    );
  }

  Widget _buildLiveSensorCard(Esp32WsService ws) {
    final t = ws.telemetry;
    final pitchRad = ws.effectivePitchDeg * 3.141592653589793 / 180.0;
    final rollRad = ws.effectiveRollDeg * 3.141592653589793 / 180.0;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF0F2238),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: const Color(0xFF22C55E).withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.sensors_rounded, color: Color(0xFF22C55E), size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Canlı Sensör (${ws.deviceName})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${ws.packetsPerSecond.toStringAsFixed(0)} Hz'
                '${ws.latencyMs != null ? ' • ${ws.latencyMs}ms' : ''}',
                style: const TextStyle(
                  color: Color(0xFF86EFAC),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              AttitudeIndicator(pitchRad: pitchRad, rollRad: rollRad, size: 74),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    _telemetryLine('Pitch (Burun)', '${ws.effectivePitchDeg.toStringAsFixed(1)}°'),
                    _telemetryLine('Roll (Yatış)', '${ws.effectiveRollDeg.toStringAsFixed(1)}°'),
                    _telemetryLine(
                      'İvme (g)',
                      '${t.ax.toStringAsFixed(2)}, ${t.ay.toStringAsFixed(2)}, ${t.az.toStringAsFixed(2)}',
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: ws.gasPressed
                                ? const Color(0xFFF97316)
                                : const Color(0xFF1E293B),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            ws.gasPressed ? 'GAZ: BASILI' : 'GAZ: 0',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: ws.firePressed
                                ? const Color(0xFFEF4444)
                                : const Color(0xFF1E293B),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            ws.firePressed ? 'ATEŞ: BASILI' : 'ATEŞ: 0',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        OutlinedButton(
                          onPressed: ws.calibrate,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF7DD3FC),
                            side: const BorderSide(color: Color(0xFF38BDF8)),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            minimumSize: const Size(0, 28),
                          ),
                          child: const Text(
                            'Kalibre Et',
                            style: TextStyle(fontSize: 11.5),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _telemetryLine(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        children: <Widget>[
          Text(
            '$label: ',
            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
          ),
          Flexible(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLaunchButtons(bool isConnected, bool isConnecting) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        FilledButton.icon(
          onPressed: isConnecting
              ? null
              : () {
                  if (isConnected) {
                    _openFlight(simulationMode: false);
                  } else {
                    _connectAndOptionallyFly(autoLaunch: true);
                  }
                },
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF10B981),
            padding: const EdgeInsets.symmetric(vertical: 15),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          icon: const Icon(Icons.play_arrow_rounded, size: 24),
          label: Text(
            isConnected
                ? 'Uçuşu Başlat (ESP32 Kontrolü)'
                : 'ESP32\'ye Bağlan ve Uçuşu Başlat',
            style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold),
          ),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () => _openFlight(simulationMode: true),
          style: OutlinedButton.styleFrom(
            foregroundColor: const Color(0xFFE2E8F0),
            side: const BorderSide(color: Color(0xFF334155)),
            padding: const EdgeInsets.symmetric(vertical: 13),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          icon: const Icon(Icons.sports_esports_rounded, size: 20),
          label: const Text(
            'Simülasyon Modunda Uç (ESP32 Olmadan Test)',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }

  Widget _buildQuickSetupCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF0E1729),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF1E293B)),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'Hızlı Bağlantı Rehberi',
            style: TextStyle(
              color: Color(0xFF7DD3FC),
              fontSize: 13,
              fontWeight: FontWeight.bold,
            ),
          ),
          SizedBox(height: 6),
          Text(
            '1. ESP32-S3\'e güç verin ve iPhone Wi-Fi\'ından "FlightESP32" (Şifre: 12345678) ağına bağlanın.\n'
            '2. Gaz Butonu: GPIO4 ↔ GND | Ateş Butonu: GPIO5 ↔ GND.\n'
            '3. Eğim kontrolü: iPhone ivmeölçeriyle hemen uçabilir veya ADXL345 lehimli ise ESP32 sensörüne geçebilirsiniz.',
            style: TextStyle(
              color: Color(0xFF94A3B8),
              fontSize: 12,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}
