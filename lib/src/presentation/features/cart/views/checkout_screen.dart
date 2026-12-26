import 'dart:async';

import 'package:ezer_fresh/src/core/providers/product_provider.dart';
import 'package:ezer_fresh/src/core/providers/providers.dart';
import 'package:ezer_fresh/src/data/services/payment_service.dart';
import 'package:ezer_fresh/src/presentation/features/cart/widgets/payment_status_dialog.dart';
import 'package:ezer_fresh/src/presentation/widgets/location_picker.dart';
import 'package:ezer_fresh/src/presentation/widgets/profile_editing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

const _green = Color(0xFF2E7D32);
const _line = Color(0xFFE3E9E3);

enum _PayWith { mobileMoney, cash }

/// Everything needed to order, on one page: where to, who to call, how to pay.
class CheckoutScreen extends ConsumerStatefulWidget {
  const CheckoutScreen({super.key});

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  final _formKey = GlobalKey<FormState>();
  final _payPhone = TextEditingController();
  _PayWith _payWith = _PayWith.mobileMoney;
  bool _filledPayPhone = false;
  bool _placing = false;
  String? _message;

  /// Kept after a lost connection, so trying again can't order twice.
  String? _cashOrderId;

  @override
  void dispose() {
    _payPhone.dispose();
    super.dispose();
  }

  /// Shown above the button. A snack bar would cover the button just when the
  /// customer needs to tap it again.
  void _tell(String message) {
    if (mounted) setState(() => _message = message);
  }

  Future<bool> _saveToProfile(Map<String, dynamic> fields) async {
    final user = ref.read(authServiceProvider).currentUser;
    if (user == null) return false;
    try {
      await ref
          .read(firestoreServiceProvider)
          .updateUserProfile(user.uid, fields);
      return true;
    } catch (error) {
      debugPrint('Could not save to profile: $error');
      _tell('That did not save. Check your internet and try again.');
      return false;
    }
  }

  Future<DeliveryPlace?> _choosePlace(DeliveryPlace? current) async {
    final place = await pickDeliveryPlace(context, current: current);
    if (place == null || !mounted) return null;
    return await _saveToProfile(place.toMap()) ? place : null;
  }

  Future<String?> _choosePhone(String current) async {
    final phone = await askForPhone(
      context,
      current: current,
      message: 'The rider will call this number about your delivery.',
    );
    if (phone == null || !mounted) return null;
    return await _saveToProfile({'contact': phone}) ? phone : null;
  }

  Future<void> _placeOrder(
    List<CartItem> items,
    DeliveryPlace? savedPlace,
    String savedPhone,
  ) async {
    if (_placing || !_formKey.currentState!.validate()) return;
    setState(() => _message = null);

    // Ask for whatever is still missing, then carry on.
    final place = savedPlace ?? await _choosePlace(null);
    if (place == null || !mounted) return;
    if (savedPhone.isEmpty && await _choosePhone('') == null) return;
    if (!mounted) return;

    setState(() => _placing = true);
    try {
      if (_payWith == _PayWith.cash) {
        await _orderWithCash(items, place);
      } else {
        await _payWithMobileMoney(items, place);
      }
    } on PaymentException catch (error) {
      if (error.priceChanged) await _refreshPrices();
      _tell(error.message);
    } catch (error, stackTrace) {
      debugPrint('Checkout failed: $error\n$stackTrace');
      _tell('Something went wrong. Please try again.');
    } finally {
      if (mounted) setState(() => _placing = false);
    }
  }

  Future<void> _refreshPrices() async {
    final cart = ref.read(cartProvider.notifier);
    try {
      cart.refreshProducts(await refreshProductsCatalog(ref));
    } catch (error) {
      debugPrint('Could not refresh prices: $error');
    }
  }

  static Map<String, int> _quantities(List<CartItem> items) => {
    for (final item in items) item.product.id: item.quantity,
  };

  static double _total(List<CartItem> items) =>
      items.fold(0, (sum, item) => sum + item.product.price * item.quantity);

