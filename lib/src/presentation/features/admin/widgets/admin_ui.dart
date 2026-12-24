import 'package:ezer_fresh/src/domain/models/order_model.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// Shared look of the shop manager screens: large text, large buttons and
/// everyday words, for people who don't work with computers all day.
const adminGreen = Color(0xFF2E7D32);

String formatUgx(num value) => 'UGX ${NumberFormat('#,##0').format(value)}';

/// "Today, 2:30 PM", "Yesterday, 9:05 AM" or "Dec 20, 9:05 AM".
String friendlyDate(DateTime date) {
  final now = DateTime.now();
  final days = DateTime(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime(date.year, date.month, date.day)).inDays;
  final day = switch (days) {
    0 => 'Today',
    1 => 'Yesterday',
    _ => DateFormat.MMMd().format(date),
  };
  return '$day, ${DateFormat.jm().format(date)}';
}

/// Whether [order] brought in money: paid online, or paid on delivery.
bool countsAsMoneyReceived(OrderModel order) =>
    order.status != 'Cancelled' &&
    (order.isPaid ||
        (order.paymentStatus == null && order.status == 'Completed'));

BoxDecoration adminPanel({Color? borderColor}) => BoxDecoration(
  color: Colors.white,
  borderRadius: BorderRadius.circular(14),
  border: Border.all(color: borderColor ?? const Color(0xFFE3E9E3)),
);

ButtonStyle adminPrimaryButton() => FilledButton.styleFrom(
  backgroundColor: adminGreen,
  foregroundColor: Colors.white,
  minimumSize: const Size(0, 50),
  textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
);

ButtonStyle adminSecondaryButton() => OutlinedButton.styleFrom(
  foregroundColor: adminGreen,
  side: const BorderSide(color: Color(0xFFA5D6A7)),
  minimumSize: const Size(0, 48),
  textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
);

void showAdminMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Asks before something that is hard to undo. True when confirmed.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = 'No, go back',
  bool dangerous = false,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message, style: const TextStyle(fontSize: 15)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(cancelLabel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          style: FilledButton.styleFrom(
            backgroundColor: dangerous ? const Color(0xFFC62828) : adminGreen,
          ),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

class AdminSearchField extends StatelessWidget {
  final String hint;
  final ValueChanged<String> onChanged;

  const AdminSearchField({
    super.key,
    required this.hint,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: color),
    );
    return TextField(
      onChanged: onChanged,
      decoration: InputDecoration(
        hintText: hint,
        prefixIcon: const Icon(Icons.search),
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(vertical: 14),
        enabledBorder: border(const Color(0xFFD5DDD5)),
        focusedBorder: border(adminGreen),
      ),
    );
  }
}

/// A row of large choices, with an optional count beside each.
class AdminChoiceBar<T> extends StatelessWidget {
  final Map<T, String> options;
  final Map<T, int> counts;
  final T selected;
  final ValueChanged<T> onSelected;

  const AdminChoiceBar({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
    this.counts = const {},
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final MapEntry(key: value, value: label) in options.entries)
          Material(
            color: value == selected ? adminGreen : Colors.white,
            shape: StadiumBorder(
              side: BorderSide(
                color: value == selected ? adminGreen : const Color(0xFFD5DDD5),
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => onSelected(value),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 11,
                ),
                child: Text(
                  counts[value] == null ? label : '$label (${counts[value]})',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: value == selected ? Colors.white : Colors.black87,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Shown when a list is empty or could not be loaded.
class AdminNotice extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final VoidCallback? onRetry;

  const AdminNotice({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.onRetry,
  });

  const AdminNotice.loadFailed({super.key, required this.onRetry})
    : icon = Icons.wifi_off_rounded,
      title = 'This could not load',
      message = 'Check your internet connection, then try again.';

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: const Color(0xFFA5D6A7)),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            if (message case final message?) ...[
              const SizedBox(height: 6),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14, color: Colors.black54),
              ),
            ],
            if (onRetry != null) ...[
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: onRetry,
                style: adminSecondaryButton(),
                child: const Text('Try again'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
