// lib/screens/profile_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';
import '../providers/composition_provider.dart';
import '../utils/theme.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: MelodiaTheme.surface,
      body: SafeArea(
        child: Consumer<CompositionProvider>(
          builder: (context, provider, _) {
            final total = provider.compositions.length;
            final published = provider.published.length;
            final totalNotes = provider.compositions.fold(0, (sum, c) => sum + c.notes.length);

            return SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  const SizedBox(height: 20),
                  _buildAvatar(),
                  const SizedBox(height: 16),
                  const Text(
                    'Pratham',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: MelodiaTheme.textPrimary),
                  ),
                  const Text(
                    '@pratham.composes',
                    style: TextStyle(color: MelodiaTheme.textMuted, fontSize: 14),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'NYU grad | Music enthusiast | Building melodies one key at a time 🎹',
                    style: TextStyle(color: MelodiaTheme.textSecondary, fontSize: 13),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),

                  // Stats row
                  _buildStatsRow(total, published, totalNotes)
                      .animate().fadeIn(delay: 200.ms),

                  const SizedBox(height: 24),

                  // Genre breakdown
                  _buildGenreBreakdown(provider),

                  const SizedBox(height: 24),

                  // Settings
                  _buildSettingsSection(),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildAvatar() {
    return Container(
      width: 88,
      height: 88,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const LinearGradient(
          colors: [MelodiaTheme.primary, MelodiaTheme.accent],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(color: MelodiaTheme.primary.withValues(alpha: 0.4), blurRadius: 20, spreadRadius: 4),
        ],
      ),
      child: const Center(
        child: Text('P', style: TextStyle(color: Colors.white, fontSize: 36, fontWeight: FontWeight.bold)),
      ),
    ).animate().scale(begin: const Offset(0.8, 0.8), end: const Offset(1, 1), duration: 500.ms, curve: Curves.elasticOut);
  }

  Widget _buildStatsRow(int total, int published, int totalNotes) {
    return Row(
      children: [
        _statTile('Compositions', '$total'),
        _divider(),
        _statTile('Published', '$published'),
        _divider(),
        _statTile('Total Notes', '$totalNotes'),
      ],
    );
  }

  Widget _statTile(String label, String value) {
    return Expanded(
      child: Column(
        children: [
          Text(value, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: MelodiaTheme.primary)),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(color: MelodiaTheme.textMuted, fontSize: 12)),
        ],
      ),
    );
  }

  Widget _divider() {
    return Container(width: 1, height: 40, color: Colors.white12);
  }

  Widget _buildGenreBreakdown(CompositionProvider provider) {
    final genreCounts = <String, int>{};
    for (final comp in provider.compositions) {
      genreCounts[comp.genre] = (genreCounts[comp.genre] ?? 0) + 1;
    }

    if (genreCounts.isEmpty) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: MelodiaTheme.surfaceCard,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Genre Breakdown', style: TextStyle(fontWeight: FontWeight.w600, color: MelodiaTheme.textPrimary, fontSize: 15)),
          const SizedBox(height: 12),
          ...genreCounts.entries.map((e) => _genreRow(e.key, e.value, provider.compositions.length)),
        ],
      ),
    );
  }

  Widget _genreRow(String genre, int count, int total) {
    final pct = count / total;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(width: 80, child: Text(genre, style: const TextStyle(color: MelodiaTheme.textSecondary, fontSize: 13))),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: pct,
                backgroundColor: MelodiaTheme.surfaceElevated,
                valueColor: const AlwaysStoppedAnimation(MelodiaTheme.primary),
                minHeight: 6,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text('$count', style: const TextStyle(color: MelodiaTheme.textMuted, fontSize: 12)),
        ],
      ),
    );
  }

  Widget _buildSettingsSection() {
    return Container(
      decoration: BoxDecoration(
        color: MelodiaTheme.surfaceCard,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          _settingsTile(Icons.notifications_outlined, 'Notifications', () {}),
          _dividerLine(),
          _settingsTile(Icons.palette_outlined, 'Theme', () {}),
          _dividerLine(),
          _settingsTile(Icons.help_outline_rounded, 'Help & Feedback', () {}),
          _dividerLine(),
          _settingsTile(Icons.info_outline_rounded, 'About Melodia', () {}),
        ],
      ),
    );
  }

  Widget _settingsTile(IconData icon, String title, VoidCallback onTap) {
    return ListTile(
      leading: Icon(icon, color: MelodiaTheme.textSecondary, size: 20),
      title: Text(title, style: const TextStyle(color: MelodiaTheme.textPrimary, fontSize: 14)),
      trailing: const Icon(Icons.chevron_right_rounded, color: MelodiaTheme.textMuted, size: 18),
      onTap: onTap,
      dense: true,
    );
  }

  Widget _dividerLine() {
    return Divider(height: 1, color: Colors.white.withValues(alpha: 0.05), indent: 16, endIndent: 16);
  }
}
