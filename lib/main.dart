import 'package:flutter/material.dart';

import 'src/app_settings.dart';
import 'src/screens/home_screen.dart';
import 'src/services/ws_message_service.dart';
import 'src/widgets/ws_dynamic_island.dart';

void main() {
  runApp(const GhsApp());
}

class GhsApp extends StatefulWidget {
  const GhsApp({super.key});

  @override
  State<GhsApp> createState() => _GhsAppState();
}

class _GhsAppState extends State<GhsApp> {
  final _wsService = WsMessageService();

  @override
  void initState() {
    super.initState();
    _connectWs();
  }

  Future<void> _connectWs() async {
    final settings = await AppSettings.load();
    _wsService.connect(settings.websocketUrl);
  }

  @override
  void dispose() {
    _wsService.dispose();
    super.dispose();
  }

  void _handleSettingsChanged(AppSettings settings) {
    _wsService.connect(settings.websocketUrl);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'GHS',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff1677ff)),
        scaffoldBackgroundColor: Colors.white,
        useMaterial3: true,
      ),
      builder: (context, child) => WsDynamicIslandOverlay(
        service: _wsService,
        child: child ?? const SizedBox.shrink(),
      ),
      home: HomeScreen(
        wsService: _wsService,
        onSettingsChanged: _handleSettingsChanged,
      ),
    );
  }
}
