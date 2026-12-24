import 'package:ezer_fresh/src/core/providers/order_provider.dart';
import 'package:ezer_fresh/src/core/providers/user_provider.dart';
import 'package:ezer_fresh/src/domain/models/order_model.dart';
import 'package:ezer_fresh/src/domain/models/order_status.dart';
import 'package:ezer_fresh/src/presentation/features/admin/views/admin_users_screen.dart';
import 'package:ezer_fresh/src/presentation/features/admin/widgets/admin_ui.dart';
import 'package:ezer_fresh/src/presentation/widgets/order/order_status_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// The manager's home: what needs doing now, how today is going, and the
/// latest orders and sign-ups.
class AdminOverviewTab extends ConsumerWidget {
  const AdminOverviewTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ordersAsync = ref.watch(adminOrdersProvider);
    final usersAsync = ref.watch(allUsersProvider);
    void retry() {
      ref.invalidate(adminOrdersProvider);
      ref.invalidate(allUsersProvider);
    }

    final orders = ordersAsync.value;
    final users = usersAsync.value;
    if (ordersAsync.hasError || usersAsync.hasError) {
      return AdminNotice.loadFailed(onRetry: retry);
    }
    if (orders == null || users == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final weekAgo = today.subtract(const Duration(days: 6));
    final ordersToday = orders.where((o) => !o.createdAt.isBefore(today));
    double moneySince(DateTime start) => orders
        .where((o) => !o.createdAt.isBefore(start) && countsAsMoneyReceived(o))
        .fold(0, (sum, order) => sum + order.totalAmount);

    final recentOrders = _Section(
      title: 'Latest orders',
      onSeeAll: () => context.go('/admin/orders'),
      emptyMessage: 'No orders yet. They will appear here by themselves.',
      children: [for (final order in orders.take(5)) _OrderRow(order: order)],
    );
    final recentUsers = _Section(
      title: 'New sign-ups',
      onSeeAll: () => context.go('/admin/users'),
      emptyMessage: 'Nobody has signed up yet.',
      children: [for (final user in users.take(5)) UserRow(user: user)],
    );

    return RefreshIndicator(
      color: adminGreen,
      onRefresh: () async => retry(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1120),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= 900;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _ToDoPanel(orders: orders),
                      const SizedBox(height: 14),
                      _FactGrid(
                        columns: wide ? 4 : 2,
                        children: [
                          _Fact(
                            label: 'Orders today',
                            value: '${ordersToday.length}',
                          ),
                          _Fact(
                            label: 'Money today',
                            value: formatUgx(moneySince(today)),
                          ),
                          _Fact(
                            label: 'Money, last 7 days',
                            value: formatUgx(moneySince(weekAgo)),
                          ),
                          _Fact(
                            label: 'New people this week',
                            value:
                                '${users.where((u) => u.isNewThisWeek).length}',
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          OutlinedButton.icon(
                            onPressed: () => context.push('/admin/upload'),
                            style: adminSecondaryButton(),
                            icon: const Icon(Icons.add),
                            label: const Text('Add a product'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => context.go('/admin/products'),
                            style: adminSecondaryButton(),
                            icon: const Icon(Icons.sell_outlined),
                            label: const Text('Change a price'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => _showHelp(context),
                            style: adminSecondaryButton(),
                            icon: const Icon(Icons.help_outline),
                            label: const Text('How it works'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                      if (wide)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: recentOrders),
                            const SizedBox(width: 20),
                            Expanded(child: recentUsers),
                          ],
                        )
                      else ...[
                        recentOrders,
                        const SizedBox(height: 24),
                        recentUsers,
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

void _showHelp(BuildContext context) {
  const steps = [
    (
      'A customer orders and pays',
      'You get a notification, and the order appears under Orders.',
    ),
    (
      'You pack it',
      'Tap "Start packing". When the bag is ready, tap "Packing is finished".',
    ),
    (
      'You choose a rider',
      'Tap "Choose a rider". A rider can also take the order from their own phone.',
    ),
    (
      'The rider delivers it',
      'The rider marks it delivered. You have nothing more to do.',
    ),
  ];
  showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('How an order works'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (index, (title, text)) in steps.indexed)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  backgroundColor: adminGreen,
                  foregroundColor: Colors.white,
                  child: Text('${index + 1}'),
                ),
                title: Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                subtitle: Text(text),
              ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          style: FilledButton.styleFrom(backgroundColor: adminGreen),
          child: const Text('I understand'),
        ),
      ],
    ),
  );
}

/// Says in one sentence what is waiting for the manager.
class _ToDoPanel extends StatelessWidget {
  final List<OrderModel> orders;

  const _ToDoPanel({required this.orders});

  @override
  Widget build(BuildContext context) {
    int count(OrderStatus status) =>
        orders.where((order) => order.orderStatus == status).length;
    String some(int n) => n == 1 ? '1 order' : '$n orders';

    final newOrders = count(OrderStatus.pending);
    final packing = count(OrderStatus.processing);
    final packed = count(OrderStatus.readyForPickup);
    final tasks = [
      if (newOrders > 0)
        (Icons.notifications_active, '${some(newOrders)} to pack'),
      if (packing > 0)
        (Icons.inventory_2_outlined, '${some(packing)} being packed'),
      if (packed > 0) (Icons.delivery_dining, '${some(packed)} waiting for a rider'),
    ];
    final busy = tasks.isNotEmpty;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: busy ? const Color(0xFFFFF6E5) : const Color(0xFFE8F5E9),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: busy ? const Color(0xFFFFD591) : const Color(0xFFC8E6C9),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            busy ? 'What needs you now' : 'All done!',
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 8),
          if (!busy)
            const Text(
              'No order is waiting. We will tell you when a new one comes in.',
              style: TextStyle(fontSize: 15),
            ),
          for (final (icon, text) in tasks)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Icon(icon, size: 22, color: const Color(0xFFB45309)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      text,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (busy) ...[
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => context.go('/admin/orders'),
              style: adminPrimaryButton(),
              child: const Text('Open these orders'),
            ),
          ],
        ],
      ),
    );
  }
}

