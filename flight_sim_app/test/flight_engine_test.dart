import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:flight_sim_app/engine/city_map.dart';
import 'package:flight_sim_app/engine/flight_physics.dart';
import 'package:flight_sim_app/engine/math3d.dart';
import 'package:flight_sim_app/models/telemetry_data.dart';

void main() {
  group('TelemetryData JSON parsing', () {
    test('parses valid ESP32-S3 telemetry packet with gas and fire buttons', () {
      const raw =
          '{"p":-12.5,"r":18.25,"g":1,"f":1,"ax":0.21,"ay":0.31,"az":0.92,"ok":1}';
      final parsed = TelemetryData.tryParseJson(raw);

      expect(parsed, isNotNull);
      expect(parsed!.pitchDeg, closeTo(-12.5, 0.01));
      expect(parsed.rollDeg, closeTo(18.25, 0.01));
      expect(parsed.gasPressed, isTrue);
      expect(parsed.firePressed, isTrue);
      expect(parsed.sensorOk, isTrue);
      expect(parsed.az, closeTo(0.92, 0.01));
    });

    test('ignores non-telemetry control messages gracefully', () {
      expect(TelemetryData.tryParseJson('{"pong":1}'), isNull);
      expect(TelemetryData.tryParseJson('{"event":"connected"}'), isNull);
      expect(TelemetryData.tryParseJson('not-json'), isNull);
    });
  });

  group('3D Camera & Near-Plane Clipping', () {
    test('projects point directly in front of camera to screen center', () {
      final cam = Camera3D(
        position: Vec3.zero,
        basis: Basis3D.fromYawPitchRoll(0, 0, 0),
        viewportSize: const Size(800, 600),
      );
      final pt = cam.projectWorldPoint(const Vec3(0, 0, 50));
      expect(pt, isNotNull);
      expect(pt!.dx, closeTo(400.0, 0.01));
      expect(pt.dy, closeTo(300.0, 0.01));
    });

    test('clips polygon crossing behind near plane cleanly', () {
      final cam = Camera3D(
        position: Vec3.zero,
        basis: Basis3D.fromYawPitchRoll(0, 0, 0),
        viewportSize: const Size(800, 600),
        nearPlane: 2.0,
      );
      final clipped = cam.clipPolygonNear(const <Vec3>[
        Vec3(-5, 0, -5),
        Vec3(5, 0, -5),
        Vec3(5, 0, 10),
        Vec3(-5, 0, 10),
      ]);
      expect(clipped.length, greaterThanOrEqualTo(3));
      for (final v in clipped) {
        expect(v.z, greaterThanOrEqualTo(1.999));
      }
    });
  });

  group('CityMap & FlightPhysicsEngine', () {
    test('generates non-empty city with clear spawn corridor', () {
      final map = CityMap.generate(seed: 42);
      expect(map.buildings.length, greaterThan(40));
      expect(map.rings.length, equals(8));

      final engine = FlightPhysicsEngine(map: map);
      expect(map.findCollision(engine.state.position, 2.5), isNull);
    });

    test('plane starts parked on runway and takes off with gas + pitch up', () {
      final map = CityMap.generate(seed: 42);
      final engine = FlightPhysicsEngine(map: map);

      expect(engine.state.onGround, isTrue);
      expect(engine.state.speed, equals(0.0));

      for (int i = 0; i < 90; i++) {
        engine.step(
          dt: 1 / 60,
          targetPitchDeg: 15,
          targetRollDeg: 0,
          gasPressed: true,
        );
      }

      expect(engine.state.onGround, isFalse);
      expect(engine.state.position.y, greaterThan(4.0));
      expect(engine.state.crashed, isFalse);
    });

    test('gas button accelerates plane and roll turns heading', () {
      final map = CityMap.generate(seed: 42);
      final engine = FlightPhysicsEngine(map: map);
      engine.state.onGround = false;
      engine.state.position = const Vec3(0, 30, -150);
      engine.state.speed = 30.0;
      final initialSpeed = engine.state.speed;
      final initialYaw = engine.state.yaw;

      for (int i = 0; i < 60; i++) {
        engine.step(
          dt: 1 / 60,
          targetPitchDeg: 0,
          targetRollDeg: 25,
          gasPressed: true,
        );
      }

      expect(engine.state.speed, greaterThan(initialSpeed + 8.0));
      expect(engine.state.yaw, greaterThan(initialYaw + 0.2));
      expect(engine.state.crashed, isFalse);
    });

    test('fire button spawns twin wing lasers', () {
      final map = CityMap.generate(seed: 42);
      final engine = FlightPhysicsEngine(map: map);

      engine.step(
        dt: 1 / 60,
        targetPitchDeg: 0,
        targetRollDeg: 0,
        gasPressed: false,
        firePressed: true,
      );

      expect(engine.state.fireActive, isTrue);
      expect(engine.state.shotsFired, equals(2));
      expect(engine.state.lasers.length, equals(2));
    });

    test('detects building collision properly', () {
      final map = CityMap.generate(seed: 42);
      final firstBuilding = map.buildings.first;
      final engine = FlightPhysicsEngine(map: map);
      engine.state.position = Vec3(
        firstBuilding.centerX,
        firstBuilding.height * 0.5,
        firstBuilding.centerZ,
      );

      final result = engine.step(
        dt: 1 / 60,
        targetPitchDeg: 0,
        targetRollDeg: 0,
        gasPressed: false,
      );

      expect(result.justCrashed, isTrue);
      expect(engine.state.crashed, isTrue);
      expect(engine.state.crashReason, contains('Bina #'));
    });
  });
}
