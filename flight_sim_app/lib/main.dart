import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'screens/home_screen.dart';
import 'services/esp32_ws_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
    ),
  );
  runApp(const FlightSimApp());
}

class FlightSimApp extends StatefulWidget {
  const FlightSimApp({super.key});

  @override
  State<FlightSimApp> createState() => _FlightSimAppState();
}

class _FlightSimAppState extends State<FlightSimApp> {
  final Esp32WsService _wsService = Esp32WsService();

  @override
  void dispose() {
    _wsService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '3D Uçuş Simülatörü (ESP32-S3)',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0284C7),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF0A1120),
      ),
      home: HomeScreen(wsService: _wsService),
    );
  }
}
