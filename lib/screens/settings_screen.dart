import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../theme/theme_manager.dart';
import '../services/database_service.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: const Text('Settings'),
        leading: IconButton(
          icon: Icon(
            PhosphorIconsRegular.caretLeft,
            color: isDark ? const Color(0xFFEFEFF5) : const Color(0xFF1A1A1A),
          ),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Appearance',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: isDark
                      ? const Color(0xFF6FCF97)
                      : const Color(0xFF4A6F28),
                ),
              ),
              const SizedBox(height: 16),
              Container(
                decoration: BoxDecoration(
                  color: theme.colorScheme.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isDark
                        ? const Color(0xFF2E2E3E)
                        : const Color(0xFFE8EDE0),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: isDark
                          ? Colors.black.withValues(alpha: 0.2)
                          : const Color(0x0A000000),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: ValueListenableBuilder<ThemeMode>(
                  valueListenable: ThemeManager.themeModeNotifier,
                  builder: (context, currentMode, _) {
                    final isDarkModeEnabled = currentMode == ThemeMode.dark;
                    return SwitchListTile(
                      activeThumbColor: const Color(0xFF6FCF97),
                      secondary: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF6FCF97).withValues(alpha: 0.1)
                              : const Color(0xFF4A6F28).withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          isDarkModeEnabled
                              ? PhosphorIconsRegular.moon
                              : PhosphorIconsRegular.sun,
                          color: isDark
                              ? const Color(0xFF6FCF97)
                              : const Color(0xFF4A6F28),
                        ),
                      ),
                      title: Text(
                        'Dark Mode',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      subtitle: Text(
                        'Reduce eye strain and conserve battery life',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: isDark ? const Color(0xFF7A7A9A) : Colors.grey,
                        ),
                      ),
                      value: isDarkModeEnabled,
                      onChanged: (bool value) {
                        ThemeManager.toggleTheme(value);
                      },
                    );
                  },
                ),
              ),
              const SizedBox(height: 32),
              Text(
                'App Info',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: isDark
                      ? const Color(0xFF6FCF97)
                      : const Color(0xFF4A6F28),
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isDark
                        ? const Color(0xFF2E2E3E)
                        : const Color(0xFFE8EDE0),
                  ),
                ),
                child: ListenableBuilder(
                  listenable: DatabaseService.instance,
                  builder: (context, _) {
                    final isCloudSynced = DatabaseService.instance.currentUserId != null;
                    return Column(
                      children: [
                        _buildInfoRow(theme, 'Version', '1.0.5'),
                        const Divider(height: 24, color: Color(0xFFE8EDE0)),
                        _buildInfoRow(theme, 'Developer', 'Team EcoKita'),
                        const Divider(height: 24, color: Color(0xFFE8EDE0)),
                        _buildInfoRow(
                          theme,
                          'Database',
                          isCloudSynced ? 'Supabase Sync Active' : 'Demo / Offline Mode',
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInfoRow(ThemeData theme, String label, String value) {
    final isDark = theme.brightness == Brightness.dark;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        Text(
          value,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: isDark ? const Color(0xFF6FCF97) : const Color(0xFF4A6F28),
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }
}
