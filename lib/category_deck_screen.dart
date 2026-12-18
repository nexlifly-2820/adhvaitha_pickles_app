// category_deck_screen.dart — Category page with "✨ Taste deck" (swipe cards) and "☰ List view"
// Matches tastedeck_list.mp4:
//  • Deck: full-height photo cards stacked & tilted, photos crossfade (close-up ↔ spoon), colour theme per product,
//    swipe or ‹ › to move, ↶ undo, Add turns into − n + stepper (card stays), ♥ wishlist, pack sizes change price,
//    tap card → product page.
//  • List: glass rows with photo, name, description, chilli meter, rating, price, Add → ✓ Added.
// Data from category_page_backend.js → GET /api/category/:slug/products
//
// pubspec.yaml:  http: ^1.2.0   google_fonts: ^6.2.1
//
// Usage (from the category section's onExplore):
//   Navigator.push(context, MaterialPageRoute(builder: (_) => CategoryDeckScreen(
//     apiBase: 'https://your-api.com/api',
//     slug: 'pickle',
//     headers: {'Authorization': 'Bearer $token'},
//     cartCount: cart.count,                                                     // ValueListenable<int>
//     onAdd: (productId, variantId, qty) async => cart.setQty(productId, variantId, qty),   // qty 0 = remove
//     onWishlist: (productId) => wishlist.toggle(productId),
//     onOpen: (productId) => Navigator.pushNamed(context, '/product', arguments: productId),
//     onCart: () => Navigator.pushNamed(context, '/cart'),
//   )));

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'shop_catalog.dart';
import 'cart_manager.dart';
import 'models.dart';
import 'navigation_util.dart';
import 'product_detail_page.dart';
import 'product_manager.dart';

Color _hex(String? s, Color fb) {
  if (s == null || s.isEmpty) return fb;
  var h = s.replaceAll('#', '');
  if (h.length == 6) h = 'FF$h';
  return Color(int.tryParse(h, radix: 16) ?? fb.value);
}

class DeckVariant {
  final String id, label;
  final double price, mrp;
  DeckVariant.fromJson(Map<String, dynamic> j)
      : id = '${j['id']}', label = j['label'] ?? '', price = (j['price'] as num?)?.toDouble() ?? 0, mrp = (j['mrp'] as num?)?.toDouble() ?? 0;
}

class DeckProduct {
  final String id, name, description, tag, cureNote, thumb;
  final List<String> photos;
  final double rating;
  final int spice;
  final Color c1, c2;
  final List<DeckVariant> variants;
  DeckProduct.fromJson(Map<String, dynamic> j)
      : id = '${j['id']}',
        name = j['name'] ?? '',
        description = j['description'] ?? '',
        tag = j['tag'] ?? '',
        cureNote = j['cureNote'] ?? '',
        thumb = j['thumb'] ?? '',
        photos = List<String>.from(j['photos'] ?? const []),
        rating = (j['rating'] as num?)?.toDouble() ?? 0,
        spice = ((j['spice'] as num?)?.toInt() ?? 0).clamp(0, 5),
        c1 = _hex(j['color1'], const Color(0xFF8A1A10)),
        c2 = _hex(j['color2'], const Color(0xFF2A0806)),
        variants = ((j['variants'] as List?) ?? []).map((e) => DeckVariant.fromJson(e)).toList();
}

String _rs(double v) => '₹${v.toStringAsFixed(v % 1 == 0 ? 0 : 2)}';
const _gold = Color(0xFFFFD27A);

class CategoryDeckScreen extends StatefulWidget {
  final String apiBase, slug;
  final Map<String, String>? headers;
  final ValueNotifier<int>? cartCount;
  final Future<bool> Function(String productId, String variantId, int qty)? onAdd;
  final ValueChanged<String>? onWishlist, onOpen;
  final VoidCallback? onCart;
  final Set<String> wishlistIds;
  const CategoryDeckScreen({super.key, required this.apiBase, required this.slug, this.headers, this.cartCount, this.onAdd,
      this.onWishlist, this.onOpen, this.onCart, this.wishlistIds = const {}});
  @override
  State<CategoryDeckScreen> createState() => _CategoryDeckScreenState();
}

class _CategoryDeckScreenState extends State<CategoryDeckScreen> with TickerProviderStateMixin {
  List<DeckProduct> _items = [];
  String _title = '', _eyebrow = '';
  bool _loading = true, _list = false;
  int _cur = 0;
  final Map<String, int> _variant = {}; // productId → selected variant index
  final Map<String, int> _qty = {};     // productId → qty in cart (this page)
  late final Set<String> _wish = {...widget.wishlistIds};
  double _drag = 0;
  late final AnimationController _fly = AnimationController(vsync: this, duration: const Duration(milliseconds: 380));
  int _flyDir = 0;
  Timer? _photoTimer;
  bool _alt = false;