class _FactGrid extends StatelessWidget {
  final int columns;
  final List<Widget> children;

  const _FactGrid({required this.columns, required this.children});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < children.length; i += columns) ...[
          if (i > 0) const SizedBox(height: 10),
          Row(
            children: [
              for (var j = i; j < i + columns; j++) ...[
                if (j > i) const SizedBox(width: 10),
                Expanded(child: children[j]),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

class _Fact extends StatelessWidget {
  final String label;
  final String value;

  const _Fact({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: adminPanel(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, color: Colors.black54),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final String emptyMessage;
  final VoidCallback onSeeAll;
  final List<Widget> children;

  const _Section({
    required this.title,
    required this.emptyMessage,
    required this.onSeeAll,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            TextButton(
              onPressed: onSeeAll,
              style: TextButton.styleFrom(foregroundColor: adminGreen),
              child: const Text('See all', style: TextStyle(fontSize: 14)),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (children.isEmpty)
          Container(
            padding: const EdgeInsets.all(20),
            decoration: adminPanel(),
            child: Text(emptyMessage, textAlign: TextAlign.center),
          ),
        for (final child in children)
          Padding(padding: const EdgeInsets.only(bottom: 8), child: child),
      ],
    );
  }
}

class _OrderRow extends StatelessWidget {
  final OrderModel order;

  const _OrderRow({required this.order});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFFE3E9E3)),
      ),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: () => context.go('/admin/orders'),
        title: Text(
          order.displayName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
        ),
        subtitle: Text(
          '${friendlyDate(order.createdAt)}\n${formatUgx(order.totalAmount)}',
        ),
        trailing: OrderStatusBadge(status: order.orderStatus, simple: true),
      ),
    );
  }
}