  Future<void> _orderWithCash(List<CartItem> items, DeliveryPlace place) async {
    final cart = ref.read(cartProvider.notifier);
    final orderId = _cashOrderId ??= const Uuid().v4();
    try {
      await ref
          .read(paymentServiceProvider)
          .placeCashOrder(
            orderId: orderId,
            quantities: _quantities(items),
            expectedTotal: _total(items).round(),
            delivery: place.toMap(),
          );
    } on PaymentException catch (error) {
      if (!error.unclear) _cashOrderId = null;
      rethrow;
    }
    _cashOrderId = null;
    cart.removePurchased(items);
    await _showDone(
      'Order placed!',
      'Please have ${_ugx(_total(items))} in cash ready for the rider.',
    );
  }

  /// Pays through MarzPay. The server creates the order once the money has
  /// arrived, so no order is written from here.
  Future<void> _payWithMobileMoney(
    List<CartItem> items,
    DeliveryPlace place,
  ) async {
    final service = ref.read(paymentServiceProvider);
    final cart = ref.read(cartProvider.notifier);
    final paymentId = const Uuid().v4();
    final started = await service.start(
      paymentId: paymentId,
      phone: _payPhone.text.trim(),
      quantities: _quantities(items),
      expectedTotal: _total(items).round(),
      delivery: place.toMap(),
    );
    if (!mounted) return;

    final status = await showDialog<PaymentStatus>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PaymentStatusDialog(
        service: service,
        paymentId: paymentId,
        initial: started,
      ),
    );

