import 'dart:math' as math;

import '../models/flight_state.dart';
import 'city_map.dart';
import 'math3d.dart';

class StepResult {
  const StepResult({
    this.justCrashed = false,
    this.justCollectedRing = false,
  });

  final bool justCrashed;
  final bool justCollectedRing;
}

/// 60 FPS gercek zamanli ucus fizigi motoru.
/// ADXL345 (Pitch + Roll) ve tek fiziksel Gaz butonu icin optimize edilmistir.
class FlightPhysicsEngine {
  FlightPhysicsEngine({
    required this.map,
    FlightState? initialState,
  }) : state = initialState ?? FlightState.initial();

  final CityMap map;
  FlightState state;

  static const double minGlideSpeed = 19.0;
  static const double maxGasSpeed = 66.0;
  static const double takeoffSpeed = 24.0;
  static const double autoLiftSpeed = 38.0;
  static const double runwayY = 2.0;
  static const double maxAltitude = 165.0;
  static const double groundCollisionY = 1.8;
  static const double airplaneRadius = 2.3;
  static const int maxTrailPoints = 26;
  static const double fireCooldownSec = 0.16;
  static const double laserSpeed = 195.0;

  double _trailTimer = 0.0;
  double _fireCooldown = 0.0;

  void reset() {
    state = FlightState.initial();
    map.resetRings();
    _trailTimer = 0.0;
    _fireCooldown = 0.0;
  }

