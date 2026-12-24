// lib/screens/home_screen.dart
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../providers/composition_provider.dart';
import '../widgets/composition_card.dart';
import '../utils/theme.dart';
import 'composer_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  void _openComposer({String? compositionId}) {
    final provider = context.read<CompositionProvider>();
    if (compositionId != null) {
      final comp = provider.compositions.firstWhere((c) => c.id == compositionId);
      provider.setActive(comp);
    } else {
      provider.createNew();
    }
    Navigator.push(context, MaterialPageRoute(builder: (_) => const ComposerScreen()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildHeader(),
            _buildTabBar(),
            Expanded(child: _buildTabViews()),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openComposer(),
        backgroundColor: MelodiaTheme.primary,
        icon: const Icon(Icons.add_rounded),
        label: const Text('New Composition', style: TextStyle(fontWeight: FontWeight.w600)),
      ).animate().slideY(begin: 1, end: 0, delay: 300.ms, duration: 400.ms),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('🎹', style: TextStyle(fontSize: 28)),
              const SizedBox(width: 10),
              const Text(
                'Melodia',
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                  color: MelodiaTheme.textPrimary,
                  letterSpacing: -0.5,
                ),
              ),
              const Spacer(),
              _buildAvatarButton(),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Your musical studio',
            style: TextStyle(color: MelodiaTheme.textMuted, fontSize: 14),
          ),
        ],
      ),
    ).animate().fadeIn(duration: 400.ms).slideY(begin: -0.1, end: 0);
  }

  Widget _buildAvatarButton() {
    return GestureDetector(
      onTap: () {},
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [MelodiaTheme.primary, MelodiaTheme.accent],
          ),
          shape: BoxShape.circle,
        ),
        child: const Center(
          child: Text('P', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        ),
      ),
    );
  }

  Widget _buildTabBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: TabBar(
        controller: _tabController,
        labelColor: MelodiaTheme.primary,
        unselectedLabelColor: MelodiaTheme.textMuted,
        indicatorColor: MelodiaTheme.primary,
        indicatorSize: TabBarIndicatorSize.label,
        tabs: const [
          Tab(text: 'My Drafts'),
          Tab(text: 'Published'),
        ],
      ),
    );
  }

  Widget _buildTabViews() {
    return TabBarView(
      controller: _tabController,
      children: [
        _buildCompositionList(isDrafts: true),
        _buildCompositionList(isDrafts: false),
      ],
    );
  }

  Widget _buildCompositionList({required bool isDrafts}) {
    return Consumer<CompositionProvider>(
      builder: (context, provider, _) {
        final list = isDrafts ? provider.drafts : provider.published;

        if (provider.isLoading) {
          return const Center(child: CircularProgressIndicator(color: MelodiaTheme.primary));
        }

        if (list.isEmpty) {
          return _buildEmpty(isDrafts);
        }

        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 100),
          itemCount: list.length,
          itemBuilder: (_, i) {
            final comp = list[i];
            return CompositionCard(
              composition: comp,
              onTap: () => _openComposer(compositionId: comp.id),
              onDelete: () => provider.deleteComposition(comp.id),
              onShare: () => _shareComposition(comp),
            );
          },
        );
      },
    );
  }

  Widget _buildEmpty(bool isDrafts) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            isDrafts ? '🎼' : '🌐',
            style: const TextStyle(fontSize: 56),
          ).animate(onPlay: (c) => c.repeat(reverse: true)).scale(
            begin: const Offset(1, 1),
            end: const Offset(1.05, 1.05),
            duration: 2000.ms,
          ),
          const SizedBox(height: 16),
          Text(
            isDrafts ? 'No drafts yet' : 'Nothing published yet',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: MelodiaTheme.textPrimary),
          ),
          const SizedBox(height: 8),
          Text(
            isDrafts
                ? 'Tap + to start composing your first melody'
                : 'Publish a draft to share with the community',
            style: const TextStyle(color: MelodiaTheme.textMuted, fontSize: 14),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  void _shareComposition(composition) {
    // Share functionality via share_plus
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Sharing "${composition.title}"...'),
        backgroundColor: MelodiaTheme.primary,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }
}
