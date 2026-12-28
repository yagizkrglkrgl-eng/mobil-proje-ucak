import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'package:flight_sim_app/main.dart';

void main() {
  testWidgets('Home and 3D Flight screens render cleanly at iPhone 11 size',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(414, 896);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const FlightSimApp());

    expect(find.text('3D Uçuş Simülatörü'), findsOneWidget);
    expect(find.text('ESP32-S3 Kablosuz Bağlantı'), findsOneWidget);

    final simButton = find.textContaining('Simülasyon Modunda Uç');
    expect(simButton, findsOneWidget);

    await tester.tap(simButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.textContaining('SIMULASYON'), findsOneWidget);
    expect(find.text('GAZ'), findsOneWidget);
    expect(find.text('ATEŞ'), findsOneWidget);
    expect(find.text('Kalibre Et'), findsOneWidget);
  });
}