  /// Her karede (frame) ucagin yonelimini, hizini, konumunu, ates etmesini ve carpismalarini gunceller.
  StepResult step({
    required double dt,
    required double targetPitchDeg,
    required double targetRollDeg,
    required bool gasPressed,
    bool firePressed = false,
  }) {
    if (state.crashed) return const StepResult();

    // Kare suresi guvenlik siniri (sekme gecisi vb. durumlarda sicramayi onler)
    final double clampedDt = dt.clamp(0.001, 0.05);
    state.flightSeconds += clampedDt;
    state.gasActive = gasPressed;
    state.fireActive = firePressed;

    // 1-4. Pistte kalkis fizigi veya havada ucus fizigi
    final double targetPitchRad =
        (targetPitchDeg.clamp(-52.0, 52.0)) * math.pi / 180.0;
    final double targetRollRad =
        (targetRollDeg.clamp(-62.0, 62.0)) * math.pi / 180.0;
    final double response = 1.0 - math.exp(-6.2 * clampedDt);

    final double targetThrottle = gasPressed ? 1.0 : 0.0;
    final double throttleRate = gasPressed ? 4.2 : 2.2;
    state.throttle +=
        (targetThrottle - state.throttle) * (1.0 - math.exp(-throttleRate * clampedDt));

    Basis3D basis;
    if (state.onGround) {
      // Pistte gaz ile hizlanma, gaz birakilinca tekerlek surtunmesiyle yavaslama
      if (gasPressed) {
        state.speed = (state.speed + 26.0 * clampedDt).clamp(0.0, maxGasSpeed);
      } else {
        state.speed = (state.speed - 18.0 * clampedDt).clamp(0.0, maxGasSpeed);
      }

      // Pistteyken hafif yer direksiyonu (roll ile yonlendirme)
      if (state.speed > 2.0) {
        final double steerFactor = (state.speed / takeoffSpeed).clamp(0.2, 1.0);
        state.yaw += math.sin(targetRollRad) * 0.85 * steerFactor * clampedDt;
      }

      // Kanatlar pistte duz kalir; kalkis hizina ulasinca burun yukari kaldirilabilir
      state.roll += (0.0 - state.roll) * response;
      final bool canRotate = state.speed >= takeoffSpeed;
      final double desiredGroundPitch =
          canRotate ? targetPitchRad.clamp(0.0, 0.35) : 0.0;
      state.pitch += (desiredGroundPitch - state.pitch) * response;

      basis = Basis3D.fromYawPitchRoll(state.yaw, state.pitch, state.roll);
      final Vec3 delta = Vec3(
        basis.forward.x * state.speed * clampedDt,
        0.0,
        basis.forward.z * state.speed * clampedDt,
      );
      state.position = Vec3(
        state.position.x + delta.x,
        runwayY,
        state.position.z + delta.z,
      );
      state.distanceTraveled += delta.length;

      // Kalkis kontrolu: yeterli hiz + burun yukari (veya tam gazda otomatik kalkis)
      if ((state.speed >= takeoffSpeed && targetPitchDeg >= 5.0) ||
          (state.speed >= autoLiftSpeed && gasPressed)) {
        state.onGround = false;
        state.pitch = math.max(state.pitch, 0.14);
        state.position = Vec3(state.position.x, runwayY + 0.9, state.position.z);
        basis = Basis3D.fromYawPitchRoll(state.yaw, state.pitch, state.roll);
      }
    } else {
      // Havada gercek ucus fizigi
      state.pitch += (targetPitchRad - state.pitch) * response;
      state.roll += (targetRollRad - state.roll) * response;

      // Koordineli donus: Kanat yatisi (roll) ucagin yonunu (yaw) dogal olarak dondurur
      final double turnRate = math.sin(state.roll) * 1.38;
      state.yaw += turnRate * clampedDt;

      // Hedef seyir hizi: gaz basiliyken hizlanir, birakilinca yavas suzulur
      final double baseTargetSpeed =
          minGlideSpeed + (maxGasSpeed - minGlideSpeed) * state.throttle;
      final double gravitySpeedEffect = -math.sin(state.pitch) * 16.0;
      final double accel = (baseTargetSpeed - state.speed) * 1.9 + gravitySpeedEffect;
      state.speed = (state.speed + accel * clampedDt).clamp(15.0, 78.0);

      basis = Basis3D.fromYawPitchRoll(state.yaw, state.pitch, state.roll);
      final double glideSink = gasPressed ? 0.0 : -1.8 * clampedDt;

      final Vec3 delta = Vec3(
        basis.forward.x * state.speed * clampedDt,
        basis.forward.y * state.speed * clampedDt + glideSink,
        basis.forward.z * state.speed * clampedDt,
      );

      Vec3 nextPos = state.position + delta;
      state.distanceTraveled += delta.length;

      // Tavan irtifa siniri
      if (nextPos.y > maxAltitude) {
        nextPos = Vec3(nextPos.x, maxAltitude, nextPos.z);
        if (state.pitch > 0) {
          state.pitch *= 0.92;
        }
      }

      // Harita dis sinir yumusak sinirlandirmasi
      final double maxRange = map.halfExtent + 140.0;
      if (nextPos.x.abs() > maxRange || nextPos.z.abs() > maxRange) {
        nextPos = Vec3(
          nextPos.x.clamp(-maxRange, maxRange),
          nextPos.y,
          nextPos.z.clamp(-maxRange, maxRange),
        );
      }

      state.position = nextPos;
    }

    // 5. Kanat ucu ruzgar izlerini (contrail) kaydet (sadece havadayken)
    _trailTimer += clampedDt;
    if (!state.onGround && _trailTimer >= 0.045) {
      _trailTimer = 0.0;
      final leftTip = basis.localToWorld(state.position, const Vec3(-3.3, 0.0, -0.7));
      final rightTip = basis.localToWorld(state.position, const Vec3(3.3, 0.0, -0.7));
      state.trailLeft.add(leftTip);
      state.trailRight.add(rightTip);
      if (state.trailLeft.length > maxTrailPoints) {
        state.trailLeft.removeAt(0);
      }
      if (state.trailRight.length > maxTrailPoints) {
        state.trailRight.removeAt(0);
      }
    }

    // 5b. Cift kanat lazer atesleme ve mermi guncelleme
    _fireCooldown = math.max(0.0, _fireCooldown - clampedDt);
    if (firePressed && _fireCooldown <= 0.0) {
      _fireCooldown = fireCooldownSec;
      final Vec3 vel = basis.forward * (state.speed + laserSpeed);
      final leftMuzzle = basis.localToWorld(state.position, const Vec3(-1.8, -0.05, 1.5));
      final rightMuzzle = basis.localToWorld(state.position, const Vec3(1.8, -0.05, 1.5));
      state.lasers.add(LaserBolt(position: leftMuzzle, velocity: vel, direction: basis.forward));
      state.lasers.add(LaserBolt(position: rightMuzzle, velocity: vel, direction: basis.forward));
      state.shotsFired += 2;
    }

    // Mermileri ilerlet ve bina/halka vurma kontrolu yap
    bool collected = false;
    final List<LaserBolt> remainingLasers = <LaserBolt>[];
    for (final bolt in state.lasers) {
      bolt.age += clampedDt;
      bolt.position = bolt.position + bolt.velocity * clampedDt;
      if (bolt.expired || bolt.position.y <= 0.2) continue;

      bool hit = false;
      // Hedef halka vuruldu mu?
      for (final ring in map.rings) {
        if (!ring.collected && bolt.position.distanceTo(ring.center) <= ring.radius + 2.2) {
          ring.collected = true;
          state.ringsCollected++;
          state.score += 100;
          collected = true;
          hit = true;
          state.sparks.add(HitSpark(position: ring.center, isTargetHit: true));
          break;
        }
      }
      if (!hit && map.findCollision(bolt.position, 1.4) != null) {
        hit = true;
        state.sparks.add(HitSpark(position: bolt.position, isTargetHit: false));
      }
      if (!hit) {
        remainingLasers.add(bolt);
      }
    }
    state.lasers = remainingLasers;

    // Patlama/kivilcim efektlerini guncelle
    for (final spark in state.sparks) {
      spark.age += clampedDt;
    }
    state.sparks.removeWhere((s) => s.expired);

    // 6. Halka (checkpoint) icinden gecerek toplama kontrolu
    for (final ring in map.rings) {
      if (!ring.collected && state.position.distanceTo(ring.center) <= ring.radius + 2.6) {
        ring.collected = true;
        state.ringsCollected++;
        state.score += 100;
        collected = true;
      }
    }
    // Tum halkalar toplandiysa yenile ve bonus puan ver
    if (collected && map.rings.every((r) => r.collected)) {
      state.score += 300;
      map.resetRings();
    }

    // 7. Zemin veya bina carpismasi kontrolu
    if (!state.onGround && state.position.y <= groundCollisionY) {
      state.position = Vec3(state.position.x, groundCollisionY, state.position.z);
      state.crashed = true;
      state.crashReason = 'Zemine carpildi!';
      return StepResult(justCrashed: true, justCollectedRing: collected);
    }

    final hitBuilding = map.findCollision(state.position, airplaneRadius);
    if (hitBuilding != null) {
      state.crashed = true;
      state.crashReason = 'Bina #${hitBuilding.id} ile carpisma!';
      return StepResult(justCrashed: true, justCollectedRing: collected);
    }

    return StepResult(justCollectedRing: collected);
  }
}
