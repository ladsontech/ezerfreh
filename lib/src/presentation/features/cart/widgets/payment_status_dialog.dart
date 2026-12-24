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
  StreamSubscription<String?>? _problemSubscription;
  Timer? _hintTimer;
  Timer? _giveUp;
  String? _problem;
  bool _slow = false;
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
    _problemSubscription = widget.service.watchProblem(widget.paymentId).listen(
      (problem) {
        if (mounted) setState(() => _problem = problem);
      },
      onError: (Object error) => debugPrint('$error'),
    );
    _hintTimer = Timer(const Duration(seconds: 30), () {
      if (mounted) setState(() => _slow = true);
    });
    // Prompts expire on the phone within a couple of minutes. The server keeps
    // checking, so a late approval still becomes an order.
    _giveUp = Timer(
      const Duration(minutes: 3),
      () => _close(PaymentStatus.pending),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _apply(widget.initial));
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _problemSubscription?.cancel();
    _hintTimer?.cancel();
    _giveUp?.cancel();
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
    if (_done || !mounted) return;
    _done = true;
    Navigator.of(context).pop(status);
  }

  String? get _hint => switch (_problem) {
    'sandbox' =>
      'Payments are in test mode, so no prompt will be sent to your phone.',
    'no-response' =>
      'The payment service is not responding. If no prompt arrives, stop and try again in a few minutes.',
    _ when _slow =>
      'No prompt yet? Check that this phone is on and has network. On MTN, dial *165# and look under My Approvals.',
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Check your phone'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            const CircularProgressIndicator(color: Color(0xFF2E7D32)),
            const SizedBox(height: 24),
            const Text(
              'Enter your Mobile Money PIN on your phone to approve the payment.',
              textAlign: TextAlign.center,
            ),
            if (_hint case final hint?) ...[
              const SizedBox(height: 16),
              Text(
                hint,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFFB45309),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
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
