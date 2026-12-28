import 'package:material_ui/material_ui.dart';

/// Havacilik yapay ufuk (Artificial Horizon) gostergesi.
/// ADXL345'ten gelen pitch ve roll degisimlerini anlik olarak gorsellestirir.
class AttitudeIndicator extends StatelessWidget {
  const AttitudeIndicator({
    super.key,
    required this.pitchRad,
    required this.rollRad,
    this.size = 76.0,
  });

  final double pitchRad;
  final double rollRad;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.65),
          width: 1.5,
        ),
        boxShadow: const <BoxShadow>[
          BoxShadow(color: Color(0x66000000), blurRadius: 8),
        ],
      ),
      child: ClipOval(
        child: CustomPaint(
          painter: _AttitudePainter(pitchRad: pitchRad, rollRad: rollRad),
        ),
      ),
    );
  }
}

class _AttitudePainter extends CustomPainter {
  const _AttitudePainter({
    required this.pitchRad,
    required this.rollRad,
  });

  final double pitchRad;
  final double rollRad;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * 0.5;
    final cy = size.height * 0.5;
    final pitchShift = (pitchRad * 42.0).clamp(-size.height * 0.45, size.height * 0.45);

    canvas.save();
    canvas.translate(cx, cy);
    canvas.rotate(-rollRad);
    canvas.translate(0, pitchShift);

    // Gokyuzu
    canvas.drawRect(
      Rect.fromLTRB(-size.width, -size.height * 1.5, size.width, 0),
      Paint()..color = const Color(0xFF0284C7),
    );
    // Zemin
    canvas.drawRect(
      Rect.fromLTRB(-size.width, 0, size.width, size.height * 1.5),
      Paint()..color = const Color(0xFF92400E),
    );
    // Ufuk cizgisi
    canvas.drawLine(
      Offset(-size.width, 0),
      Offset(size.width, 0),
      Paint()
        ..color = Colors.white
        ..strokeWidth = 1.6,
    );

    // Pitch derecelendirme cizgileri
    final tickPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.7)
      ..strokeWidth = 1.0;
    for (final offset in <double>[-18, -9, 9, 18]) {
      final w = offset.abs() > 12 ? 12.0 : 7.0;
      canvas.drawLine(Offset(-w, offset), Offset(w, offset), tickPaint);
    }

    canvas.restore();

    // Sabit ucak referans kanatlari (sari)
    final refPaint = Paint()
      ..color = const Color(0xFFFFD54F)
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(cx - 18, cy), Offset(cx - 6, cy), refPaint);
    canvas.drawLine(Offset(cx + 6, cy), Offset(cx + 18, cy), refPaint);
    canvas.drawCircle(Offset(cx, cy), 2.3, Paint()..color = const Color(0xFFFFD54F));
  }

  @override
  bool shouldRepaint(covariant _AttitudePainter oldDelegate) =>
      oldDelegate.pitchRad != pitchRad || oldDelegate.rollRad != rollRad;
}
