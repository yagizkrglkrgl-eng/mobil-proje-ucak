import 'dart:js_interop';

@JS('__phoneAccelOk')
external bool? get _phoneAccelOk;

@JS('__phoneAccelX')
external double? get _phoneAccelX;

@JS('__phoneAccelY')
external double? get _phoneAccelY;

@JS('__phoneAccelZ')
external double? get _phoneAccelZ;

@JS('requestPhoneMotionPermission')
external void _requestPhoneMotionPermission();

bool readWebAccelOk() => _phoneAccelOk ?? false;
double readWebAccelX() => _phoneAccelX ?? 0.0;
double readWebAccelY() => _phoneAccelY ?? 0.0;
double readWebAccelZ() => _phoneAccelZ ?? 9.8;

void requestWebMotionPermission() {
  try {
    _requestPhoneMotionPermission();
  } catch (_) {}
}
