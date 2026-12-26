// ignore_for_file: subtype_of_sealed_class
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:ezer_fresh/src/core/providers/providers.dart';
import 'package:ezer_fresh/src/core/services/auth_service.dart';
import 'package:ezer_fresh/src/core/services/location_service.dart';
import 'package:ezer_fresh/src/data/services/firestore_service.dart';
import 'package:ezer_fresh/src/data/services/payment_service.dart';
import 'package:ezer_fresh/src/domain/models/product_model.dart';
import 'package:ezer_fresh/src/presentation/features/cart/views/checkout_screen.dart';
import 'package:ezer_fresh/src/presentation/features/profile/views/profile_screen.dart';
import 'package:ezer_fresh/src/presentation/widgets/location_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _User extends Fake implements User {
  @override
  String get uid => 'u';
  @override
  String? get email => null;
}

class _Auth extends Fake implements AuthService {
  User? user = _User();
  String? refusal;
  int deletions = 0;

  @override
  User? get currentUser => user;

  @override
  Future<void> deleteAccount() async {
    deletions++;
    if (refusal != null) throw AccountDeletionException(refusal!);
    user = null;
  }
}

class _Doc extends Fake implements DocumentSnapshot {
  final Map<String, dynamic> fields;
  _Doc(this.fields);
  @override
  bool get exists => true;
  @override
  Object? data() => fields;
}

class _Store extends Fake implements FirestoreService {
  final Map<String, dynamic> profile;
  final _changes = StreamController<DocumentSnapshot>.broadcast();
  _Store(this.profile);

  @override
  Stream<DocumentSnapshot> getUserProfile(String uid) async* {
    yield _Doc({...profile});
    yield* _changes.stream;
  }

  @override
  Future<void> updateUserProfile(
    String uid,
    Map<String, dynamic> fields,
  ) async {
    profile.addAll(fields);
    _changes.add(_Doc({...profile}));
  }
}

class _Payments extends PaymentService {
  final cash = <Map<String, Object>>[];
  final started = <String>[];
  Object? failure;

  @override
  Future<void> placeCashOrder({
    required String orderId,
    required Map<String, int> quantities,
    required int expectedTotal,
    required Map<String, dynamic> delivery,
  }) async {
    cash.add({
      'id': orderId,
      'items': quantities,
      'total': expectedTotal,
      'address': delivery['address'] as String,
    });
    if (failure case final failure?) throw failure;
  }

  @override
  Future<PaymentStatus> start({
    required String paymentId,
    required String phone,
    required Map<String, int> quantities,
    required int expectedTotal,
    required Map<String, dynamic> delivery,
  }) async {
    started.add(phone);
    return PaymentStatus.completed;
  }

  @override
  Stream<PaymentStatus> watch(String paymentId) => const Stream.empty();
  @override
  Stream<String?> watchProblem(String paymentId) => const Stream.empty();
}

class _Places extends LocationService {
  bool denyLocation = false;

  @override
  Future<List<PlaceSuggestion>> searchPlaces(
    String input, {
    String? sessionToken,
    double? latitude,
    double? longitude,
    int radiusMeters = 50000,
  }) async => const [
    PlaceSuggestion(
      placeId: 'p',
      description: 'Acacia Mall, Cooper Road, Kampala, Uganda',
      mainText: 'Acacia Mall',
      secondaryText: 'Cooper Road, Kampala, Uganda',
    ),
  ];

  @override
  Future<PlaceDetails?> getPlaceDetails(
    String placeId, {
    String? sessionToken,
  }) async =>
      const PlaceDetails(latitude: 0.33, longitude: 32.58, address: 'x');

  @override
  Future<Position> getCurrentLocation() async => denyLocation
      ? throw Exception('denied')
      : Position(
          latitude: 0.31,
          longitude: 32.6,
          timestamp: DateTime(2026),
          accuracy: 1,
          altitude: 0,
          altitudeAccuracy: 0,
          heading: 0,
          headingAccuracy: 0,
          speed: 0,
          speedAccuracy: 0,
        );

  @override
  Future<String> getAddressFromLatLng(double a, double b) async =>
      'Ggaba Road, Kampala';
}

class _Cart extends CartNotifier {
  @override
  List<CartItem> build() => [
    CartItem(
      product: const Product(
        id: 'tomato',
        name: 'Tomatoes',
        categoryId: '1',
        imageUrl: '',
        price: 3000,
        unit: '/ kg',
        description: '',
      ),
      quantity: 2,
    ),
  ];
}

const _complete = {
  'name': 'Sample Person',
  'contact': '0772123456',
  'address': 'Plot 1',
  'latitude': 0.3,
  'longitude': 32.5,
};

