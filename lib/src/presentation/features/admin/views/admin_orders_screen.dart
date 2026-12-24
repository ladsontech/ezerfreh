import 'package:ezer_fresh/src/core/providers/order_provider.dart';
import 'package:ezer_fresh/src/core/providers/user_provider.dart';
import 'package:ezer_fresh/src/data/services/order_service.dart';
import 'package:ezer_fresh/src/domain/models/order_model.dart';
import 'package:ezer_fresh/src/domain/models/order_status.dart';
import 'package:ezer_fresh/src/presentation/features/admin/widgets/admin_ui.dart';
import 'package:ezer_fresh/src/presentation/widgets/order/order_detail_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

enum _Tab {
  toDo('To do'),
  delivering('With rider'),
  delivered('Delivered'),
  cancelled('Cancelled');

  final String label;
  const _Tab(this.label);

  static _Tab of(OrderModel order) {
    final status = order.orderStatus;
    if (status == OrderStatus.completed) return delivered;
    if (status == OrderStatus.cancelled) return cancelled;
    return status.isDeliveryPhase ? delivering : toDo;
  }
}

/// All orders. Each one shows a single button for the next thing to do;
/// everything unusual is under "More options".
class AdminOrdersScreen extends ConsumerStatefulWidget {
  const AdminOrdersScreen({super.key});

  @override
  ConsumerState<AdminOrdersScreen> createState() => _AdminOrdersScreenState();
}

class _AdminOrdersScreenState extends ConsumerState<AdminOrdersScreen> {
  _Tab _tab = _Tab.toDo;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final ordersAsync = ref.watch(adminOrdersProvider);
    final people = ref.watch(allUsersProvider).value ?? [];

