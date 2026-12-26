import 'package:flutter/material.dart';
import 'models.dart';
import 'product_repository.dart';
import 'shop_catalog.dart';
import 'cart_manager.dart';
import 'dart:async';

class ProductManager extends ChangeNotifier {
  static final ProductManager _instance = ProductManager._internal();
  factory ProductManager() => _instance;
  ProductManager._internal();

  // prices always from the Shop Catalog (Admin), never the old built-in prices
  static List<Product> _base() => ProductRepository.allProducts.where((p) => p.name.trim().toLowerCase() != 'test product').map(ShopCatalog.withPrices).toList();
  List<Product> _products = _base();
  List<Product> get products => _products;
  
  bool _isLoading = false;
  bool get isLoading => _isLoading;

  StreamSubscription? _subscription;

  void init() {
    _subscription?.cancel();
    _subscription = ProductRepository().getProductsStream().listen((firestoreProducts) {
      debugPrint('DEBUG: ProductManager received ${firestoreProducts.length} products.');
      
      // MERGE LOGIC: API products OVERRIDE hardcoded products with same name
      final Map<String, Product> mergedMap = {};
      
      // 1. Load Baseline Catalog
      for (var p in _base()) {
        final key = p.name.trim().toLowerCase();
        mergedMap[key] = p;
      }
      
      // 2. Apply API Overrides
      for (var p in firestoreProducts) {
        if (p.category != 'Error' && p.name.trim().toLowerCase() != 'test product') {
          final key = p.name.trim().toLowerCase();
          mergedMap[key] = p;
        }
      }
      
      _products = mergedMap.values.map(ShopCatalog.withPrices).toList();
      _isLoading = false;
      
      ProductRepository.refreshRecentlyViewed(_products);
      CartManager().refreshProductData(_products);
      notifyListeners();
    }, onError: (e) {
      debugPrint('DEBUG: ProductManager stream error: $e');
      _isLoading = false;
      notifyListeners();
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  Product? getProductByName(String name) {
    try {
      return _products.firstWhere((p) => p.name == name);
    } catch (e) {
      return null;
    }
  }
}
