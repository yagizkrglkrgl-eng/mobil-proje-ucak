import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:sensors_plus/sensors_plus.dart';

/// Telefonun dahili ivmeolcerinden (iPhone 11 CoreMotion) Pitch ve Roll acisi okur.
/// Acilista ilk olcumu otomatik kalibre eder, istenildiginde tek tusla sifirlanabilir.
class PhoneSensorService extends ChangeNotifier {
  StreamSubscription<AccelerometerEvent>? _sub;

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

  void start() {
    if (_listening) return;
    _listening = true;
    _calibrated = false;

    try {
      _sub = accelerometerEventStream(
        samplingPeriod: SensorInterval.gameInterval,
      ).listen(
        _onAccel,
        onError: (_) {
          // Masaustu veya sensörsüz tarayicilarda sessizce pasif kalir
          _hasReading = false;
        },
        cancelOnError: false,
      );
    } catch (_) {
      _hasReading = false;
    }
  }

  void _onAccel(AccelerometerEvent e) {
    // Telefon dikey tutuldugunda:
    // - x: sola/saga yatirma (Roll)
    // - y, z: one/arkaya egme (Pitch)
    final double rawRoll =
        -math.atan2(e.x, math.sqrt(e.y * e.y + e.z * e.z)) * 57.2957795;
    final double rawPitch = math.atan2(e.z, e.y) * 57.2957795;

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
    _listening = false;
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}