  @override
  void initState() {
    super.initState();
    _applyDeck(ShopCatalog.forDeck(widget.slug) ?? _getDefaultDeckForSlug(widget.slug));
    _load();
    _photoTimer = Timer.periodic(const Duration(milliseconds: 2200), (_) { if (mounted) setState(() => _alt = !_alt); });
  }

  static Map<String, dynamic> _getDefaultDeckForSlug(String slug) {
    final s = slug.toLowerCase();
    if (s.contains('snack')) {
      return {
        "category": { "slug": "snack", "name": "Crunchy Snacks" },
        "products": [
          {
            "id": "janthukalu",
            "name": "Karam Janthukalu",
            "description": "Crispy golden spirals spiced with ajwain and authentic red chilli.",
            "tag": "🔥 CRISPY",
            "cureNote": "✨ Fried in cold-pressed oil",
            "spice": 3,
            "rating": 4.9,
            "thumb": "assets/images/karam_janthukalu_murukku_strings_snack.jpg",
            "photos": ["assets/images/karam_janthukalu_murukku_strings_snack.jpg"],
            "variants": [{"id": "v1", "label": "250g", "price": 140, "mrp": 160}]
          },
          {
            "id": "mixture",
            "name": "Andhra Mixture",
            "description": "Crunchy sev, boondi, peanuts, and curry leaves tossed in spice.",
            "tag": "👑 TEA-TIME FAV",
            "cureNote": "🥜 Freshly roasted",
            "spice": 2,
            "rating": 4.8,
            "thumb": "assets/images/bundhi_crispy_spiced_gram_flour_droplets.jpg",
            "photos": ["assets/images/bundhi_crispy_spiced_gram_flour_droplets.jpg"],
            "variants": [{"id": "v2", "label": "250g", "price": 150, "mrp": 175}]
          }
        ]
      };
    } else if (s.contains('podi') || s.contains('powder')) {
      return {
        "category": { "slug": "podi", "name": "Traditional Podis" },
        "products": [
          {
            "id": "idli_karam",
            "name": "Idli Karam Podi",
            "description": "Authentic stone-ground gun powder spice blend with garlic and roasted chana dal.",
            "tag": "🪨 STONE-GROUND",
            "cureNote": "⚡ Freshly ground daily",
            "spice": 4,
            "rating": 4.9,
            "thumb": "assets/images/special_idli_karam_podi_gun_powder_spice_for_idlis.jpg",
            "photos": ["assets/images/special_idli_karam_podi_gun_powder_spice_for_idlis.jpg"],
            "variants": [{"id": "v3", "label": "200g", "price": 139, "mrp": 150}]
          },
          {
            "id": "munagaku_podi",
            "name": "Munagaku Podi",
            "description": "Nutritious drumstick leaves (moringa) blended with lentils and spices.",
            "tag": "🌿 HEALTHY",
            "cureNote": "🌱 Organic moringa leaves",
            "spice": 2,
            "rating": 4.7,
            "thumb": "assets/images/munagaku_karam_podi_moringa_leaves_spice_powder.jpg",
            "photos": ["assets/images/munagaku_karam_podi_moringa_leaves_spice_powder.jpg"],
            "variants": [{"id": "v4", "label": "200g", "price": 149, "mrp": 170}]
          }
        ]
      };
    } else if (s.contains('sweet')) {
      return {
        "category": { "slug": "sweet", "name": "Traditional Sweets" },
        "products": [
          {
            "id": "sunnundalu",
            "name": "Bellam Sunnundalu",
            "description": "Roasted urad dal and organic jaggery rolled with pure desi ghee.",
            "tag": "👑 PURE GHEE",
            "cureNote": "🍯 Organic jaggery",
            "spice": 0,
            "rating": 5.0,
            "thumb": "assets/images/sunnunda_laddu_roasted_urad_dal_laddu.jpg",
            "photos": ["assets/images/sunnunda_laddu_roasted_urad_dal_laddu.jpg"],
            "variants": [{"id": "v5", "label": "250g", "price": 199, "mrp": 230}]
          }
        ]
      };
    } else {
      return {
        "category": { "slug": "pickle", "name": "Traditional Pickles" },
        "products": [
          {
            "id": "mango_avakaya",
            "name": "Bellam Avakaya",
            "description": "Sweet jaggery meets fiery Guntur chilli in wood-pressed sesame oil.",
            "tag": "👑 BESTSELLER",
            "cureNote": "☀️ 21 days sun-cured",
            "spice": 3,
            "rating": 4.8,
            "thumb": "assets/images/bellam_avakaya_sweet_jaggery_mango_pickle.jpg",
            "photos": ["assets/images/bellam_avakaya_sweet_jaggery_mango_pickle.jpg"],
            "variants": [
              { "id": "v1", "label": "250g", "price": 120, "mrp": 136 },
              { "id": "v2", "label": "500g", "price": 230, "mrp": 260 },
              { "id": "v3", "label": "1kg", "price": 440, "mrp": 500 }
            ]
          },
          {
            "id": "gongura_pickle",
            "name": "Andhra Gongura",
            "description": "Tangy sorrel leaves pickled with garlic and red chillies in pure groundnut oil.",
            "tag": "🔥 AUTHENTIC",
            "cureNote": "🍃 Farm fresh sorrel",
            "spice": 4,
            "rating": 4.9,
            "thumb": "assets/images/gongura_pickle.png",
            "photos": ["assets/images/gongura_pickle.png"],
            "variants": [
              { "id": "v6", "label": "250g", "price": 130, "mrp": 150 },
              { "id": "v7", "label": "500g", "price": 250, "mrp": 290 }
            ]
          }
        ]
      };
    }
  }

