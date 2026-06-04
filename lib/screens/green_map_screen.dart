import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../services/database_service.dart';

class GreenMapScreen extends StatefulWidget {
  const GreenMapScreen({super.key});

  @override
  State<GreenMapScreen> createState() => _GreenMapScreenState();
}

class _GreenMapScreenState extends State<GreenMapScreen> {
  String _selectedCategory = 'All';
  final MapController _mapController = MapController();

  final List<String> _categories = [
    'All',
    'Drop-off Points',
    'Junk Shops',
    'Haulers',
    'Compost',
  ];

  final List<Map<String, dynamic>> _locations = [
    {
      'id': '1',
      'title': 'Green Cycle Hub',
      'category': 'Drop-off Points',
      'type': 'Certified Recycler',
      'address': 'Davao City',
      'location': const LatLng(7.0706, 125.6178), // Davao Coordinates
      'details':
          'Industrial scale recycling facility. Accepts plastics and cardboard.',
      'status': 'Open',
      'distance': 1.2,
      'requirements': 'Strictly clear PET plastics and clean cardboard only.',
    },
    {
      'id': '2',
      'title': 'Brgy. San Antonio MRF',
      'category': 'Drop-off Points',
      'type': 'Community MRF',
      'address': 'Brgy. San Antonio, Davao',
      'location': const LatLng(7.0790, 125.6200),
      'details': 'Local barangay material recovery facility.',
      'status': 'Full',
      'distance': 2.5,
      'requirements': 'Accepts mixed plastics and glass.',
    },
    {
      'id': '3',
      'title': 'Taft Scrap Buyers',
      'category': 'Junk Shops',
      'type': 'Certified Recycler',
      'address': 'Taft Ave, Davao',
      'location': const LatLng(7.0650, 125.6100),
      'details': 'Buys scrap metal and electronics.',
      'status': 'Closed',
      'distance': 5.0,
      'requirements': 'Heavy metals, wires, and old appliances.',
    },
  ];

  LatLng _getLatLngForLocationText(String locationText) {
    final cleanText = locationText.toLowerCase();
    if (cleanText.contains('buhangin')) {
      return const LatLng(7.0790, 125.6200);
    } else if (cleanText.contains('toril')) {
      return const LatLng(7.0167, 125.5000);
    } else if (cleanText.contains('lanang')) {
      return const LatLng(7.0980, 125.6320);
    } else if (cleanText.contains('matina')) {
      return const LatLng(7.0500, 125.5900);
    } else if (cleanText.contains('quezon')) {
      return const LatLng(7.0650, 125.6100);
    }
    
    // Fallback: slight randomized offset around Davao City center
    final randomOffset = (locationText.hashCode % 100) / 5000.0 - 0.01;
    return LatLng(7.0706 + randomOffset, 125.6178 + randomOffset);
  }

  List<Map<String, dynamic>> get _filteredLocations {
    final dbHaulers = DatabaseService.instance.haulers;
    final mappedHaulers = dbHaulers.map((hauler) {
      final name = hauler['name'] as String;
      final locationText = hauler['location'] as String;
      return {
        'id': 'hauler_${name}_$locationText',
        'title': name,
        'category': 'Haulers',
        'type': hauler['tag'] as String,
        'address': locationText,
        'location': _getLatLngForLocationText(locationText),
        'details': hauler['purpose'] as String,
        'status': 'Open',
        'distance': ((name.length + locationText.length) % 5) + 0.8,
        'requirements': hauler['status'] as String,
      };
    }).toList();

    final allLocations = [..._locations, ...mappedHaulers];

    if (_selectedCategory == 'All') return allLocations;
    return allLocations
        .where((loc) => loc['category'] == _selectedCategory)
        .toList();
  }

  Color _getStatusColor(String status) {
    switch (status) {
      case 'Open':
        return const Color(0xFF6FCF97);
      case 'Closed':
        return Colors.red;
      case 'Full':
        return const Color(0xFFEDD34E);
      default:
        return Colors.grey;
    }
  }