    return ordersAsync.when(
      data: (orders) => _buildOrders(orders, people),
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, __) => AdminNotice.loadFailed(
        onRetry: () => ref.invalidate(adminOrdersProvider),
      ),
    );
  }

  Widget _buildOrders(List<OrderModel> orders, List<AppUser> people) {
    final riders = people.where((user) => user.role == 'rider').toList();
    final names = {for (final person in people) person.id: person.name};
    final query = _query.trim().toLowerCase();
    // A search looks through every order, so nobody has to guess the tab.
    final shown = query.isEmpty
        ? orders.where((order) => _Tab.of(order) == _tab).toList()
        : orders
              .where(
                (order) =>
                    order.displayName.toLowerCase().contains(query) ||
                    (order.customerPhone ?? '').contains(query) ||
                    order.shortId.toLowerCase().contains(query),
              )
              .toList();
    // Oldest first when there is work to do: that customer waited longest.
    final list = query.isEmpty && _tab == _Tab.toDo
        ? shown.reversed.toList()
        : shown;

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 900 ? 2 : 1;
        return RefreshIndicator(
          onRefresh: () async => ref.invalidate(adminOrdersProvider),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1120),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                children: [
                  AdminSearchField(
                    hint: 'Find an order by name or phone',
                    onChanged: (value) => setState(() => _query = value),
                  ),
                  const SizedBox(height: 12),
                  if (query.isEmpty) ...[
                    AdminChoiceBar<_Tab>(
                      options: {for (final tab in _Tab.values) tab: tab.label},
                      counts: {
                        for (final tab in _Tab.values)
                          tab: orders.where((o) => _Tab.of(o) == tab).length,
                      },
                      selected: _tab,
                      onSelected: (tab) => setState(() => _tab = tab),
                    ),
                    const SizedBox(height: 14),
                  ],
                  if (list.isEmpty) _emptyNotice(query),
                  for (var i = 0; i < list.length; i += columns)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var j = i; j < i + columns; j++) ...[
                          if (j > i) const SizedBox(width: 12),
                          Expanded(
                            child: j < list.length
                                ? _buildCard(list[j], riders, names)
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ],
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildCard(
    OrderModel order,
    List<AppUser> riders,
    Map<String, String> names,
  ) {
    final riderId = order.riderId;
    final riderName = riderId == null ? null : names[riderId] ?? 'a rider';
    return Padding(
      key: ValueKey(order.id),
      padding: const EdgeInsets.only(bottom: 12),
      child: OrderDetailCard(
        order: order,
        simple: true,
        // The items are the packing list while there is packing to do.
        itemsExpandedByDefault: _Tab.of(order) == _Tab.toDo,
        assignedRiderLabel: riderName,
        footer: _OrderActions(
          order: order,
          riders: riders,
          riderName: riderName,
        ),
      ),
    );
  }

  Widget _emptyNotice(String query) {
    if (query.isNotEmpty) {
      return const AdminNotice(
        icon: Icons.search_off,
        title: 'No order found',
        message: 'Check the spelling, or try the phone number.',
      );
    }
    return switch (_tab) {
      _Tab.toDo => const AdminNotice(
        icon: Icons.check_circle_outline,
        title: 'All done!',
        message: 'New orders will appear here by themselves.',
      ),
      _Tab.delivering => const AdminNotice(
        icon: Icons.delivery_dining_outlined,
        title: 'No order is with a rider now',
      ),
      _Tab.delivered => const AdminNotice(
        icon: Icons.inventory_2_outlined,
        title: 'No delivered orders yet',
      ),
      _Tab.cancelled => const AdminNotice(
        icon: Icons.thumb_up_outlined,
        title: 'No cancelled orders',
      ),
    };
  }
}

enum _More { chooseRider, back, delivered, cancel }

class _OrderActions extends ConsumerStatefulWidget {
  final OrderModel order;
  final List<AppUser> riders;
  final String? riderName;

  const _OrderActions({
    required this.order,
    required this.riders,
    required this.riderName,
  });

  @override
  ConsumerState<_OrderActions> createState() => _OrderActionsState();
}

class _OrderActionsState extends ConsumerState<_OrderActions> {
  bool _saving = false;

  @override
  Widget build(BuildContext context) {
    final status = widget.order.orderStatus;
    final (hint, icon, label, action) = switch (status) {
      OrderStatus.pending => (
        'New order. Tap when you begin packing it.',
        Icons.inventory_2_outlined,
        'Start packing',
        () => _setStatus(OrderStatus.processing, 'Now packing this order.'),
      ),
      OrderStatus.processing => (
        'Put all the items in a bag, then tap below.',
        Icons.check,
        'Packing is finished',
        () => _setStatus(
          OrderStatus.readyForPickup,
          'Packed. Your riders have been told.',
        ),
      ),
      OrderStatus.readyForPickup => (
        'Packed. Choose who delivers it, or wait for a rider to take it.',
        Icons.delivery_dining,
        'Choose a rider',
        _chooseRider,
      ),
      OrderStatus.completed => (
        'Delivered. Nothing left to do.',
        null,
        '',
        null,
      ),
      OrderStatus.cancelled => ('This order was cancelled.', null, '', null),
      _ => (
        'The rider updates this order. It moves to Delivered by itself.',
        null,
        '',
        null,
      ),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(hint, style: const TextStyle(fontSize: 14, color: Colors.black87)),
        if (action != null) ...[
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: _saving ? null : action,
            style: adminPrimaryButton(),
            icon: Icon(icon, size: 20),
            label: Text(_saving ? 'Saving...' : label),
          ),
        ],
        if (status.isActive)
          Align(
            alignment: Alignment.centerRight,
            child: PopupMenuButton<_More>(
              enabled: !_saving,
              tooltip: 'More options for this order',
              onSelected: _runMore,
              itemBuilder: (_) => [
                if (status.isDeliveryPhase) ...[
                  _menuItem(
                    _More.chooseRider,
                    Icons.swap_horiz,
                    'Change the rider',
                  ),
                  _menuItem(
                    _More.delivered,
                    Icons.check_circle_outline,
                    'Mark as delivered',
                  ),
                ],
                if (status == OrderStatus.processing ||
                    status == OrderStatus.readyForPickup)
                  _menuItem(_More.back, Icons.undo, 'Go back one step'),
                _menuItem(
                  _More.cancel,
                  Icons.cancel_outlined,
                  'Cancel this order',
                ),
              ],
              child: const Padding(
                padding: EdgeInsets.fromLTRB(12, 14, 4, 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        'More options',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Colors.black54,
                        ),
                      ),
                    ),
                    Icon(Icons.arrow_drop_down, color: Colors.black54),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  PopupMenuItem<_More> _menuItem(_More value, IconData icon, String label) {
    return PopupMenuItem(
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 20),
          const SizedBox(width: 12),
          Flexible(child: Text(label)),
        ],
      ),
    );
  }

  Future<void> _runMore(_More choice) async {
    final order = widget.order;
    switch (choice) {
      case _More.chooseRider:
        await _chooseRider();
      case _More.back:
        await _setStatus(
          order.orderStatus == OrderStatus.readyForPickup
              ? OrderStatus.processing
              : OrderStatus.pending,
          'Moved back one step.',
        );
      case _More.delivered:
        final sure = await confirmAction(
          context,
          title: 'Has the customer received it?',
          message:
              'The rider normally does this. Continue only if ${order.displayName} has the order.',
          confirmLabel: 'Yes, delivered',
        );
        if (sure) {
          await _setStatus(OrderStatus.completed, 'Marked as delivered.');
        }
      case _More.cancel:
        final sure = await confirmAction(
          context,
          title: 'Cancel this order?',
          message: order.isPaid
              ? '${order.displayName} already paid ${formatUgx(order.totalAmount)}. Cancelling does not send the money back. You must refund them yourself from MarzPay.'
              : '${order.displayName} will be told that the order was cancelled.',
          confirmLabel: 'Yes, cancel it',
          dangerous: true,
        );
        if (sure) await _setStatus(OrderStatus.cancelled, 'Order cancelled.');
    }
  }

  Future<void> _chooseRider() async {
    final rider = await showModalBottomSheet<AppUser>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _RiderSheet(
        riders: widget.riders,
        currentRiderId: widget.order.riderId,
      ),
    );
    if (rider == null) return;
    final status = widget.order.orderStatus;
    await _save(
      // Someone who already set off keeps their place; the new rider takes over.
      status.isDeliveryPhase ? status : OrderStatus.assigned,
      'Given to ${rider.name}. They have been told.',
      riderId: rider.id,
    );
  }

  Future<void> _setStatus(OrderStatus status, String message) =>
      _save(status, message);

  Future<void> _save(
    OrderStatus status,
    String message, {
    String? riderId,
  }) async {
    if (!mounted) return;
    // The card can leave this tab as soon as it is saved.
    final messenger = ScaffoldMessenger.of(context);
    void show(String text) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));

    setState(() => _saving = true);
    try {
      await ref
          .read(orderServiceProvider)
          .updateStatus(widget.order.id, status, riderId: riderId);
      show(message);
    } catch (error) {
      debugPrint('Order update failed: $error');
      show('That did not save. Check your internet and try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

class _RiderSheet extends StatelessWidget {
  final List<AppUser> riders;
  final String? currentRiderId;

  const _RiderSheet({required this.riders, required this.currentRiderId});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Who will deliver it?',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 12),
            if (riders.isEmpty) ...[
              const Text(
                'You have no riders yet. Ask your rider to sign up in the app. Then open People, tap their name and choose "Rider".',
                style: TextStyle(fontSize: 15),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () {
                  Navigator.pop(context);
                  context.go('/admin/users');
                },
                style: adminPrimaryButton(),
                child: const Text('Open People'),
              ),
            ],
            for (final rider in riders)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(vertical: 4),
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFE8F5E9),
                  child: Icon(Icons.delivery_dining, color: adminGreen),
                ),
                title: Text(
                  rider.name,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                subtitle: rider.phone.isEmpty ? null : Text(rider.phone),
                trailing: rider.id == currentRiderId
                    ? const Text('Has it now')
                    : const Icon(Icons.chevron_right),
                enabled: rider.id != currentRiderId,
                onTap: () => Navigator.pop(context, rider),
              ),
          ],
        ),
      ),
    );
  }
}
