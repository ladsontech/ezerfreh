import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

/// Asks which Mobile Money number to charge. Returns null if dismissed.
Future<String?> showMobileMoneySheet(
  BuildContext context, {
  required double total,
  required String phone,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    constraints: const BoxConstraints(maxWidth: 520),
    builder: (_) => _MobileMoneySheet(total: total, phone: phone),
  );
}

/// Accepts the same formats as `normalizeUgandanPhone` in
/// functions/marzpay.js, which has the final say.
bool isUgandanMobileNumber(String value) => RegExp(
  r'^(\+?256|0)?7\d{8}$',
).hasMatch(value.replaceAll(RegExp(r'[\s\-().]'), ''));

class _MobileMoneySheet extends StatefulWidget {
  final double total;
  final String phone;

  const _MobileMoneySheet({required this.total, required this.phone});

  @override
  State<_MobileMoneySheet> createState() => _MobileMoneySheetState();
}

class _MobileMoneySheetState extends State<_MobileMoneySheet> {
  final _formKey = GlobalKey<FormState>();
  late final _phone = TextEditingController(text: widget.phone);

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  void _confirm() {
    if (_formKey.currentState!.validate()) {
      Navigator.of(context).pop(_phone.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = 'UGX ${NumberFormat('#,##0').format(widget.total)}';

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        24,
        24,
        24,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Pay with Mobile Money',
              style: GoogleFonts.lato(
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'MTN or Airtel. You will approve the payment with your PIN.',
              style: TextStyle(color: Colors.grey[600]),
            ),
            const SizedBox(height: 20),
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              autofillHints: const [AutofillHints.telephoneNumber],
              decoration: const InputDecoration(
                labelText: 'Mobile Money number',
                hintText: '0772 123 456',
                prefixIcon: Icon(Icons.phone_android),
                border: OutlineInputBorder(),
              ),
              validator: (value) => isUgandanMobileNumber(value ?? '')
                  ? null
                  : 'Enter a valid MTN or Airtel number',
              onFieldSubmitted: (_) => _confirm(),
            ),
            const SizedBox(height: 20),
            SizedBox(
              height: 52,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF2E7D32),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: _confirm,
                child: Text(
                  'Pay $total',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
