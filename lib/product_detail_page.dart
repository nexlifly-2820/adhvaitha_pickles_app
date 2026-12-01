import 'package:flutter/material.dart';
import 'product_detail_screen.dart';
import 'models.dart';
import 'navigation_util.dart';
import 'cart_page.dart';

class ProductDetailPage extends StatelessWidget {
  final Product product;
  final List<Product> allProducts;
  
  const ProductDetailPage({super.key, required this.product, this.allProducts = const []});

  @override
  Widget build(BuildContext context) {
    return ProductDetailScreen(
      apiBase: 'https://admin.adhvaithafoods.in/api',
      productId: product.name.toLowerCase().replaceAll(' ', '-'),
      product: product,
      // no onAddToCart: the screen adds exactly the size the customer picked
      onCart: () => AppNavigator.push(context, const CartPage()),
    );
  }
}
