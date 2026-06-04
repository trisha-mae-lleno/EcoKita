import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../services/database_service.dart';

class SchedulePickupScreen extends StatefulWidget {
  const SchedulePickupScreen({super.key});

  @override
  State<SchedulePickupScreen> createState() => _SchedulePickupScreenState();
}

class _SchedulePickupScreenState extends State<SchedulePickupScreen> {
  int _currentStep = 0;
  String? _selectedBarangay;
  String _selectedPaymentMethod = '';
  DateTime? _selectedDate;
  TimeOfDay? _selectedTime;

  final List<String> _barangays = [
    'Brgy. San Lorenzo',
    'Brgy. Bel-Air',
    'Brgy. Poblacion',
    'Brgy. San Antonio',
    'Brgy. Pio del Pilar',
  ];

  Map<String, dynamic>? get _officialSchedule {
    if (_selectedBarangay == null) return null;
    return {
      'days': 'Mon, Wed, Fri',
      'times': '6:00 AM - 9:00 AM',
      'categories': 'Plastics, Paper, General',
      'fee': 'Free (LGU)',
    };
  }

  Future<void> _selectDate(BuildContext context) async {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: DateTime.now().add(const Duration(days: 1)),
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 30)),
      builder: (context, child) {
        return Theme(
          data: theme.copyWith(
            colorScheme: ColorScheme.light(
              primary: isDark ? const Color(0xFF6FCF97) : const Color(0xFF4A6F28),
              onPrimary: isDark ? Colors.black : Colors.white,
              onSurface: isDark ? const Color(0xFFEFEFF5) : const Color(0xFF1A1A1A),
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null) {
      setState(() => _selectedDate = picked);
    }
  }

  Future<void> _selectTime(BuildContext context) async {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.now(),
      builder: (context, child) {
        return Theme(
          data: theme.copyWith(
            colorScheme: ColorScheme.light(
              primary: isDark ? const Color(0xFF6FCF97) : const Color(0xFF4A6F28),
              onPrimary: isDark ? Colors.black : Colors.white,
              onSurface: isDark ? const Color(0xFFEFEFF5) : const Color(0xFF1A1A1A),
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null) {
      setState(() => _selectedTime = picked);
    }
  }

  void _nextStep() {
    if (_currentStep == 0 && _selectedBarangay == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please select a barangay first.')));
      return;
    }
    if (_currentStep == 1 && (_selectedDate == null || _selectedTime == null)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please select date and time.')));
      return;
    }
    if (_currentStep == 2 && _selectedPaymentMethod.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please select a payment method.')));
      return;
    }

    if (_currentStep == 2) {
      final dateStr = '${_selectedDate!.month}/${_selectedDate!.day}/${_selectedDate!.year}';
      final timeStr = _selectedTime!.format(context);

      // Perform real database pickup registration (+50 pts!)
      DatabaseService.instance.schedulePickup(
        barangay: _selectedBarangay!,
        date: dateStr,
        time: timeStr,
        paymentMethod: _selectedPaymentMethod,
      );

      _showConfirmationDialog();
    } else {
      setState(() => _currentStep++);
    }
  }

  void _prevStep() {
    if (_currentStep > 0) setState(() => _currentStep--);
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
                      ? const Color(0xFF6FCF97).withOpacity(0.1)
                      : const Color(0xFF4A6F28).withOpacity(0.1),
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
                'Pickup Scheduled!',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Your request has been logged and sent to your solid waste office. +50 EcoPoints earned!',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: isDark ? const Color(0xFF8A9A86) : Colors.grey,
                ),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.pop(context);
                    Navigator.pop(context);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isDark ? const Color(0xFF6FCF97) : const Color(0xFF4A6F28),
                    foregroundColor: isDark ? Colors.black : Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    elevation: 0,
                  ),
                  child: const Text('Back to Home', style: TextStyle(fontFamily: 'Sora', fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildStepIndicator(bool isDark) {
    return Row(
      children: [
        _buildStepDot(0, 'Details', isDark),
        _buildStepLine(0, isDark),
        _buildStepDot(1, 'Schedule', isDark),
        _buildStepLine(1, isDark),
        _buildStepDot(2, 'Payment', isDark),
      ],
    );
  }

  Widget _buildStepDot(int step, String label, bool isDark) {
    final isActive = _currentStep >= step;
    final primaryColor = isDark ? const Color(0xFF6FCF97) : const Color(0xFF4A6F28);
    final borderColor = isDark ? const Color(0xFF2B343B) : const Color(0xFFE8EDE0);

    return Column(
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: isActive ? primaryColor : (isDark ? const Color(0xFF161A1D) : Colors.white),
            shape: BoxShape.circle,
            border: Border.all(color: isActive ? primaryColor : borderColor, width: 2),
          ),
          child: isActive
              ? Icon(
                  PhosphorIconsRegular.check,
                  color: isDark ? Colors.black : Colors.white,
                  size: 16,
                )
              : Center(
                  child: Text(
                    '${step + 1}',
                    style: TextStyle(
                      color: isDark ? const Color(0xFF8A9A86) : Colors.grey,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: TextStyle(
            fontFamily: 'DM Sans',
            fontSize: 12,
            fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
            color: isActive ? primaryColor : (isDark ? const Color(0xFF8A9A86) : Colors.grey),
          ),
        ),
      ],
    );
  }

  Widget _buildStepLine(int step, bool isDark) {
    final isActive = _currentStep > step;
    final primaryColor = isDark ? const Color(0xFF6FCF97) : const Color(0xFF4A6F28);
    final borderColor = isDark ? const Color(0xFF2B343B) : const Color(0xFFE8EDE0);

    return Expanded(
      child: Container(
        height: 2,
        margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
        color: isActive ? primaryColor : borderColor,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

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
                  if (_currentStep > 0)
                    IconButton(
                      icon: Icon(PhosphorIconsRegular.caretLeft, color: theme.colorScheme.onSurface),
                      onPressed: _prevStep,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    )
                  else if (Navigator.canPop(context))
                    IconButton(
                      icon: Icon(PhosphorIconsRegular.caretLeft, color: theme.colorScheme.onSurface),
                      onPressed: () => Navigator.pop(context),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    ),
                  if (_currentStep > 0 || Navigator.canPop(context)) const SizedBox(width: 16),
                  Text(
                    'Barangay Pickup',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),

            // Step Indicator
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 40),
              child: _buildStepIndicator(isDark),
            ),
            const SizedBox(height: 24),

            // Wizard Content
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: [
                  _buildStep1Details(theme, isDark),
                  _buildStep2Schedule(theme, isDark),
                  _buildStep3Payment(theme, isDark),
                ][_currentStep],
              ),
            ),

            // Bottom Navigation
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                border: Border(
                  top: BorderSide(
                    color: isDark ? const Color(0xFF2B343B) : const Color(0xFFE8EDE0),
                  ),
                ),
              ),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _nextStep,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isDark ? const Color(0xFF6FCF97) : const Color(0xFF4A6F28),
                    foregroundColor: isDark ? Colors.black : Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    elevation: 0,
                  ),
                  child: Text(
                    _currentStep == 2 ? 'Confirm Pickup' : 'Continue',
                    style: const TextStyle(fontFamily: 'Sora', fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStep1Details(ThemeData theme, bool isDark) {
    final borderColor = isDark ? const Color(0xFF2B343B) : const Color(0xFFE8EDE0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Which barangay do you belong to?',
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 16),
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
                style: TextStyle(fontFamily: 'DM Sans', color: isDark ? const Color(0xFF8A9A86) : Colors.grey),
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
        if (_officialSchedule != null) ...[
          const SizedBox(height: 32),
          Text(
            'Official Barangay Schedule',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: borderColor),
            ),
            child: Column(
              children: [
                _buildScheduleRow(theme, PhosphorIconsRegular.calendar, 'Pickup Days', _officialSchedule!['days']),
                Divider(height: 24, color: borderColor),
                _buildScheduleRow(theme, PhosphorIconsRegular.clock, 'Pickup Time', _officialSchedule!['times']),
                Divider(height: 24, color: borderColor),
                _buildScheduleRow(theme, PhosphorIconsRegular.recycle, 'Accepted Waste', _officialSchedule!['categories']),
                Divider(height: 24, color: borderColor),
                _buildScheduleRow(theme, PhosphorIconsRegular.wallet, 'Collection Fee', _officialSchedule!['fee']),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildScheduleRow(ThemeData theme, IconData icon, String label, String value) {
    final isDark = theme.brightness == Brightness.dark;
    final primaryColor = isDark ? const Color(0xFF6FCF97) : const Color(0xFF4A6F28);
    final dimTextColor = isDark ? const Color(0xFF8A9A86) : Colors.grey;

    return Row(
      children: [
        Icon(icon, color: primaryColor, size: 22),
        const SizedBox(width: 12),
        Text(
          label,
          style: TextStyle(fontFamily: 'DM Sans', color: dimTextColor, fontSize: 14),
        ),
        const Spacer(),
        Text(
          value,
          style: TextStyle(
            fontFamily: 'DM Sans',
            fontWeight: FontWeight.bold,
            color: theme.colorScheme.onSurface,
            fontSize: 14,
          ),
        ),
      ],
    );
  }

  Widget _buildStep2Schedule(ThemeData theme, bool isDark) {
    final borderColor = isDark ? const Color(0xFF2B343B) : const Color(0xFFE8EDE0);
    final primaryColor = isDark ? const Color(0xFF6FCF97) : const Color(0xFF4A6F28);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'When should we come?',
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Note: Special pickups must be scheduled at least 1 day in advance.',
          style: TextStyle(fontFamily: 'DM Sans', color: isDark ? const Color(0xFF8A9A86) : Colors.grey, fontSize: 14),
        ),
        const SizedBox(height: 24),
        Row(
          children: [
            Expanded(
              child: GestureDetector(
                onTap: () => _selectDate(context),
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: borderColor),
                  ),
                  child: Row(
                    children: [
                      Icon(PhosphorIconsRegular.calendar, color: primaryColor),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _selectedDate == null
                              ? 'Select Date'
                              : '${_selectedDate!.month}/${_selectedDate!.day}/${_selectedDate!.year}',
                          style: TextStyle(
                            fontFamily: 'DM Sans',
                            fontSize: 15,
                            color: _selectedDate == null
                                ? (isDark ? const Color(0xFF8A9A86) : Colors.grey)
                                : theme.colorScheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: GestureDetector(
                onTap: () => _selectTime(context),
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: borderColor),
                  ),
                  child: Row(
                    children: [
                      Icon(PhosphorIconsRegular.clock, color: primaryColor),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _selectedTime == null ? 'Select Time' : _selectedTime!.format(context),
                          style: TextStyle(
                            fontFamily: 'DM Sans',
                            fontSize: 15,
                            color: _selectedTime == null
                                ? (isDark ? const Color(0xFF8A9A86) : Colors.grey)
                                : theme.colorScheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFFEDD34E).withOpacity(0.1),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFEDD34E).withOpacity(0.5)),
          ),
          child: Row(
            children: const [
              Icon(PhosphorIconsRegular.lightbulb, color: Color(0xFFE6C200)),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Earn a bonus of +50 EcoPoints for this special pickup! Clean and sort your recyclable items.',
                  style: TextStyle(fontFamily: 'DM Sans', fontSize: 13, color: Color(0xFF8A760E)),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStep3Payment(ThemeData theme, bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'How would you like to pay?',
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'For bulk items and e-waste, LGU charges a small processing fee.',
          style: TextStyle(fontFamily: 'DM Sans', color: isDark ? const Color(0xFF8A9A86) : Colors.grey, fontSize: 14),
        ),
        const SizedBox(height: 24),
        _buildPaymentOption(theme, 'GCash', 'Pay instantly via GCash', PhosphorIconsRegular.wallet),
        const SizedBox(height: 12),
        _buildPaymentOption(theme, 'Maya', 'Pay instantly via Maya', PhosphorIconsRegular.creditCard),
        const SizedBox(height: 12),
        _buildPaymentOption(theme, 'Cash', 'Pay on pickup', PhosphorIconsRegular.money),
      ],
    );
  }

  Widget _buildPaymentOption(ThemeData theme, String method, String subtitle, IconData icon) {
    final isDark = theme.brightness == Brightness.dark;
    final isSelected = _selectedPaymentMethod == method;
    final primaryColor = isDark ? const Color(0xFF6FCF97) : const Color(0xFF4A6F28);
    final borderColor = isDark ? const Color(0xFF2B343B) : const Color(0xFFE8EDE0);

    return GestureDetector(
      onTap: () => setState(() => _selectedPaymentMethod = method),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? primaryColor : borderColor,
            width: isSelected ? 2 : 1,
          ),
          boxShadow: isSelected
              ? [BoxShadow(color: primaryColor.withOpacity(0.15), blurRadius: 10, offset: const Offset(0, 4))]
              : null,
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: isSelected ? primaryColor.withOpacity(0.1) : (isDark ? const Color(0xFF161A1D) : const Color(0xFFF5F7F2)),
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                color: isSelected ? primaryColor : theme.colorScheme.onSurface,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    method,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontFamily: 'DM Sans',
                      color: isDark ? const Color(0xFF8A9A86) : Colors.grey,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            if (isSelected) Icon(PhosphorIconsRegular.checkCircle, color: primaryColor, size: 24),
          ],
        ),
      ),
    );
  }
}
