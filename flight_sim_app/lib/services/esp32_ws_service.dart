import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../models/telemetry_data.dart';

/// ESP32-S3 (Wi-Fi AP + WebSocket) cift yonlu haberlesme servisi.
/// Hem iOS (iPhone 11) hem de Chrome/Edge/Windows uzerinde ayni kodla calisir.
class Esp32WsService extends ChangeNotifier {
  static const String defaultUrl = 'ws://192.168.4.1:81';

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _statsTimer;
  Timer? _pingTimer;

  String _url = defaultUrl;
  ConnectionStatus _status = ConnectionStatus.disconnected;
  String _statusMessage = 'Bagli degil';
  String _deviceName = 'ESP32-S3';
  TelemetryData _telemetry = TelemetryData.zero();

  // Kalibrasyon ve hassasiyet ayarlari
  double _localPitchOffset = 0.0;
  double _localRollOffset = 0.0;
  bool _invertPitch = false;
  bool _invertRoll = false;
  double _sensitivity = 1.15;
  final double _deadzoneDeg = 3.0;

  // Canli haberlesme metrikleri
  int _packetsInWindow = 0;
  double _packetsPerSecond = 0.0;
  int? _latencyMs;
  DateTime? _lastPingSentAt;

  String get url => _url;
  ConnectionStatus get status => _status;
  bool get isConnected => _status == ConnectionStatus.connected;
  String get statusMessage => _statusMessage;
  String get deviceName => _deviceName;
  TelemetryData get telemetry => _telemetry;
  double get packetsPerSecond => _packetsPerSecond;
  int? get latencyMs => _latencyMs;

  bool get invertPitch => _invertPitch;
  bool get invertRoll => _invertRoll;
  double get sensitivity => _sensitivity;
  double get deadzoneDeg => _deadzoneDeg;

  double get effectivePitchDeg {
    double raw = _telemetry.pitchDeg - _localPitchOffset;
    raw = _applyDeadzone(raw, _deadzoneDeg) * _sensitivity;
    if (_invertPitch) raw = -raw;
    return raw.clamp(-55.0, 55.0);
  }

  double get effectiveRollDeg {
    double raw = _telemetry.rollDeg - _localRollOffset;
    raw = _applyDeadzone(raw, _deadzoneDeg) * _sensitivity;
    if (_invertRoll) raw = -raw;
    return raw.clamp(-65.0, 65.0);
  }

  bool get gasPressed => _telemetry.gasPressed;
  bool get firePressed => _telemetry.firePressed;

  double _applyDeadzone(double value, double deadzone) {
    if (value.abs() <= deadzone) return 0.0;
    return value > 0 ? value - deadzone : value + deadzone;
  }

  void setInvertPitch(bool v) {
    _invertPitch = v;
    notifyListeners();
  }

  void setInvertRoll(bool v) {
    _invertRoll = v;
    notifyListeners();
  }

  void setSensitivity(double v) {
    _sensitivity = v.clamp(0.5, 2.2);
    notifyListeners();
  }

  /// ESP32-S3 WebSocket sunucusuna baglanir (varsayilan: ws://192.168.4.1:81).
  Future<void> connect(String wsUrl) async {
    await disconnect(silent: true);

    final trimmed = wsUrl.trim();
    if (trimmed.isEmpty) {
      _status = ConnectionStatus.error;
      _statusMessage = 'Gecerli bir ws:// adresi girin';
      notifyListeners();
      return;
    }

    _url = trimmed.startsWith('ws://') || trimmed.startsWith('wss://')
        ? trimmed
        : 'ws://$trimmed';

    _status = ConnectionStatus.connecting;
    _statusMessage = 'Baglaniliyor ($_url)...';
    _packetsInWindow = 0;
    _packetsPerSecond = 0.0;
    _latencyMs = null;
    notifyListeners();

    try {
      final uri = Uri.parse(_url);
      final channel = WebSocketChannel.connect(uri);
      _channel = channel;

      // Baglantinin hazir olmasini bekle (maks 5 saniye)
      await channel.ready.timeout(const Duration(seconds: 5));

      _status = ConnectionStatus.connected;
      _statusMessage = 'Baglandi ($_url)';
      notifyListeners();

      _subscription = channel.stream.listen(
        _handleMessage,
        onError: (Object err) {
          _status = ConnectionStatus.error;
          _statusMessage = 'Baglanti hatasi: $err';
          _stopTimers();
          notifyListeners();
        },
        onDone: () {
          if (_status != ConnectionStatus.disconnected) {
            _status = ConnectionStatus.disconnected;
            _statusMessage = 'Baglanti kesildi';
            _stopTimers();
            notifyListeners();
          }
        },
        cancelOnError: false,
      );

      _startTimers();
    } catch (e) {
      await _cleanupChannel();
      _status = ConnectionStatus.error;
      _statusMessage = 'Baglanilamadi: ESP32 Wi-Fi agini kontrol edin ($e)';
      notifyListeners();
    }
  }