Future<ProviderContainer> _open(
  WidgetTester tester, {
  required _Payments payments,
  required _Store store,
  _Auth? auth,
  String at = '/checkout',
}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.binding.setSurfaceSize(const Size(400, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final login = auth ?? _Auth();
  final container = ProviderContainer(
    overrides: [
      authServiceProvider.overrideWithValue(login),
      authStateProvider.overrideWith((ref) => Stream.value(login.user)),
      firestoreServiceProvider.overrideWithValue(store),
      paymentServiceProvider.overrideWithValue(payments),
      cartProvider.overrideWith(_Cart.new),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: GoRouter(
          initialLocation: at,
          routes: [
            GoRoute(
              path: '/checkout',
              builder: (_, _) => const CheckoutScreen(),
            ),
            GoRoute(
              path: '/orders',
              builder: (_, _) => const Scaffold(body: Text('my orders')),
            ),
            GoRoute(
              path: '/home',
              builder: (_, _) => const Scaffold(body: Text('shop')),
            ),
            GoRoute(
              path: '/profile',
              builder: (_, _) => const Scaffold(body: ProfileScreen()),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('cash on delivery places the order and empties the cart', (
    tester,
  ) async {
    final payments = _Payments();
    final container = await _open(
      tester,
      payments: payments,
      store: _Store({..._complete}),
    );
    await _tap(tester, 'Cash on delivery');
    expect(find.text('Mobile Money number to charge'), findsNothing);
    await _tap(tester, 'Place order');
    expect(payments.cash.single['items'], {'tomato': 2});
    expect(payments.cash.single['total'], 6000);
    expect(payments.cash.single['address'], 'Plot 1');
    expect(payments.started, isEmpty);
    expect(find.textContaining('UGX 6,000 in cash'), findsOneWidget);
    expect(container.read(cartProvider), isEmpty);
    await _tap(tester, 'See my order');
    expect(find.text('my orders'), findsOneWidget);
  });

  testWidgets('trying again after a lost connection reuses the order', (
    tester,
  ) async {
    final payments = _Payments()
      ..failure = const PaymentException('lost', unclear: true);
    final container = await _open(
      tester,
      payments: payments,
      store: _Store({..._complete}),
    );
    await _tap(tester, 'Cash on delivery');
    await _tap(tester, 'Place order');
    expect(find.text('lost'), findsOneWidget);
    expect(container.read(cartProvider), hasLength(1));
    payments.failure = null;
    await _tap(tester, 'Place order');
    expect(payments.cash[0]['id'], payments.cash[1]['id']);
  });

  testWidgets('mobile money checks the number, then charges it', (
    tester,
  ) async {
    final payments = _Payments();
    await _open(tester, payments: payments, store: _Store({..._complete}));
    await tester.enterText(find.byType(TextFormField), '12');
    await _tap(tester, 'Pay UGX 6,000');
    expect(find.textContaining('valid MTN or Airtel'), findsOneWidget);
    expect(payments.started, isEmpty);
    await tester.enterText(find.byType(TextFormField), '0753123456');
    await _tap(tester, 'Pay UGX 6,000');
    expect(payments.started, ['0753123456']);
    expect(find.text('Payment received!'), findsOneWidget);
  });

  testWidgets('a missing phone number is asked for on the way', (tester) async {
    final payments = _Payments();
    final store = _Store({..._complete, 'contact': ''});
    await _open(tester, payments: payments, store: store);
    await _tap(tester, 'Cash on delivery');
    await _tap(tester, 'Place order');
    await tester.enterText(find.byType(TextFormField), '0772000111');
    await _tap(tester, 'Save');
    expect(store.profile['contact'], '0772000111');
    expect(payments.cash, hasLength(1));
  });

  group('location picker', () {
    late List<DeliveryPlace?> results;

    Future<void> open(
      WidgetTester tester,
      _Places places, {
      DeliveryPlace? current,
    }) async {
      results = [];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                child: const Text('open'),
                onPressed: () async => results.add(
                  await showModalBottomSheet<DeliveryPlace>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => LocationPicker(
                      service: places,
                      showMap: false,
                      current: current,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await _tap(tester, 'open');
    }

    testWidgets('search, pick a suggestion, add directions', (tester) async {
      await open(tester, _Places());
      await tester.enterText(find.byType(TextField), 'acacia');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      await _tap(tester, 'Acacia Mall');
      expect(find.text('Acacia Mall, Cooper Road, Kampala'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Blue gate');
      await _tap(tester, 'Deliver here');
      expect(results.single!.toMap(), {
        'address': 'Acacia Mall, Cooper Road, Kampala',
        'apartmentSuite': 'Blue gate',
        'latitude': 0.33,
        'longitude': 32.58,
      });
    });

    testWidgets('current location, also when it is refused', (tester) async {
      final places = _Places()..denyLocation = true;
      await open(tester, places);
      await _tap(tester, 'Use my current location');
      expect(find.textContaining('could not find you'), findsOneWidget);
      places.denyLocation = false;
      await _tap(tester, 'Use my current location');
      expect(find.text('Ggaba Road, Kampala'), findsOneWidget);
      await _tap(tester, 'Deliver here');
      expect(results.single!.latitude, 0.31);
    });

    testWidgets('the saved address is one tap away', (tester) async {
      await open(tester, _Places(), current: DeliveryPlace.fromMap(_complete));
      await _tap(tester, 'Plot 1');
      expect(results.single!.address, 'Plot 1');
    });
  });

  test('addresses skip map codes and empty parts', () {
    expect(
      LocationService.addressFromGeocode({
        'results': [
          {
            'types': ['plus_code'],
            'formatted_address': '8HQP+Q6 Kampala, Uganda',
          },
          {
            'types': ['route'],
            'formatted_address': '8HQP+Q6X, Cooper Rd, , Kampala, Uganda',
          },
        ],
      }),
      'Cooper Rd, Kampala',
    );
    expect(LocationService.addressFromGeocode({'results': []}), isNull);
  });

  testWidgets('deleting an account needs a yes, then leaves', (tester) async {
    final auth = _Auth();
    await _open(
      tester,
      payments: _Payments(),
      store: _Store({..._complete, 'role': 'customer'}),
      auth: auth,
      at: '/profile',
    );
    await _tap(tester, 'Delete account');
    await _tap(tester, 'Keep my account');
    expect(auth.deletions, 0);

    auth.refusal = 'This is a staff account.';
    await _tap(tester, 'Delete account');
    await _tap(tester, 'Delete for good');
    expect(find.text('This is a staff account.'), findsOneWidget);
    expect(find.text('Log out'), findsOneWidget);

    auth.refusal = null;
    await _tap(tester, 'Delete account');
    await _tap(tester, 'Delete for good');
    expect(auth.deletions, 2);
    expect(find.text('shop'), findsOneWidget);
  });
}
