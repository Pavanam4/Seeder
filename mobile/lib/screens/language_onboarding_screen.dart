import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../services/cloud_sync_service.dart';
import '../theme/app_theme.dart';

class LanguageOnboardingScreen extends StatefulWidget {
  final VoidCallback onDone;

  const LanguageOnboardingScreen({super.key, required this.onDone});

  @override
  State<LanguageOnboardingScreen> createState() => _LanguageOnboardingScreenState();
}

class _LanguageOnboardingScreenState extends State<LanguageOnboardingScreen> {
  final CloudSyncService _cloudSync = CloudSyncService();
  String _selected = 'all';
  bool _saving = false;

  static const _options = [
    (key: 'malayalam', title: 'Malayalam', subtitle: 'Latest Mollywood & melodies', icon: Icons.music_note_rounded),
    (key: 'tamil', title: 'Tamil', subtitle: 'Kollywood hits & vibes', icon: Icons.graphic_eq_rounded),
    (key: 'hindi', title: 'Hindi', subtitle: 'Bollywood trending & classics', icon: Icons.library_music_rounded),
    (key: 'english', title: 'English', subtitle: 'Global pop, chill & hip-hop', icon: Icons.public_rounded),
    (key: 'punjabi', title: 'Punjabi', subtitle: 'High-energy Punjabi hits', icon: Icons.flash_on_rounded),
    (key: 'all', title: 'All / Mixed', subtitle: 'Trending songs across languages', icon: Icons.auto_awesome_rounded),
  ];

  Future<void> _continue() async {
    setState(() => _saving = true);
    await _cloudSync.saveMusicLanguage(_selected);
    await _cloudSync.markLanguageSelected();
    if (!mounted) return;
    setState(() => _saving = false);
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0C),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Pick your\nmusic language',
                style: GoogleFonts.playfairDisplay(
                  fontSize: 32,
                  height: 1.15,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'We will tailor your Home recommendations around your choice.',
                style: TextStyle(fontSize: 13.5, color: AppTheme.textSecondary),
              ),
              const SizedBox(height: 20),
              Expanded(
                child: GridView.builder(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 1.35,
                  ),
                  itemCount: _options.length,
                  itemBuilder: (_, i) {
                    final opt = _options[i];
                    final isActive = _selected == opt.key;
                    return GestureDetector(
                      onTap: () => setState(() => _selected = opt.key),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: isActive ? AppTheme.accent.withValues(alpha: 0.22) : AppTheme.surface,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: isActive ? AppTheme.accent : AppTheme.border,
                            width: isActive ? 1.8 : 1,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Icon(
                                  opt.icon,
                                  color: isActive ? AppTheme.accent : AppTheme.textSecondary,
                                  size: 22,
                                ),
                                if (isActive)
                                  const Icon(Icons.check_circle_rounded, color: AppTheme.accent, size: 18),
                              ],
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  opt.title,
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  opt.subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    color: AppTheme.textSecondary,
                                  ),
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
              const SizedBox(height: 16),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFF0A0A0C),
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  shape: const StadiumBorder(),
                ),
                onPressed: _saving ? null : _continue,
                child: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF0A0A0C)),
                      )
                    : const Text(
                        'Continue to Home',
                        style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
