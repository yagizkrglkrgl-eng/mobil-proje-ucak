import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

import '../models/flight_state.dart';
import 'city_map.dart';
import 'math3d.dart';

enum CameraMode {
  chase,
  cockpit,
}

/// %100 Saf Flutter/Dart 3D Ucus Sahnesi Renderer'i (CustomPainter).
/// - Gercek perspektif projeksiyon + near-plane poligon kirpma
/// - Egimli gokyuzu ufku, gunes ve atmosferik mesafe sisi
/// - Grid-sirali (z-fighting'siz) 3D bos binalar + gunes isigi golgelendirmesi
/// - 3D ucak modeli + gaz butonuna duyarli motor alevi + kanat izleri
class FlightScenePainter extends CustomPainter {
  FlightScenePainter({
    required this.state,
    required this.map,
    required this.cameraMode,
    required this.animTime,
  });

  final FlightState state;
  final CityMap map;
  final CameraMode cameraMode;
  final double animTime;

  static final Vec3 _sunDir = const Vec3(0.42, 0.65, 0.63).normalized();
  static const Color _horizonColor = Color(0xFFCDE6F5);
  static const Color _zenithColor = Color(0xFF1A4B84);
  static const Color _oceanColor = Color(0xFF3E6F8E);
  static const Color _citySlabColor = Color(0xFF59646F);
  static const Color _roadColor = Color(0xFF424B54);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final planeBasis = Basis3D.fromYawPitchRoll(
      state.yaw,
      state.pitch,
      state.roll,
    );

    // Kamera kurulumu (3. Sahis takip kamerasi veya Kokpit kamerasi)
    final Camera3D camera;
    if (cameraMode == CameraMode.chase) {
      final camBasis = Basis3D.fromYawPitchRoll(
        state.yaw,
        state.pitch * 0.72 - 0.08,
        state.roll * 0.42,
      );
      final camPos = state.position -
          planeBasis.forward * 15.5 +
          planeBasis.up * 4.4;
      final safeCamPos = Vec3(camPos.x, math.max(2.5, camPos.y), camPos.z);
      camera = Camera3D(
        position: safeCamPos,
        basis: camBasis,
        viewportSize: size,
        fovDegrees: 62.0,
      );
    } else {
      final camPos = state.position +
          planeBasis.forward * 2.4 +
          planeBasis.up * 0.9;
      camera = Camera3D(
        position: camPos,
        basis: planeBasis,
        viewportSize: size,
        fovDegrees: 70.0,
      );
    }

    // 1. Dinamik gokyuzu, ufuk cizgisi ve gunes
    _drawSkyAndHorizon(canvas, size, camera);

    // 2. Sehir adasi zemini, caddeler ve kalkis pisti
    _drawCityGroundAndRunway(canvas, camera);

    // 3. Kanat ucu izleri (3. sahis modunda)
    if (cameraMode == CameraMode.chase) {
      _drawTrails(canvas, camera);
    }

    // 4. Binalar, halkalar ve ucagi derinlik sirasina gore ciz (arka -> on)
    _drawDepthSortedWorld(canvas, camera, planeBasis);

    // 4b. 3D lazer mermileri ve carpisma kivilcimlari
    _drawLasersAndSparks(canvas, camera);