  @override
  void dispose() { _photoTimer?.cancel(); _fly.dispose(); super.dispose(); }

  Future<void> _load() async {
    try {
      final Map<String, dynamic> d = await ShopCatalog.load();
      final Map<String, dynamic>? deck = ShopCatalog.forDeck(widget.slug, d);
      if (deck != null) {
        _applyDeck(deck);
        return;
      }
    } catch (_) {}
    // nothing in this category right now → show the empty message (never spin forever)
    if (mounted) setState(() => _loading = false);
  }

  void _applyDeck(Map<String, dynamic> j) {
    if (!mounted) return;
    setState(() {
      _title = j['category']?['name'] ?? widget.slug.toUpperCase();
      _eyebrow = '${(j['products'] as List?)?.length ?? 0} VARIETIES';
      _items = ((j['products'] as List?) ?? []).map((e) => DeckProduct.fromJson(Map<String, dynamic>.from(e as Map))).toList();
      if (_items.isNotEmpty && _cur >= _items.length) _cur = 0;
      _loading = false;
    });
  }

  // transparent cut-outs (the new bowl photos) are PNGs; old full photos are JPGs
  static bool _isCutout(String url) => url.toLowerCase().split('?').first.endsWith('.png');

  Widget _smartImage(String url, {double? width, double? height, BoxFit? fit}) {
    if (url.startsWith('assets/')) {
      return Image.asset(url, width: width, height: height, fit: fit,
          errorBuilder: (_, __, ___) => Container(width: width, height: height, color: Colors.grey.shade300, child: const Icon(Icons.image)));
    }
    if (url.isEmpty) {
      return Container(width: width, height: height, color: Colors.grey.shade300, child: const Icon(Icons.image));
    }
    return Image.network(url, width: width, height: height, fit: fit,
        errorBuilder: (_, __, ___) => Container(width: width, height: height, color: Colors.grey.shade300, child: const Icon(Icons.image)));
  }
  DeckProduct get _p => _items[_cur % _items.length];
  DeckVariant? _v(DeckProduct p) => p.variants.isEmpty ? null : p.variants[(_variant[p.id] ?? 0).clamp(0, p.variants.length - 1)];

  Future<void> _move(int dir) async {
    if (_items.length < 2 || _fly.isAnimating) return;
    HapticFeedback.selectionClick();
    setState(() => _flyDir = dir);
    await _fly.forward(from: 0);
    setState(() { _cur = (_cur + dir + _items.length) % _items.length; _drag = 0; _flyDir = 0; });
    _fly.value = 0;
  }

  Future<void> _setQty(DeckProduct p, int q) async {
    final v = _v(p);
    if (v == null) return;
    q = q.clamp(0, 20);
    HapticFeedback.lightImpact();
    final before = _qty[p.id] ?? 0;
    setState(() => _qty[p.id] = q);
    final Product? cp = ShopCatalog.product(p.id);
    bool ok;
    if (cp != null) {
      // catalogue product: put exactly this size in the cart (q is the total wanted)
      final String w = v.label.isNotEmpty ? v.label : (cp.weightPriceMap.keys.isNotEmpty ? cp.weightPriceMap.keys.first : '250g');
      if (q > before) {
        CartManager().addToCart(cp, quantity: q - before, weight: w);
      } else {
        for (int k = 0; k < before - q; k++) {
          CartManager().decrementProductQuantity(cp.name, w);
        }
      }
      widget.cartCount?.value = CartManager().itemCount;
      ok = true;
    } else {
      ok = await (widget.onAdd?.call(p.id, v.id, q) ?? Future.value(true));
    }
    if (!ok && mounted) { setState(() => _qty[p.id] = before); return; }
    if (before == 0 && q > 0 && mounted) _toast('${p.name} added to cart');
  }

  void _open(DeckProduct p) {
    final Product? cp = ShopCatalog.product(p.id);
    if (cp != null) {
      AppNavigator.push(context, ProductDetailPage(product: cp, allProducts: ProductManager().products));
    } else {
      widget.onOpen?.call(p.id);
    }
  }

