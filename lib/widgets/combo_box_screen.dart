// combo_box_screen.dart — Amma's Combo Box (matches combo_box_complete.mp4, second part)
//   3D kraft box on the colourful stage stays on top; 40+ jars scroll below with categories + search.
//   Tap a jar → it flies into the next compartment. Box full → lid closes, ribbon + bow, confetti.
//   "Add 250 g box · ₹689" → POST /api/combo-box/cart (adds every jar of that size + the combo discount).

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'combo_shared.dart';
import '../cart_manager.dart';
import '../models.dart';

const Color _maroon = Color(0xFF7A1426);
const Color _ink = Color(0xFF2A1A14);
const Color _page = Color(0xFFF6F1EA);
const Color _line = Color(0xFFE5D8C9);
const Color _muted = Color(0xFF9A8878);
const Color _green = Color(0xFF1F7A45);

class ComboBoxScreen extends StatefulWidget {
  final String apiBase;
  final Map<String, String>? headers;
  final ComboData? initialData;
  final VoidCallback? onAdded;
  final VoidCallback? onBack;
  /// Edit mode (opened from the cart): start with this size + these jars, and replace the cart line
  /// whose chefNote is [replaceNote] instead of adding a second box.
  final String? initialSize;
  final List<String>? initialIds;
  final String? replaceNote;
  const ComboBoxScreen({super.key, required this.apiBase, this.headers, this.initialData, this.onAdded, this.onBack, this.initialSize, this.initialIds, this.replaceNote});
  @override
  State<ComboBoxScreen> createState() => _ComboBoxScreenState();
}

class _Flight {
  final String image;
  final Rect from, to;
  final AnimationController c;
  _Flight(this.image, this.from, this.to, this.c);
}

class _ComboBoxScreenState extends State<ComboBoxScreen> with TickerProviderStateMixin {
  ComboData? _data;
  bool _loading = true;
  String? _error;
  int _size = 0;
  List<String?> _slots = <String?>[null, null, null, null]; // productId per compartment
  final Set<int> _flying = <int>{};
  final List<_Flight> _flights = <_Flight>[];
  bool _sealed = false, _tied = false, _adding = false;
  String _cat = 'All', _query = '';
  bool _searchOpen = false;
  String? _toast;
  Timer? _toastTimer;
  final TextEditingController _search = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final Map<String, double> _aspect = <String, double>{};
  final Map<String, GlobalKey> _imgKeys = <String, GlobalKey>{};
  final GlobalKey _stackKey = GlobalKey();
  final GlobalKey _boxKey = GlobalKey();
  final List<List<double>> _conf = ComboConfetti.make(40, 11);

  late AnimationController _lid; // 1 open → 0 closed
  late AnimationController _bow;
  late AnimationController _burst;
  late AnimationController _bg;
  late List<AnimationController> _land;

  ComboSettings get _s => _data!.settings;
  String get _sizeLabel => _s.sizes.isEmpty ? '' : _s.sizes[math.min(_size, _s.sizes.length - 1)];
  List<ComboProduct> get _picked =>
      _slots.where((String? id) => id != null).map((String? id) => _data!.products.firstWhere((ComboProduct p) => p.productId == id)).toList();
  int get _count => _slots.where((String? x) => x != null).length;

