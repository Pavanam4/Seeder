import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class PrivacyPolicyScreen extends StatefulWidget {
  final int initialTab;

  const PrivacyPolicyScreen({
    super.key,
    this.initialTab = 0,
  });

  @override
  State<PrivacyPolicyScreen> createState() => _PrivacyPolicyScreenState();
}

class _PrivacyPolicyScreenState extends State<PrivacyPolicyScreen> {
  static const Color _bgDark = Color(0xFF0B0B0D);
  static const Color _sheetBg = Color(0xFF19191B);
  static const Color _accentYellow = Color(0xFFFBBF24);

  late int _selectedTab = widget.initialTab.clamp(0, 1);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bgDark,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Minimal Header
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 18, 14),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20, color: Colors.white),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 4),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Privacy & Legal',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                            color: Colors.white,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Last updated December 2026',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.white54,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Segmented Pill Switcher (Privacy Policy / Terms of Use)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: const Color(0xFF18181C),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
                ),
                child: Row(
                  children: [
                    _buildTabButton(0, 'Privacy Policy'),
                    _buildTabButton(1, 'Terms of Use'),
                  ],
                ),
              ),
            ),

            // Dark Sheet Content
            Expanded(
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: _sheetBg,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                  border: Border(
                    top: BorderSide(color: Colors.white.withValues(alpha: 0.06), width: 0.8),
                  ),
                ),
                child: ListView(
                  physics: const BouncingScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(
                    20,
                    22,
                    20,
                    MediaQuery.of(context).padding.bottom + 28,
                  ),
                  children: _selectedTab == 0 ? _buildPrivacySections() : _buildTermsSections(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTabButton(int index, String label) {
    final active = _selectedTab == index;
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (_selectedTab == index) return;
          HapticFeedback.selectionClick();
          setState(() => _selectedTab = index);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: active ? _accentYellow : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: active ? Colors.black : Colors.white60,
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildPrivacySections() {
    return [
      _buildLeadNote(
        'Seeder Music respects your privacy. This policy explains what data is processed to sync your library, play music smoothly, and deliver app updates.',
      ),
      const SizedBox(height: 18),
      _buildSection(
        icon: Icons.cloud_sync_outlined,
        title: '1. Account & Cloud Sync',
        body:
            'When you sign in with Google or Email OTP, Seeder stores your account profile ID, display name, email address, playlists, liked songs, recent plays, pinned items, and app preferences across our Firebase and Supabase cloud services so your library stays synced between your phone and PC web.',
      ),
      _buildDivider(),
      _buildSection(
        icon: Icons.folder_outlined,
        title: '2. Local Storage & Offline Downloads',
        body:
            'Songs you save for offline listening, album artwork caches, and search history remain locally on your device. You can require Wi-Fi for downloads or clear your stream cache anytime from Settings. Seeder does not access your personal photos, contacts, or unrelated files.',
      ),
      _buildDivider(),
      _buildSection(
        icon: Icons.bluetooth_connected_rounded,
        title: '3. Audio Devices & Ramp Sessions',
        body:
            'Bluetooth access is used only to show connected earbud battery levels and audio controls while connected. When you join or host a Ramp listening room, only your room code, display nickname, and playback timestamps are shared with participants in that session—never your microphone audio.',
      ),
      _buildDivider(),
      _buildSection(
        icon: Icons.link_rounded,
        title: '4. Spotify Playlist Import',
        body:
            'When you paste a public Spotify playlist link, Seeder reads public track titles and artist metadata solely to rebuild that playlist inside your library. Seeder never requests or stores your Spotify password or private account credentials.',
      ),
      _buildDivider(),
      _buildSection(
        icon: Icons.notifications_none_rounded,
        title: '5. Notifications, Updates & Diagnostics',
        body:
            'Seeder periodically checks for new releases, delta OTA patches, and basic anonymous app/install health metrics so updates install reliably. We never sell, rent, or trade your personal information to advertisers or data brokers.',
      ),
      _buildDivider(),
      _buildSection(
        icon: Icons.verified_user_outlined,
        title: '6. Your Choices & Control',
        body:
            'You can configure lock codes in Security & Vault, disable notifications, clear cached media, delete playlists, or sign out at any time. For support or data questions, contact the developer through Help & Feedback inside the app.',
      ),
      const SizedBox(height: 16),
      const Center(
        child: Text(
          'Seeder Music • Developed by Pavan',
          style: TextStyle(fontSize: 11.5, color: Colors.white30),
        ),
      ),
    ];
  }

  List<Widget> _buildTermsSections() {
    return [
      _buildLeadNote(
        'By using Seeder Music on mobile or web, you agree to these simple terms of use.',
      ),
      const SizedBox(height: 18),
      _buildSection(
        icon: Icons.music_note_outlined,
        title: '1. Personal Listening Use',
        body:
            'Seeder Music is provided for personal, non-commercial audio streaming, playlist organization, and synchronized listening with friends via Ramp.',
      ),
      _buildDivider(),
      _buildSection(
        icon: Icons.copyright_outlined,
        title: '2. Content & Third-Party Sources',
        body:
            'All trademarks, song titles, cover artwork, and media streams belong to their respective owners and providers. Users are responsible for complying with applicable copyright and platform rules in their region.',
      ),
      _buildDivider(),
      _buildSection(
        icon: Icons.group_outlined,
        title: '3. Accounts, Security & Ramp Rooms',
        body:
            'Keep your login credentials and Security & Vault PIN private. Do not abuse Ramp room codes or attempt unauthorized access to another user\'s account, playback session, or API resources.',
      ),
      _buildDivider(),
      _buildSection(
        icon: Icons.system_update_outlined,
        title: '4. Service & App Updates',
        body:
            'Features, streaming availability, and seasonal themes may change over time as Seeder improves. Official updates are delivered only through Seeder releases and OTA channels.',
      ),
      const SizedBox(height: 16),
      const Center(
        child: Text(
          'Seeder Music • Developed by Pavan',
          style: TextStyle(fontSize: 11.5, color: Colors.white30),
        ),
      ),
    ];
  }

  Widget _buildLeadNote(String text) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 13.5,
          height: 1.5,
          color: Colors.white70,
        ),
      ),
    );
  }

  Widget _buildSection({
    required IconData icon,
    required String title,
    required String body,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: _accentYellow),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            body,
            style: const TextStyle(
              fontSize: 13.5,
              height: 1.55,
              color: Colors.white60,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDivider() {
    return Divider(
      height: 1,
      thickness: 0.6,
      color: Colors.white.withValues(alpha: 0.07),
    );
  }
}
