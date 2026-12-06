import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import '../media_tools/media_tools_screen.dart';
import '../location/location_screen.dart';
import '../scanner/scanner_screen.dart';
import '../security/security_screen.dart';
import '../utilities/utilities_screen.dart';

class ScannerMediaHubPage extends StatelessWidget {
  const ScannerMediaHubPage({super.key});

  @override
  Widget build(BuildContext context) {
    return _HubCardsLayout(
      badgeText: 'Vision & Media',
      headerTitle: 'MEDIA',
      cards: [
        _HubCardData(
          title: 'Scanner',
          subtitle: 'QR, Barcode, OCR',
          icon: Icons.qr_code_scanner,
          bgColor: AppColors.scannerBg,
          accentColor: AppColors.scannerAccent,
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const ScannerScreen()),
          ),
        ),
        _HubCardData(
          title: 'Media Tools',
          subtitle: 'Image, Video, Audio',
          icon: Icons.photo_library,
          bgColor: AppColors.mediaBg,
          accentColor: AppColors.mediaAccent,
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const MediaToolsScreen()),
          ),
        ),
      ],
    );
  }
}

class UtilitiesSecurityHubPage extends StatelessWidget {
  const UtilitiesSecurityHubPage({super.key});

  @override
  Widget build(BuildContext context) {
    return _HubCardsLayout(
      badgeText: 'Utils & Security',
      headerTitle: 'SECURITY',
      cards: [
        _HubCardData(
          title: 'Utilities',
          subtitle: 'Calculator, Timer, Converter',
          icon: Icons.calculate,
          bgColor: AppColors.utilBg,
          accentColor: AppColors.utilAccent,
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const UtilitiesScreen()),
          ),
        ),
        _HubCardData(
          title: 'Security',
          subtitle: 'Biometrics, Permissions',
          icon: Icons.verified_user,
          bgColor: AppColors.securityBg,
          accentColor: AppColors.securityAccent,
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const SecurityScreen()),
          ),
        ),
        _HubCardData(
          title: 'Location',
          subtitle: 'GPS, Coordinates, Maps',
          icon: Icons.location_on,
          bgColor: const Color(0xFF0B2926),
          accentColor: Colors.tealAccent,
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const LocationScreen()),
          ),
        ),
      ],
    );
  }
}

class _HubCardData {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color bgColor;
  final Color accentColor;
  final VoidCallback onTap;

  const _HubCardData({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.bgColor,
    required this.accentColor,
    required this.onTap,
  });
}

class _HubCardsLayout extends StatelessWidget {
  final String badgeText;
  final String headerTitle;
  final List<_HubCardData> cards;

  const _HubCardsLayout({
    required this.badgeText,
    required this.headerTitle,
    required this.cards,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.background,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 14.0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFF063321),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: const Color(0xFF10B981).withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    badgeText,
                    style: const TextStyle(
                      color: Color(0xFF10B981),
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  headerTitle,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    letterSpacing: 2,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: GridView.count(
              crossAxisCount: 2,
              childAspectRatio: 1.25,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 140),
              children: cards.map((c) => _buildCard(c)).toList(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCard(_HubCardData card) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: card.onTap,
          borderRadius: BorderRadius.circular(20),
          splashColor: card.accentColor.withValues(alpha: 0.15),
          highlightColor: card.accentColor.withValues(alpha: 0.08),
          child: Ink(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  card.bgColor,
                  Color.lerp(card.bgColor, Colors.black, 0.35) ?? card.bgColor,
                ],
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: card.accentColor.withValues(alpha: 0.28),
                width: 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.3),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: card.accentColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: card.accentColor.withValues(alpha: 0.25),
                          width: 1,
                        ),
                      ),
                      child: Icon(card.icon, color: card.accentColor, size: 20),
                    ),
                    Icon(
                      Icons.arrow_forward_ios_rounded,
                      color: card.accentColor.withValues(alpha: 0.4),
                      size: 12,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      card.title,
                      textAlign: TextAlign.left,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.2,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      card.subtitle,
                      textAlign: TextAlign.left,
                      style: const TextStyle(
                        color: Color(0xFF9CA3AF),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w400,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
