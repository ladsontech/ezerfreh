import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final allUsersProvider = StreamProvider<List<AppUser>>((ref) {
  return FirebaseFirestore.instance.collection('users').snapshots().map((
    snapshot,
  ) {
    return snapshot.docs.map((doc) {
      final data = doc.data();
      return AppUser(
        id: doc.id,
        name: _stringField(data['name'], fallback: 'Guest'),
        email: _stringField(data['email'], fallback: 'No email'),
        phone: _stringField(data['contact'], fallback: ''),
        role: _stringField(data['role'], fallback: 'customer').toLowerCase(),
        createdAt: parseUserCreatedAt(data['createdAt']),
      );
    }).toList()..sort(_newestFirst);
  });
});

/// Changes fields on someone's account: what they may do (`role`), or their
/// `name` and `contact`. Firestore only allows this for admins.
final updateUserProvider =
    Provider<Future<void> Function(String userId, Map<String, Object> fields)>(
      (ref) =>
          (userId, fields) => FirebaseFirestore.instance
              .collection('users')
              .doc(userId)
              .update(fields),
    );

/// Accounts without a sign-up date go last.
int _newestFirst(AppUser a, AppUser b) {
  final aDate = a.createdAt;
  final bDate = b.createdAt;
  if (aDate == null || bDate == null) {
    return (aDate == null ? 1 : 0) - (bDate == null ? 1 : 0);
  }
  return bDate.compareTo(aDate);
}

String _stringField(Object? value, {required String fallback}) {
  final text = value?.toString().trim();
  return text == null || text.isEmpty ? fallback : text;
}

DateTime? parseUserCreatedAt(Object? value) {
  return switch (value) {
    Timestamp timestamp => timestamp.toDate(),
    DateTime dateTime => dateTime,
    String text => DateTime.tryParse(text),
    _ => null,
  };
}

class AppUser {
  final String id;
  final String name;
  final String email;
  final String phone;
  final String role;
  final DateTime? createdAt;

  AppUser({
    required this.id,
    required this.name,
    required this.email,
    this.phone = '',
    required this.role,
    this.createdAt,
  });

  bool get isNewThisWeek =>
      createdAt != null &&
      DateTime.now().difference(createdAt!) < const Duration(days: 7);
}
