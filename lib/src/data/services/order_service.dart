import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:ezer_fresh/src/domain/models/order_status.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final orderServiceProvider = Provider<OrderService>((ref) => OrderService());

class OrderService {
  final FirebaseFirestore _firestore;

  OrderService({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  Future<void> updateStatus(
    String orderId,
    OrderStatus status, {
    String? riderId,
  }) async {
    final data = <String, dynamic>{
      'status': status.label,
      'updatedAt': FieldValue.serverTimestamp(),
    };

    if (riderId != null) {
      data['riderId'] = riderId;
      if (status == OrderStatus.assigned) {
        data['assignedAt'] = FieldValue.serverTimestamp();
      }
    }

    await _firestore.collection('orders').doc(orderId).update(data);
  }

  Future<void> advanceRiderStatus({
    required String orderId,
    required OrderStatus current,
    required String riderId,
  }) async {
    final next = current.nextRiderStatus;
    if (next == null) return;

    final orderRef = _firestore.collection('orders').doc(orderId);
    await _firestore.runTransaction((transaction) async {
      // Check the live order, so two riders can't take the same delivery and a
      // double tap can't skip a step.
      final order = await transaction.get(orderRef);
      final assignedTo = order.data()?['riderId'] as String?;
      if (assignedTo != null && assignedTo != riderId) {
        throw const OrderTakenException();
      }
      final status = OrderStatus.fromString(
        order.data()?['status'] as String? ?? '',
      );
      if (status != current) return;

      transaction.update(orderRef, {
        'status': next.label,
        'updatedAt': FieldValue.serverTimestamp(),
        if (assignedTo == null) 'riderId': riderId,
        if (next == OrderStatus.assigned)
          'assignedAt': FieldValue.serverTimestamp(),
      });
    });
  }
}

class OrderTakenException implements Exception {
  const OrderTakenException();

  @override
  String toString() => 'Another rider has already taken this order.';
}