  @override
  void initState() {
    super.initState();
    _lid = AnimationController(vsync: this, duration: const Duration(milliseconds: 850), value: 1.0);
    _bow = AnimationController(vsync: this, duration: const Duration(milliseconds: 450));
    _burst = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300));
    _bg = AnimationController(vsync: this, duration: const Duration(seconds: 9))..repeat();
    _land = List<AnimationController>.generate(4, (int i) => AnimationController(vsync: this, duration: const Duration(milliseconds: 500), value: 1.0));
    if (widget.initialData != null) {
      _apply(widget.initialData!, init: true);
    } else {
      _load();
    }
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    _search.dispose();
    _searchFocus.dispose();
    _lid.dispose();
    _bow.dispose();
    _burst.dispose();
    _bg.dispose();
    for (final AnimationController c in _land) {
      c.dispose();
    }
    for (final _Flight f in _flights) {
      f.c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final ComboData? d = await fetchCombo(widget.apiBase, widget.headers);
      if (!mounted) return;
      if (d == null) {
        setState(() {
          _loading = false;
          _error = 'Could not load the combo box. Pull to retry.';
        });
        return;
      }
      _apply(d);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'No internet connection. Tap to retry.';
      });
    }
  }

  void _apply(ComboData d, {bool init = false}) {
    void set() {
      _data = d;
      _loading = false;
      _error = null;
      _slots = List<String?>.filled(d.settings.jars, null);
      // edit mode: put the customer's box back exactly as it was
      final String? sz = widget.initialSize;
      if (sz != null && d.settings.sizes.contains(sz)) _size = d.settings.sizes.indexOf(sz);
      final List<String> ids = widget.initialIds ?? const <String>[];
      int k = 0;
      for (final String id in ids) {
        if (k >= _slots.length) break;
        final Iterable<ComboProduct> m = d.products.where((ComboProduct p) => p.productId == id);
        if (m.isEmpty) continue;
        final ComboPrice? pr = m.first.prices[sz ?? (d.settings.sizes.isEmpty ? '' : d.settings.sizes[_size])];
        if (pr == null || !pr.inStock) continue;
        _slots[k++] = id;
      }
    }

    if (init) {
      set();
    } else {
      setState(set);
    }
    for (final ComboProduct p in d.products) {
      imageAspect(p.image).then((double a) {
        if (mounted) setState(() => _aspect[p.image] = a);
      });
    }
  }

  void _showToast(String t) {
    _toastTimer?.cancel();
    setState(() => _toast = t);
    _toastTimer = Timer(const Duration(milliseconds: 2400), () {
      if (mounted) setState(() => _toast = null);
    });
  }

  ComboPrice? _price(ComboProduct p) => p.prices[_sizeLabel];

  // ───────────── picking ─────────────
  Future<void> _pick(ComboProduct p) async {
    if (_sealed) {
      _showToast('Tap “Edit box” to change jars');
      return;
    }
    final int already = _slots.indexOf(p.productId);
    if (already >= 0) {
      _remove(already);
      return;
    }
    final ComboPrice? pr = _price(p);
    if (pr == null) {
      _showToast('${p.name} is not available in $_sizeLabel');
      return;
    }
    if (!pr.inStock) {
      _showToast('${p.name} ($_sizeLabel) is out of stock');
      return;
    }
    int k = -1;
    for (int i = 0; i < _slots.length; i++) {
      if (_slots[i] == null && !_flying.contains(i)) {
        k = i;
        break;
      }
    }
    if (k < 0) return;
    HapticFeedback.selectionClick();
    final Rect? from = _rectOf(_imgKeys[p.productId]);
    final Rect? to = _slotRect(k, p.image);
    if (from == null || to == null) {
      _fill(k, p);
      return;
    }
    _flying.add(k);
    final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
    final _Flight f = _Flight(p.image, from, to, c);
    setState(() {
      _flights.add(f);
      _slots[k] = p.productId; // reserve so the card shows ✓ at once
    });
    await c.forward();
    if (!mounted) return;
    setState(() => _flights.remove(f));
    c.dispose();
    _flying.remove(k);
    _fill(k, p);
  }

  void _fill(int k, ComboProduct p) {
    setState(() => _slots[k] = p.productId);
    _land[k].forward(from: 0);
    HapticFeedback.lightImpact();
    final int n = _count;
    final double pct = _s.percentFor(n);
    if (n == _s.jars) {
      _showToast('Box full! ${comboPct(pct)} off');
      Future<void>.delayed(const Duration(milliseconds: 500), _seal);
    } else if (pct > 0 && pct != _s.percentFor(n - 1)) {
      final int nextJars = _s.tiers.firstWhere((ComboTier t) => t.jars > n, orElse: () => ComboTier(0, 0)).jars;
      _showToast(nextJars > 0 ? '${comboPct(pct)} off unlocked — add ${nextJars - n} more for ${comboPct(_s.percentFor(nextJars))}' : '${comboPct(pct)} off unlocked');
    }
  }

  void _remove(int k) {
    if (_sealed || _flying.contains(k)) return;
    HapticFeedback.selectionClick();
    setState(() => _slots[k] = null);
  }

  Future<void> _seal() async {
    if (!mounted || _count < _s.jars || _flying.isNotEmpty) return;
    await _lid.animateTo(0, duration: const Duration(milliseconds: 850), curve: Curves.easeInOut);
    if (!mounted) return;
    setState(() {
      _tied = true;
      _sealed = true;
    });
    HapticFeedback.mediumImpact();
    await _bow.animateTo(1, duration: const Duration(milliseconds: 450), curve: const _BackOut());
    if (!mounted) return;
    _burst.forward(from: 0);
    _showToast('Box packed! You save ${comboRs(_totals()[2])}');
  }

  Future<void> _edit() async {
    HapticFeedback.selectionClick();
    _bow.value = 0;
    setState(() {
      _tied = false;
      _sealed = false;
    });
    await _lid.animateTo(1, duration: const Duration(milliseconds: 800), curve: const _BackOut());
  }

  void _setSize(int i) {
    if (i == _size) return;
    HapticFeedback.selectionClick();
    final String label = _s.sizes[i];
    final List<String> dropped = <String>[];
    setState(() {
      _size = i;
      for (int k = 0; k < _slots.length; k++) {
        final String? id = _slots[k];
        if (id == null) continue;
        final ComboProduct p = _data!.products.firstWhere((ComboProduct x) => x.productId == id);
        final ComboPrice? pr = p.prices[label];
        if (pr == null || !pr.inStock) {
          _slots[k] = null;
          dropped.add(p.name);
        }
      }
    });
    if (dropped.isNotEmpty) {
      if (_sealed) _edit();
      _showToast('${dropped.join(', ')} not available in $label — pick another');
    }
  }

  List<double> _totals() {
    double sum = 0, mrp = 0;
    for (final ComboProduct p in _picked) {
      final ComboPrice? pr = _price(p);
      if (pr == null) continue;
      sum += pr.price;
      mrp += math.max(pr.mrp, pr.price);
    }
    final double disc = (sum * _s.percentFor(_count) / 100 * 100).roundToDouble() / 100;
    final double total = sum - disc;
    return <double>[sum, total, math.max(0.0, mrp - total), mrp];
  }

  /// Puts the finished box into the cart as ONE line ("Amma's Combo Box · 250g") with its jars.
  Future<void> _addToCart() async {
    if (_adding || _count < _s.jars) return;
    setState(() => _adding = true);
    try {
      final List<ComboProduct> picked = List<ComboProduct>.of(_picked)..sort((ComboProduct a, ComboProduct b) => a.productId.compareTo(b.productId));
      if (picked.length != _s.jars || picked.any((ComboProduct p) => _price(p) == null)) {
        _showToast('Some jars are not available in $_sizeLabel — pick another');
        return;
      }
      final double total = _totals()[1];
      final Map<String, dynamic> spec = <String, dynamic>{
        'size': _sizeLabel,
        'ids': picked.map((ComboProduct p) => p.productId).toList(),
        'jars': picked.map((ComboProduct p) => p.name).toList(),
      };
      final String name = '${_s.titleStart} ${_s.titleAccent}'.trim().isEmpty ? "Amma's Combo Box" : '${_s.titleStart} ${_s.titleAccent}'.trim();
      // edit mode: take out the old box (keep how many boxes they had)
      int qty = 1;
      if (widget.replaceNote != null) {
        for (final CartItem old in List<CartItem>.of(CartManager().items)) {
          if (old.chefNote == widget.replaceNote) {
            qty = old.quantity;
            CartManager().removeFromCart(old);
            break;
          }
        }
      }
      CartManager().addToCart(
        comboProduct(name: name, image: picked.first.image, size: _sizeLabel, price: total),
        quantity: qty,
        weight: _sizeLabel,
        chefNote: kComboNote + jsonEncode(spec),
      );
      HapticFeedback.mediumImpact();
      _showToast(widget.replaceNote != null ? 'Box updated' : 'Box added to cart');
      await Future<void>.delayed(const Duration(milliseconds: 700));
      if (!mounted) return;
      if (widget.onAdded != null) {
        widget.onAdded!();
      } else {
        Navigator.maybePop(context);
      }
    } catch (_) {
      if (mounted) _showToast('Could not add the box. Please try again.');
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  Rect? _rectOf(GlobalKey? k) {
    final BuildContext? c = k?.currentContext;
    final BuildContext? sc = _stackKey.currentContext;
    if (c == null || sc == null) return null;
    final RenderObject? ro = c.findRenderObject();
    final RenderObject? so = sc.findRenderObject();
    if (ro is! RenderBox || so is! RenderBox || !ro.hasSize) return null;
    final Offset a = ro.localToGlobal(Offset.zero, ancestor: so);
    final Offset b = ro.localToGlobal(ro.size.bottomRight(Offset.zero), ancestor: so);
    return Rect.fromPoints(a, b);
  }

  Rect? _slotRect(int k, String image) {
    final Rect? box = _rectOf(_boxKey);
    if (box == null) return null;
    final double sc = box.width / BoxGeo.w;
    final Rect r = BoxGeo.jarRect(k, _aspect[image] ?? 1.3);
    return Rect.fromLTWH(box.left + r.left * sc, box.top + r.top * sc, r.width * sc, r.height * sc);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _page,
      body: SafeArea(
        bottom: false,
        child: _loading
            ? const Center(child: CircularProgressIndicator(color: _maroon))
            : (_data == null || _error != null)
                ? Center(
                    child: GestureDetector(
                      onTap: _load,
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(_error ?? 'Something went wrong. Tap to retry.', textAlign: TextAlign.center, style: GoogleFonts.poppins(fontSize: 14, color: _ink)),
                      ),
                    ),
                  )
                : Stack(key: _stackKey, children: <Widget>[
                    Column(children: <Widget>[
                      _topBar(),
                      _hero(),
                      const SizedBox(height: 6),
                      if (_s.sizes.length > 1) _sizes(),
                      const SizedBox(height: 6),
                      _steps(),
                      const SizedBox(height: 6),
                      _filters(),
                      Expanded(child: _grid()),
                      _bottom(),
                    ]),
                    for (final _Flight f in _flights) _flight(f),
                    if (_toast != null)
                      Positioned(
                        top: 58,
                        left: 24,
                        right: 24,
                        child: IgnorePointer(
                          child: Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                              decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(16), boxShadow: const <BoxShadow>[BoxShadow(color: Color(0x66000000), blurRadius: 18, offset: Offset(0, 8), spreadRadius: -8)]),
                              child: Text(_toast!, textAlign: TextAlign.center, style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white)),
                            ),
                          ),
                        ),
                      ),
                  ]),
      ),
    );
  }

  Widget _topBar() {
    return SizedBox(
      height: 52,
      child: Row(children: <Widget>[
        const SizedBox(width: 14),
        GestureDetector(
          onTap: () {
            if (widget.onBack != null) {
              widget.onBack!();
            } else {
              Navigator.maybePop(context);
            }
          },
          child: Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE8DDD0)), boxShadow: const <BoxShadow>[BoxShadow(color: Color(0x40603010), blurRadius: 6, offset: Offset(0, 2), spreadRadius: -3)]),
            child: const Icon(Icons.chevron_left_rounded, color: _ink, size: 22),
          ),
        ),
        Expanded(
          child: Center(
            child: Text.rich(TextSpan(children: <InlineSpan>[
              TextSpan(text: '${_s.titleStart} ', style: GoogleFonts.playfairDisplay(fontSize: 19, fontWeight: FontWeight.w700, color: _ink)),
              TextSpan(text: _s.titleAccent, style: GoogleFonts.playfairDisplay(fontSize: 19, fontWeight: FontWeight.w700, color: _maroon)),
            ])),
          ),
        ),
        const SizedBox(width: 50),
      ]),
    );
  }

  Widget _hero() {
    final double w = MediaQuery.of(context).size.width - 24;
    // compact stage: leaves most of the screen for the products
    final double h = math.min(w * 244 / 366, (MediaQuery.of(context).size.height * 0.12).clamp(84.0, 112.0));
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      width: w,
      height: h,
      decoration: BoxDecoration(color: _maroon, borderRadius: BorderRadius.circular(20)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: FittedBox(
          fit: BoxFit.contain,
          child: SizedBox(
            width: 366,
            height: 244,
            child: Stack(clipBehavior: Clip.none, children: <Widget>[
              const Positioned.fill(child: ColoredBox(color: _maroon)), // flat brand colour (no neon gradient)
              Positioned(
                left: 183 - 160,
                top: 198,
                width: 300,
                height: 34,
                child: Container(
                  decoration: const BoxDecoration(
                    borderRadius: BorderRadius.all(Radius.elliptical(150, 17)),
                    color: Color(0x33FFF4E2),
                  ),
                ),
              ),
              Positioned(
                left: (366 - 289) / 2 - 8,
                top: 36,
                width: 289,
                height: 185,
                child: AnimatedBuilder(
                  animation: Listenable.merge(<Listenable>[_lid, _bow, ..._land]),
                  builder: (BuildContext c, Widget? ch) => _box(),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: 40,
                child: IgnorePointer(
                  child: Center(
                    child: AnimatedBuilder(
                      animation: _burst,
                      builder: (BuildContext c, Widget? ch) => CustomPaint(painter: ComboConfetti(_burst.value, _conf, const <Color>[Color(0xFFFFE14D), Colors.white, Color(0xFF7CF2A6), Color(0xFFFFB3CF), Color(0xFFFFC069)])),
                    ),
                  ),
                ),
              ),
              if (_sealed)
                Positioned(
                  left: 14,
                  top: 12,
                  child: GestureDetector(
                    onTap: _edit,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(color: const Color(0xEBFFFFFF), borderRadius: BorderRadius.circular(14)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: <Widget>[const Icon(Icons.edit_outlined, size: 14, color: _maroon), const SizedBox(width: 5), Text('Edit box', style: GoogleFonts.poppins(fontSize: 11.5, fontWeight: FontWeight.w700, color: _maroon))]),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _box() {
    final List<String> jars = <String>[];
    final List<double> asp = <double>[];
    final List<double> land = <double>[];
    for (int k = 0; k < 4; k++) {
      final String? id = k < _slots.length ? _slots[k] : null;
      final bool show = id != null && !_flying.contains(k);
      final ComboProduct? p = show ? _data!.products.firstWhere((ComboProduct x) => x.productId == id) : null;
      jars.add(p?.image ?? '');
      asp.add(p == null ? 1.3 : (_aspect[p.image] ?? 1.3));
      land.add(_land[k].value);
    }
    int next = -1;
    for (int k = 0; k < _slots.length; k++) {
      if (_slots[k] == null && !_flying.contains(k)) {
        next = k;
        break;
      }
    }
    final BoxState bs = BoxState(th: _lid.value, tied: _tied, bow: _bow.value, next: _sealed ? -1 : next, label: '${_s.boxLabel} · $_sizeLabel', lidText: _s.lidText);
    final List<Widget> xs = <Widget>[];
    if (!_sealed && _lid.value > 0.9) {
      for (int k = 0; k < 4; k++) {
        if (jars[k].isEmpty) continue;
        final Rect r = BoxGeo.jarRect(k, asp[k]);
        xs.add(Positioned(
          left: r.right - 10,
          top: r.top - 6,
          child: GestureDetector(
            onTap: () => _remove(k),
            child: Container(
              width: 22,
              height: 22,
              alignment: Alignment.center,
              decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: <BoxShadow>[BoxShadow(color: Color(0x40000000), blurRadius: 6, offset: Offset(0, 2))]),
              child: const Icon(Icons.close_rounded, size: 14, color: _maroon),
            ),
          ),
        ));
      }
    }
    return SizedBox(
      key: _boxKey,
      child: KraftBox(state: bs, jars: jars, aspects: asp, land: land, hideJars: _lid.value < 0.45, overlays: xs),
    );
  }

  Widget _sizes() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: const Color(0xFFEFE6DA), borderRadius: BorderRadius.circular(12)),
      child: Row(children: <Widget>[
        for (int i = 0; i < _s.sizes.length; i++)
          Expanded(
            child: GestureDetector(
              onTap: () => _setSize(i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                padding: const EdgeInsets.symmetric(vertical: 8),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: i == _size ? Colors.white : Colors.transparent,
                  borderRadius: BorderRadius.circular(9),
                  boxShadow: i == _size ? const <BoxShadow>[BoxShadow(color: Color(0x4D603010), blurRadius: 6, offset: Offset(0, 2), spreadRadius: -2)] : null,
                ),
                child: Text('${_s.sizes[i]} box', style: GoogleFonts.poppins(fontSize: 12.5, fontWeight: FontWeight.w600, color: i == _size ? _maroon : const Color(0xFF7A6656))),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _steps() {
    final int n = _count;
    // one compact row: "2 jars · 10% off" — the step you have reached turns green
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(children: <Widget>[
        for (int i = 0; i < _s.tiers.length && i < 4; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              padding: const EdgeInsets.symmetric(vertical: 7),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: n >= _s.tiers[i].jars ? const Color(0xFFE6F2E8) : Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: n >= _s.tiers[i].jars ? _green : _line),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
                  if (n >= _s.tiers[i].jars) ...<Widget>[const Icon(Icons.check_rounded, size: 13, color: _green), const SizedBox(width: 3)],
                  Text('${_s.tiers[i].jars} jars · ${comboPct(_s.tiers[i].percent)} off',
                      style: GoogleFonts.poppins(fontSize: 11.5, fontWeight: FontWeight.w600, color: n >= _s.tiers[i].jars ? _green : const Color(0xFF5A4636))),
                ]),
              ),
            ),
          ),
        ],
      ]),
    );
  }

  Widget _filters() {
    final List<String> cats = <String>['All', ..._s.categories];
    return SizedBox(
      height: 42,
      child: _searchOpen
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              child: Container(
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: _line), boxShadow: const <BoxShadow>[BoxShadow(color: Color(0x337A1426), spreadRadius: 2)]),
                child: Row(children: <Widget>[
                  const SizedBox(width: 10),
                  const Icon(Icons.search_rounded, size: 18, color: _muted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: TextField(
                      controller: _search,
                      focusNode: _searchFocus,
                      onChanged: (String v) => setState(() => _query = v.trim().toLowerCase()),
                      style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w600, color: _ink),
                      decoration: InputDecoration(
                          isDense: true, border: InputBorder.none, hintText: 'Search ${_data!.products.length} jars…', hintStyle: GoogleFonts.poppins(fontSize: 13, color: _muted)),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => setState(() {
                      _searchOpen = false;
                      _query = '';
                      _search.clear();
                      FocusScope.of(context).unfocus();
                    }),
                    child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.close_rounded, size: 18, color: _muted)),
                  ),
                ]),
              ),
            )
          : ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5), children: <Widget>[
              GestureDetector(
                onTap: () {
                  setState(() {
                    _searchOpen = true;
                    _cat = 'All';
                  });
                  Future<void>.delayed(const Duration(milliseconds: 50), () {
                    if (mounted) _searchFocus.requestFocus();
                  });
                },
                child: Container(
                  width: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: _line)),
                  child: const Icon(Icons.search_rounded, size: 18, color: _ink),
                ),
              ),
              for (final String c in cats) ...<Widget>[
                const SizedBox(width: 7),
                GestureDetector(
                  onTap: () => setState(() => _cat = c),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: _cat == c ? _maroon : Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: _cat == c ? _maroon : _line)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
                      if (c != 'All') ...<Widget>[
                        Icon(_catIcon(c), size: 15, color: _cat == c ? Colors.white : _catColor(c)),
                        const SizedBox(width: 5),
                      ],
                      Text(c == 'All' ? 'All ${_data!.products.length}' : c,
                          style: GoogleFonts.poppins(fontSize: 12.5, fontWeight: FontWeight.w600, color: _cat == c ? Colors.white : const Color(0xFF3A2A1E))),
                    ]),
                  ),
                ),
              ],
            ]),
    );
  }

  Widget _grid() {
    final List<ComboProduct> list = _data!.products.where((ComboProduct p) {
      if (_cat != 'All' && p.category.toLowerCase() != _cat.toLowerCase()) return false;
      if (_query.isNotEmpty && !p.name.toLowerCase().contains(_query)) return false;
      return true;
    }).toList();

    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisExtent: 178, crossAxisSpacing: 8, mainAxisSpacing: 8),
      itemCount: list.length,
      itemBuilder: (BuildContext c, int i) => _card(list[i]),
    );
  }

  Widget _card(ComboProduct p) {
    final ComboPrice? pr = _price(p);
    final bool available = pr != null && pr.inStock;
    final int pickedIndex = _slots.indexOf(p.productId);
    final bool picked = pickedIndex >= 0;
    final GlobalKey k = _imgKeys.putIfAbsent(p.productId, () => GlobalKey());

    return GestureDetector(
      onTap: () => _pick(p),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: picked ? _green : _line, width: picked ? 2 : 1),
        ),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
            Stack(children: <Widget>[
              Container(
                height: 76,
                width: double.infinity,
                decoration: BoxDecoration(color: const Color(0xFFFBF1E0), borderRadius: BorderRadius.circular(12)),
                padding: const EdgeInsets.all(6),
                child: Center(key: k, child: comboImage(p.image, fit: BoxFit.contain)),
              ),
              if (picked)
                Positioned(top: 6, right: 6, child: Container(
                  width: 22, height: 22,
                  decoration: const BoxDecoration(color: _green, shape: BoxShape.circle),
                  child: const Icon(Icons.check_rounded, size: 15, color: Colors.white),
                )),
            ]),
            const SizedBox(height: 5),
            Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(fontSize: 13, height: 1.3, fontWeight: FontWeight.w600, color: _ink)),
            Text('$_sizeLabel jar', style: GoogleFonts.poppins(fontSize: 11, height: 1.3, color: const Color(0xFF7A6656))),
            const Spacer(),
            Row(crossAxisAlignment: CrossAxisAlignment.center, children: <Widget>[
              Expanded(
                child: available
                    ? FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: <Widget>[
                          Text(comboRs(pr.price), style: GoogleFonts.poppins(fontSize: 14.5, fontWeight: FontWeight.w700, color: _maroon)),
                          if (pr.mrp > pr.price) ...<Widget>[
                            const SizedBox(width: 3),
                            Text(comboRs(pr.mrp), style: GoogleFonts.poppins(fontSize: 11, color: _muted, decoration: TextDecoration.lineThrough)),
                          ],
                        ]),
                      )
                    : Text('Out of stock', maxLines: 1, style: GoogleFonts.poppins(fontSize: 11.5, fontWeight: FontWeight.w600, color: const Color(0xFFB42318))),
              ),
              const SizedBox(width: 4),
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: picked ? _green : Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: picked ? _green : (available ? _maroon : _line), width: 1.3),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
                  if (!picked) Icon(Icons.add_rounded, size: 14, color: available ? _maroon : _muted),
                  Text(picked ? 'Added' : 'Add', style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w600, color: picked ? Colors.white : (available ? _maroon : _muted))),
                ]),
              ),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _slotStrip() {
    return Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
      for (int k = 0; k < _slots.length; k++) ...<Widget>[
        if (k > 0) const SizedBox(width: 2),
        _slotChip(k),
      ],
    ]);
  }

  Widget _slotChip(int k) {
    final String? id = _slots[k];
    ComboProduct? p;
    if (id != null) {
      for (final ComboProduct x in _data!.products) {
        if (x.productId == id) { p = x; break; }
      }
    }
    final bool filled = p != null;
    final double d = _slots.length > 4 ? 26 : 30;
    // a small circle per jar: number when empty, the jar's picture when picked (tap to remove)
    final Widget circle = AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: d,
        height: d,
        padding: const EdgeInsets.all(2),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: filled ? const Color(0xFFFBF1E0) : Colors.transparent,
          shape: BoxShape.circle,
          border: Border.all(color: filled ? _green : const Color(0xFFC9B48E), width: 1.4),
        ),
        child: filled
            ? ClipOval(child: comboImage(p.image, fit: BoxFit.contain))
            : Text('${k + 1}', style: GoogleFonts.poppins(fontSize: 11, color: const Color(0xFF8A7360))),
      );
    // picked jar: small red cross on the top-right corner to remove it
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: filled ? () => _remove(k) : null,
      child: Padding(
        padding: const EdgeInsets.only(top: 5, right: 5),
        child: Stack(clipBehavior: Clip.none, children: <Widget>[
          circle,
          if (filled)
            Positioned(
              top: -5,
              right: -5,
              child: Container(
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  color: const Color(0xFFB42318),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
                child: const Icon(Icons.close_rounded, size: 11, color: Colors.white),
              ),
            ),
        ]),
      ),
    );
  }

  Widget _bottom() {
    final List<double> t = _totals();
    final bool full = _count >= _s.jars;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(24)), boxShadow: <BoxShadow>[BoxShadow(color: Color(0x33603010), blurRadius: 20, offset: Offset(0, -6), spreadRadius: -4)]),
      child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
        Row(children: <Widget>[
        _slotStrip(),
        const SizedBox(width: 8),
        Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: <Widget>[
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: <Widget>[
            Text(comboRs(t[1]), style: GoogleFonts.playfairDisplay(fontSize: 18, fontWeight: FontWeight.w700, color: _ink)),
            if (t[2] > 0) ...<Widget>[
              const SizedBox(width: 6),
              Text(comboRs(t[3]), style: GoogleFonts.poppins(fontSize: 11, color: _muted, decoration: TextDecoration.lineThrough)),
            ],
          ]),
          Text(t[2] > 0 ? 'Save ${comboRs(t[2])}' : '$_count of ${_s.jars}',
              style: GoogleFonts.poppins(fontSize: 10.5, fontWeight: FontWeight.w600, color: t[2] > 0 ? _green : _muted)),
        ]),
        const SizedBox(width: 8),
        Expanded(child: SizedBox(
          height: 42,
          child: ElevatedButton(
            onPressed: full ? _addToCart : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: _maroon,
              disabledBackgroundColor: const Color(0xFFEFE3CE),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              elevation: 0,
            ),
            child: _adding
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                : FittedBox(fit: BoxFit.scaleDown, child: Text(full ? '${widget.replaceNote != null ? 'Update' : 'Add'} $_sizeLabel box' : _nextHint(),
                    maxLines: 1, style: GoogleFonts.poppins(fontSize: 12.5, fontWeight: FontWeight.w700, color: full ? Colors.white : const Color(0xFF5A4636)))),
          ),
        )),
      ]),
      ]),
    );
  }

  /// "Add 1 more to save 10%" — tells the customer what the next jar gets them.
  String _nextHint() {
    final int n = _count;
    for (final ComboTier t in _s.tiers) {
      if (t.jars > n) {
        final int k = t.jars - n;
        return 'Add $k more · save ${comboPct(t.percent)}';
      }
    }
    final int left = _s.jars - n;
    return 'Pick $left more jar${left > 1 ? 's' : ''}';
  }

  Widget _flight(_Flight f) {
    return AnimatedBuilder(
      animation: f.c,
      builder: (BuildContext c, Widget? ch) {
        final double t = Curves.easeInOut.transform(f.c.value);
        final double x = lerpD(f.from.left, f.to.left, t);
        final double y = lerpD(f.from.top, f.to.top, t) - math.sin(t * math.pi) * 80;
        final double sz = lerpD(f.from.width, f.to.width, t);
        return Positioned(
          left: x,
          top: y,
          width: sz,
          height: sz,
          child: IgnorePointer(child: comboImage(f.image, fit: BoxFit.contain)),
        );
      },
    );
  }

  IconData _catIcon(String c) {
    switch (c.toLowerCase()) {
      case 'pickles':
        return Icons.local_drink_outlined; // jar
      case 'podis':
        return Icons.local_fire_department_outlined;
      case 'snacks':
        return Icons.cookie_outlined;
      case 'sweets':
        return Icons.cake_outlined;
      default:
        return Icons.category_outlined;
    }
  }

  Color _catColor(String c) {
    switch (c.toLowerCase()) {
      case 'pickles':
        return const Color(0xFF2F6B45);
      case 'podis':
        return const Color(0xFFC0392B);
      case 'snacks':
        return const Color(0xFFB9772E);
      case 'sweets':
        return const Color(0xFFB0457A);
      default:
        return const Color(0xFF5A4636);
    }
  }
}

class _BackOut extends Curve {
  const _BackOut();
  @override
  double transform(double t) {
    const double c1 = 1.70158, c2 = c1 + 1;
    return 1 + c2 * math.pow(t - 1, 3).toDouble() + c1 * math.pow(t - 1, 2).toDouble();
  }
}

class _StagePainter extends CustomPainter {
  final double t;
  _StagePainter(this.t);
  @override
  void paint(Canvas canvas, Size size) {
    final Rect rect = Offset.zero & size;
    final Paint p = Paint()
      ..shader = RadialGradient(
        center: Alignment(0.3 * math.sin(t * math.pi * 2), -0.2),
        radius: 1.1,
        colors: const <Color>[Color(0xFF5B2EFF), Color(0xFF9D33FF), Color(0xFFE040FB), Color(0xFFFF6B6B)],
        stops: const <double>[0.0, 0.4, 0.7, 1.0],
      ).createShader(rect);
    canvas.drawRect(rect, p);
    final Paint dot = Paint()..color = const Color(0x33FFFFFF);
    for (double x = 16; x < size.width; x += 32) {
      for (double y = 16; y < size.height; y += 32) {
        canvas.drawCircle(Offset(x, y), 1.5, dot);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StagePainter old) => old.t != t;
}
