import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

import '../engine/city_map.dart';
import '../models/flight_state.dart';

/// 2D kusbakisi mini radar: sehirdeki bos binalari, pisti, halkalari ve ucagin yonunu gosterir.
class MiniRadar extends StatelessWidget {
  const MiniRadar({
    super.key,
    required this.state,
    required this.map,
    this.size = 112.0,
  });

  final FlightState state;
  final CityMap map;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xCC0B1320),
        border: Border.all(
          color: const Color(0xFF38BDF8).withValues(alpha: 0.65),
          width: 1.5,
        ),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x66000000),
            blurRadius: 10,
          ),
        ],
      ),
      child: ClipOval(
        child: CustomPaint(
          painter: _MiniRadarPainter(state: state, map: map),
        ),
      ),
    );
  }
}

class _MiniRadarPainter extends CustomPainter {
  const _MiniRadarPainter({
    required this.state,
    required this.map,
  });

  final FlightState state;
  final CityMap map;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.5, size.height * 0.5);
    final radius = size.width * 0.5;
    final double scale = radius / 230.0; // 230m radar menzili

    // Radar halkalari ve arti ekseni
    final ringPaint = Paint()
      ..color = const Color(0xFF38BDF8).withValues(alpha: 0.18)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    canvas.drawCircle(center, radius * 0.45, ringPaint);
    canvas.drawCircle(center, radius * 0.85, ringPaint);
    canvas.drawLine(Offset(0, center.dy), Offset(size.width, center.dy), ringPaint);
    canvas.drawLine(Offset(center.dx, 0), Offset(center.dx, size.height), ringPaint);

    // Ucagin baktigi yon yukari olacak sekilde haritayi dondur (Heading-Up Radar)
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-state.yaw);

    Offset toRadar(double wx, double wz) {
      final dx = (wx - state.position.x) * scale;
      final dz = (wz - state.position.z) * scale;
      return Offset(dx, -dz); // +Z yukari
    }

    // Kalkis pisti
    final r0 = toRadar(-CityMap.runwayHalfWidth, CityMap.runwayMaxZ);
    final r1 = toRadar(CityMap.runwayHalfWidth, CityMap.runwayMinZ);
    canvas.drawRect(
      Rect.fromPoints(r0, r1),
      Paint()..color = const Color(0xFF94A3B8).withValues(alpha: 0.5),
    );

    // Bos binalar
    final bPaint = Paint()..color = const Color(0xFFCBD5E1).withValues(alpha: 0.62);
    for (final b in map.buildings) {
      final p0 = toRadar(b.minX, b.maxZ);
      final p1 = toRadar(b.maxX, b.minZ);
      final rect = Rect.fromPoints(p0, p1);
      if (rect.center.distance > radius + 14.0) continue;
      canvas.drawRect(rect, bPaint);
    }

    // Aktif ucus halkalari (sari noktalar)
    final ringDotPaint = Paint()..color = const Color(0xFFFFD54F);
    for (final ring in map.rings) {
      if (ring.collected) continue;
      final pt = toRadar(ring.center.x, ring.center.z);
      if (pt.distance <= radius - 3) {
        canvas.drawCircle(pt, 3.0, ringDotPaint);
      }
    }

    canvas.restore();

    // Merkezdeki ucak simgesi (daima yukari bakar)
    final planePath = Path()
      ..moveTo(center.dx, center.dy - 7.0)
      ..lineTo(center.dx + 5.5, center.dy + 5.0)
      ..lineTo(center.dx, center.dy + 2.2)
      ..lineTo(center.dx - 5.5, center.dy + 5.0)
      ..close();
    canvas.drawPath(
      planePath,
      Paint()..color = state.crashed ? Colors.redAccent : const Color(0xFF22D3EE),
    );

    // Kuzey (N) isareti
    final northAngle = -state.yaw - math.pi * 0.5;
    final nPos = Offset(
      center.dx + math.cos(northAngle) * (radius - 9.0),
      center.dy + math.sin(northAngle) * (radius - 9.0),
    );
    final tp = TextPainter(
      text: const TextSpan(
        text: 'N',
        style: TextStyle(
          color: Color(0xFFF87171),
          fontSize: 9.5,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, nPos - Offset(tp.width * 0.5, tp.height * 0.5));
  }

  @override
  bool shouldRepaint(covariant _MiniRadarPainter oldDelegate) => true;
}
