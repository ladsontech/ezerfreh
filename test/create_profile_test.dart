// ignore_for_file: subtype_of_sealed_class
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:ezer_fresh/src/core/providers/providers.dart';
import 'package:ezer_fresh/src/core/services/auth_service.dart';
import 'package:ezer_fresh/src/data/services/firestore_service.dart';
import 'package:ezer_fresh/src/presentation/features/profile/views/create_profile_screen.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _User extends Fake implements User {
  @override
  String get uid => 'u';
  @override
  String? get displayName => null;
  @override
  String? get email => null;
  @override
  String? get phoneNumber => null;
}

class _Auth extends Fake implements AuthService {
  @override
  User? get currentUser => _User();
}

class _Doc extends Fake implements DocumentSnapshot {
  @override
  Object? data() => {'name': 'Customer', 'address': 'Plot 1', 'latitude': 0.3, 'longitude': 32.5, 'role': 'customer'};
}

class _Store extends Fake implements FirestoreService {
  bool offline = false;
  final saved = <Map<String, dynamic>>[];

  @override
  Future<DocumentSnapshot> getUserProfileDoc(
    String uid, {
    bool cacheFirst = true,
  }) async => offline ? throw Exception('offline') : _Doc();

  @override
  Future<void> updateUserProfile(
    String uid,
    Map<String, dynamic> fields,
  ) async => saved.add(fields);
}

Future<void> _open(WidgetTester tester, _Store store) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authServiceProvider.overrideWithValue(_Auth()),
        firestoreServiceProvider.overrideWithValue(store),
        userRoleProvider.overrideWithValue(const AsyncData('customer')),
      ],
      child: MaterialApp.router(
        routerConfig: GoRouter(
          routes: [
            GoRoute(path: '/', builder: (_, __) => const CreateProfileScreen()),
            GoRoute(path: '/home', builder: (_, __) => const Text('shop')),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('asks for a real name and phone, keeps the address', (
    tester,
  ) async {
    final store = _Store();
    await _open(tester, store);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Type the name'), findsOneWidget);
    expect(find.textContaining('Type a phone number'), findsOneWidget);
    expect(store.saved, isEmpty);

    await tester.enterText(find.byType(TextFormField).first, 'Sample Person');
    await tester.enterText(find.byType(TextFormField).last, '0772123456');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(store.saved, [
      {
        'name': 'Sample Person',
        'contact': '0772123456',
        'address': 'Plot 1',
        'apartmentSuite': '',
        'latitude': 0.3,
        'longitude': 32.5,
        'isProfileComplete': true,
      },
    ]);
    expect(find.text('shop'), findsOneWidget);
  });

  testWidgets('a failed load can not erase details', (tester) async {
    final store = _Store()..offline = true;
    await _open(tester, store);
    expect(find.text('Save'), findsNothing);

    store.offline = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Save'), findsOneWidget);
  });
}
