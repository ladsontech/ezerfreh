import 'package:ezer_fresh/src/core/providers/order_provider.dart';
import 'package:ezer_fresh/src/core/providers/product_provider.dart';
import 'package:ezer_fresh/src/core/providers/providers.dart';
import 'package:ezer_fresh/src/core/providers/user_provider.dart';
import 'package:ezer_fresh/src/data/services/order_service.dart';
import 'package:ezer_fresh/src/domain/models/order_model.dart';
import 'package:ezer_fresh/src/domain/models/order_status.dart';
import 'package:ezer_fresh/src/domain/models/product_model.dart';
import 'package:ezer_fresh/src/presentation/features/admin/views/admin_dashboard_view.dart';
import 'package:ezer_fresh/src/presentation/features/admin/views/admin_orders_screen.dart';
import 'package:ezer_fresh/src/presentation/features/admin/views/admin_products_list_screen.dart';
import 'package:ezer_fresh/src/presentation/features/admin/views/admin_users_screen.dart';
import 'package:ezer_fresh/src/presentation/features/admin/views/upload_product_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeOrders implements OrderService {
  final calls = <(String, OrderStatus, String?)>[];

  @override
  Future<void> updateStatus(
    String orderId,
    OrderStatus status, {
    String? riderId,
  }) async => calls.add((orderId, status, riderId));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

OrderModel _order(String status) => OrderModel(
  id: 'order-$status',
  userId: 'c',
  items: [OrderItem(productId: 'p', name: 'Tomatoes', quantity: 2, price: 3000)],
  totalAmount: 6000,
  createdAt: DateTime.now(),
  status: status,
  address: 'Plot 1 Kampala Road, Kampala',
  customerName: 'Sample Customer',
  customerPhone: '0772000000',
  paymentStatus: 'paid',
);

final _people = [
  AppUser(id: 'c', name: 'Sample Customer', email: 'c@example.com', role: 'customer'),
  AppUser(id: 'r', name: 'Sample Rider', email: 'r@example.com', role: 'rider'),
];

final _product = Product(
  id: 'p',
  name: 'Tomatoes',
  categoryId: '1',
  imageUrl: '',
  price: 3000,
  unit: '/ kg',
  description: '',
);

Future<_FakeOrders> _open(
  WidgetTester tester,
  Widget screen, {
  List<OrderModel> orders = const [],
  void Function(String, Map<String, Object>)? onUser,
  Size size = const Size(390, 1600),
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final service = _FakeOrders();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        orderServiceProvider.overrideWithValue(service),
        authStateProvider.overrideWith((ref) => Stream.value(null)),
        adminOrdersProvider.overrideWith((ref) => Stream.value(orders)),
        allUsersProvider.overrideWith((ref) => Stream.value(_people)),
        adminProductsProvider.overrideWith((ref) => Stream.value([_product])),
        updateUserProvider.overrideWithValue(
          (id, fields) async => onUser?.call(id, fields),
        ),
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(body: screen),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return service;
}

void main() {
  testWidgets('each order offers its next step', (tester) async {
    for (final (status, button, next) in [
      ('Pending', 'Start packing', OrderStatus.processing),
      ('Processing', 'Packing is finished', OrderStatus.readyForPickup),
    ]) {
      final service = await _open(
        tester,
        AdminOrdersScreen(key: ValueKey(status)),
        orders: [_order(status)],
      );
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
      expect(service.calls, [('order-$status', next, null)]);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a packed order can be given to a rider', (tester) async {
    final service = await _open(
      tester,
      const AdminOrdersScreen(),
      orders: [_order('Ready for Pickup')],
    );
    await tester.tap(find.text('Choose a rider'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sample Rider'));
    await tester.pumpAndSettle();
    expect(service.calls, [
      ('order-Ready for Pickup', OrderStatus.assigned, 'r'),
    ]);
  });

  testWidgets('cancelling a paid order warns about the refund', (tester) async {
    final service = await _open(
      tester,
      const AdminOrdersScreen(),
      orders: [_order('Pending')],
    );
    Future<void> openCancel() async {
      await tester.tap(find.text('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel this order'));
      await tester.pumpAndSettle();
    }

    await openCancel();
    expect(find.textContaining('does not send the money back'), findsOneWidget);
    await tester.tap(find.text('No, go back'));
    await tester.pumpAndSettle();
    expect(service.calls, isEmpty);

    await openCancel();
    await tester.tap(find.text('Yes, cancel it'));
    await tester.pumpAndSettle();
    expect(service.calls, [('order-Pending', OrderStatus.cancelled, null)]);
  });

  testWidgets('a customer can be made a rider', (tester) async {
    final changes = <String>[];
    await _open(
      tester,
      const AdminUsersScreen(),
      onUser: (id, fields) => changes.add('$id $fields'),
    );
    await tester.tap(find.text('Sample Customer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Can see and deliver orders.'));
    await tester.pumpAndSettle();
    expect(changes, isEmpty);
    await tester.tap(find.text('Yes, change it'));
    await tester.pumpAndSettle();
    expect(changes, ['c {role: rider}']);
  });

  testWidgets("a manager can add someone's phone number", (tester) async {
    final changes = <String>[];
    await _open(
      tester,
      const AdminUsersScreen(),
      onUser: (id, fields) => changes.add('$id $fields'),
    );
    await tester.tap(find.text('Sample Rider'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add phone number'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '12');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.textContaining('for example 0772123456'), findsOneWidget);
    expect(changes, isEmpty);

    await tester.enterText(find.byType(TextFormField), '0772 123 456');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(changes, ['r {contact: 0772 123 456}']);
  });

  testWidgets('the product form says what is missing', (tester) async {
    await _open(tester, const UploadProductScreen());
    await tester.tap(find.text('Put it in the shop'));
    await tester.pumpAndSettle();
    expect(find.text('Add a photo of the product'), findsOneWidget);
    expect(find.text('Type the name of the product'), findsOneWidget);
    expect(find.text('Choose one group'), findsOneWidget);
  });

  // An overflow fails the test.
  testWidgets('screens fit a small phone with large text', (tester) async {
    final orders = [
      for (final status in OrderStatus.values) _order(status.label),
    ];
    for (final screen in const [
      AdminOverviewTab(),
      AdminOrdersScreen(),
      AdminUsersScreen(),
      AdminProductsListScreen(),
      UploadProductScreen(),
    ]) {
      await _open(
        tester,
        screen,
        orders: orders,
        size: const Size(320, 3000),
        textScale: 1.4,
      );
      await tester.pumpWidget(const SizedBox());
    }
  });
}
