import 'package:ezer_fresh/src/core/providers/providers.dart';
import 'package:ezer_fresh/src/core/providers/user_provider.dart';
import 'package:ezer_fresh/src/presentation/features/admin/widgets/admin_ui.dart';
import 'package:ezer_fresh/src/presentation/widgets/profile_editing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

const _roleNames = {
  'customer': 'Customer',
  'rider': 'Rider',
  'admin': 'Manager',
};

const _roleExplanations = {
  'customer': 'Can shop and see their own orders.',
  'rider': 'Can see and deliver orders.',
  'admin': 'Can see and change everything, like you.',
};

/// Everyone with an account. Tapping a person shows how to reach them and lets
/// the manager make them a rider or another manager.
class AdminUsersScreen extends ConsumerStatefulWidget {
  const AdminUsersScreen({super.key});

  @override
  ConsumerState<AdminUsersScreen> createState() => _AdminUsersScreenState();
}

class _AdminUsersScreenState extends ConsumerState<AdminUsersScreen> {
  String _role = 'all';
  String _query = '';

  @override
  Widget build(BuildContext context) {
    return ref
        .watch(allUsersProvider)
        .when(
          data: _buildPeople,
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, __) => AdminNotice.loadFailed(
            onRetry: () => ref.invalidate(allUsersProvider),
          ),
        );
  }

  Widget _buildPeople(List<AppUser> people) {
    final query = _query.trim().toLowerCase();
    final shown = people
        .where(
          (person) =>
              (_role == 'all' || person.role == _role) &&
              (person.name.toLowerCase().contains(query) ||
                  person.email.toLowerCase().contains(query) ||
                  person.phone.contains(query)),
        )
        .toList();

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
          itemCount: shown.length + 1,
          itemBuilder: (context, index) {
            if (index > 0) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: UserRow(user: shown[index - 1]),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AdminSearchField(
                  hint: 'Find a person by name or phone',
                  onChanged: (value) => setState(() => _query = value),
                ),
                const SizedBox(height: 12),
                AdminChoiceBar<String>(
                  options: const {
                    'all': 'Everyone',
                    'customer': 'Customers',
                    'rider': 'Riders',
                    'admin': 'Managers',
                  },
                  counts: {
                    'all': people.length,
                    for (final role in _roleNames.keys)
                      role: people.where((p) => p.role == role).length,
                  },
                  selected: _role,
                  onSelected: (role) => setState(() => _role = role),
                ),
                const SizedBox(height: 14),
                if (shown.isEmpty)
                  AdminNotice(
                    icon: Icons.people_outline,
                    title: _role == 'rider' && query.isEmpty
                        ? 'No riders yet'
                        : 'Nobody found',
                    message: _role == 'rider' && query.isEmpty
                        ? 'Ask your rider to sign up in the app. Then find them under Everyone, tap their name and choose "Rider".'
                        : null,
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// One person. Also used on the home screen.
class UserRow extends StatelessWidget {
  final AppUser user;

  const UserRow({super.key, required this.user});

  @override
  Widget build(BuildContext context) {
    final contact = user.phone.isEmpty ? user.email : user.phone;
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFFE3E9E3)),
      ),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: () => showModalBottomSheet<void>(
          context: context,
          showDragHandle: true,
          isScrollControlled: true,
          builder: (_) => _PersonSheet(user: user),
        ),
        leading: CircleAvatar(
          backgroundColor: const Color(0xFFE8F5E9),
          child: Icon(
            switch (user.role) {
              'rider' => Icons.delivery_dining,
              'admin' => Icons.storefront,
              _ => Icons.person_outline,
            },
            color: adminGreen,
          ),
        ),
        title: Text(
          user.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
        ),
        subtitle: Text(
          user.createdAt == null
              ? contact
              : '$contact\nJoined: ${friendlyDate(user.createdAt!)}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _roleNames[user.role] ?? user.role,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: adminGreen,
              ),
            ),
            const Icon(Icons.chevron_right, color: Colors.black38),
          ],
        ),
      ),
    );
  }
}

class _PersonSheet extends ConsumerStatefulWidget {
  final AppUser user;

  const _PersonSheet({required this.user});

  @override
  ConsumerState<_PersonSheet> createState() => _PersonSheetState();
}

class _PersonSheetState extends ConsumerState<_PersonSheet> {
  bool _saving = false;

  AppUser get _user =>
      (ref.watch(allUsersProvider).value ?? [])
          .where((user) => user.id == widget.user.id)
          .firstOrNull ??
      widget.user;

  @override
  Widget build(BuildContext context) {
    // The live record, so a new phone number shows straight away.
    final user = _user;
    // Managers can't demote themselves and lock the shop out.
    final isMe = ref.watch(authStateProvider).value?.uid == user.id;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              user.name,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 4),
            Text(user.email, style: const TextStyle(fontSize: 15)),
            if (user.phone.isNotEmpty) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () =>
                    launchUrl(Uri(scheme: 'tel', path: user.phone)),
                style: adminSecondaryButton(),
                icon: const Icon(Icons.call),
                label: Text('Call ${user.phone}'),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                OutlinedButton.icon(
                  onPressed: _saving ? null : () => _changePhone(user),
                  style: adminSecondaryButton(),
                  icon: const Icon(Icons.phone_outlined),
                  label: Text(
                    user.phone.isEmpty ? 'Add phone number' : 'Change number',
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _saving ? null : () => _changeName(user),
                  style: adminSecondaryButton(),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Change name'),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Text(
              isMe
                  ? 'This is your own account.'
                  : 'What does this person do?',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            if (!isMe)
              for (final MapEntry(key: role, value: name) in _roleNames.entries)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  enabled: !_saving,
                  leading: Icon(
                    role == user.role
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    color: adminGreen,
                  ),
                  title: Text(
                    name,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(_roleExplanations[role]!),
                  onTap: role == user.role ? null : () => _changeRole(role),
                ),
          ],
        ),
      ),
    );
  }

  Future<void> _changePhone(AppUser user) async {
    final phone = await askForPhone(context, current: user.phone);
    if (phone != null) await _saveContact(user, {'contact': phone});
  }

  Future<void> _changeName(AppUser user) async {
    final name = await askForName(context, current: user.name);
    if (name != null) await _saveContact(user, {'name': name});
  }

  Future<void> _saveContact(AppUser user, Map<String, Object> fields) async {
    if (!mounted) return;
    setState(() => _saving = true);
    var message = 'Saved.';
    try {
      await ref.read(updateUserProvider)(user.id, fields);
    } catch (error) {
      debugPrint('Contact change failed: $error');
      message = 'That did not save. Check your internet and try again.';
    }
    if (!mounted) return;
    setState(() => _saving = false);
    showAdminMessage(context, message);
  }

  Future<void> _changeRole(String role) async {
    final user = widget.user;
    final name = _roleNames[role]!.toLowerCase();
    final sure = await confirmAction(
      context,
      title: 'Make ${user.name} a $name?',
      message: _roleExplanations[role]!,
      confirmLabel: 'Yes, change it',
      dangerous: role == 'admin',
    );
    if (!sure || !mounted) return;

    setState(() => _saving = true);
    try {
      await ref.read(updateUserProvider)(user.id, {'role': role});
      if (!mounted) return;
      showAdminMessage(context, '${user.name} is now a $name.');
      Navigator.pop(context);
    } catch (error) {
      debugPrint('Role change failed: $error');
      if (!mounted) return;
      setState(() => _saving = false);
      Navigator.pop(context);
      showAdminMessage(
        context,
        'That did not save. Check your internet and try again.',
      );
    }
  }
}
