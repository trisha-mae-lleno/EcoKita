import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'schedule_pickup_screen.dart';
import '../widgets/ecokita_logo.dart';
import '../services/database_service.dart';

class HomeScreen extends StatefulWidget {
  final Function(int)? onSwitchTab;
  const HomeScreen({super.key, this.onSwitchTab});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return ListenableBuilder(
      listenable: DatabaseService.instance,
      builder: (context, _) {
        final db = DatabaseService.instance;
        final history = db.scanHistory;
        final total = history.length;

        // Calculate composition ratios dynamically
        int recyclable = 0;
        int organic = 0;
        int hazardous = 0;
        int landfill = 0;

        for (final item in history) {
          final cat = item['category'] as String;
          if (cat == 'Recyclable') {
            recyclable++;
          } else if (cat == 'Organic') {
            organic++;
          } else if (cat == 'Hazardous') {
            hazardous++;
          } else if (cat == 'Landfill') {
            landfill++;
          }
        }

        // Determine dominant category dynamically
        final catCounts = {
          'Recyclable': recyclable,
          'Organic': organic,
          'Hazardous': hazardous,
          'Landfill': landfill,
        };
        final dominantEntry = catCounts.entries.reduce(
          (a, b) => a.value >= b.value ? a : b,
        );

        // Defaults if no scans yet
        int recFlex = total > 0 ? ((recyclable / total) * 100).round() : 50;
        int orgFlex = total > 0 ? ((organic / total) * 100).round() : 33;
        int hazFlex = total > 0 ? ((hazardous / total) * 100).round() : 17;
        int lndFlex = total > 0 ? ((landfill / total) * 100).round() : 0;

        // Ensure at least some flex is set if all are 0
        if (total > 0 &&
            recFlex == 0 &&
            orgFlex == 0 &&
            hazFlex == 0 &&
            lndFlex == 0) {
          recFlex = 100;
        }

        return SingleChildScrollView(
          padding: const EdgeInsets.only(
            left: 20,
            right: 20,
            top: 60,
            bottom: 24,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top Bar
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      const EcoKitaLogo(size: 38),
                      const SizedBox(width: 10),
                      Text(
                        'EcoKita',
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          fontSize: 22,
                        ),
                      ),
                    ],
                  ),
                  GestureDetector(
                    onTap: () {
                      widget.onSwitchTab?.call(4); // Switch to Profile
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEDD34E),
                        borderRadius: BorderRadius.circular(100),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x2B000000),
                            blurRadius: 10,
                            offset: Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            PhosphorIconsRegular.leaf,
                            size: 16,
                            color: Color(0xFF1A1A1A),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '${db.ecoPoints} pts',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontSize: 13,
                              color: const Color(0xFF1A1A1A),
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 28),

