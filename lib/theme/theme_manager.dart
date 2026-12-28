import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

class ThemeManager {
  static final ValueNotifier<ThemeMode> themeModeNotifier = ValueNotifier(ThemeMode.light);

  static bool get isDarkMode => themeModeNotifier.value == ThemeMode.dark;

  static void toggleTheme(bool isDark) {
    themeModeNotifier.value = isDark ? ThemeMode.dark : ThemeMode.light;
  }

  // Premium Palette Colors
  static const Color primaryGreenLight = Color(0xFF4A6F28);
  static const Color primaryGreenDark = Color(0xFF6FCF97);
  static const Color secondaryYellow = Color(0xFFEDD34E);

  static ThemeData get lightTheme {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: const Color(0xFFF5F7F2),
      colorScheme: ColorScheme.fromSeed(
        seedColor: primaryGreenLight,
        primary: primaryGreenLight,
        secondary: secondaryYellow,
        surface: Colors.white,
        onSurface: const Color(0xFF1A1A1A),
        brightness: Brightness.light,
      ),
      textTheme: GoogleFonts.dmSansTextTheme().copyWith(
        displayLarge: GoogleFonts.sora(fontSize: 32, fontWeight: FontWeight.bold, color: const Color(0xFF1A1A1A)),
        displayMedium: GoogleFonts.sora(fontSize: 28, fontWeight: FontWeight.bold, color: const Color(0xFF1A1A1A)),
        displaySmall: GoogleFonts.sora(fontSize: 24, fontWeight: FontWeight.bold, color: const Color(0xFF1A1A1A)),
        headlineLarge: GoogleFonts.sora(fontSize: 24, fontWeight: FontWeight.bold, color: const Color(0xFF1A1A1A)),
        headlineMedium: GoogleFonts.sora(fontSize: 20, fontWeight: FontWeight.bold, color: const Color(0xFF1A1A1A)),
        headlineSmall: GoogleFonts.sora(fontSize: 18, fontWeight: FontWeight.bold, color: const Color(0xFF1A1A1A)),
        titleLarge: GoogleFonts.sora(fontSize: 18, fontWeight: FontWeight.bold, color: const Color(0xFF1A1A1A)),
        titleMedium: GoogleFonts.sora(fontSize: 16, fontWeight: FontWeight.w600, color: const Color(0xFF1A1A1A)),
        titleSmall: GoogleFonts.sora(fontSize: 14, fontWeight: FontWeight.w600, color: const Color(0xFF1A1A1A)),
        bodyLarge: GoogleFonts.dmSans(fontSize: 16, color: const Color(0xFF1A1A1A)),
        bodyMedium: GoogleFonts.dmSans(fontSize: 14, color: const Color(0xFF333333)),
        bodySmall: GoogleFonts.dmSans(fontSize: 12, color: Colors.grey),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: IconThemeData(color: Color(0xFF1A1A1A)),
        titleTextStyle: TextStyle(
          fontFamily: 'Sora',
          fontSize: 20,
          fontWeight: FontWeight.bold,
          color: Color(0xFF1A1A1A),
        ),
      ),
    );
  }

  static ThemeData get darkTheme {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: const Color(0xFF0E0E12),
      colorScheme: ColorScheme.fromSeed(
        seedColor: primaryGreenDark,
        primary: primaryGreenDark,
        secondary: secondaryYellow,
        surface: const Color(0xFF1A1A22),
        onSurface: const Color(0xFFEFEFF5),
        brightness: Brightness.dark,
      ),
      textTheme: GoogleFonts.dmSansTextTheme(ThemeData.dark().textTheme).copyWith(
        displayLarge: GoogleFonts.sora(fontSize: 32, fontWeight: FontWeight.bold, color: const Color(0xFFEFEFF5)),
        displayMedium: GoogleFonts.sora(fontSize: 28, fontWeight: FontWeight.bold, color: const Color(0xFFEFEFF5)),
        displaySmall: GoogleFonts.sora(fontSize: 24, fontWeight: FontWeight.bold, color: const Color(0xFFEFEFF5)),
        headlineLarge: GoogleFonts.sora(fontSize: 24, fontWeight: FontWeight.bold, color: const Color(0xFFEFEFF5)),
        headlineMedium: GoogleFonts.sora(fontSize: 20, fontWeight: FontWeight.bold, color: const Color(0xFFEFEFF5)),
        headlineSmall: GoogleFonts.sora(fontSize: 18, fontWeight: FontWeight.bold, color: const Color(0xFFEFEFF5)),
        titleLarge: GoogleFonts.sora(fontSize: 18, fontWeight: FontWeight.bold, color: const Color(0xFFEFEFF5)),
        titleMedium: GoogleFonts.sora(fontSize: 16, fontWeight: FontWeight.w600, color: const Color(0xFFEFEFF5)),
        titleSmall: GoogleFonts.sora(fontSize: 14, fontWeight: FontWeight.w600, color: const Color(0xFFEFEFF5)),
        bodyLarge: GoogleFonts.dmSans(fontSize: 16, color: const Color(0xFFEFEFF5)),
        bodyMedium: GoogleFonts.dmSans(fontSize: 14, color: const Color(0xFFCCCCCC)),
        bodySmall: GoogleFonts.dmSans(fontSize: 12, color: const Color(0xFF7A7A9A)),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: IconThemeData(color: Color(0xFFEFEFF5)),
        titleTextStyle: TextStyle(
          fontFamily: 'Sora',
          fontSize: 20,
          fontWeight: FontWeight.bold,
          color: Color(0xFFEFEFF5),
        ),
      ),
    );
  }
}