  void _toast(String t) {
    final e = OverlayEntry(builder: (_) => Positioned(
      top: MediaQuery.of(context).padding.top + 66, left: 0, right: 0,
      child: Center(child: Material(color: Colors.transparent, child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
        child: Text(t, style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w700, color: const Color(0xFF2A0806))),
      ))),
    ));
    Overlay.of(context).insert(e);
    Future.delayed(const Duration(milliseconds: 1500), e.remove);
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    final p = _items.isEmpty ? null : _p;
    return Scaffold(
      body: TweenAnimationBuilder<Color?>(
        tween: ColorTween(end: p?.c1 ?? const Color(0xFF7A1A10)), duration: const Duration(milliseconds: 800),
        builder: (_, a, child) => TweenAnimationBuilder<Color?>(
          tween: ColorTween(end: p?.c2 ?? const Color(0xFF2A0806)), duration: const Duration(milliseconds: 800),
          builder: (_, b, __) => DecoratedBox(
            decoration: const BoxDecoration(color: Color(0xFFFBF5EA)), // light page; maroon band on top
            child: child,
          ),
        ),
        child: _loading
            ? const Center(child: CircularProgressIndicator(color: _gold))
            : Padding(
                padding: EdgeInsets.zero,
                child: Column(children: [
                  Container(
                    color: _lMaroon,
                    padding: EdgeInsets.only(top: top + 12, bottom: 14),
                    child: Column(children: [
                      _header(),
                      const SizedBox(height: 12),
                      _segment(),
                    ]),
                  ),
                  Expanded(child: _items.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 32),
                            child: Column(mainAxisSize: MainAxisSize.min, children: [
                              const Icon(Icons.inventory_2_outlined, size: 44, color: _lMuted),
                              const SizedBox(height: 10),
                              Text('Amma is preparing new flavours here', textAlign: TextAlign.center, style: GoogleFonts.poppins(color: _lInk, fontSize: 15, fontWeight: FontWeight.w600)),
                              const SizedBox(height: 6),
                              Text('Check back soon, or explore our other favourites.', textAlign: TextAlign.center, style: GoogleFonts.poppins(color: _lMuted, fontSize: 12.5)),
                              const SizedBox(height: 16),
                              OutlinedButton(
                                onPressed: () => Navigator.of(context).maybePop(),
                                style: OutlinedButton.styleFrom(foregroundColor: _lMaroon, side: const BorderSide(color: _lMaroon), shape: const StadiumBorder()),
                                child: const Text('Explore other categories'),
                              ),
                            ]),
                          ),
                        )
                      : AnimatedSwitcher(duration: const Duration(milliseconds: 350), child: _list ? _listView() : _deckView())),
                ]),
              ),
      ),
    );
  }

  Widget _glassBtn(Widget child, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(width: 40, height: 40, alignment: Alignment.center,
            decoration: BoxDecoration(color: Colors.white.withOpacity(.12), borderRadius: BorderRadius.circular(13),
                border: Border.all(color: Colors.white.withOpacity(.2))),
            child: child),
      );

  Widget _header() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: [
          _glassBtn(const Icon(Icons.arrow_back_rounded, color: Colors.white, size: 20), () => Navigator.maybePop(context)),
          Expanded(child: Column(children: [
            Text(_eyebrow, style: GoogleFonts.poppins(fontSize: 9, letterSpacing: 2.4, fontWeight: FontWeight.w800, color: _gold)),
            Text(_title, style: GoogleFonts.rozhaOne(fontSize: 24, height: 1, color: Colors.white)),
          ])),
          _glassBtn(Stack(clipBehavior: Clip.none, children: [
            const Icon(Icons.shopping_bag_outlined, color: Colors.white, size: 20),
            if (widget.cartCount != null)
              Positioned(right: -8, top: -8, child: ValueListenableBuilder<int>(
                valueListenable: widget.cartCount!,
                builder: (_, n, __) => Container(width: 18, height: 18, alignment: Alignment.center,
                    decoration: const BoxDecoration(color: _gold, shape: BoxShape.circle),
                    child: Text('$n', style: GoogleFonts.poppins(fontSize: 10, fontWeight: FontWeight.w800, color: const Color(0xFF3B1F00)))),
              )),
          ]), () => widget.onCart?.call()),
        ]),
      );

  Widget _segment() => Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: Colors.black.withOpacity(.2), borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          for (final (i, label, icon) in [(0, 'Taste deck', Icons.style_outlined), (1, 'List view', Icons.view_list_rounded)])
            Expanded(child: GestureDetector(
              onTap: () => setState(() => _list = i == 1),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(color: (_list ? 1 : 0) == i ? const Color(0xFFFFF4E2) : Colors.transparent, borderRadius: BorderRadius.circular(11)),
                alignment: Alignment.center,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icon, size: 16, color: (_list ? 1 : 0) == i ? const Color(0xFF2A0806) : Colors.white),
                  const SizedBox(width: 6),
                  Text(label, style: GoogleFonts.poppins(fontSize: 12.5, fontWeight: FontWeight.w700,
                      color: (_list ? 1 : 0) == i ? const Color(0xFF2A0806) : Colors.white)),
                ]),
              ),
            )),
        ]),
      );

  // ───────────── deck ─────────────
  Widget _deckView() {
    final n = _items.length;
    return Column(key: const ValueKey('deck'), children: [
      Expanded(child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 22, 16, 0),
        child: LayoutBuilder(builder: (_, c) => Stack(clipBehavior: Clip.none, children: [
          for (int k = math.min(2, n - 1); k >= 0; k--) _stackCard(k, c),
        ])),
      )),
      const SizedBox(height: 10),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (int i = 0; i < n; i++)
          AnimatedContainer(duration: const Duration(milliseconds: 300), margin: const EdgeInsets.symmetric(horizontal: 2.5),
              width: i == _cur ? 18 : 6, height: 6,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(3), color: i == _cur ? _lMaroon : const Color(0xFFD9C7A6))),
      ]),
      const SizedBox(height: 12),
      _actions(),
      const SizedBox(height: 8),
      Text('Swipe for the next one · Tap the card for details', style: GoogleFonts.poppins(fontSize: 12, color: _lMuted)),
      SizedBox(height: 12 + MediaQuery.of(context).padding.bottom),
    ]);
  }

  Widget _stackCard(int k, BoxConstraints c) {
    final p = _items[(_cur + k) % _items.length];
    if (k == 0) {
      return AnimatedBuilder(
        animation: _fly,
        builder: (_, child) {
          final dx = _drag + _flyDir * 480 * Curves.easeIn.transform(_fly.value);
          return Opacity(
            opacity: (1 - _fly.value).clamp(0, 1),
            child: Transform(
              alignment: const Alignment(0, 1.4),
              transform: Matrix4.identity()..translate(dx)..rotateZ(dx / 1200),
              child: child,
            ),
          );
        },
        child: GestureDetector(
          onTap: () => _open(p),
          onHorizontalDragUpdate: (d) => setState(() => _drag += d.delta.dx),
          onHorizontalDragEnd: (d) {
            final v = d.primaryVelocity ?? 0;
            if (_drag.abs() > 90 || v.abs() > 700) {
              _move((_drag + v / 10) < 0 ? 1 : -1);
            } else {
              setState(() => _drag = 0);
            }
          },
          child: _card(p, c),
        ),
      );
    }
    // cards waiting behind
    final t = 1 - (_flyDir != 0 ? _fly.value : 0) * (k == 1 ? 1 : 0);
    return AnimatedBuilder(animation: _fly, builder: (_, child) {
      final kk = k - (_flyDir != 0 ? _fly.value : 0);
      return Transform.translate(offset: Offset(0, -16.0 * kk),
          child: Transform.scale(scale: 1 - .06 * kk, child: Transform.rotate(angle: (k.isOdd ? 3 : -3) * math.pi / 180 * kk.clamp(0, 1), child: child)));
    }, child: Opacity(opacity: t > 0 ? 1 : 0, child: IgnorePointer(child: _card(p, c))));
  }

  // White card: photo on cream at the top, details below (text never sits on the photo).
  Widget _card(DeckProduct p, BoxConstraints c) {
    final v = _v(p);
    final photo = p.photos.isEmpty ? p.thumb : p.photos[(_alt && p.photos.length > 1) ? 1 : 0];
    final bool wished = _wish.contains(p.id);
    return Container(
      width: c.maxWidth, height: c.maxHeight,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22), border: Border.all(color: _lLine)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: Stack(fit: StackFit.expand, children: [
          _Sunburst(palette: _burstColors[math.max(0, _items.indexOf(p)) % _burstColors.length]),
          if (_isCutout(photo))
            Padding(padding: const EdgeInsets.fromLTRB(24, 30, 24, 8), child: _smartImage(photo, fit: BoxFit.contain))
          else
            AnimatedSwitcher(duration: const Duration(milliseconds: 600), child: _smartImage(photo, fit: BoxFit.cover, width: c.maxWidth, height: c.maxHeight)),
          if (p.tag.isNotEmpty)
            Positioned(left: 12, top: 12, child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: _lLine)),
              child: Text(_clean(p.tag).toUpperCase(), style: GoogleFonts.poppins(fontSize: 10.5, letterSpacing: 1.2, fontWeight: FontWeight.w600, color: _lMaroon)),
            )),
          Positioned(right: 10, top: 10, child: GestureDetector(
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => wished ? _wish.remove(p.id) : _wish.add(p.id));
              widget.onWishlist?.call(p.id);
            },
            child: Container(
              width: 38, height: 38,
              decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, border: Border.all(color: _lLine)),
              child: Icon(wished ? Icons.favorite_rounded : Icons.favorite_border_rounded, size: 19, color: const Color(0xFFC0392B)),
            ),
          )),
        ])),
        Container(
          color: const Color(0xFFFFF8EC),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.playfairDisplay(fontSize: 24, height: 1.1, fontWeight: FontWeight.w700, color: _lInk)),
                const SizedBox(height: 3),
                Text(p.description, maxLines: 2, overflow: TextOverflow.ellipsis, style: GoogleFonts.poppins(fontSize: 12.5, height: 1.45, color: _lMuted)),
              ])),
              if (v != null) ...[
                const SizedBox(width: 10),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(_rs(v.price), style: GoogleFonts.poppins(fontSize: 21, fontWeight: FontWeight.w700, color: _lInk)),
                  if (v.mrp > v.price) Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(_rs(v.mrp), style: GoogleFonts.poppins(fontSize: 11.5, color: const Color(0xFF9A8670), decoration: TextDecoration.lineThrough)),
                    const SizedBox(width: 4),
                    Text('${((v.mrp - v.price) / v.mrp * 100).round()}% off', style: GoogleFonts.poppins(fontSize: 11.5, fontWeight: FontWeight.w600, color: const Color(0xFF2F6B45))),
                  ]),
                ]),
              ],
            ]),
            const SizedBox(height: 10),
            Row(children: [
              for (int k = 0; k < 5; k++)
                Container(width: 10, height: 4, margin: const EdgeInsets.only(right: 2),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(2), color: k < p.spice ? const Color(0xFFE4572E) : const Color(0xFFEADCCB))),
              const SizedBox(width: 5),
              Text(_heatWords[p.spice.clamp(0, 5)], style: GoogleFonts.poppins(fontSize: 12, color: _lMuted)),
              if (p.cureNote.isNotEmpty) ...[
                const SizedBox(width: 10),
                Flexible(child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(color: const Color(0xFFFDF1D8), borderRadius: BorderRadius.circular(20)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(p.cureNote.toLowerCase().contains('sun') ? Icons.wb_sunny_outlined : Icons.verified_outlined, size: 13, color: const Color(0xFF8A5A10)),
                    const SizedBox(width: 4),
                    Flexible(child: Text(_clean(p.cureNote), maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.poppins(fontSize: 11.5, fontWeight: FontWeight.w500, color: const Color(0xFF8A5A10)))),
                  ]),
                )),
              ],
            ]),
            if (p.variants.length > 1) ...[
              const SizedBox(height: 12),
              Row(children: [
                for (int i = 0; i < p.variants.length && i < 3; i++)
                  Expanded(child: GestureDetector(
                    onTap: () => setState(() { _variant[p.id] = i; _qty[p.id] = 0; }),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      margin: EdgeInsets.only(right: i < math.min(p.variants.length, 3) - 1 ? 8 : 0),
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: (_variant[p.id] ?? 0) == i ? _lMaroon : Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: (_variant[p.id] ?? 0) == i ? _lMaroon : const Color(0xFFD9C7A6)),
                      ),
                      child: Text(p.variants[i].label, style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w600, color: (_variant[p.id] ?? 0) == i ? Colors.white : _lInk)),
                    ),
                  )),
              ]),
            ],
          ]),
        ),
      ]),
    );
  }

  Widget _round(Widget child, VoidCallback onTap, {double size = 46, String label = ''}) => Semantics(
        button: true, label: label,
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(width: size, height: size, alignment: Alignment.center,
                decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle,
                    boxShadow: [BoxShadow(color: Colors.black.withOpacity(.6), blurRadius: 20, offset: const Offset(0, 12), spreadRadius: -8)]),
                child: child),
            if (label.isNotEmpty) ...[
              const SizedBox(height: 5),
              Text(label, style: GoogleFonts.poppins(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.white.withOpacity(.85))),
            ],
          ]),
        ),
      );

  Widget _actions() {
    final p = _p, q = _qty[p.id] ?? 0;
    Widget circle(IconData ic, VoidCallback onTap, String label) => Semantics(
          button: true, label: label,
          child: GestureDetector(
            onTap: () { HapticFeedback.selectionClick(); onTap(); },
            child: Container(width: 50, height: 50,
                decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, border: Border.all(color: const Color(0xFFD9C7A6))),
                child: Icon(ic, size: 24, color: _lInk)),
          ),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(children: [
        circle(Icons.chevron_left_rounded, () => _move(-1), 'Previous'),
        const SizedBox(width: 10),
        Expanded(child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: q == 0
              ? GestureDetector(
                  key: const ValueKey('add'),
                  onTap: () => _setQty(p, 1),
                  child: Container(
                    height: 50, alignment: Alignment.center,
                    decoration: BoxDecoration(color: _lMaroon, borderRadius: BorderRadius.circular(14)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.add_shopping_cart_rounded, size: 20, color: Colors.white),
                      const SizedBox(width: 8),
                      Text('Add to cart', style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.white)),
                    ]),
                  ),
                )
              : Container(
                  key: const ValueKey('qty'),
                  height: 50,
                  decoration: BoxDecoration(color: const Color(0xFF2F6B45), borderRadius: BorderRadius.circular(14)),
                  child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                    GestureDetector(onTap: () => _setQty(p, q - 1), behavior: HitTestBehavior.opaque,
                        child: const Padding(padding: EdgeInsets.all(10), child: Icon(Icons.remove_rounded, color: Colors.white))),
                    Text('$q in cart', style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.white)),
                    GestureDetector(onTap: () => _setQty(p, q + 1), behavior: HitTestBehavior.opaque,
                        child: const Padding(padding: EdgeInsets.all(10), child: Icon(Icons.add_rounded, color: Colors.white))),
                  ]),
                ),
        )),
        const SizedBox(width: 10),
        circle(Icons.chevron_right_rounded, () => _move(1), 'Next'),
      ]),
    );
  }

  // ───────────── list ─────────────
  // ── list view: light cream panel, white cards, one clear action per product ──
  static const Color _lInk = Color(0xFF2B1A10);
  static const Color _lMuted = Color(0xFF6B5545);
  static const Color _lMaroon = Color(0xFF7A1424);
  static const Color _lLine = Color(0xFFEADCC4);

  Widget _listView() => Container(
        key: const ValueKey('list'),
        decoration: const BoxDecoration(color: Color(0xFFFBF5EA), borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        child: ListView.builder(
          padding: EdgeInsets.fromLTRB(14, 14, 14, 24 + MediaQuery.of(context).padding.bottom),
          itemCount: _items.length,
          itemBuilder: (_, i) {
            final p = _items[i], v = _v(p), q = _qty[p.id] ?? 0;
            final String t = p.thumb.isNotEmpty ? p.thumb : (p.photos.isEmpty ? '' : p.photos.first);
            return TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1), duration: Duration(milliseconds: 350 + i * 80), curve: Curves.easeOut,
              builder: (_, tt, child) => Opacity(opacity: tt.clamp(0, 1), child: Transform.translate(offset: Offset(0, 14 * (1 - tt)), child: child)),
              child: GestureDetector(
                onTap: () => _open(p),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: q > 0 ? const Color(0xFF2F6B45) : _lLine, width: q > 0 ? 1.5 : 1)),
                  child: IntrinsicHeight(
                    child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Container(
                        width: 92, height: 92,
                        decoration: BoxDecoration(color: const Color(0xFFFBF1E0), borderRadius: BorderRadius.circular(12)),
                        clipBehavior: Clip.antiAlias,
                        padding: _isCutout(t) ? const EdgeInsets.all(6) : EdgeInsets.zero,
                        child: _isCutout(t) ? _smartImage(t, fit: BoxFit.contain) : _smartImage(t, width: 92, height: 92, fit: BoxFit.cover),
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.poppins(fontSize: 15.5, fontWeight: FontWeight.w600, color: _lInk)),
                        const SizedBox(height: 2),
                        Text(p.description, maxLines: 2, overflow: TextOverflow.ellipsis, style: GoogleFonts.poppins(fontSize: 12.5, height: 1.4, color: _lMuted)),
                        const SizedBox(height: 6),
                        Row(children: [
                          for (int k = 0; k < 5; k++)
                            Container(width: 10, height: 4, margin: const EdgeInsets.only(right: 2),
                                decoration: BoxDecoration(borderRadius: BorderRadius.circular(2), color: k < p.spice ? const Color(0xFFE4572E) : const Color(0xFFEADCCB))),
                          const SizedBox(width: 5),
                          Text(_heatWords[p.spice.clamp(0, 5)], style: GoogleFonts.poppins(fontSize: 11.5, color: _lMuted)),
                        ]),
                        const Spacer(),
                        const SizedBox(height: 6),
                        Row(children: [
                          if (v != null) Text(_rs(v.price), style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700, color: _lInk)),
                          if (v != null && v.mrp > v.price) ...[
                            const SizedBox(width: 6),
                            Text(_rs(v.mrp), style: GoogleFonts.poppins(fontSize: 11.5, color: const Color(0xFF9A8670), decoration: TextDecoration.lineThrough)),
                          ],
                          const Spacer(),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 220),
                            child: q == 0
                                ? GestureDetector(
                                    key: const ValueKey('add'),
                                    onTap: () => _setQty(p, 1),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                      decoration: BoxDecoration(color: _lMaroon, borderRadius: BorderRadius.circular(10)),
                                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                                        const Icon(Icons.add_rounded, size: 16, color: Colors.white),
                                        const SizedBox(width: 4),
                                        Text('Add', style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.white)),
                                      ]),
                                    ),
                                  )
                                : Container(
                                    key: const ValueKey('qty'),
                                    decoration: BoxDecoration(color: const Color(0xFFE6F2E8), borderRadius: BorderRadius.circular(10)),
                                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                                      GestureDetector(onTap: () => _setQty(p, q - 1), behavior: HitTestBehavior.opaque,
                                          child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.remove_rounded, size: 16, color: Color(0xFF2F6B45)))),
                                      Text('$q', style: GoogleFonts.poppins(fontSize: 13.5, fontWeight: FontWeight.w700, color: const Color(0xFF2F6B45))),
                                      GestureDetector(onTap: () => _setQty(p, q + 1), behavior: HitTestBehavior.opaque,
                                          child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.add_rounded, size: 16, color: Color(0xFF2F6B45)))),
                                    ]),
                                  ),
                          ),
                        ]),
                      ])),
                    ]),
                  ),
                ),
              ),
            );
          },
        ),
      );

  // Heat meter: 5 bars + a word, readable on dark cards (replaces the chilli emojis).
  static const _heatWords = ['No heat', 'Mild', 'Medium', 'Hot', 'Very hot', 'Extra hot'];
  Widget _chillies(int n, double size, {bool dark = false}) {
    final big = size >= 14;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text('Heat · ${_heatWords[n.clamp(0, 5)]}', style: GoogleFonts.poppins(fontSize: big ? 11.5 : 10.5, fontWeight: FontWeight.w600, color: Colors.white.withOpacity(.9))),
      const SizedBox(height: 4),
      Row(mainAxisSize: MainAxisSize.min, children: [
        for (int i = 0; i < 5; i++)
          Container(
            width: big ? 16 : 11, height: big ? 6 : 5, margin: const EdgeInsets.only(right: 3),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(3),
                color: i < n ? const Color(0xFFE4572E) : Colors.white.withOpacity(.22)),
          ),
      ]),
    ]);
  }

  // Removes emojis from admin-entered tags/notes so labels look clean and professional.
  static String _clean(String t) => t
      .replaceAll(RegExp(r'[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{FE0F}\u{200D}\u{2B00}-\u{2BFF}]', unicode: true), '')
      .trim();
}


