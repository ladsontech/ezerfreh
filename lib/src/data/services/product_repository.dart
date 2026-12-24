import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:ezer_fresh/src/core/services/product_cache_service.dart';
import 'package:ezer_fresh/src/domain/models/product_model.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// The catalog over plain HTTP. `web/index.html` preloads this exact address,
/// so on the web the products arrive while the app itself is downloading.
const _catalogUrl =
    'https://firestore.googleapis.com/v1/projects/ezerfresh-f87af/databases/(default)/documents/products?'
    'pageSize=300&orderBy=createdAt%20desc';

class ProductRepository {
  static bool _preloadUsed = false;

  final FirebaseFirestore _firestore;
  final ProductCacheService _cache;

  ProductRepository({FirebaseFirestore? firestore, ProductCacheService? cache})
    : _firestore = firestore ?? FirebaseFirestore.instance,
      _cache = cache ?? ProductCacheService();

  Stream<List<Product>> watchCachedProducts() async* {
    final cached = await _cache.read();
    var emittedProducts = false;
    List<Product>? lastProducts;

    if (cached != null && cached.products.isNotEmpty) {
      emittedProducts = true;
      lastProducts = cached.products;
      yield cached.products;

      if (cached.isFresh(_cache.now)) return;
    } else if (!kIsWeb) {
      try {
        final localProducts = await _getProductsFromFirestore(Source.cache);
        if (localProducts.isNotEmpty) {
          emittedProducts = true;
          lastProducts = localProducts;
          yield localProducts;
        }
      } catch (_) {
        // Firestore's local cache may not have the query yet.
      }
    }

    try {
      final serverProducts =
          await _getPreloadedProducts() ??
          await _getProductsFromFirestore(Source.server);
      await _cache.write(serverProducts);

      if (!emittedProducts || !_sameProducts(lastProducts, serverProducts)) {
        yield serverProducts;
      }
    } catch (_) {
      if (!emittedProducts) rethrow;
    }
  }

  Stream<List<Product>> watchLiveProducts() {
    return _allProductsQuery.snapshots().map(_productsFromSnapshot);
  }

  Stream<Product?> watchProductById(String id) {
    return _firestore
        .collection('products')
        .doc(id)
        .snapshots()
        .map(_productFromDocument);
  }

  Future<void> clearCache() => _cache.clear();

  Query<Map<String, dynamic>> get _allProductsQuery {
    return _firestore
        .collection('products')
        .orderBy('createdAt', descending: true);
  }

  /// The preloaded catalog, or null to ask Firestore instead. Only the first
  /// load of a visit uses it, so a refresh always gets current prices.
  Future<List<Product>?> _getPreloadedProducts() async {
    if (!kIsWeb || _preloadUsed) return null;
    _preloadUsed = true;
    try {
      final response = await http
          .get(Uri.parse(_catalogUrl))
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return null;
      return parseCatalog(utf8.decode(response.bodyBytes));
    } catch (error) {
      debugPrint('Preloaded catalog unavailable: $error');
      return null;
    }
  }

  /// Reads a Firestore REST listing. Null when it is not the whole catalog.
  @visibleForTesting
  List<Product>? parseCatalog(String body) {
    final json = jsonDecode(body) as Map<String, dynamic>;
    final documents = json['documents'] as List?;
    if (documents == null || json['nextPageToken'] != null) return null;
    return [
      for (final document in documents.cast<Map<String, dynamic>>())
        _productFromData((document['name'] as String).split('/').last, {
          for (final field
              in (document['fields'] as Map<String, dynamic>).entries)
            field.key: _restValue(field.value as Map<String, dynamic>),
        }),
    ];
  }

  static Object? _restValue(Map<String, dynamic> value) => switch (value) {
    {'stringValue': final String text} => text,
    {'integerValue': final Object number} => int.parse('$number'),
    {'doubleValue': final num number} => number,
    _ => null,
  };

  Future<List<Product>> _getProductsFromFirestore(Source source) async {
    final snapshot = await _allProductsQuery.get(GetOptions(source: source));
    return _productsFromSnapshot(snapshot);
  }

  List<Product> _productsFromSnapshot(
    QuerySnapshot<Map<String, dynamic>> snapshot,
  ) {
    return snapshot.docs
        .map(_productFromDocument)
        .whereType<Product>()
        .toList(growable: false);
  }

  Product? _productFromDocument(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data();
    if (!doc.exists || data == null) return null;
    return _productFromData(doc.id, data);
  }

  Product _productFromData(String id, Map<String, dynamic> data) {
    final categoryId = data['categoryId'] as String? ?? '1';
    final price = data['price'];
    final unit = data['unit'] as String? ?? _getDefaultUnit(categoryId);

    return Product(
      id: id,
      name: data['name'] as String? ?? 'N/A',
      categoryId: categoryId,
      categoryName: data['categoryName'] as String?,
      imageUrl: data['imageUrl'] as String? ?? '',
      price: price is num ? price.toDouble() : 0,
      unit: unit,
      description:
          data['description'] as String? ?? 'No description available.',
    );
  }

  bool _sameProducts(List<Product>? current, List<Product> next) {
    if (current == null || current.length != next.length) return false;

    for (var i = 0; i < current.length; i++) {
      if (current[i].toJson().toString() != next[i].toJson().toString()) {
        return false;
      }
    }

    return true;
  }

  String _getDefaultUnit(String categoryId) {
    switch (categoryId) {
      case '1':
        return '/ Kg';
      case '2':
        return '/ Piece';
      case '3':
        return '/ Bundle';
      case '4':
        return '/ Pack';
      default:
        return '/ Unit';
    }
  }
}
