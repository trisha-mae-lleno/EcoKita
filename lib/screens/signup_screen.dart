import 'package:flutter/material.dart';
import 'main_layout.dart';
import '../services/database_service.dart';
import '../services/locations_data.dart';

class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key});

  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  String? _selectedProvince;
  String? _selectedCity;
  String? _selectedBarangay;
  bool _isLoading = false;

  void _signup() async {
    final name = _nameController.text.trim();
    final email = _emailController.text.trim();
    final password = _passwordController.text.trim();

    if (name.isEmpty ||
        email.isEmpty ||
        password.isEmpty ||
        _selectedProvince == null ||
        _selectedCity == null ||
        _selectedBarangay == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please fill in all details, including address')),
      );
      return;
    }

    setState(() => _isLoading = true);
    try {
      final success = await DatabaseService.instance.signUp(
        name: name,
        email: email,
        password: password,
        province: _selectedProvince!,
        city: _selectedCity!,
        barangay: _selectedBarangay!,
      );
      setState(() => _isLoading = false);

      if (success && mounted) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const MainLayout()),
          (route) => false,
        );
      }
    } catch (e) {
      setState(() => _isLoading = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Registration failed: ${e.toString().replaceAll('AuthException: ', '')}'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    // Load dynamic lists
    List<String> provinces = philippineLocations.keys.toList();
    List<String> cities = _selectedProvince != null
        ? philippineLocations[_selectedProvince]!.keys.toList()
        : [];
    List<String> barangays = (_selectedProvince != null && _selectedCity != null)
        ? philippineLocations[_selectedProvince]![_selectedCity]!
        : [];

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: isDark ? Colors.white : Colors.black),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 28.0, vertical: 16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Create an Account',
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: isDark ? const Color(0xFF6FCF97) : const Color(0xFF4A6F28),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Join the green movement today',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: isDark ? const Color(0xFF7A7A9A) : Colors.grey.shade600,
                ),
              ),
              const SizedBox(height: 36),
              // Name Input
              TextField(
                controller: _nameController,
                style: theme.textTheme.bodyLarge,
                decoration: InputDecoration(
                  labelText: 'Full Name',
                  labelStyle: TextStyle(
                    color: isDark ? const Color(0xFF7A7A9A) : Colors.grey.shade600,
                  ),
                  prefixIcon: Icon(
                    Icons.person_outline,
                    color: isDark ? const Color(0xFF6FCF97) : const Color(0xFF4A6F28),
                  ),
                  filled: true,
                  fillColor: theme.colorScheme.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(
                      color: isDark ? const Color(0xFF2E2E3E) : const Color(0xFFE8EDE0),
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(
                      color: isDark ? const Color(0xFF2E2E3E) : const Color(0xFFE8EDE0),
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(
                      color: isDark ? const Color(0xFF6FCF97) : const Color(0xFF4A6F28),
                      width: 2,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              // Email Input
              TextField(
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                style: theme.textTheme.bodyLarge,
                decoration: InputDecoration(
                  labelText: 'Email Address',
                  labelStyle: TextStyle(
                    color: isDark ? const Color(0xFF7A7A9A) : Colors.grey.shade600,
                  ),
                  prefixIcon: Icon(
                    Icons.email_outlined,
                    color: isDark ? const Color(0xFF6FCF97) : const Color(0xFF4A6F28),
                  ),
                  filled: true,
                  fillColor: theme.colorScheme.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(
                      color: isDark ? const Color(0xFF2E2E3E) : const Color(0xFFE8EDE0),
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(
                      color: isDark ? const Color(0xFF2E2E3E) : const Color(0xFFE8EDE0),
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(
                      color: isDark ? const Color(0xFF6FCF97) : const Color(0xFF4A6F28),
                      width: 2,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),

              // province dropdown
              DropdownButtonFormField<String>(
                decoration: InputDecoration(
                  labelText: 'Province',
                  labelStyle: TextStyle(
                    color: isDark ? const Color(0xFF7A7A9A) : Colors.grey.shade600,
                  ),
                  prefixIcon: Icon(
                    Icons.map_outlined,
                    color: isDark ? const Color(0xFF6FCF97) : const Color(0xFF4A6F28),
                  ),
                  filled: true,
                  fillColor: theme.colorScheme.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(
                      color: isDark ? const Color(0xFF2E2E3E) : const Color(0xFFE8EDE0),
                    ),
                  ),
                ),
                dropdownColor: theme.colorScheme.surface,
                style: theme.textTheme.bodyLarge,
                value: _selectedProvince,
                items: provinces
                    .map((p) => DropdownMenuItem(value: p, child: Text(p)))
                    .toList(),
                onChanged: (val) {
                  setState(() {
                    _selectedProvince = val;
                    _selectedCity = null;
                    _selectedBarangay = null;
                  });
                },
              ),
              const SizedBox(height: 20),

              // City dropdown
              DropdownButtonFormField<String>(
                decoration: InputDecoration(
                  labelText: 'City / Municipality',
                  labelStyle: TextStyle(
                    color: isDark ? const Color(0xFF7A7A9A) : Colors.grey.shade600,
                  ),
                  prefixIcon: Icon(
                    Icons.location_city_outlined,
                    color: isDark ? const Color(0xFF6FCF97) : const Color(0xFF4A6F28),
                  ),
                  filled: true,
                  fillColor: theme.colorScheme.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(
                      color: isDark ? const Color(0xFF2E2E3E) : const Color(0xFFE8EDE0),
                    ),
                  ),
                ),
                disabledHint: const Text('Select a Province first'),
                dropdownColor: theme.colorScheme.surface,
                style: theme.textTheme.bodyLarge,
                value: _selectedCity,
                items: cities
                    .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                    .toList(),
                onChanged: _selectedProvince == null
                    ? null
                    : (val) {
                        setState(() {
                          _selectedCity = val;
                          _selectedBarangay = null;
                        });
                      },
              ),
              const SizedBox(height: 20),

              // Barangay dropdown
              DropdownButtonFormField<String>(
                decoration: InputDecoration(
                  labelText: 'Barangay',
                  labelStyle: TextStyle(
                    color: isDark ? const Color(0xFF7A7A9A) : Colors.grey.shade600,
                  ),
                  prefixIcon: Icon(
                    Icons.home_work_outlined,
                    color: isDark ? const Color(0xFF6FCF97) : const Color(0xFF4A6F28),
                  ),
                  filled: true,
                  fillColor: theme.colorScheme.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(
                      color: isDark ? const Color(0xFF2E2E3E) : const Color(0xFFE8EDE0),
                    ),
                  ),
                ),
                disabledHint: const Text('Select a City first'),
                dropdownColor: theme.colorScheme.surface,
                style: theme.textTheme.bodyLarge,
                value: _selectedBarangay,
                items: barangays
                    .map((b) => DropdownMenuItem(value: b, child: Text(b)))
                    .toList(),
                onChanged: _selectedCity == null
                    ? null
                    : (val) {
                        setState(() {
                          _selectedBarangay = val;
                        });
                      },
              ),
              const SizedBox(height: 20),

              // Password Input
              TextField(
                controller: _passwordController,
                obscureText: true,
                style: theme.textTheme.bodyLarge,
                decoration: InputDecoration(
                  labelText: 'Password',
                  labelStyle: TextStyle(
                    color: isDark ? const Color(0xFF7A7A9A) : Colors.grey.shade600,
                  ),
                  prefixIcon: Icon(
                    Icons.lock_outline,
                    color: isDark ? const Color(0xFF6FCF97) : const Color(0xFF4A6F28),
                  ),
                  filled: true,
                  fillColor: theme.colorScheme.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(
                      color: isDark ? const Color(0xFF2E2E3E) : const Color(0xFFE8EDE0),
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(
                      color: isDark ? const Color(0xFF2E2E3E) : const Color(0xFFE8EDE0),
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(
                      color: isDark ? const Color(0xFF6FCF97) : const Color(0xFF4A6F28),
                      width: 2,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 36),
              // Submit Button
              ElevatedButton(
                onPressed: _isLoading ? null : _signup,
                style: ElevatedButton.styleFrom(
                  backgroundColor: isDark ? const Color(0xFF6FCF97) : const Color(0xFF4A6F28),
                  foregroundColor: isDark ? Colors.black : Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  elevation: 0,
                ),
                child: _isLoading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        'Sign Up',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: isDark ? Colors.black : Colors.white,
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
