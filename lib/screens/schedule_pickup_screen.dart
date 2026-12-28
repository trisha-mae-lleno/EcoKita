import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../services/database_service.dart';
import '../services/locations_data.dart';

class SchedulePickupScreen extends StatefulWidget {
  const SchedulePickupScreen({super.key});

  @override
  State<SchedulePickupScreen> createState() => _SchedulePickupScreenState();
}

class _SchedulePickupScreenState extends State<SchedulePickupScreen> {
  String? _selectedBarangay;
  late final List<String> _barangays;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    
    // Fetch barangays from user's current city/province or default list
    final db = DatabaseService.instance;
    final userProvince = db.userProvince;
    final userCity = db.userCity;
    
    final provData = philippineLocations[userProvince];
    final cityBarangays = provData?[userCity];
    
    if (cityBarangays != null && cityBarangays.isNotEmpty) {
      _barangays = List.from(cityBarangays);
    } else {
      _barangays = [
        'Brgy. San Lorenzo',
        'Brgy. Bel-Air',
        'Brgy. Poblacion',
        'Brgy. San Antonio',
        'Brgy. Pio del Pilar',
      ];
    }

    // Auto-select user's current barangay if it is in the list
    if (_barangays.contains(db.userBarangay)) {
      _selectedBarangay = db.userBarangay;
    } else if (_barangays.isNotEmpty) {
      _selectedBarangay = _barangays[0];
    }
  }

  Map<String, String> _getScheduleForBarangay(String barangay) {
    // Generate a consistent deterministic schedule based on the barangay name hash
    final nameHash = barangay.hashCode;
    
    final daysOptions = [
      'Mondays, Wednesdays, Fridays',
      'Tuesdays, Thursdays, Saturdays',
      'Mondays, Thursdays',
      'Tuesdays, Fridays',
      'Wednesdays, Saturdays',
    ];
    final timesOptions = [
      '6:00 AM - 9:00 AM',
      '7:00 AM - 10:00 AM',
      '8:00 AM - 11:00 AM',
      '6:30 AM - 9:30 AM',
    ];
    final wasteOptions = [
      'Plastics, Paper, Cardboard, Glass',
      'Organic Waste, Recyclables, Plastic Bottles',
      'Recyclables, E-Waste, Paper & Metal',
      'Hazardous Waste, Plastic, Paper, Biodegradables',
    ];
    
    final days = daysOptions[nameHash.abs() % daysOptions.length];
    final times = timesOptions[nameHash.abs() % timesOptions.length];
    final waste = wasteOptions[nameHash.abs() % wasteOptions.length];
    
    return {
      'days': days,
      'times': times,
      'categories': waste,
      'fee': 'Free (LGU-sponsored)',
      'status': 'Active Collection',
    };
  }

  Future<void> _saveBarangay() async {
    if (_selectedBarangay == null) return;
    
    setState(() => _isSaving = true);
    
    final db = DatabaseService.instance;
    await db.updateProfile(
      name: db.userName,
      province: db.userProvince,
      city: db.userCity,
      barangay: _selectedBarangay!,
    );
    
    setState(() => _isSaving = false);
    
    if (mounted) {
      _showConfirmationDialog();
    }
  }

  void _showConfirmationDialog() {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return AlertDialog(
          backgroundColor: theme.colorScheme.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          contentPadding: const EdgeInsets.all(24),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF6FCF97).withValues(alpha: 0.1)
                      : const Color(0xFF4A6F28).withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  PhosphorIconsRegular.checkCircle,
                  color: isDark ? const Color(0xFF6FCF97) : const Color(0xFF4A6F28),
                  size: 32,
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'Barangay Saved!',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  fontFamily: 'Sora',
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Your registered barangay is updated to $_selectedBarangay. The LGU waste collection schedule has been updated accordingly.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontFamily: 'DM Sans',
                  color: isDark ? const Color(0xFF8A9A86) : Colors.grey,
                ),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.pop(context); // Pop dialog
                    Navigator.pop(context); // Pop screen
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isDark ? const Color(0xFF6FCF97) : const Color(0xFF4A6F28),
                    foregroundColor: isDark ? Colors.black : Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    elevation: 0,
                  ),
                  child: const Text(
                    'Back to Home',
                    style: TextStyle(fontFamily: 'Sora', fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final primaryColor = isDark ? const Color(0xFF6FCF97) : const Color(0xFF4A6F28);
    final borderColor = isDark ? const Color(0xFF2B343B) : const Color(0xFFE8EDE0);
    
    final schedule = _selectedBarangay != null ? _getScheduleForBarangay(_selectedBarangay!) : null;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        child: Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.all(20),
              child: Row(
                children: [
                  IconButton(
                    icon: Icon(PhosphorIconsRegular.caretLeft, color: theme.colorScheme.onSurface),
                    onPressed: () => Navigator.pop(context),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
                  const SizedBox(width: 16),
                  Text(
                    'Barangay Pickup Schedule',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Sora',
                    ),
                  ),
                ],
              ),
            ),

            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 10),
                    
                    // Welcome & explanation card
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1E2620) : const Color(0xFFF4F7F1),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: primaryColor.withValues(alpha: 0.2)),
                      ),
                      child: Row(
                        children: [
                          Icon(PhosphorIconsRegular.truck, color: primaryColor, size: 28),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Automatic LGU Collection',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: isDark ? Colors.white : const Color(0xFF2E4D1A),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'You do not need to schedule a pickup manually. The city collection truck sweeps each barangay on a set schedule.',
                                  style: TextStyle(
                                    fontFamily: 'DM Sans',
                                    fontSize: 13,
                                    height: 1.4,
                                    color: isDark ? const Color(0xFFB0C0A5) : Colors.grey.shade700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 32),

                    Text(
                      'Select Your Barangay',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Sora',
                      ),
                    ),
                    const SizedBox(height: 12),
                    
                    // Barangay Dropdown Selector
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: borderColor),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          isExpanded: true,
                          dropdownColor: theme.colorScheme.surface,
                          hint: Text(
                            'Select your barangay',
                            style: TextStyle(
                              fontFamily: 'DM Sans',
                              color: isDark ? const Color(0xFF8A9A86) : Colors.grey,
                            ),
                          ),
                          value: _selectedBarangay,
                          items: _barangays
                              .map((b) => DropdownMenuItem(
                                    value: b,
                                    child: Text(
                                      b,
                                      style: TextStyle(
                                        fontFamily: 'DM Sans',
                                        color: theme.colorScheme.onSurface,
                                        fontSize: 15,
                                      ),
                                    ),
                                  ))
                              .toList(),
                          onChanged: (val) => setState(() => _selectedBarangay = val),
                          icon: Icon(PhosphorIconsRegular.caretDown, color: theme.colorScheme.onSurface),
                        ),
                      ),
                    ),

                    if (schedule != null) ...[
                      const SizedBox(height: 32),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Official Barangay Schedule',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                              fontFamily: 'Sora',
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xFF2D6A4F).withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(100),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFF6FCF97),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  schedule['status']!,
                                  style: const TextStyle(
                                    color: Color(0xFF6FCF97),
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    fontFamily: 'DM Sans',
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      
                      // Schedule details container
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surface,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: borderColor),
                        ),
                        child: Column(
                          children: [
                            _buildScheduleRow(theme, PhosphorIconsRegular.calendar, 'Pickup Days', schedule['days']!),
                            Divider(height: 24, color: borderColor),
                            _buildScheduleRow(theme, PhosphorIconsRegular.clock, 'Pickup Time', schedule['times']!),
                            Divider(height: 24, color: borderColor),
                            _buildScheduleRow(theme, PhosphorIconsRegular.recycle, 'Accepted Waste', schedule['categories']!),
                            Divider(height: 24, color: borderColor),
                            _buildScheduleRow(theme, PhosphorIconsRegular.wallet, 'Collection Fee', schedule['fee']!),
                          ],
                        ),
                      ),
                      
                      const SizedBox(height: 24),
                      
                      // Hint banner
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEDD34E).withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFFEDD34E).withValues(alpha: 0.4)),
                        ),
                        child: Row(
                          children: const [
                            Icon(PhosphorIconsRegular.lightbulb, color: Color(0xFFE6C200), size: 20),
                            SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Make sure your waste is separated and clean before the collection time. Clean plastics earn bonus EcoPoints during the community scan validation.',
                                style: TextStyle(
                                  fontFamily: 'DM Sans', 
                                  fontSize: 12.5, 
                                  height: 1.4,
                                  color: Color(0xFF8A760E),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 40),
                  ],
                ),
              ),
            ),

            // Bottom Confirm Button
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                border: Border(
                  top: BorderSide(color: borderColor),
                ),
              ),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _isSaving ? null : _saveBarangay,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primaryColor,
                    foregroundColor: isDark ? Colors.black : Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    elevation: 0,
                  ),
                  child: _isSaving
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Text(
                          'Save Barangay & Confirm',
                          style: TextStyle(fontFamily: 'Sora', fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildScheduleRow(ThemeData theme, IconData icon, String label, String value) {
    final isDark = theme.brightness == Brightness.dark;
    final primaryColor = isDark ? const Color(0xFF6FCF97) : const Color(0xFF4A6F28);
    final dimTextColor = isDark ? const Color(0xFF8A9A86) : Colors.grey;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: primaryColor, size: 22),
        const SizedBox(width: 12),
        Text(
          label,
          style: TextStyle(fontFamily: 'DM Sans', color: dimTextColor, fontSize: 14),
        ),
        const Spacer(),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontFamily: 'DM Sans',
              fontWeight: FontWeight.bold,
              color: theme.colorScheme.onSurface,
              fontSize: 14,
            ),
          ),
        ),
      ],
    );
  }
}