  void _handleMessage(dynamic raw) {
    if (raw is! String) return;

    // Telemetri paketi mi?
    final parsed = TelemetryData.tryParseJson(raw);
    if (parsed != null) {
      _telemetry = parsed;
      _packetsInWindow++;
      if (_status != ConnectionStatus.connected) {
        _status = ConnectionStatus.connected;
        _statusMessage = 'Baglandi';
      }
      notifyListeners();
      return;
    }

    // Olay / kontrol mesaji mi?
    try {
      final dynamic obj = jsonDecode(raw);
      if (obj is Map<String, dynamic>) {
        if (obj['pong'] != null && _lastPingSentAt != null) {
          _latencyMs = DateTime.now().difference(_lastPingSentAt!).inMilliseconds;
          notifyListeners();
        } else if (obj['event'] == 'connected') {
          _deviceName = (obj['device'] ?? 'ESP32-S3').toString();
          notifyListeners();
        } else if (obj['event'] == 'calibrated') {
          // ESP32 kendi offset'ini sifirladigi icin lokal offset'i 0'la
          _localPitchOffset = 0.0;
          _localRollOffset = 0.0;
          notifyListeners();
        }
      }
    } catch (_) {
      // Bilinmeyen mesaj yok sayilir
    }
  }

  /// Mevcut egimi sifir noktasi (duz ucus) olarak kalibre eder.
  void calibrate() {
    if (isConnected && _channel != null) {
      try {
        _channel!.sink.add('{"cmd":"cal"}');
      } catch (_) {
        _localPitchOffset = _telemetry.pitchDeg;
        _localRollOffset = _telemetry.rollDeg;
      }
    } else {
      _localPitchOffset = _telemetry.pitchDeg;
      _localRollOffset = _telemetry.rollDeg;
    }
    notifyListeners();
  }

  /// Ucak binaya carptiginda ESP32-S3'e geri bildirim (LED uyarisi) gonderir.
  void sendCrashAlert() {
    if (!isConnected || _channel == null) return;
    try {
      _channel!.sink.add('{"cmd":"crash"}');
    } catch (_) {}
  }

  void _startTimers() {
    _stopTimers();
    _statsTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _packetsPerSecond = _packetsInWindow.toDouble();
      _packetsInWindow = 0;
      notifyListeners();
    });
    _pingTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (isConnected && _channel != null) {
        _lastPingSentAt = DateTime.now();
        try {
          _channel!.sink.add('{"cmd":"ping"}');
        } catch (_) {}
      }
    });
  }

  void _stopTimers() {
    _statsTimer?.cancel();
    _statsTimer = null;
    _pingTimer?.cancel();
    _pingTimer = null;
  }

  Future<void> _cleanupChannel() async {
    _stopTimers();
    await _subscription?.cancel();
    _subscription = null;
    try {
      await _channel?.sink.close();
    } catch (_) {}
    _channel = null;
  }

  Future<void> disconnect({bool silent = false}) async {
    _status = ConnectionStatus.disconnected;
    _statusMessage = 'Baglanti kesildi';
    _packetsPerSecond = 0.0;
    _latencyMs = null;
    await _cleanupChannel();
    if (!silent) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _stopTimers();
    _subscription?.cancel();
    try {
      _channel?.sink.close();
    } catch (_) {}
    super.dispose();
  }
}