    // 5. Kaza olduysa kirmizi vurgu kenarligi
    if (state.crashed) {
      final crashPaint = Paint()
        ..color = Colors.red.withValues(alpha: 0.22)
        ..style = PaintingStyle.fill;
      canvas.drawRect(Offset.zero & size, crashPaint);
    }
  }

  void _drawSkyAndHorizon(Canvas canvas, Size size, Camera3D cam) {
    final double rollAngle = math.atan2(cam.basis.right.y, cam.basis.up.y);
    final double safeUpY = cam.basis.up.y.abs() < 0.15
        ? (cam.basis.up.y >= 0 ? 0.15 : -0.15)
        : cam.basis.up.y;
    final double horizonY = cam.focalLength * (cam.basis.forward.y / safeUpY);
    final double diag = math.sqrt(size.width * size.width + size.height * size.height);

    canvas.save();
    canvas.translate(cam.halfW, cam.halfH);
    canvas.rotate(rollAngle);

    // Gokyuzu gradyani (ufuk ustu)
    final skyRect = Rect.fromLTRB(-diag, -diag * 1.5, diag, horizonY + 2.0);
    final skyPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[
          _zenithColor,
          Color(0xFF4B89C8),
          _horizonColor,
        ],
        stops: <double>[0.15, 0.72, 1.0],
      ).createShader(Rect.fromLTRB(-diag, horizonY - diag * 0.7, diag, horizonY));
    canvas.drawRect(skyRect, skyPaint);

    // Okyanus / uzak zemin gradyani (ufuk alti)
    final seaRect = Rect.fromLTRB(-diag, horizonY, diag, diag * 1.5);
    final seaPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[
          Color(0xFF9AC0D8),
          _oceanColor,
          Color(0xFF284D67),
        ],
        stops: <double>[0.0, 0.22, 1.0],
      ).createShader(Rect.fromLTRB(-diag, horizonY, diag, horizonY + diag * 0.65));
    canvas.drawRect(seaRect, seaPaint);

    // Ince ufuk parlamasi
    final hazePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..strokeWidth = 2.0;
    canvas.drawLine(Offset(-diag, horizonY), Offset(diag, horizonY), hazePaint);

    canvas.restore();

    // Gunes projeksiyonu
    final sunScreen = cam.projectWorldPoint(cam.position + _sunDir * 420.0);
    if (sunScreen != null) {
      final glow = Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            const Color(0xFFFFF8DC).withValues(alpha: 0.95),
            const Color(0xFFFFE082).withValues(alpha: 0.40),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: sunScreen, radius: 70.0));
      canvas.drawCircle(sunScreen, 70.0, glow);
      canvas.drawCircle(
        sunScreen,
        15.0,
        Paint()..color = const Color(0xFFFFFDF0),
      );
    }
  }

  void _drawCityGroundAndRunway(Canvas canvas, Camera3D cam) {
    final e = map.halfExtent;
    // Ana sehir adasi beton zemini
    _fillWorldQuad(
      canvas,
      cam,
      <Vec3>[
        Vec3(-e, 0.0, -e),
        Vec3(e, 0.0, -e),
        Vec3(e, 0.0, e),
        Vec3(-e, 0.0, e),
      ],
      _citySlabColor,
      strokeColor: const Color(0xFF7B8794),
      strokeWidth: 1.5,
    );

    // Sehir izgara caddeleri
    final gridPaint = Paint()
      ..color = _roadColor.withValues(alpha: 0.55)
      ..strokeWidth = 1.2;

    final int gridHalf = 5;
    for (int i = -gridHalf; i <= gridHalf + 1; i++) {
      final coord = (i - 0.5) * map.cellSize;
      _drawWorldLine(canvas, cam, Vec3(coord, 0.05, -e), Vec3(coord, 0.05, e), gridPaint);
      _drawWorldLine(canvas, cam, Vec3(-e, 0.05, coord), Vec3(e, 0.05, coord), gridPaint);
    }

    // Kalkis pisti (koyu asfalt)
    const rw = CityMap.runwayHalfWidth;
    const z0 = CityMap.runwayMinZ;
    const z1 = CityMap.runwayMaxZ;
    _fillWorldQuad(
      canvas,
      cam,
      const <Vec3>[
        Vec3(-rw, 0.08, z0),
        Vec3(rw, 0.08, z0),
        Vec3(rw, 0.08, z1),
        Vec3(-rw, 0.08, z1),
      ],
      const Color(0xFF2B3036),
      strokeColor: const Color(0xFFCFD8DC),
      strokeWidth: 1.4,
    );

    // Pist ortasi kesikli beyaz seritler
    for (double z = z0 + 8.0; z < z1 - 8.0; z += 16.0) {
      _fillWorldQuad(
        canvas,
        cam,
        <Vec3>[
          Vec3(-0.65, 0.12, z),
          Vec3(0.65, 0.12, z),
          Vec3(0.65, 0.12, z + 7.5),
          Vec3(-0.65, 0.12, z + 7.5),
        ],
        const Color(0xFFECEFF1),
      );
    }
  }

  void _drawLasersAndSparks(Canvas canvas, Camera3D cam) {
    // 3D Lazer atislari
    for (final bolt in state.lasers) {
      final tail = bolt.position - bolt.direction * 9.5;
      final head = bolt.position + bolt.direction * 2.5;
      final cHead = cam.worldToCamera(head);
      if (cHead.z < cam.nearPlane || cHead.z > cam.farPlane) continue;

      final glowWidth = (260.0 / math.max(18.0, cHead.z)).clamp(3.0, 10.0);
      _drawWorldLine(
        canvas,
        cam,
        tail,
        head,
        Paint()
          ..color = const Color(0x88F43F5E)
          ..strokeWidth = glowWidth * 1.9
          ..strokeCap = StrokeCap.round,
      );
      _drawWorldLine(
        canvas,
        cam,
        tail,
        head,
        Paint()
          ..color = const Color(0xFFFEF08A)
          ..strokeWidth = glowWidth * 0.7
          ..strokeCap = StrokeCap.round,
      );
    }

    // Hedef / Bina vurma kivilcimlari
    for (final spark in state.sparks) {
      final c = cam.worldToCamera(spark.position);
      if (c.z < cam.nearPlane || c.z > cam.farPlane) continue;
      final pt = cam.projectCameraPoint(c);
      final p = spark.progress;
      final alpha = (1.0 - p).clamp(0.0, 1.0);
      final baseR = spark.isTargetHit ? 1400.0 : 620.0;
      final radius = ((baseR / math.max(20.0, c.z)) * (0.4 + p * 1.2)).clamp(6.0, 68.0);

      final ringColor = spark.isTargetHit
          ? const Color(0xFFFFD54F)
          : const Color(0xFFFB923C);

      canvas.drawCircle(
        pt,
        radius,
        Paint()
          ..color = ringColor.withValues(alpha: alpha * 0.85)
          ..style = PaintingStyle.stroke
          ..strokeWidth = (3.5 * (1.0 - p)).clamp(1.0, 4.0),
      );
      canvas.drawCircle(
        pt,
        radius * 0.45,
        Paint()..color = Colors.white.withValues(alpha: alpha * 0.7),
      );
    }
  }

  void _drawTrails(Canvas canvas, Camera3D cam) {
    _drawTrailRibbon(canvas, cam, state.trailLeft);
    _drawTrailRibbon(canvas, cam, state.trailRight);
  }

  void _drawTrailRibbon(Canvas canvas, Camera3D cam, List<Vec3> pts) {
    if (pts.length < 2) return;
    for (int i = 1; i < pts.length; i++) {
      final p0 = cam.projectWorldPoint(pts[i - 1]);
      final p1 = cam.projectWorldPoint(pts[i]);
      if (p0 == null || p1 == null) continue;
      final t = i / pts.length;
      final alpha = (t * (state.gasActive ? 0.55 : 0.25)).clamp(0.0, 0.65);
      final paint = Paint()
        ..color = Colors.white.withValues(alpha: alpha)
        ..strokeWidth = 1.0 + t * (state.gasActive ? 2.6 : 1.3)
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(p0, p1, paint);
    }
  }

  void _drawDepthSortedWorld(Canvas canvas, Camera3D cam, Basis3D planeBasis) {
    // Grid tabanli binalar + halkalar + ucak icin tek derinlik listesi
    final items = <_Renderable>[];

    // 1. Binalar (L1 hucre mesafesi non-overlapping grid icin kusursuz siralama saglar)
    for (final b in map.buildings) {
      final center = Vec3(b.centerX, b.height * 0.5, b.centerZ);
      final camCenter = cam.worldToCamera(center);
      // Tamamen kameranin arkasindaki veya cok uzaktaki binalari ele
      if (camCenter.z < -30.0 || camCenter.z > cam.farPlane) continue;

      final sortKey = (b.cellCenterX - cam.position.x).abs() +
          (b.cellCenterZ - cam.position.z).abs();
      final euclideanDist = math.sqrt(
        (b.centerX - cam.position.x) * (b.centerX - cam.position.x) +
            (b.centerZ - cam.position.z) * (b.centerZ - cam.position.z),
      );

      items.add(_Renderable(
        sortKey: sortKey,
        draw: () => _drawBuilding(canvas, cam, b, euclideanDist),
      ));
    }

    // 2. Ucus halkalari (henuz toplanmayanlar)
    for (final ring in map.rings) {
      if (ring.collected) continue;
      final camCenter = cam.worldToCamera(ring.center);
      if (camCenter.z < cam.nearPlane || camCenter.z > cam.farPlane) continue;
      final sortKey = (ring.center.x - cam.position.x).abs() +
          (ring.center.z - cam.position.z).abs();
      items.add(_Renderable(
        sortKey: sortKey,
        draw: () => _drawSkyRing(canvas, cam, ring, camCenter.z),
      ));
    }

    // 3. 3D Ucak (3. sahis modunda)
    if (cameraMode == CameraMode.chase) {
      final planeSortKey = (state.position.x - cam.position.x).abs() +
          (state.position.z - cam.position.z).abs();
      items.add(_Renderable(
        sortKey: planeSortKey,
        draw: () => _drawAirplane(canvas, cam, planeBasis),
      ));
    }

    // Arkadan one sirala (buyuk mesafe once cizilir)
    items.sort((a, b) => b.sortKey.compareTo(a.sortKey));

    for (final item in items) {
      item.draw();
    }
  }

  void _drawBuilding(Canvas canvas, Camera3D cam, CityBuilding b, double dist) {
    final fogT = ((dist - 150.0) / 360.0).clamp(0.0, 0.78);
    final outlineColor = Color.lerp(
      const Color(0xFF334155),
      _horizonColor,
      (fogT + 0.15).clamp(0.0, 0.9),
    )!;
    final bool drawDetails = dist < 210.0;

    // Gorunur yan duvarlari matematiksel backface testiyle ciz
    // +X (Dogu) duvari
    if (cam.position.x > b.maxX) {
      final verts = <Vec3>[
        Vec3(b.maxX, 0.0, b.minZ),
        Vec3(b.maxX, 0.0, b.maxZ),
        Vec3(b.maxX, b.height, b.maxZ),
        Vec3(b.maxX, b.height, b.minZ),
      ];
      _drawShadedBuildingWall(
        canvas, cam, verts, const Vec3(1, 0, 0), b, fogT, outlineColor, drawDetails,
      );
    }

    // -X (Bati) duvari
    if (cam.position.x < b.minX) {
      final verts = <Vec3>[
        Vec3(b.minX, 0.0, b.maxZ),
        Vec3(b.minX, 0.0, b.minZ),
        Vec3(b.minX, b.height, b.minZ),
        Vec3(b.minX, b.height, b.maxZ),
      ];
      _drawShadedBuildingWall(
        canvas, cam, verts, const Vec3(-1, 0, 0), b, fogT, outlineColor, drawDetails,
      );
    }

    // +Z (Kuzey) duvari
    if (cam.position.z > b.maxZ) {
      final verts = <Vec3>[
        Vec3(b.maxX, 0.0, b.maxZ),
        Vec3(b.minX, 0.0, b.maxZ),
        Vec3(b.minX, b.height, b.maxZ),
        Vec3(b.maxX, b.height, b.maxZ),
      ];
      _drawShadedBuildingWall(
        canvas, cam, verts, const Vec3(0, 0, 1), b, fogT, outlineColor, drawDetails,
      );
    }

    // -Z (Guney) duvari
    if (cam.position.z < b.minZ) {
      final verts = <Vec3>[
        Vec3(b.minX, 0.0, b.minZ),
        Vec3(b.maxX, 0.0, b.minZ),
        Vec3(b.maxX, b.height, b.minZ),
        Vec3(b.minX, b.height, b.minZ),
      ];
      _drawShadedBuildingWall(
        canvas, cam, verts, const Vec3(0, 0, -1), b, fogT, outlineColor, drawDetails,
      );
    }

    // Cati (kamera binanin tepesinden yuksekse)
    if (cam.position.y > b.height) {
      final roofColor = _shadeColor(b.baseColor, const Vec3(0, 1, 0), fogT, boost: 1.07);
      _fillWorldQuad(
        canvas,
        cam,
        <Vec3>[
          Vec3(b.minX, b.height, b.minZ),
          Vec3(b.maxX, b.height, b.minZ),
          Vec3(b.maxX, b.height, b.maxZ),
          Vec3(b.minX, b.height, b.maxZ),
        ],
        roofColor,
        strokeColor: outlineColor,
        strokeWidth: 1.0,
      );

      // Kucuk cati kutusu (mimari detay)
      if (b.hasPenthouse && drawDetails) {
        final insetX = b.width * 0.28;
        final insetZ = b.depth * 0.28;
        final topY = b.height + 3.2;
        final pColor = _shadeColor(const Color(0xFF94A3B8), const Vec3(0, 1, 0), fogT);
        _fillWorldQuad(
          canvas,
          cam,
          <Vec3>[
            Vec3(b.minX + insetX, topY, b.minZ + insetZ),
            Vec3(b.maxX - insetX, topY, b.minZ + insetZ),
            Vec3(b.maxX - insetX, topY, b.maxZ - insetZ),
            Vec3(b.minX + insetX, topY, b.maxZ - insetZ),
          ],
          pColor,
          strokeColor: outlineColor,
          strokeWidth: 0.8,
        );
      }
    }
  }

  void _drawShadedBuildingWall(
    Canvas canvas,
    Camera3D cam,
    List<Vec3> verts,
    Vec3 normal,
    CityBuilding b,
    double fogT,
    Color outlineColor,
    bool drawDetails,
  ) {
    final wallColor = _shadeColor(b.baseColor, normal, fogT);
    _fillWorldQuad(
      canvas,
      cam,
      verts,
      wallColor,
      strokeColor: outlineColor,
      strokeWidth: 1.0,
    );

    // Bos bina kat cizgileri (yakin binalarda olcek ve derinlik hissi verir)
    if (drawDetails && b.floors >= 4) {
      final floorPaint = Paint()
        ..color = Color.lerp(
          const Color(0xFF475569).withValues(alpha: 0.28),
          _horizonColor.withValues(alpha: 0.05),
          fogT,
        )!
        ..strokeWidth = 0.9;

      final pBottomLeft = verts[0];
      final pBottomRight = verts[1];
      final step = math.max(1, (b.floors / 6).floor());
      for (int f = 1; f < b.floors; f += step) {
        final y = (f / b.floors) * b.height;
        _drawWorldLine(
          canvas,
          cam,
          Vec3(pBottomLeft.x, y, pBottomLeft.z),
          Vec3(pBottomRight.x, y, pBottomRight.z),
          floorPaint,
        );
      }
    }
  }

  void _drawSkyRing(Canvas canvas, Camera3D cam, SkyRing ring, double depth) {
    const int segs = 14;
    final cosY = math.cos(ring.yaw);
    final sinY = math.sin(ring.yaw);
    final pulse = 1.0 + 0.06 * math.sin(animTime * 4.5 + ring.id);
    final r = ring.radius * pulse;

    final ringPts = <Offset>[];
    for (int i = 0; i <= segs; i++) {
      final a = (i / segs) * math.pi * 2.0;
      final lx = math.cos(a) * r;
      final ly = math.sin(a) * r;
      final worldPt = Vec3(
        ring.center.x + lx * cosY,
        ring.center.y + ly,
        ring.center.z - lx * sinY,
      );
      final projected = cam.projectWorldPoint(worldPt);
      if (projected == null) return;
      ringPts.add(projected);
    }

    final path = Path()..moveTo(ringPts.first.dx, ringPts.first.dy);
    for (int i = 1; i < ringPts.length; i++) {
      path.lineTo(ringPts[i].dx, ringPts[i].dy);
    }

    final width = (520.0 / math.max(25.0, depth)).clamp(2.2, 8.0);
    // Dis parlama
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFF00E5FF).withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = width * 2.2
        ..strokeJoin = StrokeJoin.round,
    );
    // Ana halka
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFFFFD54F)
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeJoin = StrokeJoin.round,
    );
  }

  void _drawAirplane(Canvas canvas, Camera3D cam, Basis3D b) {
    final pos = state.position;
    Vec3 p(double x, double y, double z) => b.localToWorld(pos, Vec3(x, y, z));

    // Ucagin 3D parcalari (yerel koordinatlar: +Z burun, +X sag kanat, +Y ust)
    final faces = <_MeshFace>[
      // Sol ana kanat
      _MeshFace(
        verts: <Vec3>[
          p(-0.45, 0.0, 1.3),
          p(-3.6, -0.08, -0.75),
          p(-3.3, -0.08, -1.45),
          p(-0.45, 0.0, -0.95),
        ],
        color: const Color(0xFFF1F5F9),
      ),
      // Sag ana kanat
      _MeshFace(
        verts: <Vec3>[
          p(0.45, 0.0, 1.3),
          p(0.45, 0.0, -0.95),
          p(3.3, -0.08, -1.45),
          p(3.6, -0.08, -0.75),
        ],
        color: const Color(0xFFF1F5F9),
      ),
      // Sol kanat kirmizi serit
      _MeshFace(
        verts: <Vec3>[
          p(-2.5, -0.04, -0.1),
          p(-3.55, -0.07, -0.75),
          p(-3.28, -0.07, -1.42),
          p(-2.35, -0.04, -1.25),
        ],
        color: const Color(0xFFEF4444),
      ),
      // Sag kanat kirmizi serit
      _MeshFace(
        verts: <Vec3>[
          p(2.5, -0.04, -0.1),
          p(2.35, -0.04, -1.25),
          p(3.28, -0.07, -1.42),
          p(3.55, -0.07, -0.75),
        ],
        color: const Color(0xFFEF4444),
      ),
      // Kuyruk yatay kanatciklari (sol & sag)
      _MeshFace(
        verts: <Vec3>[
          p(-0.22, 0.05, -2.0),
          p(-1.45, 0.05, -2.75),
          p(-1.3, 0.05, -3.15),
          p(-0.2, 0.05, -2.95),
        ],
        color: const Color(0xFFE2E8F0),
      ),
      _MeshFace(
        verts: <Vec3>[
          p(0.22, 0.05, -2.0),
          p(0.2, 0.05, -2.95),
          p(1.3, 0.05, -3.15),
          p(1.45, 0.05, -2.75),
        ],
        color: const Color(0xFFE2E8F0),
      ),
      // Govde alt & yan yuzeyler
      _MeshFace(
        verts: <Vec3>[
          p(0.0, 0.0, 3.1),
          p(-0.48, -0.25, 0.8),
          p(-0.28, -0.18, -2.9),
          p(0.28, -0.18, -2.9),
          p(0.48, -0.25, 0.8),
        ],
        color: const Color(0xFFCBD5E1),
      ),
      // Govde ust yuzey
      _MeshFace(
        verts: <Vec3>[
          p(0.0, 0.08, 3.1),
          p(0.48, 0.22, 0.8),
          p(0.28, 0.20, -2.9),
          p(-0.28, 0.20, -2.9),
          p(-0.48, 0.22, 0.8),
        ],
        color: const Color(0xFFF8FAFC),
      ),
      // Kokpit cami (koyu mavi/cam)
      _MeshFace(
        verts: <Vec3>[
          p(0.0, 0.30, 1.95),
          p(0.32, 0.50, 0.75),
          p(0.22, 0.42, -0.35),
          p(-0.22, 0.42, -0.35),
          p(-0.32, 0.50, 0.75),
        ],
        color: const Color(0xFF0EA5E9),
      ),
      // Dikey kuyruk kanadi (kirmizi)
      _MeshFace(
        verts: <Vec3>[
          p(0.0, 0.20, -1.7),
          p(0.0, 1.38, -2.85),
          p(0.0, 1.32, -3.22),
          p(0.0, 0.16, -2.98),
        ],
        color: const Color(0xFFDC2626),
      ),
    ];

    // Motor egzoz alevi (Gaz butonuna basilinca buyur ve parlar!)
    final flameLen = state.gasActive
        ? 1.9 + 0.55 * math.sin(animTime * 42.0)
        : 0.45 + 0.1 * math.sin(animTime * 18.0);
    final flameWidth = state.gasActive ? 0.34 : 0.18;
    faces.add(
      _MeshFace(
        verts: <Vec3>[
          p(-flameWidth, 0.02, -2.95),
          p(flameWidth, 0.02, -2.95),
          p(0.0, 0.02, -2.95 - flameLen),
        ],
        color: state.gasActive
            ? const Color(0xFFFF9800)
            : const Color(0xFF38BDF8),
        unlit: true,
      ),
    );
    if (state.gasActive) {
      faces.add(
        _MeshFace(
          verts: <Vec3>[
            p(-flameWidth * 0.55, 0.04, -2.96),
            p(flameWidth * 0.55, 0.04, -2.96),
            p(0.0, 0.04, -2.96 - flameLen * 0.65),
          ],
          color: const Color(0xFFFFF59D),
          unlit: true,
        ),
      );
    }

    // Yuzeyleri kameraya olan ortalama derinlige gore arkadan one sirala
    final sorted = <({double depth, _MeshFace face})>[];
    for (final f in faces) {
      double zSum = 0.0;
      for (final v in f.verts) {
        zSum += cam.worldToCamera(v).z;
      }
      sorted.add((depth: zSum / f.verts.length, face: f));
    }
    sorted.sort((a, b) => b.depth.compareTo(a.depth));

    for (final entry in sorted) {
      final f = entry.face;
      Color finalColor = f.color;
      if (!f.unlit && f.verts.length >= 3) {
        final n = (f.verts[1] - f.verts[0]).cross(f.verts[2] - f.verts[0]).normalized();
        final light = 0.68 + 0.32 * n.dot(_sunDir).abs();
        finalColor = Color.fromARGB(
          255,
          (f.color.r * 255.0 * light).round().clamp(0, 255),
          (f.color.g * 255.0 * light).round().clamp(0, 255),
          (f.color.b * 255.0 * light).round().clamp(0, 255),
        );
      }
      _fillWorldQuad(
        canvas,
        cam,
        f.verts,
        finalColor,
        strokeColor: f.unlit ? null : const Color(0xFF1E293B).withValues(alpha: 0.55),
        strokeWidth: 0.9,
      );
    }
  }

  Color _shadeColor(Color base, Vec3 normal, double fogT, {double boost = 1.0}) {
    final double sunDot = normal.dot(_sunDir);
    final double light = ((0.56 + 0.44 * ((sunDot + 1.0) * 0.5)) * boost).clamp(0.35, 1.15);
    final shaded = Color.fromARGB(
      255,
      (base.r * 255.0 * light).round().clamp(0, 255),
      (base.g * 255.0 * light).round().clamp(0, 255),
      (base.b * 255.0 * light).round().clamp(0, 255),
    );
    return Color.lerp(shaded, _horizonColor, fogT)!;
  }

  void _fillWorldQuad(
    Canvas canvas,
    Camera3D cam,
    List<Vec3> verts,
    Color fillColor, {
    Color? strokeColor,
    double strokeWidth = 1.0,
  }) {
    final pts = cam.projectWorldPolygon(verts);
    if (pts == null || pts.length < 3) return;

    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (int i = 1; i < pts.length; i++) {
      path.lineTo(pts[i].dx, pts[i].dy);
    }
    path.close();

    canvas.drawPath(
      path,
      Paint()
        ..color = fillColor
        ..style = PaintingStyle.fill,
    );
    if (strokeColor != null) {
      canvas.drawPath(
        path,
        Paint()
          ..color = strokeColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  void _drawWorldLine(Canvas canvas, Camera3D cam, Vec3 a, Vec3 b, Paint paint) {
    final ca = cam.worldToCamera(a);
    final cb = cam.worldToCamera(b);
    if (ca.z < cam.nearPlane && cb.z < cam.nearPlane) return;

    Vec3 p0 = ca;
    Vec3 p1 = cb;
    if (p0.z < cam.nearPlane) {
      final t = (cam.nearPlane - p0.z) / (p1.z - p0.z);
      p0 = Vec3(p0.x + (p1.x - p0.x) * t, p0.y + (p1.y - p0.y) * t, cam.nearPlane);
    } else if (p1.z < cam.nearPlane) {
      final t = (cam.nearPlane - p1.z) / (p0.z - p1.z);
      p1 = Vec3(p1.x + (p0.x - p1.x) * t, p1.y + (p0.y - p1.y) * t, cam.nearPlane);
    }

    canvas.drawLine(cam.projectCameraPoint(p0), cam.projectCameraPoint(p1), paint);
  }

  @override
  bool shouldRepaint(covariant FlightScenePainter oldDelegate) => true;
}

class _Renderable {
  const _Renderable({required this.sortKey, required this.draw});
  final double sortKey;
  final VoidCallback draw;
}

class _MeshFace {
  const _MeshFace({
    required this.verts,
    required this.color,
    this.unlit = false,
  });
  final List<Vec3> verts;
  final Color color;
  final bool unlit;
}
