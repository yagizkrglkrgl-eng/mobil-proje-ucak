import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:sensors_plus/sensors_plus.dart';

import 'web_motion_stub.dart'
    if (dart.library.js_interop) 'web_motion_bridge.dart' as web_motion;

/// Telefonun dahili ivmeolcerinden (iPhone 11 CoreMotion / Safari HTTPS DeviceMotion)
/// Pitch ve Roll acisi okur. Acilista otomatik kalibre eder, tek tusla sifirlanabilir.
class PhoneSensorService extends ChangeNotifier {
  StreamSubscription<AccelerometerEvent>? _sub;
  Timer? _webPollTimer;

  bool _listening = false;
  bool _hasReading = false;
  bool _calibrated = false;

  double _filteredPitch = 0.0;
  double _filteredRoll = 0.0;
  double _pitchOffset = 0.0;
  double _rollOffset = 0.0;

  static const double _alpha = 0.22;
  static const double _deadzoneDeg = 2.5;

  bool get isListening => _listening;
  bool get hasReading => _hasReading;

  void requestPermission() {
    if (kIsWeb) {
      web_motion.requestWebMotionPermission();
    }
  }

  void start() {
    if (_listening) return;
    _listening = true;
    _calibrated = false;

    if (kIsWeb) {
      web_motion.requestWebMotionPermission();
      _webPollTimer = Timer.periodic(const Duration(milliseconds: 16), (_) {
        if (web_motion.readWebAccelOk()) {
          _ingestAccel(
            web_motion.readWebAccelX(),
            web_motion.readWebAccelY(),
            web_motion.readWebAccelZ(),
          );
        }
      });
      return;
    }

    try {
      _sub = accelerometerEventStream(
        samplingPeriod: SensorInterval.gameInterval,
      ).listen(
        (e) => _ingestAccel(e.x, e.y, e.z),
        onError: (_) {
          _hasReading = false;
        },
        cancelOnError: false,
      );
    } catch (_) {
      _hasReading = false;
    }
  }

  void _ingestAccel(double x, double y, double z) {
    // Telefon ekrani bazli (dikey/yatay donusturulmus) eksen hesabi:
    // - Sola/saga yatirma -> sola/saga donus (Roll)
    // - One/arkaya egme -> burun asagi/yukari (Pitch, +/-180 sicramasiz atan2(z, -y))
    final double rawRoll =
        math.atan2(x, math.sqrt(y * y + z * z)) * 57.2957795;
    final double rawPitch = math.atan2(z, -y) * 57.2957795;

    if (!_hasReading) {
      _filteredPitch = rawPitch;
      _filteredRoll = rawRoll;
      _hasReading = true;
    } else {
      _filteredPitch += _alpha * (rawPitch - _filteredPitch);
      _filteredRoll += _alpha * (rawRoll - _filteredRoll);
    }

    if (!_calibrated) {
      _pitchOffset = _filteredPitch;
      _rollOffset = _filteredRoll;
      _calibrated = true;
    }
  }

  void calibrate() {
    if (kIsWeb) {
      web_motion.requestWebMotionPermission();
    }
    if (!_hasReading) return;
    _pitchOffset = _filteredPitch;
    _rollOffset = _filteredRoll;
    _calibrated = true;
    notifyListeners();
  }

  double getEffectivePitchDeg({
    double sensitivity = 1.2,
    bool invert = false,
  }) {
    if (!_hasReading) return 0.0;
    double v = _filteredPitch - _pitchOffset;
    if (v.abs() <= _deadzoneDeg) {
      v = 0.0;
    } else {
      v = (v > 0 ? v - _deadzoneDeg : v + _deadzoneDeg) * sensitivity;
    }
    if (invert) v = -v;
    return v.clamp(-52.0, 52.0);
  }

  double getEffectiveRollDeg({
    double sensitivity = 1.2,
    bool invert = false,
  }) {
    if (!_hasReading) return 0.0;
    double v = _filteredRoll - _rollOffset;
    if (v.abs() <= _deadzoneDeg) {
      v = 0.0;
    } else {
      v = (v > 0 ? v - _deadzoneDeg : v + _deadzoneDeg) * sensitivity;
    }
    if (invert) v = -v;
    return v.clamp(-62.0, 62.0);
  }

  void stop() {
    _sub?.cancel();
    _sub = null;
    _webPollTimer?.cancel();
    _webPollTimer = null;
    _listening = false;
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}
