import 'package:ezer_fresh/src/core/providers/order_provider.dart';
import 'package:ezer_fresh/src/core/providers/product_provider.dart';
import 'package:ezer_fresh/src/core/providers/user_provider.dart';
import 'package:ezer_fresh/src/domain/models/order_model.dart';
import 'package:ezer_fresh/src/domain/models/order_status.dart';
import 'package:ezer_fresh/src/presentation/features/admin/views/admin_users_screen.dart';
import 'package:ezer_fresh/src/presentation/widgets/order/order_status_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

class AdminOverviewTab extends ConsumerWidget {
  const AdminOverviewTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final productsAsync = ref.watch(adminProductsProvider);
    final ordersAsync = ref.watch(adminOrdersProvider);
    final usersAsync = ref.watch(allUsersProvider);

    final orders = ordersAsync.asData?.value ?? [];
    final users = usersAsync.asData?.value ?? [];

    final pendingOrders = orders
        .where((o) => o.orderStatus == OrderStatus.pending)
        .length;
    final activeOrders = orders.where((o) => o.orderStatus.isActive).length;
    final deliveryOrders = orders
        .where((o) => o.orderStatus.isDeliveryPhase)
        .length;
    // Money actually received: paid online, or older unpaid orders once
    // delivered. Cancelled orders and test payments don't count.
    final revenue = orders
        .where(
          (o) =>
              o.orderStatus != OrderStatus.cancelled &&
              (o.isPaid ||
                  (o.paymentStatus == null &&
                      o.orderStatus == OrderStatus.completed)),
        )
        .fold<double>(0, (sum, order) => sum + order.totalAmount);
    final customers = users.where((u) => u.role == 'customer').length;
    final newThisWeek = users.where((u) => u.isNewThisWeek).length;

    final loadingOrders = ordersAsync.isLoading && ordersAsync.asData == null;
    final loadingUsers = usersAsync.isLoading && usersAsync.asData == null;
    final hasErrors =
        productsAsync.hasError || ordersAsync.hasError || usersAsync.hasError;

    return RefreshIndicator(
      color: const Color(0xFF2E7D32),
      onRefresh: () async {
        ref.invalidate(adminProductsProvider);
        ref.invalidate(adminOrdersProvider);
        ref.invalidate(allUsersProvider);
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1120),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (hasErrors) ...[
                    _SyncWarning(
                      productsFailed: productsAsync.hasError,
                      ordersFailed: ordersAsync.hasError,
                      usersFailed: usersAsync.hasError,
                    ),
                    const SizedBox(height: 12),
                  ],
                  _ResponsiveGrid(
                    children: [
                      _StatTile(
                        data: _StatData(
                          label: 'New orders',
                          value: _countValue(loadingOrders, pendingOrders),
                          detail: 'Waiting to be processed',
                          icon: Icons.notifications_active_outlined,
                          color: const Color(0xFFE67E22),
                          onTap: () => context.go('/admin/orders'),
                        ),
                      ),
                      _StatTile(
                        data: _StatData(
                          label: 'Active orders',
                          value: _countValue(loadingOrders, activeOrders),
                          detail: '$deliveryOrders with riders',
                          icon: Icons.local_shipping_outlined,
                          color: const Color(0xFF0984E3),
                          onTap: () => context.go('/admin/orders'),
                        ),
                      ),
                      _StatTile(
                        data: _StatData(
                          label: 'Revenue',
                          value: _moneyValue(loadingOrders, revenue),
                          detail: 'Money received',
                          icon: Icons.payments_outlined,
                          color: const Color(0xFF2E7D32),
                          onTap: () => context.go('/admin/orders'),
                        ),
                      ),
                      _StatTile(
                        data: _StatData(
                          label: 'Customers',
                          value: _countValue(loadingUsers, customers),
                          detail: '$newThisWeek new this week',
                          icon: Icons.people_outline,
                          color: const Color(0xFF6C5CE7),
                          onTap: () => context.go('/admin/users'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final recentOrders = _RecentPanel(
                        title: 'Recent orders',
                        emptyMessage: 'No orders yet.',
                        loading: loadingOrders,
                        onViewAll: () => context.go('/admin/orders'),
                        rows: [
                          for (final order in orders.take(6))
                            _RecentOrderRow(order: order),
                        ],
                      );
                      final recentUsers = _RecentPanel(
                        title: 'Recent sign-ups',
                        emptyMessage: 'No sign-ups yet.',
                        loading: loadingUsers,
                        onViewAll: () => context.go('/admin/users'),
                        rows: [
                          for (final user in users.take(6))
                            Padding(
                              padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
                              child: UserRow(user: user),
                            ),
                        ],
                      );

                      if (constraints.maxWidth < 900) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            recentOrders,
                            const SizedBox(height: 22),
                            recentUsers,
                          ],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 6, child: recentOrders),
                          const SizedBox(width: 20),
                          Expanded(flex: 5, child: recentUsers),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _countValue(bool loading, int value) => loading ? '...' : '$value';

  String _moneyValue(bool loading, double value) {
    if (loading) return '...';
    return 'UGX ${NumberFormat.compact().format(value)}';
  }
}

class _SyncWarning extends StatelessWidget {
  final bool productsFailed;
  final bool ordersFailed;
  final bool usersFailed;

  const _SyncWarning({
    required this.productsFailed,
    required this.ordersFailed,
    required this.usersFailed,
  });

  @override
  Widget build(BuildContext context) {
    final failed = [
      if (productsFailed) 'products',
      if (ordersFailed) 'orders',
      if (usersFailed) 'users',
    ].join(', ');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF8EB),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFFFDFAC)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.cloud_off_outlined,
            color: Color(0xFFC77700),
            size: 18,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Some live data could not sync: $failed.',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xFF7A4B00),
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;

  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        color: Colors.grey.shade800,
        fontSize: 15,
        fontWeight: FontWeight.w900,
      ),
    );
  }
}

