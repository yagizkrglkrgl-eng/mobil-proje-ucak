import 'dart:math' as math;
import 'dart:ui';

/// Hafif ve yuksek performansli 3D vektor sinifi.
class Vec3 {
  const Vec3(this.x, this.y, this.z);

  final double x;
  final double y;
  final double z;

  static const Vec3 zero = Vec3(0, 0, 0);
  static const Vec3 up = Vec3(0, 1, 0);

  Vec3 operator +(Vec3 o) => Vec3(x + o.x, y + o.y, z + o.z);
  Vec3 operator -(Vec3 o) => Vec3(x - o.x, y - o.y, z - o.z);
  Vec3 operator -() => Vec3(-x, -y, -z);
  Vec3 operator *(double s) => Vec3(x * s, y * s, z * s);

  double dot(Vec3 o) => x * o.x + y * o.y + z * o.z;

  Vec3 cross(Vec3 o) => Vec3(
        y * o.z - z * o.y,
        z * o.x - x * o.z,
        x * o.y - y * o.x,
      );

  double get lengthSquared => x * x + y * y + z * z;
  double get length => math.sqrt(lengthSquared);

  Vec3 normalized() {
    final len = length;
    if (len < 1e-8) return Vec3.zero;
    return Vec3(x / len, y / len, z / len);
  }

  double distanceTo(Vec3 o) => (this - o).length;
}

/// Ucak veya kamera icin ortonormal 3D yonelim tabani (Right, Up, Forward).
class Basis3D {
  const Basis3D({
    required this.right,
    required this.up,
    required this.forward,
  });

  final Vec3 right;
  final Vec3 up;
  final Vec3 forward;

  /// Havacilik koordinat sistemi:
  /// - +Z ileri (yaw = 0)
  /// - +Y yukari (+pitch burun yukari)
  /// - +X sag (+roll sag kanat asagi / saga yatis)
  factory Basis3D.fromYawPitchRoll(double yaw, double pitch, double roll) {
    final sy = math.sin(yaw);
    final cy = math.cos(yaw);
    final sp = math.sin(pitch);
    final cp = math.cos(pitch);
    final sr = math.sin(roll);
    final cr = math.cos(roll);

    final forward = Vec3(sy * cp, sp, cy * cp);
    final right0 = Vec3(cy, 0.0, -sy);
    final up0 = forward.cross(right0);

    final right = right0 * cr - up0 * sr;
    final up = right0 * sr + up0 * cr;

    return Basis3D(right: right, up: up, forward: forward);
  }

  /// Yerel uzay noktasini dunya uzayina donusturur.
  Vec3 localToWorld(Vec3 origin, Vec3 local) {
    return Vec3(
      origin.x + right.x * local.x + up.x * local.y + forward.x * local.z,
      origin.y + right.y * local.x + up.y * local.y + forward.y * local.z,
      origin.z + right.z * local.x + up.z * local.y + forward.z * local.z,
    );
  }
}

/// Perspektif 3D kamera + near-plane poligon kirpma (Sutherland-Hodgman).
class Camera3D {
  Camera3D({
    required this.position,
    required this.basis,
    required this.viewportSize,
    this.fovDegrees = 62.0,
    this.nearPlane = 1.2,
    this.farPlane = 560.0,
  })  : halfW = viewportSize.width * 0.5,
        halfH = viewportSize.height * 0.5,
        focalLength = (viewportSize.height * 0.5) /
            math.tan((fovDegrees * 0.5) * math.pi / 180.0);

  final Vec3 position;
  final Basis3D basis;
  final Size viewportSize;
  final double fovDegrees;
  final double nearPlane;
  final double farPlane;
  final double halfW;
  final double halfH;
  final double focalLength;

  Vec3 worldToCamera(Vec3 world) {
    final dx = world.x - position.x;
    final dy = world.y - position.y;
    final dz = world.z - position.z;
    return Vec3(
      dx * basis.right.x + dy * basis.right.y + dz * basis.right.z,
      dx * basis.up.x + dy * basis.up.y + dz * basis.up.z,
      dx * basis.forward.x + dy * basis.forward.y + dz * basis.forward.z,
    );
  }

  Offset projectCameraPoint(Vec3 cam) {
    final invZ = focalLength / cam.z;
    return Offset(halfW + cam.x * invZ, halfH - cam.y * invZ);
  }

  Offset? projectWorldPoint(Vec3 world) {
    final cam = worldToCamera(world);
    if (cam.z < nearPlane) return null;
    return projectCameraPoint(cam);
  }

  /// Kamera arkasina tasan poligonlari z = nearPlane duzleminde temizce keser.
  List<Vec3> clipPolygonNear(List<Vec3> camVerts) {
    final int n = camVerts.length;
    if (n < 3) return const <Vec3>[];

    final out = <Vec3>[];
    for (int i = 0; i < n; i++) {
      final a = camVerts[i];
      final b = camVerts[(i + 1) % n];
      final aIn = a.z >= nearPlane;
      final bIn = b.z >= nearPlane;

      if (aIn && bIn) {
        out.add(b);
      } else if (aIn && !bIn) {
        final t = (nearPlane - a.z) / (b.z - a.z);
        out.add(Vec3(
          a.x + (b.x - a.x) * t,
          a.y + (b.y - a.y) * t,
          nearPlane,
        ));
      } else if (!aIn && bIn) {
        final t = (nearPlane - a.z) / (b.z - a.z);
        out.add(Vec3(
          a.x + (b.x - a.x) * t,
          a.y + (b.y - a.y) * t,
          nearPlane,
        ));
        out.add(b);
      }
    }
    return out;
  }

  /// Dunya uzayi poligonunu kirparak 2D ekran koordinatlarina donusturur.
  List<Offset>? projectWorldPolygon(List<Vec3> worldVerts) {
    final camVerts = <Vec3>[
      for (final v in worldVerts) worldToCamera(v),
    ];

    bool anyInFront = false;
    for (final c in camVerts) {
      if (c.z >= nearPlane) {
        anyInFront = true;
        break;
      }
    }
    if (!anyInFront) return null;

    final clipped = clipPolygonNear(camVerts);
    if (clipped.length < 3) return null;

    final pts = <Offset>[
      for (final c in clipped) projectCameraPoint(c),
    ];
    return pts;
  }
}
