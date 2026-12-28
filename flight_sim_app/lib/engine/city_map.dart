import 'dart:math' as math;
import 'dart:ui';

import 'math3d.dart';

class CityBuilding {
  const CityBuilding({
    required this.id,
    required this.minX,
    required this.maxX,
    required this.minZ,
    required this.maxZ,
    required this.cellCenterX,
    required this.cellCenterZ,
    required this.height,
    required this.baseColor,
    required this.floors,
    required this.hasPenthouse,
  });

  final int id;
  final double minX;
  final double maxX;
  final double minZ;
  final double maxZ;
  final double cellCenterX;
  final double cellCenterZ;
  final double height;
  final Color baseColor;
  final int floors;
  final bool hasPenthouse;

  double get centerX => (minX + maxX) * 0.5;
  double get centerZ => (minZ + maxZ) * 0.5;
  double get width => maxX - minX;
  double get depth => maxZ - minZ;

  /// Kure - AABB carpisma kontrolu (ucak carpisma algilamasi).
  bool intersectsSphere(Vec3 p, double radius) {
    final cx = p.x.clamp(minX, maxX);
    final cy = p.y.clamp(0.0, height);
    final cz = p.z.clamp(minZ, maxZ);
    final dx = p.x - cx;
    final dy = p.y - cy;
    final dz = p.z - cz;
    return (dx * dx + dy * dy + dz * dz) <= (radius * radius);
  }
}

class SkyRing {
  SkyRing({
    required this.id,
    required this.center,
    required this.radius,
    required this.yaw,
    this.collected = false,
  });

  final int id;
  final Vec3 center;
  final double radius;
  final double yaw;
  bool collected;
}

/// Kucuk, duzenli 3D bos binalar sehri + kalkis pisti + ucus halkalari.
class CityMap {
  CityMap._({
    required this.buildings,
    required this.rings,
    required this.halfExtent,
    required this.cellSize,
  });

  final List<CityBuilding> buildings;
  final List<SkyRing> rings;
  final double halfExtent;
  final double cellSize;

  // Pist sinirlari
  static const double runwayHalfWidth = 11.0;
  static const double runwayMinZ = -215.0;
  static const double runwayMaxZ = -65.0;

  factory CityMap.generate({int seed = 42}) {
    final rng = math.Random(seed);
    const double cellSize = 42.0;
    const int gridHalf = 5; // -5..+5 => 11x11 blokluk kompakt sehir (~460m x 460m)
    const double halfExtent = (gridHalf + 0.8) * cellSize;

    // Minimalist bos beton/celik bina paleti
    const palette = <Color>[
      Color(0xFFD6DCE5), // acik beton
      Color(0xFFC2CCD9), // serin gri
      Color(0xFFE2DDD5), // sicak kirec tasi
      Color(0xFFB4C0CE), // celik mavisi gri
      Color(0xFFD0C9C0), // tas grisi
      Color(0xFFC8D4DC), // buz grisi
    ];

    final buildings = <CityBuilding>[];
    int id = 1;

    for (int gx = -gridHalf; gx <= gridHalf; gx++) {
      for (int gz = -gridHalf; gz <= gridHalf; gz++) {
        final cx = gx * cellSize;
        final cz = gz * cellSize;

        // Kalkis pisti ve baslangic koridorunu bos birak (x = 0, z <= -20)
        if (gx == 0 && gz <= 0) continue;
        // Pistin iki yanindaki hemen bitisik bloklarda ilk kalkisi rahatlat
        if (gx.abs() == 1 && gz <= -3) continue;
        // Merkezde acik bir sehir meydani birak (gx=0, gz=1)
        if (gx == 0 && gz == 1) continue;
        // Bazi parselleri park/bos arsa olarak birak (~%22 bosluk)
        if (rng.nextDouble() < 0.22) continue;

        final distFromCenter = math.sqrt(gx * gx + gz * gz);
        // Merkeze yakin binalar daha yuksek, kenarlara dogru daha alcak (gercekci siluet)
        final heightFactor = (1.35 - distFromCenter * 0.13).clamp(0.45, 1.35);
        final height = (18.0 + rng.nextDouble() * 58.0 * heightFactor).clamp(16.0, 94.0);

        final w = 16.0 + rng.nextDouble() * 11.0; // max 27m (42m hucrede >=15m cadde boslugu!)
        final d = 16.0 + rng.nextDouble() * 11.0;
        final jitterX = (rng.nextDouble() - 0.5) * (cellSize - w - 12.0).clamp(0.0, 6.0);
        final jitterZ = (rng.nextDouble() - 0.5) * (cellSize - d - 12.0).clamp(0.0, 6.0);

        final bx = cx + jitterX;
        final bz = cz + jitterZ;

        buildings.add(
          CityBuilding(
            id: id++,
            minX: bx - w * 0.5,
            maxX: bx + w * 0.5,
            minZ: bz - d * 0.5,
            maxZ: bz + d * 0.5,
            cellCenterX: cx,
            cellCenterZ: cz,
            height: height,
            baseColor: palette[rng.nextInt(palette.length)],
            floors: (height / 5.5).round().clamp(3, 18),
            hasPenthouse: height > 44.0 && rng.nextBool(),
          ),
        );
      }
    }

    // Sehir uzerinde ve caddeler arasinda ucus halkalari (opsiyonel hedef/skor)
    final rings = <SkyRing>[
      SkyRing(id: 1, center: const Vec3(0, 30, -85), radius: 10.5, yaw: 0.0),
      SkyRing(id: 2, center: const Vec3(0, 38, 15), radius: 10.5, yaw: 0.15),
      SkyRing(id: 3, center: const Vec3(64, 48, 84), radius: 11.0, yaw: 0.9),
      SkyRing(id: 4, center: const Vec3(126, 42, 0), radius: 11.0, yaw: 1.57),
      SkyRing(id: 5, center: const Vec3(84, 52, -105), radius: 11.0, yaw: 2.3),
      SkyRing(id: 6, center: const Vec3(-84, 44, -84), radius: 11.0, yaw: -2.2),
      SkyRing(id: 7, center: const Vec3(-126, 54, 42), radius: 11.0, yaw: -1.4),
      SkyRing(id: 8, center: const Vec3(-42, 62, 126), radius: 11.5, yaw: -0.5),
    ];

    return CityMap._(
      buildings: buildings,
      rings: rings,
      halfExtent: halfExtent,
      cellSize: cellSize,
    );
  }

  void resetRings() {
    for (final ring in rings) {
      ring.collected = false;
    }
  }

  CityBuilding? findCollision(Vec3 pos, double radius) {
    for (final b in buildings) {
      if (b.intersectsSphere(pos, radius)) {
        return b;
      }
    }
    return null;
  }
}
