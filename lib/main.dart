import 'package:flutter/material.dart';

import 'src/screens/home_screen.dart';

void main() {
  runApp(const GhsApp());
}

class GhsApp extends StatelessWidget {
  const GhsApp({super.key});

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
      home: const HomeScreen(),
    );
  }
}