  void _showLocationDetails(Map<String, dynamic> location) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border.all(
              color: isDark ? const Color(0xFF2B343B) : const Color(0xFFE8EDE0),
            ),
          ),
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
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withOpacity(0.1),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      location['category'] == 'Haulers'
                          ? PhosphorIconsRegular.users
                          : PhosphorIconsRegular.leaf,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          location['title'],
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontSize: 18,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: _getStatusColor(
                                  location['status'],
                                ).withOpacity(0.15),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                location['status'],
                                style: TextStyle(
                                  color: _getStatusColor(location['status']),
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  fontFamily: 'DM Sans',
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${location['distance']} km away • ${location['type']}',
                              style: TextStyle(
                                color: theme.colorScheme.primary,
                                fontSize: 13,
                                fontFamily: 'DM Sans',
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    PhosphorIconsRegular.mapPin,
                    color: theme.colorScheme.onSurface,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      location['address'],
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    PhosphorIconsRegular.warningCircle,
                    color: theme.colorScheme.onSurface,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Requirements:',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            fontFamily: 'DM Sans',
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          location['requirements'],
                          style: theme.textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    PhosphorIconsRegular.info,
                    color: theme.colorScheme.onSurface,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      location['details'],
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 32),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(context),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: theme.colorScheme.primary,
                    foregroundColor: isDark ? Colors.black : Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    elevation: 0,
                  ),
                  child: const Text(
                    'Get Directions',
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
        );
      },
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

    return ListenableBuilder(
      listenable: DatabaseService.instance,
      builder: (context, _) {
        final locations = _filteredLocations;
        return Scaffold(
          body: Stack(
            children: [
              // Full Screen Map
              FlutterMap(
                mapController: _mapController,
                options: MapOptions(
                  initialCenter: const LatLng(7.0706, 125.6178), // Davao City
                  initialZoom: 13.0,
                ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.ecokita.app',
                tileBuilder: (context, tileWidget, tile) {
                  return ColorFiltered(
                    colorFilter: ColorFilter.mode(
                      primaryColor.withOpacity(isDark ? 0.4 : 0.25),
                      BlendMode.srcATop,
                    ),
                    child: tileWidget,
                  );
                },
              ),
              MarkerLayer(
                markers: locations.map((loc) {
                  return Marker(
                    point: loc['location'] as LatLng,
                    width: 48,
                    height: 48,
                    child: GestureDetector(
                      onTap: () {
                        _showLocationDetails(loc);
                        _mapController.move(loc['location'] as LatLng, 14.0);
                      },
                      child: Container(
                        decoration: BoxDecoration(
                          color: primaryColor,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2.5),
                          boxShadow: const [
                            BoxShadow(
                              color: Colors.black26,
                              blurRadius: 6,
                              offset: Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Icon(
                          loc['category'] == 'Haulers'
                              ? PhosphorIconsRegular.users
                              : PhosphorIconsRegular.leaf,
                          color: isDark ? Colors.black : Colors.white,
                          size: 22,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),

          // Floating Top Elements
          SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Search Bar
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                  child: Container(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surface,
                      borderRadius: BorderRadius.circular(100),
                      border: Border.all(color: borderColor),
                      boxShadow: [
                        BoxShadow(
                          color: isDark
                              ? Colors.black.withOpacity(0.3)
                              : const Color(0x1A728A4E),
                          blurRadius: 20,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: TextField(
                      style: theme.textTheme.bodyLarge,
                      decoration: InputDecoration(
                        hintText: 'Search map...',
                        hintStyle: TextStyle(
                          color: isDark ? const Color(0xFF8A9A86) : Colors.grey,
                          fontSize: 15,
                          fontFamily: 'DM Sans',
                        ),
                        prefixIcon: Icon(
                          PhosphorIconsRegular.magnifyingGlass,
                          color: theme.colorScheme.onSurface,
                        ),
                        suffixIcon: Icon(
                          PhosphorIconsRegular.slidersHorizontal,
                          color: primaryColor,
                        ),
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 16,
                        ),
                      ),
                    ),
                  ),
                ),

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
                          onTap: () =>
                              setState(() => _selectedCategory = category),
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
                              boxShadow: isSelected
                                  ? [
                                      BoxShadow(
                                        color: primaryColor.withOpacity(0.25),
                                        blurRadius: 10,
                                        offset: const Offset(0, 4),
                                      ),
                                    ]
                                  : null,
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
              ],
            ),
          ),

          // Horizontal Peek List
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              height: 190,
              padding: const EdgeInsets.only(bottom: 12),
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: locations.length,
                itemBuilder: (context, index) {
                  final loc = locations[index];
                  return GestureDetector(
                    onTap: () {
                      _mapController.move(loc['location'] as LatLng, 15.0);
                      _showLocationDetails(loc);
                    },
                    child: Container(
                      width: 270,
                      margin: const EdgeInsets.only(
                        right: 16,
                        bottom: 16,
                        top: 8,
                      ),
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surface,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: borderColor),
                        boxShadow: [
                          BoxShadow(
                            color: isDark
                                ? Colors.black.withOpacity(0.3)
                                : const Color(0x1A728A4E),
                            blurRadius: 16,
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
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: primaryColor.withOpacity(0.15),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  loc['category'] == 'Haulers'
                                      ? PhosphorIconsRegular.users
                                      : PhosphorIconsRegular.leaf,
                                  color: primaryColor,
                                  size: 22,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      loc['title'],
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                            fontSize: 15,
                                            fontWeight: FontWeight.bold,
                                          ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${loc['type']} • ${loc['distance']}km',
                                      style: TextStyle(
                                        color: isDark
                                            ? const Color(0xFF8A9A86)
                                            : Colors.grey,
                                        fontFamily: 'DM Sans',
                                        fontSize: 12,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const Spacer(),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: _getStatusColor(
                                    loc['status'],
                                  ).withOpacity(0.15),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  loc['status'],
                                  style: TextStyle(
                                    color: _getStatusColor(loc['status']),
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    fontFamily: 'DM Sans',
                                  ),
                                ),
                              ),
                              Icon(
                                PhosphorIconsRegular.caretRight,
                                size: 18,
                                color: theme.colorScheme.onSurface,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  },
);
  }
}
