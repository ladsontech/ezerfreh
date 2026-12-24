import 'package:ezer_fresh/src/presentation/widgets/location_picker.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

const _green = Color(0xFF2E7D32);

String? validateName(String? value) =>
    (value ?? '').trim().isEmpty ? 'Type the name' : null;

/// Loose on purpose: any number that can be called. Mobile Money has its own
/// stricter check at checkout.
String? validatePhone(String? value) {
  final digits = (value ?? '').replaceAll(RegExp(r'[\s\-().]'), '');
  return RegExp(r'^\+?\d{9,15}$').hasMatch(digits)
      ? null
      : 'Type a phone number, for example 0772123456';
}

/// Asks for a name in a small window. Null when cancelled.
Future<String?> askForName(BuildContext context, {String current = ''}) =>
    _ask(
      context,
      title: current.isEmpty ? 'Add a name' : 'Change the name',
      label: 'Name',
      current: current,
      validator: validateName,
      keyboardType: TextInputType.name,
    );

/// Asks for a phone number in a small window. Null when cancelled.
Future<String?> askForPhone(
  BuildContext context, {
  String current = '',
  String? message,
}) => _ask(
  context,
  title: current.isEmpty ? 'Add a phone number' : 'Change the phone number',
  label: 'Phone number',
  message: message,
  current: current,
  validator: validatePhone,
  keyboardType: TextInputType.phone,
);

Future<String?> _ask(
  BuildContext context, {
  required String title,
  required String label,
  required String current,
  required FormFieldValidator<String> validator,
  required TextInputType keyboardType,
  String? message,
}) => showDialog<String>(
  context: context,
  builder: (_) => _AskDialog(
    title: title,
    label: label,
    current: current,
    validator: validator,
    keyboardType: keyboardType,
    message: message,
  ),
);

class _AskDialog extends StatefulWidget {
  final String title;
  final String label;
  final String current;
  final String? message;
  final FormFieldValidator<String> validator;
  final TextInputType keyboardType;

  const _AskDialog({
    required this.title,
    required this.label,
    required this.current,
    required this.message,
    required this.validator,
    required this.keyboardType,
  });

  @override
  State<_AskDialog> createState() => _AskDialogState();
}

class _AskDialogState extends State<_AskDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _controller = TextEditingController(text: widget.current);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (_formKey.currentState!.validate()) {
      Navigator.pop(context, _controller.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.message case final message?) ...[
              Text(message, style: const TextStyle(fontSize: 15)),
              const SizedBox(height: 14),
            ],
            TextFormField(
              controller: _controller,
              autofocus: true,
              keyboardType: widget.keyboardType,
              textCapitalization: TextCapitalization.words,
              validator: widget.validator,
              onFieldSubmitted: (_) => _submit(),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              decoration: InputDecoration(
                labelText: widget.label,
                errorMaxLines: 2,
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          style: FilledButton.styleFrom(backgroundColor: _green),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// Opens the map to choose a delivery address, starting from the one in
/// [profile]. Returns the profile fields to save, or null when cancelled.
Future<Map<String, dynamic>?> askForAddress(
  BuildContext context,
  Map<String, dynamic> profile,
) {
  String? text(String key) {
    final value = (profile[key] as String?)?.trim() ?? '';
    return value.isEmpty ? null : value;
  }

  final latitude = (profile['latitude'] as num?)?.toDouble();
  final longitude = (profile['longitude'] as num?)?.toDouble();

  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    clipBehavior: Clip.antiAlias,
    backgroundColor: Colors.white,
    builder: (sheetContext) => Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
      ),
      child: SizedBox(
        height: MediaQuery.sizeOf(sheetContext).height * 0.88,
        child: LocationPicker(
          initialAddress: text('address'),
          initialLatLng: latitude != null && longitude != null
              ? LatLng(latitude, longitude)
              : null,
          initialApartmentSuite: text('apartmentSuite'),
          confirmButtonLabel: 'Save address',
          onLocationSelected: (latLng, address, apartmentSuite) =>
              Navigator.pop(sheetContext, <String, dynamic>{
                'address': address,
                'apartmentSuite': apartmentSuite,
                'latitude': latLng.latitude,
                'longitude': latLng.longitude,
              }),
        ),
      ),
    ),
  );
}
