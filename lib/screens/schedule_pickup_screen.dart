import 'package:flutter/material.dart';

class SchedulePickupScreen extends StatelessWidget {
  const SchedulePickupScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFFF8A00), Color(0xFFE65100)],
              ),
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFFFF8A00).withOpacity(0.3),
                  blurRadius: 12,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: const [
                    Icon(Icons.local_shipping, color: Colors.white, size: 32),
                    SizedBox(width: 12),
                    Text(
                      'Request Pickup',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'Schedule a collection for your recyclables',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 32),
          Text(
            'Select Service Type',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: const Color(0xFF003314),
                ),
          ),
          const SizedBox(height: 16),
          Row(
            children: const [
              Expanded(
                child: _ServiceTypeCard(
                  icon: Icons.person_outline,
                  title: 'Community Hauler',
                  subtitle: 'Free pickup',
                  iconColor: Color(0xFF00A859),
                ),
              ),
              SizedBox(width: 16),
              Expanded(
                child: _ServiceTypeCard(
                  icon: Icons.local_shipping_outlined,
                  title: 'Recycling Center',
                  subtitle: 'Earn more points',
                  iconColor: Color(0xFF2196F3),
                ),
              ),
            ],
          ),
          const SizedBox(height: 32),
          Text(
            'What are you recycling?',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: const Color(0xFF003314),
                ),
          ),
          const SizedBox(height: 16),
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 2,
            mainAxisSpacing: 16,
            crossAxisSpacing: 16,
            childAspectRatio: 1.5,
            children: const [
              _RecycleCategoryCard(title: 'Plastic Bottles', icon: Icons.water_drop, color: Colors.blue),
              _RecycleCategoryCard(title: 'Paper & Cardboard', icon: Icons.description, color: Colors.brown),
              _RecycleCategoryCard(title: 'Glass Bottles', icon: Icons.liquor, color: Colors.green),
              _RecycleCategoryCard(title: 'Metal Cans', icon: Icons.delete, color: Colors.red),
              _RecycleCategoryCard(title: 'E-Waste', icon: Icons.phone_iphone, color: Colors.purple),
              _RecycleCategoryCard(title: 'Textiles', icon: Icons.checkroom, color: Colors.teal),
            ],
          ),
        ],
      ),
    );
  }
}

class _ServiceTypeCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color iconColor;

  const _ServiceTypeCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Icon(icon, size: 32, color: iconColor),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 14,
              color: Color(0xFF003314),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12,
              color: Colors.grey,
            ),
          ),
        ],
      ),
    );
  }
}

class _RecycleCategoryCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color color;

  const _RecycleCategoryCard({
    required this.title,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 36, color: color),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: Color(0xFF003314),
            ),
          ),
        ],
      ),
    );
  }
}
