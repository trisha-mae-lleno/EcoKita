import 'package:flutter/material.dart';

class HaulerDirectoryScreen extends StatelessWidget {
  const HaulerDirectoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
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
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Available Haulers',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: const Color(0xFF003314),
                      ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Connect with people willing to pick up your recyclables',
                  style: TextStyle(
                    color: Colors.black54,
                    fontSize: 14,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          const _HaulerCard(
            name: 'Marie Santos',
            location: 'Quezon City',
            willingToPickup: 'Plastic bottles',
            purpose: 'School project',
            rating: '4.8',
            status: 'Available',
            isAvailable: true,
          ),
          const SizedBox(height: 16),
          const _HaulerCard(
            name: 'Juan Dela Cruz',
            location: 'Manila',
            willingToPickup: 'Paper, Cardboard',
            purpose: 'Community recycling',
            rating: '4.9',
            status: 'Available',
            isAvailable: true,
          ),
          const SizedBox(height: 16),
          const _HaulerCard(
            name: 'Ana Reyes',
            location: 'Makati',
            willingToPickup: 'E-Waste',
            purpose: 'Personal use',
            rating: '4.7',
            status: 'Busy',
            isAvailable: false,
          ),
        ],
      ),
    );
  }
}

class _HaulerCard extends StatelessWidget {
  final String name;
  final String location;
  final String willingToPickup;
  final String purpose;
  final String rating;
  final String status;
  final bool isAvailable;

  const _HaulerCard({
    required this.name,
    required this.location,
    required this.willingToPickup,
    required this.purpose,
    required this.rating,
    required this.status,
    required this.isAvailable,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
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
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                backgroundColor: const Color(0xFFE8F5E9),
                radius: 24,
                child: const Icon(Icons.person_outline, color: Color(0xFF00A859), size: 28),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Color(0xFF003314)),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      location,
                      style: const TextStyle(color: Colors.grey, fontSize: 12),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: isAvailable ? const Color(0xFFE8F5E9) : Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  status,
                  style: TextStyle(
                    color: isAvailable ? const Color(0xFF00A859) : Colors.grey,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.only(left: 64),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Willing to pickup: ', style: TextStyle(color: Colors.black54, fontSize: 12)),
                    Expanded(
                      child: Text(willingToPickup, style: const TextStyle(color: Color(0xFF008080), fontSize: 12, fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Purpose: ', style: TextStyle(color: Colors.black54, fontSize: 12)),
                    Expanded(
                      child: Text(purpose, style: const TextStyle(color: Color(0xFF003314), fontSize: 12)),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Icon(Icons.star, color: Colors.amber, size: 16),
                    const SizedBox(width: 4),
                    Text(rating, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF003314))),
                  ],
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () {},
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF00A859),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      elevation: 0,
                    ),
                    child: const Text('Contact Hauler', style: TextStyle(fontWeight: FontWeight.bold)),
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
