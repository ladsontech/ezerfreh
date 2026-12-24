import 'package:ezer_fresh/src/core/providers/order_provider.dart';
import 'package:ezer_fresh/src/core/providers/providers.dart';
import 'package:ezer_fresh/src/domain/models/order_status.dart';
import 'package:ezer_fresh/src/presentation/features/admin/widgets/admin_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

class EzerHeaderScaffold extends ConsumerWidget {
  final String title;
  final String subtitle;
  final Widget body;
  final List<Widget>? actions;

  const EzerHeaderScaffold({
    super.key,
    required this.title,
    required this.subtitle,
    required this.body,
    this.actions,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAF8),
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(90),
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAF8),
            border: Border(
              bottom: BorderSide(color: Colors.black.withValues(alpha: 0.03)),
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.lato(
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                            color: Colors.black87,
                          ),
                        ),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.lato(
                            color: Colors.grey[500],
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (actions != null) ...actions!,
                  const SizedBox(width: 8),
                  if (ref.watch(userRoleProvider).value == 'admin') ...[
                    const _NewOrdersBell(),
                    const SizedBox(width: 12),
                  ],
                  _buildHeaderIcon(
                    icon: Icons.logout,
                    tooltip: 'Log out',
                    color: Colors.redAccent,
                    onPressed: () async {
                      final sure = await confirmAction(
                        context,
                        title: 'Log out?',
                        message: 'You will need to sign in again next time.',
                        confirmLabel: 'Yes, log out',
                      );
                      if (!sure) return;
                      await ref.read(authServiceProvider).signOut();
                      if (context.mounted) context.go('/login');
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      body: body,
    );
  }
}

/// Shows how many orders are waiting and opens them.
class _NewOrdersBell extends ConsumerWidget {
  const _NewOrdersBell();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final waiting = (ref.watch(adminOrdersProvider).value ?? [])
        .where((order) => order.orderStatus == OrderStatus.pending)
        .length;
    return Badge.count(
      count: waiting,
      isLabelVisible: waiting > 0,
      child: _buildHeaderIcon(
        icon: Icons.notifications_none,
        tooltip: 'New orders',
        onPressed: () => context.go('/admin/orders'),
      ),
    );
  }
}

Widget _buildHeaderIcon({
  required IconData icon,
  required VoidCallback onPressed,
  required String tooltip,
  Color? color,
}) {
  return Container(
    decoration: BoxDecoration(
      color: Colors.white,
      shape: BoxShape.circle,
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.04),
          blurRadius: 8,
          offset: const Offset(0, 2),
        ),
      ],
    ),
    child: IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, color: color ?? Colors.black87, size: 20),
      padding: const EdgeInsets.all(8),
      constraints: const BoxConstraints(),
    ),
  );
}
