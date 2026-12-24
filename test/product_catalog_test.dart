import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:ezer_fresh/src/data/services/product_repository.dart';
import 'package:flutter_test/flutter_test.dart';

class _NoFirestore extends Fake implements FirebaseFirestore {}

void main() {
  final repository = ProductRepository(firestore: _NoFirestore());

  test('reads products from a Firestore REST listing', () {
    final products = repository.parseCatalog('''
{"documents": [
  {"name": "projects/x/databases/(default)/documents/products/a",
   "fields": {"name": {"stringValue": "Apple"},
              "price": {"integerValue": "1000"},
              "categoryId": {"stringValue": "2"}}},
  {"name": "projects/x/databases/(default)/documents/products/b",
   "fields": {"name": {"stringValue": "Okra"},
              "price": {"doubleValue": 1500.5},
              "unit": {"stringValue": "/ kg"}}}
]}''')!;
    expect(products.map((p) => p.id), ['a', 'b']);
    expect(products.map((p) => p.price), [1000, 1500.5]);
    expect(products.first.name, 'Apple');
    expect(products.last.unit, '/ kg');
  });

  test('ignores an incomplete listing', () {
    expect(
      repository.parseCatalog('{"documents": [], "nextPageToken": "x"}'),
      isNull,
    );
  });
}