    switch (status) {
      case PaymentStatus.completed:
        cart.removePurchased(items);
        await _showDone(
          'Payment received!',
          'Your order is with our shop. We will tell you when it is on the way.',
        );
      case PaymentStatus.failed:
        _tell('The payment did not go through. Your cart is still here.');
      case PaymentStatus.review:
        cart.removePurchased(items);
        _tell(
          'We received a different amount than expected. Our team will contact you.',
        );
      case PaymentStatus.pending || null:
        _tell(
          'If you approve the payment, your order will appear in the Orders tab. Please do not pay twice.',
        );
        // Keep listening so a late approval still empties the cart.
        unawaited(
          service
              .watch(paymentId)
              .firstWhere((status) => status != PaymentStatus.pending)
              .then((status) {
                if (status == PaymentStatus.completed) {
                  cart.removePurchased(items);
                }
              })
              .catchError((Object error) {
                debugPrint('Stopped watching payment: $error');
              }),
        );
    }
  }

  Future<void> _showDone(String title, String message) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.check_circle, color: _green, size: 64),
        title: Text(title, textAlign: TextAlign.center),
        content: Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 15),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            style: FilledButton.styleFrom(backgroundColor: _green),
            child: const Text('See my order'),
          ),
        ],
      ),
    );
    if (mounted) context.go('/orders');
  }

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(cartProvider);
    final user = ref.watch(authStateProvider).value;
    final profile = user == null
        ? null
        : ref.watch(userProfileProvider(user.uid)).value?.data()
              as Map<String, dynamic>?;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAF8),
      appBar: AppBar(
        title: const Text('Checkout'),
        backgroundColor: Colors.white,
      ),
      body: items.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Your cart is empty',
                    style: TextStyle(fontSize: 18),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () => context.go('/home'),
                    style: FilledButton.styleFrom(backgroundColor: _green),
                    child: const Text('Go to the shop'),
                  ),
                ],
              ),
            )
          : profile == null
          ? const Center(child: CircularProgressIndicator(color: _green))
          : _buildCheckout(items, profile),
    );
  }

  Widget _buildCheckout(List<CartItem> items, Map<String, dynamic> profile) {
    final place = DeliveryPlace.fromMap(profile);
    final name = (profile['name'] as String?)?.trim() ?? '';
    final phone = (profile['contact'] as String?)?.trim() ?? '';
    final total = _ugx(_total(items));
    if (!_filledPayPhone && phone.isNotEmpty) {
      _filledPayPhone = true;
      _payPhone.text = phone;
    }

    return Form(
      key: _formKey,
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              children: [
                for (final section in [
                  _Section(
                    title: 'Deliver to',
                    child: _DetailTile(
                      icon: Icons.location_on,
                      title: place?.address ?? 'Set your location',
                      subtitle: place == null
                          ? 'Use where you are now, or search'
                          : place.details,
                      action: place == null ? 'Set' : 'Change',
                      missing: place == null,
                      onTap: _placing ? null : () => _choosePlace(place),
                    ),
                  ),
                  _Section(
                    title: 'The rider will call',
                    child: _DetailTile(
                      icon: Icons.phone,
                      title: phone.isEmpty ? 'Add your phone number' : phone,
                      subtitle: name,
                      action: phone.isEmpty ? 'Add' : 'Change',
                      missing: phone.isEmpty,
                      onTap: _placing ? null : () => _choosePhone(phone),
                    ),
                  ),
                  _Section(title: 'How will you pay?', child: _buildPayWith()),
                  _Section(title: 'Your order', child: _buildItems(items)),
                ])
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: section,
                    ),
                  ),
              ],
            ),
          ),
          Material(
            color: Colors.white,
            elevation: 8,
            child: SafeArea(
              top: false,
              child: Center(
                heightFactor: 1,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 592),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_message case final message?)
                          Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFF6E5),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              message,
                              style: const TextStyle(fontSize: 15),
                            ),
                          ),
                        Row(
                          children: [
                            const Text('Total', style: TextStyle(fontSize: 17)),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                total,
                                textAlign: TextAlign.end,
                                style: const TextStyle(
                                  fontSize: 21,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: _placing
                              ? null
                              : () => _placeOrder(items, place, phone),
                          style: FilledButton.styleFrom(
                            backgroundColor: _green,
                            minimumSize: const Size(0, 54),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: Text(
                            _placing
                                ? 'Please wait...'
                                : _payWith == _PayWith.cash
                                ? 'Place order'
                                : 'Pay $total',
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPayWith() {
    return RadioGroup<_PayWith>(
      groupValue: _payWith,
      onChanged: (value) {
        if (value != null && !_placing) setState(() => _payWith = value);
      },
      child: Column(
        children: [
          const RadioListTile<_PayWith>(
            value: _PayWith.mobileMoney,
            activeColor: _green,
            title: Text(
              'Mobile Money',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text('MTN or Airtel. Approve with your PIN.'),
            secondary: Icon(Icons.phone_android, color: _green),
          ),
          if (_payWith == _PayWith.mobileMoney)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
              child: TextFormField(
                controller: _payPhone,
                enabled: !_placing,
                keyboardType: TextInputType.phone,
                validator: (value) => isUgandanMobileNumber(value ?? '')
                    ? null
                    : 'Enter a valid MTN or Airtel number',
                decoration: InputDecoration(
                  labelText: 'Mobile Money number to charge',
                  hintText: '0772 123 456',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
          const Divider(height: 1, color: _line),
          const RadioListTile<_PayWith>(
            value: _PayWith.cash,
            activeColor: _green,
            title: Text(
              'Cash on delivery',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text('Pay the rider when your order arrives.'),
            secondary: Icon(Icons.payments_outlined, color: _green),
          ),
        ],
      ),
    );
  }

  Widget _buildItems(List<CartItem> items) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    child: Column(
      children: [
        for (final item in items)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text('${item.quantity} × ${item.product.name}'),
                ),
                const SizedBox(width: 12),
                Text(
                  _ugx(item.product.price * item.quantity),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

String _ugx(double amount) => 'UGX ${NumberFormat('#,##0').format(amount)}';

class _Section extends StatelessWidget {
  final String title;
  final Widget child;

  const _Section({required this.title, required this.child});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
        ),
        Material(
          color: Colors.white,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: _line),
          ),
          child: child,
        ),
      ],
    ),
  );
}

class _DetailTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String action;
  final bool missing;
  final VoidCallback? onTap;

  const _DetailTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.action,
    required this.missing,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => ListTile(
    tileColor: missing ? const Color(0xFFFFF6E5) : null,
    leading: Icon(icon, color: _green),
    title: Text(
      title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontWeight: FontWeight.w700),
    ),
    subtitle: subtitle.isEmpty
        ? null
        : Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
    trailing: Text(
      action,
      style: const TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w800,
        color: _green,
      ),
    ),
    onTap: onTap,
  );
}
