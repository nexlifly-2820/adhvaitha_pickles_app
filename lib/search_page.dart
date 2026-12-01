import 'package:flutter/material.dart';
import 'models.dart';
import 'product_detail_page.dart';
import 'product_manager.dart';
import 'product_repository.dart';
import 'navigation_util.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:math' as math;
import 'shop_settings.dart';

class SearchPage extends StatefulWidget {
  final bool autoListen;
  final String? initialQuery;
  const SearchPage({super.key, this.autoListen = false, this.initialQuery});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final TextEditingController _searchController = TextEditingController();
  static const String _recentKey = 'aj_recent_searches';
  List<String> recentSearches = <String>[];
  List<String> trendingSearches = ShopSettings().popularSearches; // Admin → Shop Settings → Popular searches
  List<Product> searchResults = [];
  bool isSearching = false;

  late stt.SpeechToText _speech;
  bool _isListening = false;

  @override
  void initState() {
    super.initState();
    _speech = stt.SpeechToText();
    SharedPreferences.getInstance().then((SharedPreferences p) {
      final List<String> saved = p.getStringList(_recentKey) ?? const <String>[];
      if (mounted && saved.isNotEmpty) setState(() => recentSearches = saved);
    }).catchError((_) {});
    ShopSettings().ensureLoaded().then((_) {
      if (mounted) setState(() => trendingSearches = ShopSettings().popularSearches);
    });
    if (widget.initialQuery != null) {
      _searchController.text = widget.initialQuery!;
      _performSearch(widget.initialQuery!);
    }
    if (widget.autoListen) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _listen());
    }
  }

  void _listen() async {
    if (!_isListening) {
      bool available = await _speech.initialize(
        onStatus: (val) => print('onStatus: $val'),
        onError: (val) => print('onError: $val'),
      );
      if (available) {
        setState(() => _isListening = true);
        _speech.listen(
          onResult: (val) => setState(() {
            _searchController.text = val.recognizedWords;
            _performSearch(val.recognizedWords);
            if (val.hasConfidenceRating && val.confidence > 0) {
              // Optionally handle confidence
            }
          }),
        );
      }
    } else {
      setState(() => _isListening = false);
      _speech.stop();
    }
  }

  void _remember(String q) {
    final String v = q.trim();
    if (v.length < 2) return;
    setState(() {
      recentSearches.removeWhere((String e) => e.toLowerCase() == v.toLowerCase());
      recentSearches.insert(0, v);
      if (recentSearches.length > 8) recentSearches = recentSearches.sublist(0, 8);
    });
    SharedPreferences.getInstance().then((SharedPreferences p) => p.setStringList(_recentKey, recentSearches)).catchError((_) => false);
  }

  void _clearRecent() {
    setState(() => recentSearches = <String>[]);
    SharedPreferences.getInstance().then((SharedPreferences p) => p.remove(_recentKey)).catchError((_) => false);
  }

  void _searchFor(String q) {
    _searchController.text = q;
    _searchController.selection = TextSelection.collapsed(offset: q.length);
    _performSearch(q);
    _remember(q);
  }

  // edit distance, for "did you mean" when nothing matches (gongora → Gongura)
  static int _dist(String a, String b) {
    if (a == b) return 0;
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;
    List<int> prev = List<int>.generate(b.length + 1, (int i) => i);
    for (int i = 1; i <= a.length; i++) {
      final List<int> cur = List<int>.filled(b.length + 1, 0);
      cur[0] = i;
      for (int j = 1; j <= b.length; j++) {
        cur[j] = math.min(math.min(cur[j - 1] + 1, prev[j] + 1), prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1));
      }
      prev = cur;
    }
    return prev[b.length];
  }

  /// closest product names to what was typed (best first)
  List<Product> _suggestions(String query) {
    final String q = query.toLowerCase().replaceAll(RegExp(r'[^a-z ]'), '').trim();
    if (q.length < 3) return <Product>[];
    final List<MapEntry<Product, int>> scored = <MapEntry<Product, int>>[];
    for (final Product p in ProductManager().products) {
      final List<String> words = p.name.toLowerCase().replaceAll(RegExp(r'[^a-z ]'), ' ').split(' ').where((String w) => w.length > 2).toList();
      int best = 99;
      for (final String qw in q.split(' ').where((String w) => w.length > 2)) {
        for (final String w in words) {
          final String cut = w.length > qw.length + 2 ? w.substring(0, qw.length) : w;
          best = math.min(best, _dist(qw, cut));
        }
      }
      if (best <= 2) scored.add(MapEntry<Product, int>(p, best));
    }
    scored.sort((MapEntry<Product, int> a, MapEntry<Product, int> b) => a.value.compareTo(b.value));
    return scored.take(5).map((MapEntry<Product, int> e) => e.key).toList();
  }

  void _performSearch(String query) {
    if (query.isEmpty) {
      setState(() {
        isSearching = false;
        searchResults = [];
      });
      return;
    }

    final String lowerQuery = query.toLowerCase();

    setState(() {
      isSearching = true;
      searchResults = ProductManager().products.where((product) {
        final bool matchesName = product.name.toLowerCase().contains(lowerQuery);
        final bool matchesCategory = product.category.toLowerCase().contains(lowerQuery);
        final bool matchesDescription = product.description.toLowerCase().contains(lowerQuery);
        final bool matchesIngredient = product.ingredients.any((i) {
          final name = i['name'] ?? '';
          final title = i['title'] ?? '';
          return name.toLowerCase().contains(lowerQuery) || title.toLowerCase().contains(lowerQuery);
        });
        final bool matchesSpice = product.secretIngredient.name.toLowerCase().contains(lowerQuery);
        
        // Mood-based mappings
        bool matchesMood = false;
        if (lowerQuery.contains('spicy') || lowerQuery.contains('hot')) {
          matchesMood = product.description.toLowerCase().contains('spicy') || 
                        product.name.toLowerCase().contains('karam') ||
                        product.name.toLowerCase().contains('chilli');
        } else if (lowerQuery.contains('sweet')) {
          matchesMood = product.description.toLowerCase().contains('sweet') || 
                        product.name.toLowerCase().contains('bellam') ||
                        product.name.toLowerCase().contains('jaggery');
        } else if (lowerQuery.contains('andhra')) {
          matchesMood = product.origin.toLowerCase().contains('andhra');
        }

        return matchesName || matchesCategory || matchesDescription || matchesIngredient || matchesSpice || matchesMood;
      }).toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFFF8E8),
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back_ios_new, size: 18),
        ),
        title: TextField(
          controller: _searchController,
          autofocus: true,
          onChanged: _performSearch,
          decoration: const InputDecoration(
            hintText: 'Search flavors of tradition...',
            border: InputBorder.none,
          ),
          onSubmitted: (val) => _remember(val),
        ),
        actions: [
          IconButton(
            onPressed: _listen,
            icon: Icon(
              _isListening ? Icons.mic_rounded : Icons.mic_none_rounded,
              color: _isListening ? Colors.red : const Color(0xFF18453B),
            ),
          ).animate(target: _isListening ? 1 : 0).scale(begin: const Offset(1, 1), end: const Offset(1.2, 1.2)).then().shimmer(),
          IconButton(
            onPressed: () {
              _searchController.clear();
              _performSearch('');
            }, 
            icon: const Icon(Icons.close_rounded)
          ),
        ],
      ),
      body: !isSearching 
        ? _buildDiscoveryView() 
        : _buildResultsView(),
    );
  }

  Widget _buildDiscoveryView() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (recentSearches.isNotEmpty) ...[
            Row(children: [
              const Expanded(child: Text('RECENT SEARCHES', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.5, fontSize: 11, color: Colors.grey))),
              GestureDetector(onTap: _clearRecent, child: const Text('Clear', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF18453B)))),
            ]),
            const SizedBox(height: 15),
            Wrap(
              spacing: 10,
              children: recentSearches.map((s) => ActionChip(
                label: Text(s, style: const TextStyle(fontSize: 12)),
                backgroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                onPressed: () => _searchFor(s),
              )).toList(),
            ),
            const SizedBox(height: 40),
          ],
          if (trendingSearches.isNotEmpty) ...[
          const Text('POPULAR SEARCHES', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.5, fontSize: 11, color: Colors.grey)),
          const SizedBox(height: 15),
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: trendingSearches.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, index) => ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.trending_up_rounded, color: Color(0xFFD4AF37), size: 20),
              title: Text(trendingSearches[index], style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
              onTap: () => _searchFor(trendingSearches[index]),
            ),
          ),
          const SizedBox(height: 40),
          ],
          const Text('DISCOVER BY MOOD', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.5, fontSize: 11, color: Colors.grey)),
          const SizedBox(height: 15),
          Row(
            children: [
              _MoodChip(
                label: 'Feeling Spicy?', 
                color: Colors.red.shade700, 
                icon: Icons.whatshot, 
                onTap: () {
                  _searchController.text = 'Spicy';
                  _performSearch('Spicy');
                }
              ),
              const SizedBox(width: 12),
              _MoodChip(
                label: 'Sweet Cravings', 
                color: Colors.orange.shade800, 
                icon: Icons.cookie, 
                onTap: () {
                  _searchController.text = 'Sweet';
                  _performSearch('Sweet');
                }
              ),
            ],
          ),
          const SizedBox(height: 12),
          _MoodChip(
            label: 'The Andhra Special', 
            color: const Color(0xFF18453B), 
            icon: Icons.auto_awesome, 
            onTap: () {
              _searchController.text = 'Andhra';
              _performSearch('Andhra');
            }
          ),
          
          const SizedBox(height: 40),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFF18453B),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Row(
              children: [
                Icon(Icons.auto_awesome_rounded, color: Color(0xFFD4AF37)),
                SizedBox(width: 15),
                Expanded(
                  child: Text(
                    'AI: Try searching "spicy morning snack"',
                    style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResultsView() {
    if (searchResults.isEmpty) {
      final List<Product> close = _suggestions(_searchController.text);
      return ListView(
        padding: const EdgeInsets.fromLTRB(24, 30, 24, 24),
        children: [
          Icon(Icons.search_off_rounded, size: 70, color: const Color(0xFF18453B).withOpacity(0.15)),
          const SizedBox(height: 14),
          Text('No flavors matched "${_searchController.text.trim()}"', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.grey)),
          const SizedBox(height: 4),
          const Text('Check the spelling or try one of these', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.grey)),
          if (close.isNotEmpty) ...[
            const SizedBox(height: 22),
            const Text('DID YOU MEAN', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.5, fontSize: 11, color: Colors.grey)),
            const SizedBox(height: 8),
            for (final Product p in close)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: ClipRRect(borderRadius: BorderRadius.circular(10), child: SizedBox(width: 44, height: 44, child: _buildImage(p.image))),
                title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                subtitle: Text(p.category, style: const TextStyle(color: Color(0xFFD4AF37), fontSize: 11, fontWeight: FontWeight.bold)),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () {
                  _remember(p.name);
                  AppNavigator.push(context, ProductDetailPage(product: p));
                },
              ),
          ],
          if (trendingSearches.isNotEmpty) ...[
            const SizedBox(height: 22),
            const Text('POPULAR SEARCHES', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.5, fontSize: 11, color: Colors.grey)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: trendingSearches.map((s) => ActionChip(
                label: Text(s, style: const TextStyle(fontSize: 12)),
                backgroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                onPressed: () => _searchFor(s),
              )).toList(),
            ),
          ],
        ],
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(15),
      itemCount: searchResults.length,
      itemBuilder: (context, index) {
        final product = searchResults[index];
        return Container(
          margin: const EdgeInsets.only(bottom: 15),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.02), blurRadius: 10)],
          ),
          child: Material(
            color: Colors.transparent,
            child: ListTile(
              contentPadding: const EdgeInsets.all(10),
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: _buildImage(product.image),
              ),
              title: Text(product.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
              subtitle: Text(product.category, style: const TextStyle(color: Color(0xFFD4AF37), fontSize: 11, fontWeight: FontWeight.bold)),
              trailing: Text(product.defaultPrice, style: const TextStyle(fontWeight: FontWeight.w900, color: Color(0xFF18453B))),
              onTap: () {
                _remember(_searchController.text);
                AppNavigator.push(context, ProductDetailPage(product: product));
              },
            ),
          ),
        ).animate().fadeIn(delay: (index * 50).ms).slideX(begin: 0.1, end: 0);
      },
    );
  }
  Widget _buildImage(String path) {
    if (path.isEmpty) {
      return Container(width: 60, height: 60, color: Colors.grey.shade50, child: const Icon(Icons.image_not_supported_outlined, color: Colors.grey, size: 20));
    }
    if (path.startsWith('http')) {
      return Image.network(
        path, width: 60, height: 60, fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) => Container(
          width: 60, height: 60, color: Colors.grey.shade50,
          child: const Icon(Icons.broken_image_outlined, color: Colors.grey, size: 20),
        ),
      );
    }
    // Safety check for local assets
    String assetPath = path;
    if (!assetPath.startsWith('assets/')) {
      assetPath = 'assets/images/$path';
    }
    return Image.asset(
      assetPath, width: 60, height: 60, fit: BoxFit.cover,
      errorBuilder: (context, error, stackTrace) => Container(
        width: 60, height: 60, color: Colors.grey.shade50,
        child: const Icon(Icons.image_not_supported_outlined, color: Colors.grey, size: 20),
      ),
    );
  }
}

class _MoodChip extends StatelessWidget {
  final String label;
  final Color color;
  final IconData icon;
  final VoidCallback onTap;
  const _MoodChip({required this.label, required this.color, required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: color.withOpacity(0.08),
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: color.withOpacity(0.2)),
          ),
          child: Column(
            children: [
              Icon(icon, color: color, size: 24),
              const SizedBox(height: 8),
              Text(label, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 12)),
            ],
          ),
        ),
      ),
    );
  }
}
