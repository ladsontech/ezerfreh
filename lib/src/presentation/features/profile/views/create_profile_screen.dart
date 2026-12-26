import 'package:ezer_fresh/src/core/providers/providers.dart';
import 'package:ezer_fresh/src/presentation/widgets/location_picker.dart';
import 'package:ezer_fresh/src/presentation/widgets/profile_editing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

const _green = Color(0xFF2E7D32);

/// Asks a new person for their name, phone and (optionally) address.
class CreateProfileScreen extends ConsumerStatefulWidget {
  const CreateProfileScreen({super.key});

  @override
  ConsumerState<CreateProfileScreen> createState() =>
      _CreateProfileScreenState();
}

class _CreateProfileScreenState extends ConsumerState<CreateProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  DeliveryPlace? _place;

  bool _loading = true;
  bool _loadFailed = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final user = ref.read(authServiceProvider).currentUser;
    if (user == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    if (_loadFailed) {
      setState(() {
        _loading = true;
        _loadFailed = false;
      });
    }
    try {
      final doc = await ref
          .read(firestoreServiceProvider)
          .getUserProfileDoc(user.uid);
      if (!mounted) return;
      final data = doc.data() as Map<String, dynamic>? ?? {};
      final name = (data['name'] as String?)?.trim() ?? '';
      // Sign-up by phone or Google fills in these stand-ins; ask for the real
      // name instead of keeping them.
      final isStandIn = name == 'Customer' || name == 'Google User';
      _nameController.text = name.isEmpty || isStandIn
          ? user.displayName ?? ''
          : name;
      _phoneController.text =
          (data['contact'] as String?) ?? user.phoneNumber ?? '';
      _place = DeliveryPlace.fromMap(data);
    } catch (error) {
      debugPrint('Error loading profile: $error');
      // Never show an empty form here: saving it would erase their details.
      _loadFailed = true;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _pickPlace() async {
    final picked = await pickDeliveryPlace(context, current: _place);
    if (picked != null && mounted) setState(() => _place = picked);
  }

  Future<void> _save() async {
    final user = ref.read(authServiceProvider).currentUser;
    if (user == null || !_formKey.currentState!.validate()) return;

    setState(() => _saving = true);
    try {
      await ref.read(firestoreServiceProvider).updateUserProfile(user.uid, {
        'name': _nameController.text.trim(),
        'contact': _phoneController.text.trim(),
        ...?_place?.toMap(),
        if (user.email case final email?) 'email': email,
        'isProfileComplete': true,
      });
      if (!mounted) return;
      if (context.canPop()) {
        context.pop();
      } else {
        context.go(switch (ref.read(userRoleProvider).value) {
          'admin' => '/admin',
          'rider' => '/rider',
          _ => '/home',
        });
      }
    } catch (error) {
      debugPrint('Error saving profile: $error');
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('That did not save. Check your internet and try again.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAF8),
      appBar: AppBar(
        title: const Text('Your details'),
        backgroundColor: Colors.white,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: _green))
          : _loadFailed
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Your details could not load.'),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _load,
                    style: FilledButton.styleFrom(backgroundColor: _green),
                    child: const Text('Try again'),
                  ),
                ],
              ),
            )
          : _buildForm(),
    );
  }

  Widget _buildForm() {
    final place = _place;
    return Form(
      key: _formKey,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _label('Your name'),
                TextFormField(
                  controller: _nameController,
                  textCapitalization: TextCapitalization.words,
                  autofillHints: const [AutofillHints.name],
                  validator: validateName,
                  decoration: _decoration('For example: Sarah Nakato'),
                ),
                _label('Your phone number'),
                TextFormField(
                  controller: _phoneController,
                  keyboardType: TextInputType.phone,
                  autofillHints: const [AutofillHints.telephoneNumber],
                  validator: validatePhone,
                  decoration: _decoration('0772123456').copyWith(
                    helperText: 'So the rider can call you about a delivery.',
                    helperMaxLines: 2,
                  ),
                ),
                _label('Where should we deliver?'),
                Material(
                  color: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: const BorderSide(color: Color(0xFFD5DDD5)),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    leading: const Icon(Icons.location_on, color: _green),
                    title: Text(
                      place?.address ?? 'Set your location',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      place == null
                          ? 'Use where you are now, or search'
                          : place.details.isEmpty
                          ? 'Tap to change'
                          : place.details,
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _saving ? null : _pickPlace,
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: Text(
                    'You can also skip this and choose when you order.',
                    style: TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ),
                const SizedBox(height: 28),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  style: FilledButton.styleFrom(
                    backgroundColor: _green,
                    minimumSize: const Size(0, 52),
                    textStyle: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(_saving ? 'Saving...' : 'Save'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 8),
    child: Text(
      text,
      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
    ),
  );

  InputDecoration _decoration(String hint) => InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(color: Colors.black38),
    filled: true,
    fillColor: Colors.white,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xFFD5DDD5)),
    ),
  );
}
