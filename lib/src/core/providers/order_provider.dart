import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:ezer_fresh/src/domain/models/order_model.dart';
import 'package:ezer_fresh/src/domain/models/order_status.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Stream<List<OrderModel>> _ordersFromQuery(Query query) {
  return query.snapshots().map(
    (snapshot) =>
        snapshot.docs.map((doc) => OrderModel.fromFirestore(doc)).toList(),
  );
}

final adminOrdersProvider = StreamProvider<List<OrderModel>>((ref) {
  return _ordersFromQuery(
    FirebaseFirestore.instance
        .collection('orders')
        .orderBy('createdAt', descending: true)
        .limit(300),
  );
});

final customerOrdersProvider = StreamProvider.family<List<OrderModel>, String>((
  ref,
  userId,
) {
  return _ordersFromQuery(
    FirebaseFirestore.instance
        .collection('orders')
        .where('userId', isEqualTo: userId)
        .orderBy('createdAt', descending: true)
        .limit(25),
  );
});

/// Every order still in progress. Filtered on the server, so an order can't drop
/// off the riders' queue just because newer ones came in.
final riderOrdersProvider = StreamProvider<List<OrderModel>>((ref) {
  return _ordersFromQuery(
    FirebaseFirestore.instance
        .collection('orders')
        .where(
          'status',
          whereIn: [
            for (final status in OrderStatus.values)
              if (status.isActive) status.label,
            'Out for Delivery', // Older name for "On the Way".
          ],
        )
        .orderBy('createdAt', descending: true)
        .limit(200),
  );
});

/// Finished orders delivered by one rider.
final riderHistoryProvider = StreamProvider.family<List<OrderModel>, String>((
  ref,
  riderId,
) {
  return _ordersFromQuery(
    FirebaseFirestore.instance
        .collection('orders')
        .where('riderId', isEqualTo: riderId)
        .orderBy('createdAt', descending: true)
        .limit(100),
  ).map(
    (orders) => orders.where((order) => order.orderStatus.isTerminal).toList(),
  );
});
