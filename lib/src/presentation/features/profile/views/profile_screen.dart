import 'dart:async';

import 'package:ezer_fresh/src/core/services/auth_service.dart';
import 'package:ezer_fresh/src/core/providers/providers.dart';
import 'package:ezer_fresh/src/presentation/features/admin/widgets/admin_ui.dart';
import 'package:ezer_fresh/src/presentation/widgets/location_picker.dart';
import 'package:ezer_fresh/src/presentation/widgets/profile_editing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authService = ref.watch(authServiceProvider);
    final user = authService.currentUser;

    if (user == null) {
      return _SignedOutProfile(onLogin: () => context.go('/login'));
    }

    final profileStream = ref.watch(userProfileProvider(user.uid));

    return profileStream.when(
      data: (profile) {
        final data = profile.data() as Map<String, dynamic>?;

        if (!profile.exists || data == null) {
          return _MissingProfile(
            email: user.email,
            onCreateProfile: () => context.push('/create-profile'),
            onSignOut: () => _signOut(context, ref),
            onDelete: () => _deleteAccount(context, ref),
          );
        }

        return _ProfileContent(
          data: data,
          authEmail: user.email,
          onEditName: () async {
            final name = await askForName(
              context,
              current: _value(data['name'], fallback: ''),
            );
            if (name != null && context.mounted) {
              await _save(context, ref, user.uid, {'name': name});
            }
          },
          onEditPhone: () async {
            final phone = await askForPhone(
              context,
              current: _value(data['contact'], fallback: ''),
            );
            if (phone != null && context.mounted) {
              await _save(context, ref, user.uid, {'contact': phone});
            }
          },
          onEditAddress: () async {
            final place = await pickDeliveryPlace(
              context,
              current: DeliveryPlace.fromMap(data),
            );
            if (place != null && context.mounted) {
              await _save(context, ref, user.uid, place.toMap());
            }
          },
          onSignOut: () => _signOut(context, ref),
          onDelete: () => _deleteAccount(context, ref),
        );
      },
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => _SimpleMessage(
        icon: Icons.error_outline,
        title: 'Could not load profile',
        message: '$error',
      ),
    );
  }

  Future<void> _save(
    BuildContext context,
    WidgetRef ref,
    String uid,
    Map<String, dynamic> fields,
  ) async {
    try {
      await ref.read(firestoreServiceProvider).updateUserProfile(uid, fields);
      if (context.mounted) showAdminMessage(context, 'Saved.');
    } catch (error) {
      debugPrint('Profile change failed: $error');
      if (context.mounted) {
        showAdminMessage(
          context,
          'That did not save. Check your internet and try again.',
        );
      }
    }
  }

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final sure = await confirmAction(
      context,
      title: 'Log out?',
      message: 'You will need to sign in again next time.',
      confirmLabel: 'Yes, log out',
    );
    if (!sure) return;
    await ref.read(authServiceProvider).signOut();
    if (context.mounted) context.go('/login');
  }

  Future<void> _deleteAccount(BuildContext context, WidgetRef ref) async {
    final sure = await confirmAction(
      context,
      title: 'Delete your account?',
      message:
          'Your login, name, phone number and address will be deleted for good. '
          'You cannot undo this.\n\n'
          'The shop keeps a record of past sales without your details. If an '
          'order is still on its way, the rider keeps your address until it is '
          'delivered.',
      confirmLabel: 'Delete for good',
      cancelLabel: 'Keep my account',
      dangerous: true,
    );
    if (!sure || !context.mounted) return;

    // This page goes away while the account is being deleted, so hold on to
    // what is needed afterwards.
    final auth = ref.read(authServiceProvider);
    final router = GoRouter.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context, rootNavigator: true);
    final progress = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: [
              CircularProgressIndicator(color: adminGreen),
              SizedBox(width: 20),
              Expanded(child: Text('Deleting your account...')),
            ],
          ),
        ),
      ),
    );
    unawaited(navigator.push(progress));

    String message;
    try {
      await auth.deleteAccount();
      message = 'Your account has been deleted.';
    } on AccountDeletionException catch (error) {
      message = error.message;
    } catch (error) {
      debugPrint('Sign-out after deletion failed: $error');
      message = 'Something went wrong. Please log out and check again.';
    }
    if (progress.isActive) navigator.removeRoute(progress);
    if (auth.currentUser == null) router.go('/home');
    messenger.showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 6)),
    );
  }
}

/// Everything about the person on one page. Each line has its own button, so
/// changing a phone number never means filling in a whole form.
class _ProfileContent extends StatelessWidget {
  final Map<String, dynamic> data;
  final String? authEmail;
  final VoidCallback onEditName;
  final VoidCallback onEditPhone;
  final VoidCallback onEditAddress;
  final VoidCallback onSignOut;
  final VoidCallback onDelete;