// ───── Sunburst photo background: a different colour on every card ─────
// Each entry: [ray colour A, ray colour B, centre glow]
const List<List<Color>> _burstColors = [
  [Color(0xFFE8613A), Color(0xFFD9502C), Color(0xFFFFE2B0)], // chilli orange
  [Color(0xFF2E8B57), Color(0xFF23764A), Color(0xFFE6F7C8)], // leaf green
  [Color(0xFFE8A820), Color(0xFFD69510), Color(0xFFFFF1C4)], // turmeric
  [Color(0xFFC2185B), Color(0xFFAD1457), Color(0xFFFFD6E4)], // rose
  [Color(0xFF8E2418), Color(0xFF7A1C12), Color(0xFFFFD9A8)], // deep red
  [Color(0xFF1E6FB8), Color(0xFF185E9E), Color(0xFFD8ECFF)], // blue
  [Color(0xFF6A3FB5), Color(0xFF5A329C), Color(0xFFEADCFF)], // purple
  [Color(0xFF00897B), Color(0xFF00796B), Color(0xFFD3F5EF)], // teal
];

class _Sunburst extends StatelessWidget {
  final List<Color> palette;
  const _Sunburst({required this.palette});
  @override
  Widget build(BuildContext context) => ClipRect(child: CustomPaint(painter: _SunburstPainter(palette)));
}

