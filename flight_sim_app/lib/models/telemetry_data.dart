import 'dart:convert';

enum ConnectionStatus {
  disconnected,
  connecting,
  connected,
  error,
}

class TelemetryData {
  const TelemetryData({
    required this.pitchDeg,
    required this.rollDeg,
    required this.gasPressed,
    required this.firePressed,
    required this.ax,
    required this.ay,
    required this.az,
    required this.sensorOk,
    required this.receivedAt,
  });

  final double pitchDeg;
  final double rollDeg;
  final bool gasPressed;
  final bool firePressed;
  final double ax;
  final double ay;
  final double az;
  final bool sensorOk;
  final DateTime receivedAt;

  static TelemetryData zero() => TelemetryData(
        pitchDeg: 0.0,
        rollDeg: 0.0,
        gasPressed: false,
        firePressed: false,
        ax: 0.0,
        ay: 0.0,
        az: 1.0,
        sensorOk: true,
        receivedAt: DateTime.fromMillisecondsSinceEpoch(0),
      );

  /// ESP32-S3 WebSocket uzerinden gelen JSON paketini ayristirir.
  /// Ornek paket: {"p": -8.45, "r": 14.20, "g": 1, "ax": 0.15, "ay": 0.24, "az": 0.96, "ok": 1}
  static TelemetryData? tryParseJson(String raw) {
    try {
      final dynamic decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      if (!decoded.containsKey('p') || !decoded.containsKey('r')) return null;

      double toDouble(dynamic v, [double fallback = 0.0]) {
        if (v is num) return v.toDouble();
        if (v is String) return double.tryParse(v) ?? fallback;
        return fallback;
      }

      final dynamic gVal = decoded['g'];
      final bool gas = (gVal is bool)
          ? gVal
          : (gVal is num ? gVal != 0 : gVal.toString() == '1');

      final dynamic fVal = decoded['f'];
      final bool fire = fVal == null
          ? false
          : (fVal is bool
              ? fVal
              : (fVal is num ? fVal != 0 : fVal.toString() == '1'));

      final dynamic okVal = decoded['ok'];
      final bool ok = okVal == null
          ? true
          : (okVal is bool
              ? okVal
              : (okVal is num ? okVal != 0 : okVal.toString() == '1'));

      return TelemetryData(
        pitchDeg: toDouble(decoded['p']).clamp(-85.0, 85.0),
        rollDeg: toDouble(decoded['r']).clamp(-85.0, 85.0),
        gasPressed: gas,
        firePressed: fire,
        ax: toDouble(decoded['ax']),
        ay: toDouble(decoded['ay']),
        az: toDouble(decoded['az'], 1.0),
        sensorOk: ok,
        receivedAt: DateTime.now(),
      );
    } catch (_) {
      return null;
    }
  }
}