  const _ProfileContent({
    required this.data,
    required this.authEmail,
    required this.onEditName,
    required this.onEditPhone,
    required this.onEditAddress,
    required this.onSignOut,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final name = _value(data['name'], fallback: '');
    final phone = _value(data['contact'], fallback: '');
    final email = _value(data['email'], fallback: authEmail ?? '');
    final role = _value(data['role'], fallback: 'customer').toLowerCase();
    final address = [
      _value(data['address'], fallback: ''),
      _value(data['apartmentSuite'], fallback: ''),
    ].where((part) => part.isNotEmpty).join(', ');

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 30,
                  backgroundColor: const Color(0xFFE8F5E9),
                  child: Text(
                    _initials(name),
                    style: const TextStyle(
                      color: adminGreen,
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name.isEmpty ? 'Your account' : name,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      if (role == 'admin' || role == 'rider')
                        Text(
                          role == 'admin' ? 'Shop manager' : 'Rider',
                          style: const TextStyle(color: Colors.black54),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            _DetailRow(
              icon: Icons.person_outline,
              label: 'Name',
              value: name,
              onEdit: onEditName,
            ),
            _DetailRow(
              icon: Icons.phone_outlined,
              label: 'Phone number',
              value: phone,
              onEdit: onEditPhone,
            ),
            // Only customers have things delivered to them.
            if (role != 'admin' && role != 'rider')
              _DetailRow(
                icon: Icons.location_on_outlined,
                label: 'Delivery address',
                value: address,
                onEdit: onEditAddress,
              ),
            if (email.isNotEmpty)
              _DetailRow(
                icon: Icons.email_outlined,
                label: 'Email',
                value: email,
              ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: onSignOut,
              style: adminSecondaryButton(),
              icon: const Icon(Icons.logout),
              label: const Text('Log out'),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: onDelete,
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFFC62828),
              ),
              child: const Text('Delete account'),
            ),
          ],
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final VoidCallback? onEdit;

  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
    this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final missing = value.isEmpty;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: missing ? const Color(0xFFFFF6E5) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: missing ? const Color(0xFFFFD591) : const Color(0xFFE3E9E3),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onEdit,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(icon, color: adminGreen),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: const TextStyle(
                          fontSize: 13,
                          color: Colors.black54,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        missing ? 'Not added yet' : value,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                if (onEdit != null) ...[
                  const SizedBox(width: 10),
                  Text(
                    missing ? 'Add' : 'Change',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: adminGreen,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SignedOutProfile extends StatelessWidget {
  final VoidCallback onLogin;

  const _SignedOutProfile({required this.onLogin});

  @override
  Widget build(BuildContext context) {
    return _SimpleMessage(
      icon: Icons.lock_person_outlined,
      title: 'Sign in to view your profile',
      message: 'Your account details and settings will appear here.',
      action: FilledButton(
        onPressed: onLogin,
        child: const Text('Login / Sign Up'),
      ),
    );
  }
}

class _MissingProfile extends StatelessWidget {
  final String? email;
  final VoidCallback onCreateProfile;
  final VoidCallback onSignOut;
  final VoidCallback onDelete;

  const _MissingProfile({
    required this.email,
    required this.onCreateProfile,
    required this.onSignOut,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 40, 16, 96),
      children: [
        _SimpleMessage(
          icon: Icons.person_add_outlined,
          title: 'Complete your profile',
          message: email ?? 'Add your details so the app can serve you better.',
          action: FilledButton(
            onPressed: onCreateProfile,
            child: const Text('Complete Profile'),
          ),
        ),
        const SizedBox(height: 12),
        Center(
          child: TextButton.icon(
            onPressed: onSignOut,
            icon: const Icon(Icons.logout),
            label: const Text('Sign out'),
          ),
        ),
        Center(
          child: TextButton(
            onPressed: onDelete,
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFC62828),
            ),
            child: const Text('Delete account'),
          ),
        ),
      ],
    );
  }
}

class _SimpleMessage extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  const _SimpleMessage({
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 56, color: const Color(0xFF2E7D32)),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: GoogleFonts.lato(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                message,
                textAlign: TextAlign.center,
                style: GoogleFonts.lato(color: Colors.grey[600]),
              ),
              if (action != null) ...[const SizedBox(height: 18), action!],
            ],
          ),
        ),
      ),
    );
  }
}

String _value(dynamic value, {String fallback = 'Not set'}) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? fallback : text;
}

String _initials(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty)
      .toList();
  if (parts.isEmpty) return 'EF';
  if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
  return '${parts.first.substring(0, 1)}${parts.last.substring(0, 1)}'
      .toUpperCase();
}