class _SunburstPainter extends CustomPainter {
  final List<Color> p;
  _SunburstPainter(this.p);
  @override
  void paint(Canvas canvas, Size size) {
    final Offset c = Offset(size.width / 2, size.height * 0.58);
    final double r = math.sqrt(size.width * size.width + size.height * size.height);
    canvas.drawRect(Offset.zero & size, Paint()..color = p[1]);
    final Paint ray = Paint()..color = p[0];
    const int n = 18;
    for (int i = 0; i < n; i++) {
      final double a = i * 2 * math.pi / n;
      final double b = a + math.pi / n;
      final Path path = Path()
        ..moveTo(c.dx, c.dy)
        ..lineTo(c.dx + r * math.cos(a), c.dy + r * math.sin(a))
        ..lineTo(c.dx + r * math.cos(b), c.dy + r * math.sin(b))
        ..close();
      canvas.drawPath(path, ray);
    }
    final double g = size.shortestSide * 0.62;
    canvas.drawCircle(c, g, Paint()..shader = RadialGradient(colors: [p[2], p[2].withOpacity(0.55), p[2].withOpacity(0)], stops: const [0.0, 0.3, 1.0]).createShader(Rect.fromCircle(center: c, radius: g)));
  }

  @override
  bool shouldRepaint(covariant _SunburstPainter old) => old.p != p;
}
