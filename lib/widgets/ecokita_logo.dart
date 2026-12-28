import 'package:material_ui/material_ui.dart';

class EcoKitaLogo extends StatelessWidget {
  final double size;

  const EcoKitaLogo({super.key, this.size = 80});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.12), // Dynamic inner padding
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E2328) : const Color(0xFFE8EDE0),
        shape: BoxShape.circle,
        border: Border.all(
          color: isDark ? const Color(0xFF6FCF97) : const Color(0xFF4A6F28),
          width: size * 0.05, // Responsive border thickness
        ),
        boxShadow: [
          BoxShadow(
            color: isDark
                ? const Color(0xFF6FCF97).withValues(alpha: 0.18)
                : const Color(0xFF4A6F28).withValues(alpha: 0.12),
            blurRadius: size * 0.15,
            offset: Offset(0, size * 0.05),
          ),
        ],
      ),
      child: ClipOval(
        child: Image.asset(
          'assets/images/logo.png',
          fit: BoxFit.contain,
        ),
      ),
    );
  }
}
