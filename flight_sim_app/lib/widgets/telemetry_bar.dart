import 'package:material_ui/material_ui.dart';

import '../models/telemetry_data.dart';
import '../services/esp32_ws_service.dart';

/// Ust HUD canli ESP32-S3 haberlesme ve sensor telemetri cubugu.
class TelemetryBar extends StatelessWidget {
  const TelemetryBar({
    super.key,
    required this.wsService,
    required this.controlLabel,
    required this.simulationMode,
    required this.activePitchDeg,
    required this.activeRollDeg,
    required this.gasActive,
    required this.fireActive,
    required this.score,
    required this.onBack,
    required this.onSettings,
  });

  final Esp32WsService wsService;
  final String controlLabel;
  final bool simulationMode;
  final double activePitchDeg;
  final double activeRollDeg;
  final bool gasActive;
  final bool fireActive;
  final int score;
  final VoidCallback onBack;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final bool connected = wsService.isConnected;
    final Color statusColor;
    final String statusLabel;

    if (connected) {
      statusColor = const Color(0xFF22C55E);
      final hz = wsService.packetsPerSecond.toStringAsFixed(0);
      final ping = wsService.latencyMs != null ? ' • ${wsService.latencyMs}ms' : '';
      statusLabel = 'ESP32 (${hz}Hz$ping) • $controlLabel';
    } else if (simulationMode) {
      statusColor = const Color(0xFFF59E0B);
      statusLabel = 'SIMULASYON • $controlLabel';
    } else if (wsService.status == ConnectionStatus.connecting) {
      statusColor = const Color(0xFF38BDF8);
      statusLabel = 'BAGLANILIYOR...';
    } else {
      statusColor = const Color(0xFFEF4444);
      statusLabel = 'BAGLANTI YOK';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xC80B1320),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: statusColor.withValues(alpha: 0.55),
          width: 1.2,
        ),
      ),
      child: Row(
        children: <Widget>[
          IconButton(
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
            color: Colors.white,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            tooltip: 'Ana Menu',
          ),
          const SizedBox(width: 4),
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: statusColor,
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: statusColor.withValues(alpha: 0.75),
                  blurRadius: 6,
                ),
              ],
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  statusLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  'P:${activePitchDeg.toStringAsFixed(1)}°  '
                  'R:${activeRollDeg.toStringAsFixed(1)}°  '
                  'GAZ:${gasActive ? "1" : "0"}  '
                  'ATEŞ:${fireActive ? "1" : "0"}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFFE2E8F0),
                    fontSize: 11,
                    fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFF1E293B),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(Icons.stars_rounded, size: 14, color: Color(0xFFFFD54F)),
                const SizedBox(width: 4),
                Text(
                  '$score',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            onPressed: onSettings,
            icon: const Icon(Icons.tune_rounded, size: 19),
            color: const Color(0xFF94A3B8),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            tooltip: 'Sensor ve Baglanti Ayarlari',
          ),
        ],
      ),
    );
  }
}