class _ResponsiveGrid extends StatelessWidget {
  final List<Widget> children;

  const _ResponsiveGrid({required this.children});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 920 ? 4 : 2;
        const spacing = 12.0;
        final width =
            (constraints.maxWidth - (columns - 1) * spacing) / columns;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: children
              .map((child) => SizedBox(width: width, child: child))
              .toList(),
        );
      },
    );
  }
}

class _StatTile extends StatelessWidget {
  final _StatData data;

  const _StatTile({required this.data});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: data.onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        constraints: const BoxConstraints(minHeight: 112),
        padding: const EdgeInsets.all(14),
        decoration: _panelDecoration(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: data.color.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(data.icon, size: 19, color: data.color),
                ),
                const Spacer(),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              data.value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.grey.shade900,
                fontSize: 22,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              data.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.grey.shade700,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              data.detail,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: Colors.grey.shade500, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}

class _RecentPanel extends StatelessWidget {
  final String title;
  final String emptyMessage;
  final bool loading;
  final VoidCallback onViewAll;
  final List<Widget> rows;

  const _RecentPanel({
    required this.title,
    required this.emptyMessage,
    required this.loading,
    required this.onViewAll,
    required this.rows,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: _SectionTitle(title)),
            TextButton(
              onPressed: onViewAll,
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF2E7D32),
              ),
              child: const Text('View all'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          decoration: _panelDecoration(),
          clipBehavior: Clip.antiAlias,
          child: loading || rows.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(26),
                  child: Center(
                    child: loading
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(
                            emptyMessage,
                            style: const TextStyle(
                              color: Colors.grey,
                              fontSize: 13,
                            ),
                          ),
                  ),
                )
              : Column(
                  children: [
                    for (final (index, row) in rows.indexed) ...[
                      if (index > 0)
                        Divider(height: 1, color: Colors.grey.shade100),
                      row,
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}

class _RecentOrderRow extends StatelessWidget {
  final OrderModel order;

  const _RecentOrderRow({required this.order});

  @override
  Widget build(BuildContext context) {
    final status = order.orderStatus;

    return Padding(
      padding: const EdgeInsets.all(14),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 400;
          final titleBlock = Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: status.color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(status.icon, color: status.color, size: 19),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      order.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.grey.shade800,
                        fontWeight: FontWeight.w900,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${order.shortId} · ${order.totalItems} items · ${DateFormat.MMMd().add_jm().format(order.createdAt)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.grey.shade500,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (order.hasContactInfo) ...[
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Icon(
                            Icons.phone_outlined,
                            size: 11,
                            color: Colors.grey.shade500,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            order.customerPhone!,
                            style: TextStyle(
                              color: Colors.grey.shade600,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          );

          final amountBlock = Column(
            crossAxisAlignment: compact
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.end,
            children: [
              Text(
                'UGX ${NumberFormat('#,##0').format(order.totalAmount)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.grey.shade900,
                  fontWeight: FontWeight.w900,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 5),
              OrderStatusBadge(status: status, compact: true),
            ],
          );

          if (compact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [titleBlock, const SizedBox(height: 10), amountBlock],
            );
          }

          return Row(
            children: [
              Expanded(child: titleBlock),
              const SizedBox(width: 16),
              Flexible(child: amountBlock),
            ],
          );
        },
      ),
    );
  }
}

class _StatData {
  final String label;
  final String value;
  final String detail;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _StatData({
    required this.label,
    required this.value,
    required this.detail,
    required this.icon,
    required this.color,
    required this.onTap,
  });
}

BoxDecoration _panelDecoration({Color? borderColor}) {
  return BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(8),
    border: Border.all(color: borderColor ?? const Color(0xFFE8ECE8)),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withValues(alpha: 0.025),
        blurRadius: 10,
        offset: const Offset(0, 3),
      ),
    ],
  );
}
