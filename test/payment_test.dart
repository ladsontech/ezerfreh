import 'package:ezer_fresh/src/core/providers/cart_provider.dart';
import 'package:ezer_fresh/src/data/services/payment_service.dart';
import 'package:ezer_fresh/src/domain/models/product_model.dart';
import 'package:ezer_fresh/src/presentation/features/cart/widgets/mobile_money_sheet.dart';
import 'package:ezer_fresh/src/presentation/features/cart/widgets/payment_status_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeService extends PaymentService {
  PaymentStatus status = PaymentStatus.pending;
  String? problem;

  @override
  Future<PaymentStatus> check(String paymentId) async => status;

  @override
  Stream<PaymentStatus> watch(String paymentId) => const Stream.empty();

  @override
  Stream<String?> watchProblem(String paymentId) => Stream.value(problem);
}

Product _product(String id, double price) => Product(
  id: id,
  name: id,
  categoryId: '1',
  imageUrl: '',
  price: price,
  unit: 'kg',
  description: '',
);

/// Pumps a page whose button opens [open] and records what it returns.
Future<List<T?>> _launch<T>(
  WidgetTester tester,
  Future<T?> Function(BuildContext) open,
) async {
  final results = <T?>[];
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => results.add(await open(context)),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  return results;
}

void main() {
  testWidgets('mobile money needs a valid number', (tester) async {
    final results = await _launch(
      tester,
      (context) => showMobileMoneySheet(context, total: 6000, phone: '123'),
    );
    await tester.tap(find.text('Pay UGX 6,000'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid MTN or Airtel number'), findsOneWidget);
    expect(results, isEmpty);

    await tester.enterText(find.byType(TextFormField), '0772 123 456');
    await tester.tap(find.text('Pay UGX 6,000'));
    await tester.pumpAndSettle();
    expect(results, ['0772 123 456']);
  });

  testWidgets('waiting dialog closes once payment completes', (tester) async {
    final service = _FakeService();
    final results = await _launch(
      tester,
      (context) => showDialog<PaymentStatus>(
        context: context,
        builder: (_) => PaymentStatusDialog(
          service: service,
          paymentId: 'id',
          initial: PaymentStatus.pending,
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 10));
    expect(find.text('Check your phone'), findsOneWidget);

    service.status = PaymentStatus.completed;
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(results, [PaymentStatus.completed]);
  });

  testWidgets('waiting dialog explains a missing prompt and gives up', (
    tester,
  ) async {
    final service = _FakeService()..problem = 'sandbox';
    final results = await _launch(
      tester,
      (context) => showDialog<PaymentStatus>(
        context: context,
        builder: (_) => PaymentStatusDialog(
          service: service,
          paymentId: 'id',
          initial: PaymentStatus.pending,
        ),
      ),
    );
    expect(find.textContaining('test mode'), findsOneWidget);
    await tester.pump(const Duration(minutes: 3));
    await tester.pump(const Duration(seconds: 1));
    expect(results, [PaymentStatus.pending]);
  });

  test('buying keeps items added while paying', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final cart = container.read(cartProvider.notifier);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    cart.addItem(_product('a', 1000));
    cart.addItem(_product('b', 500));
    final purchased = container.read(cartProvider);
    cart.addItem(_product('b', 500));
    cart.removePurchased(purchased);
    expect(container.read(cartProvider).single.product.id, 'b');
    expect(container.read(cartProvider).single.quantity, 1);

    cart.refreshProducts([_product('b', 700)]);
    expect(cart.total, 700);
  });
}