              // Greeting Card
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: isDark
                        ? [const Color(0xFF2D6A4F), const Color(0xFF1B4332)]
                        : [const Color(0xFF728A4E), const Color(0xFF5A6D3E)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: isDark
                          ? Colors.black.withValues(alpha: 0.3)
                          : const Color(0x1F728A4E),
                      blurRadius: 20,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Hello, ${db.userName.split(' ')[0]} 👋',
                            style: theme.textTheme.headlineMedium?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 24,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            total > 0
                                ? 'You have logged $total waste items! 🌟'
                                : 'Start classifying waste and earn points! 🌱',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.8),
                              fontSize: 15,
                              fontFamily: 'DM Sans',
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        shape: BoxShape.circle,
                      ),
                      child: const Center(
                        child: Text('🎓', style: TextStyle(fontSize: 26)),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 32),

              // Quick Actions Section
              Text(
                'Quick Actions',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _QuickActionCard(
                      title: 'Pickup',
                      subtitle: 'Get your garbage\npicked up',
                      icon: PhosphorIconsRegular.truck,
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const SchedulePickupScreen(),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: _QuickActionCard(
                      title: 'Haulers',
                      subtitle: 'Be a hauler or\ncontact one',
                      icon: PhosphorIconsRegular.handshake,
                      onTap: () {
                        widget.onSwitchTab?.call(3);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 32),

              // Green Initiatives Section
              Text(
                'Green Initiatives',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 280,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  clipBehavior: Clip.none,
                  children: const [
                    _InitiativeCard(
                      imagePath: 'assets/images/tanim.png',
                      title: 'TANIM',
                      description:
                          'Tree Planting Association based in Davao. Plant 1 tree for every 100 points donated.',
                      fullDetails:
                          'TANIM partners with upland barangays in Davao to restore native forest cover. Every 100 EcoPoints sponsors 1 native tree sapling planted, geotagged, and maintained for a year.',
                      partner: 'TANIM Association Davao',
                      location: 'Marilog District, Davao City',
                      pointsCost: 100,
                      impactLabel: 'Plants 1 native tree sapling',
                      iconEmoji: '🌳',
                    ),
                    SizedBox(width: 16),
                    _InitiativeCard(
                      imagePath: 'assets/images/baybayin.png',
                      title: 'Baybayin Coastal',
                      description:
                          'Beach cleanup drive, Davao Gulf. 50 pts = 1 cleanup kit sponsored.',
                      fullDetails:
                          'Baybayin Coastal organizes monthly shoreline cleanups along the Davao Gulf to keep plastics out of marine habitats. Sponsoring a kit provides gloves, tongs, and sorting sacks for volunteers.',
                      partner: 'Baybayin Coastal Volunteers',
                      location: 'Times Beach & Davao Gulf',
                      pointsCost: 50,
                      impactLabel: 'Sponsors 1 volunteer cleanup kit',
                      iconEmoji: '🌊',
                    ),
                    SizedBox(width: 16),
                    _InitiativeCard(
                      imagePath: 'assets/images/green_classroom.png',
                      title: 'GreenClassroom PH',
                      description:
                          'Donate school supplies made from recycled materials. 200 pts = 1 kit.',
                      fullDetails:
                          'GreenClassroom PH upcycles clean plastics and paper into durable notebooks, rulers, and eco-desk kits distributed to public elementary schools across Mindanao.',
                      partner: 'GreenClassroom PH',
                      location: 'Davao City Public Schools',
                      pointsCost: 200,
                      impactLabel: 'Provides 1 upcycled school kit',
                      iconEmoji: '🎒',
                    ),
                    SizedBox(width: 16),
                    _InitiativeCard(
                      imagePath: 'assets/images/urban_harvest.png',
                      title: 'Urban Harvest Davao',
                      description:
                          'Community composting program. 75 pts = 1 compost bin seeding.',
                      fullDetails:
                          'Urban Harvest Davao turns neighborhood kitchen scraps into nutrient-rich compost for community vegetable gardens. Your points help seed a barangay compost bin with starter culture.',
                      partner: 'Urban Harvest Collective',
                      location: 'Talomo & Buhangin Barangays',
                      pointsCost: 75,
                      impactLabel: 'Seeds 1 community compost bin',
                      iconEmoji: '🌱',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 32),

              // EcoSort Descriptive Statistics Card
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'EcoSort Descriptive Stats',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      fontSize: 18,
                    ),
                  ),
                  GestureDetector(
                    onTap: () =>
                        widget.onSwitchTab?.call(2), // Switch to EcoSort
                    child: Text(
                      'View Details',
                      style: TextStyle(
                        color: isDark
                            ? const Color(0xFF6FCF97)
                            : const Color(0xFF4A6F28),
                        fontFamily: 'DM Sans',
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surface,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: isDark
                        ? const Color(0xFF2E2E3E)
                        : const Color(0xFFE8EDE0),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: isDark
                          ? Colors.black.withValues(alpha: 0.2)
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
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF6FCF97).withValues(alpha: 0.1)
                                : const Color(0xFF4A6F28).withValues(alpha: 0.1),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            PhosphorIconsRegular.chartBar,
                            color: isDark
                                ? const Color(0xFF6FCF97)
                                : const Color(0xFF4A6F28),
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Household Segregation Ratio',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                              ),
                              Text(
                                total > 0
                                    ? 'Based on $total real scan items'
                                    : 'Awaiting your EcoSort scan inputs',
                                style: TextStyle(
                                  fontFamily: 'DM Sans',
                                  fontSize: 12,
                                  color: isDark
                                      ? const Color(0xFF7A7A9A)
                                      : Colors.grey,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    // Horizontal ratio bar
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox(
                        height: 14,
                        child: Row(
                          children: [
                            if (recFlex > 0)
                              Expanded(
                                flex: recFlex,
                                child: Container(
                                  color: const Color(0xFF6FCF97),
                                ),
                              ),
                            if (orgFlex > 0)
                              Expanded(
                                flex: orgFlex,
                                child: Container(
                                  color: const Color(0xFFEDD34E),
                                ),
                              ),
                            if (hazFlex > 0)
                              Expanded(
                                flex: hazFlex,
                                child: Container(
                                  color: const Color(0xFFFF6B6B),
                                ),
                              ),
                            if (lndFlex > 0)
                              Expanded(
                                flex: lndFlex,
                                child: Container(
                                  color: const Color(0xFF90A4AE),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    // Legends
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        _buildMiniLegend(
                          const Color(0xFF6FCF97),
                          'Recycle ($recFlex%)',
                        ),
                        _buildMiniLegend(
                          const Color(0xFFEDD34E),
                          'Organic ($orgFlex%)',
                        ),
                        _buildMiniLegend(
                          const Color(0xFFFF6B6B),
                          'Hazard ($hazFlex%)',
                        ),
                        if (lndFlex > 0)
                          _buildMiniLegend(
                            const Color(0xFF90A4AE),
                            'Landfill ($lndFlex%)',
                          ),
                      ],
                    ),
                    const Divider(height: 32, color: Color(0xFFE8EDE0)),
                    Row(
                      children: [
                        const Icon(
                          PhosphorIconsRegular.lightbulb,
                          color: Color(0xFF8A760E),
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            total > 0
                                ? 'Dynamic Segregation insight: ${dominantEntry.key} waste makes up the highest share (${((dominantEntry.value / total) * 100).round()}%) of your logged items.'
                                : 'Start scanning waste items with EcoSort to see personalized household segregation insights.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: isDark
                                  ? const Color(0xFF7A7A9A)
                                  : Colors.grey.shade700,
                              height: 1.4,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMiniLegend(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Text(
          label,
          style: const TextStyle(
            fontFamily: 'DM Sans',
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }
}

class _QuickActionCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;

  const _QuickActionCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isDark ? const Color(0xFF2E2E3E) : const Color(0xFFE8EDE0),
          ),
          boxShadow: [
            BoxShadow(
              color: isDark
                  ? Colors.black.withValues(alpha: 0.2)
                  : const Color(0x1F728A4E),
              blurRadius: 20,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF6FCF97).withValues(alpha: 0.1)
                    : const Color(0xFF4A6F28).withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                color: isDark
                    ? const Color(0xFF6FCF97)
                    : const Color(0xFF4A6F28),
                size: 24,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
                fontSize: 17,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: isDark
                    ? const Color(0xFF7A7A9A)
                    : const Color(0xFF1A1A1A),
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InitiativeCard extends StatelessWidget {
  final String imagePath;
  final String title;
  final String description;
  final String fullDetails;
  final String partner;
  final String location;
  final int pointsCost;
  final String impactLabel;
  final String iconEmoji;

  const _InitiativeCard({
    required this.imagePath,
    required this.title,
    required this.description,
    required this.fullDetails,
    required this.partner,
    required this.location,
    required this.pointsCost,
    required this.impactLabel,
    required this.iconEmoji,
  });

  void _showInitiativeSheet(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final primaryColor = theme.colorScheme.primary;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return ListenableBuilder(
          listenable: DatabaseService.instance,
          builder: (context, _) {
            final db = DatabaseService.instance;
            final canAfford = db.ecoPoints >= pointsCost;

            return Container(
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: 180,
                    width: double.infinity,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Image.asset(imagePath, fit: BoxFit.cover),
                        Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.black.withValues(alpha: 0.1),
                                Colors.black.withValues(alpha: 0.75),
                              ],
                            ),
                          ),
                        ),
                        Positioned(
                          top: 12,
                          right: 12,
                          child: IconButton(
                            onPressed: () => Navigator.pop(sheetContext),
                            icon: const Icon(Icons.close, color: Colors.white),
                            style: IconButton.styleFrom(
                              backgroundColor: Colors.black.withValues(alpha: 0.4),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 20,
                          bottom: 16,
                          right: 20,
                          child: Row(
                            children: [
                              Text(iconEmoji, style: const TextStyle(fontSize: 28)),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  title,
                                  style: theme.textTheme.headlineSmall?.copyWith(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(PhosphorIconsRegular.handshake, size: 16, color: primaryColor),
                            const SizedBox(width: 6),
                            Text(
                              partner,
                              style: TextStyle(
                                fontFamily: 'DM Sans',
                                fontWeight: FontWeight.bold,
                                color: primaryColor,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Icon(PhosphorIconsRegular.mapPin, size: 16, color: Colors.grey),
                            const SizedBox(width: 6),
                            Text(
                              location,
                              style: theme.textTheme.bodySmall?.copyWith(fontSize: 13),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Text(
                          fullDetails,
                          style: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
                        ),
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: primaryColor.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            children: [
                              Icon(PhosphorIconsRegular.leaf, color: primaryColor, size: 20),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  '$impactLabel  •  $pointsCost EcoPoints',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: theme.colorScheme.onSurface,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            onPressed: canAfford
                                ? () async {
                                    final ok = await db.redeemPoints(
                                      title: '$title Sponsorship',
                                      partner: partner,
                                      cost: pointsCost,
                                      category: 'Donation',
                                    );
                                    if (!context.mounted) return;
                                    Navigator.pop(sheetContext);
                                    if (ok) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            'Thank you! Donated $pointsCost EcoPoints to $title.',
                                          ),
                                          backgroundColor: primaryColor,
                                          behavior: SnackBarBehavior.floating,
                                        ),
                                      );
                                    }
                                  }
                                : null,
                            icon: Icon(
                              canAfford ? PhosphorIconsRegular.heart : PhosphorIconsRegular.lock,
                              size: 18,
                            ),
                            label: Text(
                              canAfford
                                  ? 'Sponsor with $pointsCost EcoPoints'
                                  : 'Need ${pointsCost - db.ecoPoints} more EcoPoints (You have ${db.ecoPoints})',
                              style: const TextStyle(
                                fontFamily: 'Sora',
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: primaryColor,
                              foregroundColor: isDark ? Colors.black : Colors.white,
                              disabledBackgroundColor: Colors.grey.withValues(alpha: 0.2),
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                              elevation: 0,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      width: 280,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        image: DecorationImage(image: AssetImage(imagePath), fit: BoxFit.cover),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1F728A4E),
            blurRadius: 20,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.transparent,
              const Color(0xFF1A1A1A).withValues(alpha: 0.85),
            ],
            stops: const [0.3, 1.0],
          ),
        ),
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.2),
                shape: BoxShape.circle,
              ),
              child: Text(iconEmoji, style: const TextStyle(fontSize: 16)),
            ),
            const SizedBox(height: 12),
            Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 18,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontFamily: 'DM Sans',
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => _showInitiativeSheet(context),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFEDD34E),
                foregroundColor: const Color(0xFF1A1A1A),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(100),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 10,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: const [
                  Text(
                    'Learn More',
                    style: TextStyle(
                      fontFamily: 'DM Sans',
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                  SizedBox(width: 6),
                  Icon(PhosphorIconsRegular.arrowRight, size: 16),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
