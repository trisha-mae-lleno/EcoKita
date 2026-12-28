import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'screens/login_screen.dart';
import 'theme/theme_manager.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize Supabase
  await Supabase.initialize(
    url: 'https://spfkrkoefjmfktwsgvau.supabase.co',
    anonKey: 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InNwZmtya29lZmptZmt0d3NndmF1Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzgzMTU1MDgsImV4cCI6MjA5Mzg5MTUwOH0.gnX5QK7wzwR5AFONnCknvdl6kKHM2MJFm-pR4tSLjsQ',
  );

  runApp(const EcoTradeApp());
}

class EcoTradeApp extends StatelessWidget {
  const EcoTradeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeManager.themeModeNotifier,
      builder: (context, currentMode, _) {
        return MaterialApp(
          title: 'EcoKita',
          theme: ThemeManager.lightTheme,
          darkTheme: ThemeManager.darkTheme,
          themeMode: currentMode,
          home: const LoginScreen(),
          debugShowCheckedModeBanner: false,
        );
      },
    );
  }
}

