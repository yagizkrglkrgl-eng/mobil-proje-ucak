import '../engine/math3d.dart';

class LaserBolt {
  LaserBolt({
    required this.position,
    required this.velocity,
    required this.direction,
    this.age = 0.0,
    this.maxAge = 2.0,
  });

  Vec3 position;
  final Vec3 velocity;
  final Vec3 direction;
  double age;
  final double maxAge;

  bool get expired => age >= maxAge;
}

class HitSpark {
  HitSpark({
    required this.position,
    required this.isTargetHit,
    this.age = 0.0,
    this.maxAge = 0.42,
  });

  final Vec3 position;
  final bool isTargetHit;
  double age;
  final double maxAge;

  bool get expired => age >= maxAge;
  double get progress => (age / maxAge).clamp(0.0, 1.0);
}

class FlightState {
  FlightState({
    required this.position,
    required this.yaw,
    required this.pitch,
    required this.roll,
    required this.speed,
    required this.throttle,
    required this.gasActive,
    required this.fireActive,
    required this.onGround,
    required this.crashed,
    required this.crashReason,
    required this.score,
    required this.ringsCollected,
    required this.shotsFired,
    required this.flightSeconds,
    required this.distanceTraveled,
    required this.trailLeft,
    required this.trailRight,
    required this.lasers,
    required this.sparks,
  });

  Vec3 position;
  double yaw;      // radyan, 0 = +Z (Kuzey)
  double pitch;    // radyan, + = burun yukari
  double roll;     // radyan, + = saga yatis
  double speed;    // m/s (oyun birimi)
  double throttle; // 0.0 .. 1.0
  bool gasActive;
  bool fireActive;
  bool onGround;
  bool crashed;
  String crashReason;
  int score;
  int ringsCollected;
  int shotsFired;
  double flightSeconds;
  double distanceTraveled;
  List<Vec3> trailLeft;
  List<Vec3> trailRight;
  List<LaserBolt> lasers;
  List<HitSpark> sparks;

  double get altitude => position.y.clamp(0.0, 999.0);
  double get airspeedKnots => speed * 2.4;
  double get headingDegrees {
    final deg = (yaw * 180.0 / 3.141592653589793) % 360.0;
    return deg < 0 ? deg + 360.0 : deg;
  }

  factory FlightState.initial() => FlightState(
        position: const Vec3(0.0, 2.0, -205.0),
        yaw: 0.0,
        pitch: 0.0,
        roll: 0.0,
        speed: 0.0,
        throttle: 0.0,
        gasActive: false,
        fireActive: false,
        onGround: true,
        crashed: false,
        crashReason: '',
        score: 0,
        ringsCollected: 0,
        shotsFired: 0,
        flightSeconds: 0.0,
        distanceTraveled: 0.0,
        trailLeft: <Vec3>[],
        trailRight: <Vec3>[],
        lasers: <LaserBolt>[],
        sparks: <HitSpark>[],
      );
}
