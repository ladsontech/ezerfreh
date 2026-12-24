import 'dart:async';

import 'package:ezer_fresh/src/data/services/payment_service.dart';
import 'package:flutter/material.dart';

/// Waits for a started payment. Pops with the final status, or with
/// [PaymentStatus.pending] when the customer chooses not to keep waiting.
class PaymentStatusDialog extends StatefulWidget {
  final PaymentService service;
  final String paymentId;
  final PaymentStatus initial;

  const PaymentStatusDialog({
    super.key,
    required this.service,
    required this.paymentId,
    required this.initial,
  });

  @override
  State<PaymentStatusDialog> createState() => _PaymentStatusDialogState();
}

class _PaymentStatusDialogState extends State<PaymentStatusDialog> {
  StreamSubscription<PaymentStatus>? _subscription;
  Timer? _poll;
  bool _checking = false;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    // Firestore pushes the result the moment the server knows it. Polling
    // covers a slow or missing notification from MarzPay.
    _subscription = widget.service
        .watch(widget.paymentId)
        .listen(_apply, onError: (Object error) => debugPrint('$error'));
    _poll = Timer.periodic(const Duration(seconds: 10), (_) => _check());
    WidgetsBinding.instance.addPostFrameCallback((_) => _apply(widget.initial));
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    if (_checking) return;
    _checking = true;
    try {
      _apply(await widget.service.check(widget.paymentId));
    } catch (error) {
      debugPrint('Payment check failed: $error');
    } finally {
      _checking = false;
    }
  }

  void _apply(PaymentStatus status) {
    if (mounted && status != PaymentStatus.pending) _close(status);
  }

  void _close(PaymentStatus status) {
    if (_done) return;
    _done = true;
    Navigator.of(context).pop(status);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Check your phone'),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(height: 8),
            CircularProgressIndicator(color: Color(0xFF2E7D32)),
            SizedBox(height: 24),
            Text(
              'Enter your Mobile Money PIN on your phone to approve the payment.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => _close(PaymentStatus.pending),
            child: const Text('Stop waiting'),
          ),
        ],
      ),
    );
  }
}
