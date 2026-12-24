import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final paymentServiceProvider = Provider<PaymentService>(
  (ref) => PaymentService(),
);

enum PaymentStatus {
  pending,
  completed,
  failed,

  /// Money arrived but not the expected amount; staff follow up by hand.
  review;

  static PaymentStatus fromString(Object? value) => switch (value) {
    'completed' => completed,
    'failed' || 'expired' => failed,
    'review' => review,
    _ => pending,
  };
}

/// A payment that could not be started, with a message for the customer.
class PaymentException implements Exception {
  final String message;

  /// The shop's prices differ from the ones in the cart.
  final bool priceChanged;

  const PaymentException(this.message, {this.priceChanged = false});

  @override
  String toString() => message;
}

/// Talks to our Cloud Functions, which hold the MarzPay keys and decide what
/// was paid. The app only starts payments and watches their status.
class PaymentService {
  FirebaseFunctions get _functions =>
      FirebaseFunctions.instanceFor(region: 'us-central1');

  Future<PaymentStatus> start({
    required String paymentId,
    required String phone,
    required Map<String, int> quantities,
    required int expectedTotal,
    required Map<String, dynamic> delivery,
  }) async {
    try {
      return await _call('startPayment', {
        'paymentId': paymentId,
        'phone': phone,
        'items': [
          for (final entry in quantities.entries)
            {'productId': entry.key, 'quantity': entry.value},
        ],
        'expectedTotal': expectedTotal,
        'delivery': delivery,
      });
    } on FirebaseFunctionsException catch (error) {
      const connectionCodes = {
        'unavailable',
        'deadline-exceeded',
        'internal',
        'unknown',
      };
      if (!connectionCodes.contains(error.code)) {
        final details = error.details;
        throw PaymentException(
          error.message ?? 'The payment could not be started.',
          priceChanged: details is Map && details['reason'] == 'price-changed',
        );
      }
      // The connection dropped, so the request may or may not have arrived.
      // Ask before letting the customer try again and risk paying twice.
      return _recover(paymentId);
    }
  }

  Future<PaymentStatus> _recover(String paymentId) async {
    try {
      return await check(paymentId);
    } on FirebaseFunctionsException catch (error) {
      throw PaymentException(
        error.code == 'not-found'
            ? 'We could not reach the payment service. You have not been charged. Please try again.'
            : 'The connection was lost. If you approve a payment prompt on your phone, your order will appear in the Orders tab.',
      );
    }
  }

  /// Has the server ask MarzPay for the latest status.
  Future<PaymentStatus> check(String paymentId) =>
      _call('checkPayment', {'paymentId': paymentId});

  Stream<PaymentStatus> watch(String paymentId) {
    return FirebaseFirestore.instance
        .collection('payments')
        .doc(paymentId)
        .snapshots()
        .where((snapshot) => snapshot.exists)
        .map(
          (snapshot) => PaymentStatus.fromString(snapshot.data()!['status']),
        );
  }

  /// Why no prompt may arrive: `sandbox`, `no-response`, or null when all is
  /// well.
  Stream<String?> watchProblem(String paymentId) {
    return FirebaseFirestore.instance
        .collection('payments')
        .doc(paymentId)
        .snapshots()
        .map((snapshot) => snapshot.data()?['problem'] as String?);
  }

  Future<PaymentStatus> _call(String name, Map<String, dynamic> data) async {
    final result = await _functions
        .httpsCallable(
          name,
          options: HttpsCallableOptions(timeout: const Duration(seconds: 70)),
        )
        .call<Map<Object?, Object?>>(data);
    return PaymentStatus.fromString(result.data['status']);
  }
}
