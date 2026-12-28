import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../services/database_service.dart';
import 'inbox_screen.dart';

class HaulerDirectoryScreen extends StatefulWidget {
  const HaulerDirectoryScreen({super.key});

  @override
  State<HaulerDirectoryScreen> createState() => _HaulerDirectoryScreenState();
}

class _HaulerDirectoryScreenState extends State<HaulerDirectoryScreen> {
  String _selectedCategory = 'All';
  String _selectedAvailability = 'All';
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  final List<String> _categories = [
    'All',
    'Plastic Bottles',
    'E-Waste',
    'Cardboard',
    'Metal',
    'Glass',
    'Clothing',
  ];

  List<Map<String, dynamic>> _getFilteredHaulers(List<Map<String, dynamic>> all) {
    final q = _searchQuery.trim().toLowerCase();
    return all.where((hauler) {
      final tag = (hauler['tag'] ?? '').toString().toLowerCase();
      final status = (hauler['status'] ?? '').toString().toLowerCase();
      if (_selectedCategory != 'All') {
        final cat = _selectedCategory.toLowerCase();
        bool matchesCat = tag.contains(cat);
        if (cat == 'plastic bottles' && tag.contains('plastic')) matchesCat = true;
        if (cat == 'e-waste' && tag.contains('e-waste')) matchesCat = true;
        if (cat == 'cardboard' && tag.contains('cardboard')) matchesCat = true;
        if (cat == 'metal' && tag.contains('metal')) matchesCat = true;
        if (cat == 'glass' && tag.contains('glass')) matchesCat = true;
        if (cat == 'clothing' && tag.contains('cloth')) matchesCat = true;
        if (!matchesCat) return false;
      }
      if (_selectedAvailability != 'All') {
        final av = _selectedAvailability.toLowerCase();
        if (av == 'both') {
          if (!(status.contains('pickup') && status.contains('meetup'))) return false;
        } else if (!status.contains(av)) {
          return false;
        }
      }
      if (q.isNotEmpty) {
        final hay = [
          hauler['name'],
          hauler['location'],
          hauler['tag'],
          hauler['purpose'],
          hauler['status'],
        ].join(' ').toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();
  }

  void _showAvailabilityFilterSheet() {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final primaryColor = theme.colorScheme.primary;
    final options = ['All', 'Pickup', 'Meetup', 'Both'];

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Filter by Availability',
                style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: options.map((opt) {
                  final isSelected = _selectedAvailability == opt;
                  return ChoiceChip(
                    label: Text(opt),
                    selected: isSelected,
                    selectedColor: primaryColor,
                    labelStyle: TextStyle(
                      color: isSelected
                          ? (isDark ? Colors.black : Colors.white)
                          : theme.colorScheme.onSurface,
                      fontWeight: FontWeight.bold,
                    ),
                    onSelected: (_) {
                      setState(() => _selectedAvailability = opt);
                      Navigator.pop(sheetContext);
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
            ],
          ),
        );
      },
    );
  }

  void _showPostAsHaulerSheet() {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final borderColor = isDark
        ? const Color(0xFF2B343B)
        : const Color(0xFFE8EDE0);

    final nameController = TextEditingController(text: DatabaseService.instance.userName);
    final locationController = TextEditingController(text: DatabaseService.instance.completeAddress);
    String selectedGarbage = 'Plastic Bottles';
    String selectedPurpose = 'School project';
    String selectedAvailability = 'Pickup';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Container(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom,
              ),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                border: Border.all(color: borderColor),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF2B343B)
                              : Colors.grey.shade300,
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      'Post as Hauler',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 24),
                    _buildInputField('Name', 'Enter your name', nameController, theme),
                    const SizedBox(height: 16),
                    _buildInputField('Location', 'e.g., Buhangin, Davao', locationController, theme),
                    const SizedBox(height: 16),
                    const Text(
                      'Garbage type',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: ['Plastic Bottles', 'E-Waste', 'Cardboard', 'Metal', 'Glass', 'Clothing'].map((type) {
                        final isSelected = selectedGarbage == type;
                        return GestureDetector(
                          onTap: () => setModalState(() => selectedGarbage = type),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? theme.colorScheme.primary
                                  : (isDark ? const Color(0xFF161A1D) : const Color(0xFFF5F7F2)),
                              borderRadius: BorderRadius.circular(100),
                            ),
                            child: Text(
                              type,
                              style: TextStyle(
                                color: isSelected
                                    ? (isDark ? Colors.black : Colors.white)
                                    : theme.colorScheme.onSurface,
                                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Purpose',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF161A1D)
                            : const Color(0xFFF5F7F2),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          isExpanded: true,
                          dropdownColor: theme.colorScheme.surface,
                          value: selectedPurpose,
                          items:
                              [
                                'School project',
                                'Livelihood',
                                'Community',
                                'Other',
                              ].map((String value) {
                                return DropdownMenuItem<String>(
                                  value: value,
                                  child: Text(
                                    value,
                                    style: TextStyle(
                                      color: theme.colorScheme.onSurface,
                                    ),
                                  ),
                                );
                              }).toList(),
                          onChanged: (val) {
                            if (val != null) {
                              setModalState(() => selectedPurpose = val);
                            }
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Availability',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: ['Pickup', 'Meetup', 'Both'].map((mode) {
                        final isSelected = selectedAvailability == mode;
                        return Expanded(
                          child: GestureDetector(
                            onTap: () => setModalState(() => selectedAvailability = mode),
                            child: Container(
                              margin: const EdgeInsets.symmetric(horizontal: 4),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? theme.colorScheme.primary
                                    : (isDark ? const Color(0xFF161A1D) : const Color(0xFFF5F7F2)),
                                borderRadius: BorderRadius.circular(100),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                mode,
                                style: TextStyle(
                                  color: isSelected
                                      ? (isDark ? Colors.black : Colors.white)
                                      : theme.colorScheme.onSurface,
                                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 32),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: () {
                          if (nameController.text.trim().isEmpty ||
                              locationController.text.trim().isEmpty) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Please fill in both Name and Location fields.'),
                                backgroundColor: Colors.red,
                              ),
                            );
                            return;
                          }

                          // Choose avatar color dynamically
                          final colors = [
                            const Color(0xFF728A4E),
                            const Color(0xFFEDD34E),
                            const Color(0xFFFF6B6B),
                            const Color(0xFF90A4AE),
                            const Color(0xFF6FCF97),
                          ];
                          final color = colors[(nameController.text.length + locationController.text.length) % colors.length];

                          // Format status text
                          String statusText = '🟢 Willing to Pickup';
                          if (selectedAvailability == 'Meetup') {
                            statusText = '🟡 Meetup Only';
                          } else if (selectedAvailability == 'Both') {
                            statusText = '🟢 Willing to Pickup & Meetup';
                          }

                          final newHauler = {
                            'name': nameController.text.trim(),
                            'location': locationController.text.trim().startsWith('📍')
                                ? locationController.text.trim()
                                : '📍 ${locationController.text.trim()}',
                            'tag': '♻️ $selectedGarbage',
                            'purpose': 'Purpose: $selectedPurpose',
                            'status': statusText,
                            'avatarColor': color,
                          };

                          DatabaseService.instance.addHauler(newHauler);
                          Navigator.pop(context);

                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Row(
                                children: [
                                  const Icon(Icons.check_circle_rounded, color: Colors.white),
                                  const SizedBox(width: 8),
                                  Text(
                                    'Successfully posted as a Hauler!',
                                    style: TextStyle(
                                      fontFamily: 'Sora',
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                              backgroundColor: theme.colorScheme.primary,
                              behavior: SnackBarBehavior.floating,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                            ),
                          );
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: theme.colorScheme.primary,
                          foregroundColor: isDark ? Colors.black : Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          elevation: 0,
                        ),
                        child: const Text(
                          'Post Listing',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'Sora',
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showEditHaulerSheet(Map<String, dynamic> hauler) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final borderColor = isDark
        ? const Color(0xFF2B343B)
        : const Color(0xFFE8EDE0);

    final nameController = TextEditingController(text: hauler['name']);
    final locationController = TextEditingController(
      text: hauler['location'].toString().replaceAll('📍 ', ''),
    );

    String rawGarbage = hauler['tag'].toString().replaceAll('♻️ ', '').trim();
    if (!['Plastic Bottles', 'E-Waste', 'Cardboard', 'Metal', 'Glass', 'Clothing'].contains(rawGarbage)) {
      rawGarbage = 'Plastic Bottles';
    }
    String selectedGarbage = rawGarbage;

    String rawPurpose = hauler['purpose'].toString().replaceAll('Purpose: ', '').trim();
    if (!['School project', 'Livelihood', 'Community', 'Other'].contains(rawPurpose)) {
      rawPurpose = 'School project';
    }
    String selectedPurpose = rawPurpose;

    String selectedAvailability = 'Pickup';
    final rawStatus = hauler['status'].toString();
    if (rawStatus.contains('Pickup & Meetup') || rawStatus.contains('Both')) {
      selectedAvailability = 'Both';
    } else if (rawStatus.contains('Meetup')) {
      selectedAvailability = 'Meetup';
    }

    String selectedAvailabilityStatus = hauler['availability_status'] ?? 'Open';
    if (!['Open', 'Closed', 'Full'].contains(selectedAvailabilityStatus)) {
      selectedAvailabilityStatus = 'Open';
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Container(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom,
              ),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                border: Border.all(color: borderColor),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF2B343B)
                              : Colors.grey.shade300,
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      'Edit Hauler Posting',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 24),
                    _buildInputField('Name', 'Enter your name', nameController, theme),
                    const SizedBox(height: 16),
                    _buildInputField('Location', 'e.g., Buhangin, Davao', locationController, theme),
                    const SizedBox(height: 16),
                    const Text(
                      'Garbage type',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: ['Plastic Bottles', 'E-Waste', 'Cardboard', 'Metal', 'Glass', 'Clothing'].map((type) {
                        final isSelected = selectedGarbage == type;
                        return GestureDetector(
                          onTap: () => setModalState(() => selectedGarbage = type),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? theme.colorScheme.primary
                                  : (isDark ? const Color(0xFF161A1D) : const Color(0xFFF5F7F2)),
                              borderRadius: BorderRadius.circular(100),
                            ),
                            child: Text(
                              type,
                              style: TextStyle(
                                color: isSelected
                                    ? (isDark ? Colors.black : Colors.white)
                                    : theme.colorScheme.onSurface,
                                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Purpose',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF161A1D)
                            : const Color(0xFFF5F7F2),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          isExpanded: true,
                          dropdownColor: theme.colorScheme.surface,
                          value: selectedPurpose,
                          items: [
                            'School project',
                            'Livelihood',
                            'Community',
                            'Other',
                          ].map((String value) {
                            return DropdownMenuItem<String>(
                              value: value,
                              child: Text(
                                value,
                                style: TextStyle(
                                  color: theme.colorScheme.onSurface,
                                ),
                              ),
                            );
                          }).toList(),
                          onChanged: (val) {
                            if (val != null) {
                              setModalState(() => selectedPurpose = val);
                            }
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Availability',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: ['Pickup', 'Meetup', 'Both'].map((mode) {
                        final isSelected = selectedAvailability == mode;
                        return Expanded(
                          child: GestureDetector(
                            onTap: () => setModalState(() => selectedAvailability = mode),
                            child: Container(
                              margin: const EdgeInsets.symmetric(horizontal: 4),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? theme.colorScheme.primary
                                    : (isDark ? const Color(0xFF161A1D) : const Color(0xFFF5F7F2)),
                                borderRadius: BorderRadius.circular(100),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                mode,
                                style: TextStyle(
                                  color: isSelected
                                      ? (isDark ? Colors.black : Colors.white)
                                      : theme.colorScheme.onSurface,
                                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Posting Status',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: ['Open', 'Closed', 'Full'].map((status) {
                        final isSelected = selectedAvailabilityStatus == status;
                        Color statusColor = Colors.green;
                        if (status == 'Closed') statusColor = Colors.redAccent;
                        if (status == 'Full') statusColor = Colors.orange;

                        return Expanded(
                          child: GestureDetector(
                            onTap: () => setModalState(() => selectedAvailabilityStatus = status),
                            child: Container(
                              margin: const EdgeInsets.symmetric(horizontal: 4),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? statusColor
                                    : (isDark ? const Color(0xFF161A1D) : const Color(0xFFF5F7F2)),
                                borderRadius: BorderRadius.circular(100),
                                border: Border.all(
                                  color: isSelected ? Colors.transparent : borderColor,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                status,
                                style: TextStyle(
                                  color: isSelected
                                      ? Colors.white
                                      : theme.colorScheme.onSurface,
                                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 32),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: () {
                          if (nameController.text.trim().isEmpty ||
                              locationController.text.trim().isEmpty) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Please fill in both Name and Location fields.'),
                                backgroundColor: Colors.red,
                              ),
                            );
                            return;
                          }

                          String statusText = '🟢 Willing to Pickup';
                          if (selectedAvailability == 'Meetup') {
                            statusText = '🟡 Meetup Only';
                          } else if (selectedAvailability == 'Both') {
                            statusText = '🟢 Willing to Pickup & Meetup';
                          }

                          if (selectedAvailabilityStatus == 'Closed') {
                            statusText = '🔴 Posting Closed (Unavailable)';
                          } else if (selectedAvailabilityStatus == 'Full') {
                            statusText = '🟠 Capacity Full';
                          }

                          final updatedHauler = {
                            'name': nameController.text.trim(),
                            'location': locationController.text.trim().startsWith('📍')
                                ? locationController.text.trim()
                                : '📍 ${locationController.text.trim()}',
                            'tag': '♻️ $selectedGarbage',
                            'purpose': 'Purpose: $selectedPurpose',
                            'status': statusText,
                            'availability': selectedAvailability,
                            'availability_status': selectedAvailabilityStatus,
                          };

                          DatabaseService.instance.updateHauler(hauler['id'], updatedHauler);
                          Navigator.pop(context);

                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Row(
                                children: [
                                  const Icon(Icons.check_circle_rounded, color: Colors.white),
                                  const SizedBox(width: 8),
                                  const Text(
                                    'Successfully updated your Hauler posting!',
                                    style: TextStyle(
                                      fontFamily: 'Sora',
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                              backgroundColor: theme.colorScheme.primary,
                              behavior: SnackBarBehavior.floating,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                            ),
                          );
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: theme.colorScheme.primary,
                          foregroundColor: isDark ? Colors.black : Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          elevation: 0,
                        ),
                        child: const Text(
                          'Save Changes',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'Sora',
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showDeleteConfirmDialog(Map<String, dynamic> hauler) {
    showDialog(
      context: context,
      builder: (context) {
        final theme = Theme.of(context);
        final isDark = theme.brightness == Brightness.dark;

        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          backgroundColor: theme.colorScheme.surface,
          title: Row(
            children: [
              const Icon(Icons.warning_amber_rounded, color: Colors.redAccent, size: 28),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Delete Posting?',
                  style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: const Text(
            'Are you sure you want to permanently delete this hauler posting? This action cannot be undone.',
            style: TextStyle(fontFamily: 'DM Sans', height: 1.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(
                'Cancel',
                style: TextStyle(
                  color: isDark ? Colors.white60 : Colors.grey.shade600,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            ElevatedButton(
              onPressed: () {
                DatabaseService.instance.deleteHauler(hauler['id']);
                Navigator.pop(context);

                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: const Text('Hauler posting deleted successfully.'),
                    backgroundColor: Colors.redAccent,
                    behavior: SnackBarBehavior.floating,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                );
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.redAccent,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: const Text('Delete', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        );
      },
    );
  }

  Widget _buildInputField(String label, String placeholder, TextEditingController controller, ThemeData theme) {
    final isDark = theme.brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: controller,
          style: theme.textTheme.bodyLarge,
          decoration: InputDecoration(
            hintText: placeholder,
            hintStyle: TextStyle(
              color: isDark ? const Color(0xFF8A9A86) : Colors.grey,
            ),
            filled: true,
            fillColor: isDark
                ? const Color(0xFF161A1D)
                : const Color(0xFFF5F7F2),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none,
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 14,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final primaryColor = theme.colorScheme.primary;
    final borderColor = isDark
        ? const Color(0xFF2B343B)
        : const Color(0xFFE8EDE0);

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        child: Column(
          children: [
            // Top Bar
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Haulers',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Row(
                    children: [
                      GestureDetector(
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const InboxScreen(),
                            ),
                          );
                        },
                        child: Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFF1E2620) : const Color(0xFFF4F7F1),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: borderColor),
                          ),
                          child: Icon(
                            PhosphorIconsRegular.chatsTeardrop,
                            color: primaryColor,
                            size: 18,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      GestureDetector(
                        onTap: _showPostAsHaulerSheet,
                        child: Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: primaryColor,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            PhosphorIconsRegular.plus,
                            color: isDark ? Colors.black : Colors.white,
                            size: 18,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Search & Filter Bar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Container(
                decoration: BoxDecoration(
                  color: theme.colorScheme.surface,
                  borderRadius: BorderRadius.circular(100),
                  border: Border.all(color: borderColor),
                  boxShadow: [
                    BoxShadow(
                      color: isDark
                          ? Colors.black.withValues(alpha: 0.3)
                          : const Color(0x1F728A4E),
                      blurRadius: 20,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: TextField(
                  controller: _searchController,
                  onChanged: (val) => setState(() => _searchQuery = val),
                  style: theme.textTheme.bodyLarge,
                  decoration: InputDecoration(
                    hintText: 'Search haulers near you...',
                    hintStyle: TextStyle(
                      color: isDark ? const Color(0xFF8A9A86) : Colors.grey,
                      fontSize: 15,
                      fontFamily: 'DM Sans',
                    ),
                    prefixIcon: Icon(
                      PhosphorIconsRegular.magnifyingGlass,
                      color: theme.colorScheme.onSurface,
                    ),
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_searchQuery.isNotEmpty)
                          IconButton(
                            icon: Icon(Icons.close_rounded, color: theme.colorScheme.onSurface, size: 18),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                          ),
                        IconButton(
                          icon: Icon(
                            PhosphorIconsRegular.slidersHorizontal,
                            color: _selectedAvailability == 'All' ? primaryColor : const Color(0xFFEDD34E),
                          ),
                          onPressed: _showAvailabilityFilterSheet,
                        ),
                      ],
                    ),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Filter Pills
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: _categories.map((category) {
                  final isSelected = _selectedCategory == category;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8.0),
                    child: GestureDetector(
                      onTap: () {
                        setState(() {
                          _selectedCategory = category;
                        });
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? primaryColor
                              : theme.colorScheme.surface,
                          borderRadius: BorderRadius.circular(100),
                          border: Border.all(
                            color: isSelected ? primaryColor : borderColor,
                          ),
                        ),
                        child: Text(
                          category,
                          style: TextStyle(
                            color: isSelected
                                ? (isDark ? Colors.black : Colors.white)
                                : theme.colorScheme.onSurface,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'DM Sans',
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 24),

            // Hauler Cards List
            Expanded(
              child: ListenableBuilder(
                listenable: DatabaseService.instance,
                builder: (context, _) {
                  final db = DatabaseService.instance;
                  final filtered = _getFilteredHaulers(db.haulers);

                  if (filtered.isEmpty) {
                    final hasActiveFilter = _searchQuery.isNotEmpty ||
                        _selectedCategory != 'All' ||
                        _selectedAvailability != 'All';
                    return Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            PhosphorIconsRegular.users,
                            size: 48,
                            color: isDark ? const Color(0xFF8A9A86) : Colors.grey,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            hasActiveFilter
                                ? 'No haulers match your filters.'
                                : 'No haulers registered yet.',
                            style: TextStyle(
                              fontFamily: 'Sora',
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            hasActiveFilter
                                ? 'Try clearing your search or category filter.'
                                : 'Tap the + button to post as a hauler!',
                            style: TextStyle(
                              fontFamily: 'DM Sans',
                              fontSize: 14,
                              color: isDark ? const Color(0xFF8A9A86) : Colors.grey,
                            ),
                          ),
                          if (hasActiveFilter) ...[
                            const SizedBox(height: 16),
                            OutlinedButton(
                              onPressed: () {
                                _searchController.clear();
                                setState(() {
                                  _searchQuery = '';
                                  _selectedCategory = 'All';
                                  _selectedAvailability = 'All';
                                });
                              },
                              child: const Text('Clear Filters'),
                            ),
                          ],
                        ],
                      ),
                    );
                  }

                  return ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final hauler = filtered[index];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 16.0),
                        child: Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surface,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: borderColor),
                            boxShadow: [
                              BoxShadow(
                                color: isDark
                                    ? Colors.black.withValues(alpha: 0.3)
                                    : const Color(0x1F728A4E),
                                blurRadius: 20,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    width: 48,
                                    height: 48,
                                    decoration: BoxDecoration(
                                      color: hauler['avatarColor'] ?? (() {
                                        final colors = [
                                          const Color(0xFF728A4E),
                                          const Color(0xFFEDD34E),
                                          const Color(0xFFFF6B6B),
                                          const Color(0xFF90A4AE),
                                          const Color(0xFF6FCF97),
                                        ];
                                        return colors[(hauler['name']?.toString().length ?? 0) % colors.length];
                                      })(),
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Center(
                                      child: Text(
                                        '👩',
                                        style: TextStyle(fontSize: 24),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          hauler['name'],
                                          style: theme.textTheme.titleMedium
                                              ?.copyWith(
                                                fontWeight: FontWeight.bold,
                                              ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          hauler['location'],
                                          style: TextStyle(
                                            fontFamily: 'DM Sans',
                                            color: primaryColor,
                                            fontSize: 14,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEDD34E),
                                  borderRadius: BorderRadius.circular(100),
                                ),
                                child: Text(
                                  hauler['tag'],
                                  style: const TextStyle(
                                    color: Color(0xFF1A1A1A),
                                    fontFamily: 'DM Sans',
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                hauler['purpose'],
                                style: TextStyle(
                                  fontFamily: 'DM Sans',
                                  fontStyle: FontStyle.italic,
                                  color: isDark
                                      ? const Color(0xFF8A9A86)
                                      : Colors.grey.shade700,
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                hauler['status'],
                                style: const TextStyle(
                                  fontFamily: 'DM Sans',
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 16),
                              (() {
                                final currentUserId = DatabaseService.instance.currentUserId;
                                final isMyPosting = currentUserId != null
                                    ? (hauler['created_by'] == currentUserId)
                                    : (hauler['created_by'] == null);

                                if (isMyPosting) {
                                  return Row(
                                    children: [
                                      Expanded(
                                        child: OutlinedButton.icon(
                                          onPressed: () => _showEditHaulerSheet(hauler),
                                          icon: const Icon(Icons.edit_rounded, size: 18),
                                          label: const Text('Edit Post'),
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: primaryColor,
                                            side: BorderSide(color: primaryColor, width: 1.5),
                                            shape: RoundedRectangleBorder(
                                              borderRadius: BorderRadius.circular(14),
                                            ),
                                            padding: const EdgeInsets.symmetric(vertical: 14),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      IconButton(
                                        onPressed: () => _showDeleteConfirmDialog(hauler),
                                        icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
                                        style: IconButton.styleFrom(
                                          backgroundColor: Colors.redAccent.withValues(alpha: 0.1),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(14),
                                          ),
                                          padding: const EdgeInsets.all(12),
                                        ),
                                      ),
                                    ],
                                  );
                                }

                                return SizedBox(
                                  width: double.infinity,
                                  child: ElevatedButton(
                                    onPressed: () {
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => ChatScreen(
                                            haulerName: hauler['name'],
                                            haulerUserId: hauler['created_by'],
                                            haulerId: hauler['id'],
                                          ),
                                        ),
                                      );
                                    },
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: primaryColor,
                                      foregroundColor: isDark
                                          ? Colors.black
                                          : Colors.white,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 14,
                                      ),
                                      elevation: 0,
                                    ),
                                    child: const Text(
                                      'Contact Hauler',
                                      style: TextStyle(
                                        fontFamily: 'Sora',
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                      ),
                                    ),
                                  ),
                                );
                              })(),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ChatScreen extends StatefulWidget {
  final String haulerName;
  final String? haulerUserId;
  final String? haulerId;
  const ChatScreen({super.key, required this.haulerName, this.haulerUserId, this.haulerId});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final List<Map<String, dynamic>> _messages = [];
  final _messageController = TextEditingController();
  final _scrollController = ScrollController();
  Timer? _timer;

  String get _chatPartnerId => widget.haulerUserId ?? widget.haulerId ?? widget.haulerName;

  @override
  void initState() {
    super.initState();
    _loadRealTimeMessages();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _loadRealTimeMessagesSilent());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadRealTimeMessages() async {
    if (!mounted) return;
    try {
      final msgs = await DatabaseService.instance.fetchChatMessages(_chatPartnerId);
      if (!mounted) return;
      setState(() {
        _messages.clear();
        _messages.addAll(msgs);
      });
      _scrollToBottom();
    } catch (e) {
      debugPrint('Error loading chat messages: $e');
    }
  }

  Future<void> _loadRealTimeMessagesSilent() async {
    if (!mounted) return;
    try {
      final msgs = await DatabaseService.instance.fetchChatMessages(_chatPartnerId);
      if (!mounted) return;
      if (msgs.length != _messages.length) {
        setState(() {
          _messages.clear();
          _messages.addAll(msgs);
        });
        _scrollToBottom();
      }
    } catch (e) {
      debugPrint('Silent chat refresh failed: $e');
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _sendMessage() async {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;

    _messageController.clear();
    final now = DateTime.now();
    final timeStr = '${now.hour > 12 ? now.hour - 12 : (now.hour == 0 ? 12 : now.hour)}:${now.minute.toString().padLeft(2, '0')} ${now.hour >= 12 ? 'PM' : 'AM'}';

    setState(() {
      _messages.add({
        'text': text,
        'isMe': true,
        'time': timeStr,
      });
    });
    _scrollToBottom();

    await DatabaseService.instance.sendChatMessage(_chatPartnerId, text, haulerId: widget.haulerId);
    _loadRealTimeMessagesSilent();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final primaryColor = theme.colorScheme.primary;
    final borderColor = isDark
        ? const Color(0xFF2B343B)
        : const Color(0xFFE8EDE0);

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: theme.colorScheme.surface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(
            PhosphorIconsRegular.caretLeft,
            color: theme.colorScheme.onSurface,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: const BoxDecoration(
                color: Color(0xFF728A4E),
                shape: BoxShape.circle,
              ),
              child: const Center(
                child: Text('👩', style: TextStyle(fontSize: 18)),
              ),
            ),
            const SizedBox(width: 10),
            Text(
              widget.haulerName,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(width: 10),
            Container(
              width: 8,
              height: 8,
              decoration: const BoxDecoration(
                color: Colors.green,
                shape: BoxShape.circle,
              ),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.all(20),
              itemCount: _messages.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 24),
                    child: Center(
                      child: Text(
                        'You are now connected with ${widget.haulerName} via EcoKita.',
                        style: TextStyle(
                          color: isDark ? const Color(0xFF8A9A86) : Colors.grey,
                          fontSize: 13,
                          fontFamily: 'DM Sans',
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }

                final msg = _messages[index - 1];
                final isMe = msg['isMe'] as bool;

                return Align(
                  alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    margin: EdgeInsets.only(
                      bottom: 16,
                      left: isMe ? 60 : 0,
                      right: isMe ? 0 : 60,
                    ),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: isMe ? primaryColor : theme.colorScheme.surface,
                      borderRadius: BorderRadius.only(
                        topLeft: const Radius.circular(16),
                        topRight: const Radius.circular(16),
                        bottomLeft: isMe ? const Radius.circular(16) : Radius.zero,
                        bottomRight: isMe ? Radius.zero : const Radius.circular(16),
                      ),
                      border: isMe ? null : Border.all(color: borderColor),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          msg['text'] as String,
                          style: TextStyle(
                            color: isMe
                                ? (isDark ? Colors.black : Colors.white)
                                : theme.colorScheme.onSurface,
                            fontFamily: 'DM Sans',
                            fontSize: 15,
                            fontWeight: isMe ? FontWeight.w500 : FontWeight.normal,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          msg['time'] as String,
                          style: TextStyle(
                            color: isMe
                                ? (isDark ? Colors.black54 : Colors.white70)
                                : theme.textTheme.bodySmall?.color?.withValues(alpha: 0.6),
                            fontSize: 10,
                            fontFamily: 'DM Sans',
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              border: Border(top: BorderSide(color: borderColor)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _messageController,
                    style: theme.textTheme.bodyLarge,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _sendMessage(),
                    decoration: InputDecoration(
                      hintText: 'Type a message...',
                      hintStyle: TextStyle(
                        fontFamily: 'DM Sans',
                        color: isDark ? const Color(0xFF8A9A86) : Colors.grey,
                      ),
                      filled: true,
                      fillColor: isDark
                          ? const Color(0xFF161A1D)
                          : const Color(0xFFF5F7F2),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(100),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 14,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                GestureDetector(
                  onTap: _sendMessage,
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: primaryColor,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      PhosphorIconsRegular.paperPlaneRight,
                      color: isDark ? Colors.black : Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
