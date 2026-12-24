// lib/screens/explore_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../models/models.dart';
import '../utils/audio_engine.dart';
import '../utils/theme.dart';
import '../widgets/composition_card.dart';

class ExploreScreen extends StatefulWidget {
  const ExploreScreen({super.key});

  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen> {
  final _audio = AudioEngine();
  final _searchController = TextEditingController();
  String _selectedGenre = 'All';
  String? _playingId;

  late List<FeedPost> _posts;

  static const List<String> _genres = [
    'All', 'Classical', 'Jazz', 'Pop', 'Ambient', 'Electronic', 'Folk'
  ];

  @override
  void initState() {
    super.initState();
    _posts = sampleFeedPosts();
    _audio.initialize();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _audio.stopPlayback();
    super.dispose();
  }

  List<FeedPost> get _filteredPosts {
    var result = _posts;
    if (_selectedGenre != 'All') {
      result = result.where((p) => p.composition.genre == _selectedGenre).toList();
    }
    final query = _searchController.text.toLowerCase();
    if (query.isNotEmpty) {
      result = result.where((p) =>
        p.composition.title.toLowerCase().contains(query) ||
        p.authorName.toLowerCase().contains(query)
      ).toList();
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: MelodiaTheme.surface,
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(),
            _buildSearchBar(),
            _buildGenreFilter(),
            Expanded(child: _buildFeed()),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      child: Row(
        children: [
          const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Explore',
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: MelodiaTheme.textPrimary),
              ),
              Text(
                'Discover music from the community',
                style: TextStyle(color: MelodiaTheme.textMuted, fontSize: 13),
              ),
            ],
          ),
          const Spacer(),
          IconButton(
            icon: const Icon(Icons.notifications_outlined, color: MelodiaTheme.textSecondary),
            onPressed: () {},
          ),
        ],
      ),
    ).animate().fadeIn(duration: 400.ms);
  }

  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: TextField(
        controller: _searchController,
        onChanged: (_) => setState(() {}),
        style: const TextStyle(color: MelodiaTheme.textPrimary),
        decoration: InputDecoration(
          hintText: 'Search compositions or artists...',
          hintStyle: const TextStyle(color: MelodiaTheme.textMuted, fontSize: 14),
          prefixIcon: const Icon(Icons.search_rounded, color: MelodiaTheme.textMuted),
          filled: true,
          fillColor: MelodiaTheme.surfaceCard,
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
          suffixIcon: _searchController.text.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.clear_rounded, color: MelodiaTheme.textMuted, size: 18),
                  onPressed: () {
                    _searchController.clear();
                    setState(() {});
                  },
                )
              : null,
        ),
      ),
    );
  }

  Widget _buildGenreFilter() {
    return SizedBox(
      height: 40,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
        itemCount: _genres.length,
        itemBuilder: (_, i) {
          final genre = _genres[i];
          final selected = _selectedGenre == genre;
          return GestureDetector(
            onTap: () => setState(() => _selectedGenre = genre),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              margin: const EdgeInsets.only(right: 8),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              decoration: BoxDecoration(
                color: selected ? MelodiaTheme.primary : MelodiaTheme.surfaceCard,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: selected ? MelodiaTheme.primary : Colors.white.withValues(alpha: 0.1),
                ),
              ),
              child: Text(
                genre,
                style: TextStyle(
                  color: selected ? Colors.white : MelodiaTheme.textSecondary,
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildFeed() {
    final posts = _filteredPosts;
    if (posts.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('🔍', style: TextStyle(fontSize: 48)),
            const SizedBox(height: 12),
            Text(
              'No results for "$_selectedGenre"',
              style: const TextStyle(color: MelodiaTheme.textMuted, fontSize: 15),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
      itemCount: posts.length,
      itemBuilder: (_, i) => FeedPostCard(
        post: posts[i],
        onPlay: () {
          setState(() => _playingId = posts[i].id);
          _audio.playComposition(posts[i].composition, _dummyPlayback);
        },
      ),
    );
  }

  // Minimal playback provider stub for the explore feed
  get _dummyPlayback => _DummyPlayback();
}

// A no-op playback provider for standalone demo playback in Explore
class _DummyPlayback {
  void startPlayback(_) {}
  void stopPlayback() {}
  void updateBeat(_) {}
}
