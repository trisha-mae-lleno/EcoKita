import 'package:flutter/material.dart';

class GreenMapScreen extends StatelessWidget {
  const GreenMapScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 400,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  const Color(0xFFE8F0FE), // Light blue top left
                  const Color(0xFFE8F5E9), // Light green bottom right
                ],
              ),
              borderRadius: BorderRadius.circular(24),
            ),
            child: Stack(
              children: [
                // Markers
                const Positioned(
                  top: 80,
                  left: 100,
                  child: _MapMarker(icon: Icons.location_on, color: Color(0xFF00A859)),
                ),
                const Positioned(
                  top: 150,
                  left: 180,
                  child: _MapPinWithIcon(icon: Icons.account_circle, color: Color(0xFF2196F3)),
                ),
                const Positioned(
                  top: 140,
                  left: 230,
                  child: _MapMarker(icon: Icons.eco, color: Color(0xFF00A859)),
                ),
                
                // Map Labels
                Positioned(
                  top: 190,
                  left: 0,
                  right: 0,
                  child: Column(
                    children: [
                      const Text(
                        'Interactive Map',
                        style: TextStyle(
                          color: Color(0xFF003314),
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Showing eco-locations near you',
                        style: TextStyle(
                          color: Colors.black.withOpacity(0.6),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),

                // Legend Card at Bottom
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.only(
                        bottomLeft: Radius.circular(24),
                        bottomRight: Radius.circular(24),
                        topLeft: Radius.circular(16),
                        topRight: Radius.circular(16),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: const [
                        _LegendItem(color: Color(0xFF00A859), label: 'Recycling\nCenters'),
                        _LegendItem(color: Color(0xFF00A859), label: 'TANIM\nLocations'),
                        _LegendItem(color: Color(0xFF2196F3), label: 'Haulers'),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Text(
            'Nearby Locations',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: const Color(0xFF003314),
                ),
          ),
          const SizedBox(height: 16),
          const _LocationCard(
            title: 'Recycling Center - Makati',
            subtitle: 'Recycling Center',
            iconColor: Color(0xFFE8F5E9),
            icon: Icons.location_on_outlined,
          ),
          const SizedBox(height: 12),
          const _LocationCard(
            title: 'TANIM Office - QC',
            subtitle: 'TANIM Location',
            iconColor: Color(0xFFE8F5E9),
            icon: Icons.eco_outlined,
          ),
        ],
      ),
    );
  }
}

class _MapMarker extends StatelessWidget {
  final IconData icon;
  final Color color;

  const _MapMarker({required this.icon, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: color.withOpacity(0.4),
            blurRadius: 8,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Icon(icon, color: Colors.white, size: 16),
    );
  }
}

class _MapPinWithIcon extends StatelessWidget {
  final IconData icon;
  final Color color;

  const _MapPinWithIcon({required this.icon, required this.color});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Icon(Icons.location_on, color: color, size: 48),
        Transform.translate(
          offset: const Offset(0, -32),
          child: Icon(icon, color: Colors.white, size: 16),
        ),
      ],
    );
  }
}

class _LegendItem extends StatelessWidget {
  final Color color;
  final String label;

  const _LegendItem({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: Color(0xFF003314)),
        ),
      ],
    );
  }
}

class _LocationCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final Color iconColor;
  final IconData icon;

  const _LocationCard({
    required this.title,
    required this.subtitle,
    required this.iconColor,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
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
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: iconColor,
            radius: 24,
            child: Icon(icon, color: const Color(0xFF00A859)),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: Color(0xFF003314),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: Colors.grey,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: Colors.grey),
        ],
      ),
    );
  }
}
