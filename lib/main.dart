import 'package:flutter/material.dart';
import 'screens/main_layout.dart';

void main() {
  runApp(const EcoTradeApp());
}

class EcoTradeApp extends StatelessWidget {
  const EcoTradeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Eco-Trade',
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFFF2FBFA), // Light green background
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF00A859), // Primary green
          brightness: Brightness.light,
        ),
        fontFamily: 'Inter',
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.transparent,
          elevation: 0,
        ),
      ),
      themeMode: ThemeMode.light,
      home: const MainLayout(),
      debugShowCheckedModeBanner: false,
    );
  }
}
