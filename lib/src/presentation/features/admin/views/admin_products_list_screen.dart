import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:ezer_fresh/src/core/providers/product_provider.dart';
import 'package:ezer_fresh/src/domain/models/product_model.dart';
import 'package:ezer_fresh/src/presentation/features/admin/widgets/admin_ui.dart';
import 'package:ezer_fresh/src/presentation/widgets/product_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Everything on sale, with the two everyday jobs (new price, edit) as buttons.
class AdminProductsListScreen extends ConsumerStatefulWidget {
  const AdminProductsListScreen({super.key});

  @override
  ConsumerState<AdminProductsListScreen> createState() =>
      _AdminProductsListScreenState();
}

class _AdminProductsListScreenState
    extends ConsumerState<AdminProductsListScreen> {
  String _query = '';
  String _category = 'all';

  static const _categories = {
    'all': 'All',
    '1': 'Vegetables',
    '2': 'Fruits',
    '3': 'Herbs',
    '4': 'Spices',
  };

  @override
  Widget build(BuildContext context) {
    return ref
        .watch(adminProductsProvider)
        .when(
          data: _buildList,
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, __) => AdminNotice.loadFailed(
            onRetry: () => ref.invalidate(adminProductsProvider),
          ),
        );
  }

  Widget _buildList(List<Product> products) {
    final query = _query.trim().toLowerCase();
    final shown =
        products
            .where(
              (product) =>
                  (_category == 'all' || product.categoryId == _category) &&
                  product.name.toLowerCase().contains(query),
            )
            .toList()
          ..sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
          itemCount: shown.length + 1,
          itemBuilder: (context, index) {
            if (index > 0) {
              final product = shown[index - 1];
              return Padding(
                key: ValueKey(product.id),
                padding: const EdgeInsets.only(bottom: 8),
                child: _ProductRow(product: product),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  onPressed: () => context.push('/admin/upload'),
                  style: adminPrimaryButton(),
                  icon: const Icon(Icons.add),
                  label: const Text('Add a new product'),
                ),
                const SizedBox(height: 12),
                AdminSearchField(
                  hint: 'Find a product',
                  onChanged: (value) => setState(() => _query = value),
                ),
                const SizedBox(height: 12),
                AdminChoiceBar<String>(
                  options: _categories,
                  counts: {
                    for (final id in _categories.keys)
                      id: id == 'all'
                          ? products.length
                          : products.where((p) => p.categoryId == id).length,
                  },
                  selected: _category,
                  onSelected: (id) => setState(() => _category = id),
                ),
                const SizedBox(height: 14),
                if (shown.isEmpty)
                  const AdminNotice(
                    icon: Icons.search_off,
                    title: 'No product found',
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ProductRow extends ConsumerWidget {
  final Product product;

  const _ProductRow({required this.product});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final details = Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            width: 64,
            height: 64,
            child: ProductImage(product.imageUrl),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                product.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '${formatUgx(product.price)} ${product.perUnit}',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: adminGreen,
                ),
              ),
            ],
          ),
        ),
      ],
    );
    final buttons = [
      OutlinedButton(
        onPressed: () => _changePrice(context, ref),
        style: adminSecondaryButton(),
        child: const Text('Change price'),
      ),
      const SizedBox(width: 8),
      OutlinedButton(
        onPressed: () => context.push(
          '/admin/products/${Uri.encodeComponent(product.id)}/edit',
        ),
        style: adminSecondaryButton(),
        child: const Text('Edit'),
      ),
      IconButton(
        tooltip: 'Remove ${product.name}',
        onPressed: () => _remove(context, ref),
        icon: const Icon(Icons.delete_outline, color: Color(0xFFC62828)),
      ),
    ];

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: adminPanel(),
      child: LayoutBuilder(
        builder: (context, constraints) => constraints.maxWidth >= 600
            ? Row(children: [Expanded(child: details), ...buttons])
            : Column(
                children: [
                  details,
                  const SizedBox(height: 10),
                  Row(
                    children: [Expanded(child: buttons[0]), ...buttons.skip(1)],
                  ),
                ],
              ),
      ),
    );
  }

  Future<void> _changePrice(BuildContext context, WidgetRef ref) async {
    final price = await showDialog<int>(
      context: context,
      builder: (_) => _PriceDialog(product: product),
    );
    if (price == null || price == product.price || !context.mounted) return;
    await _save(
      context,
      ref,
      (doc) => doc.update({
        'price': price,
        'updatedAt': FieldValue.serverTimestamp(),
      }),
      '${product.name} now costs ${formatUgx(price)}.',
    );
  }

  Future<void> _remove(BuildContext context, WidgetRef ref) async {
    final sure = await confirmAction(
      context,
      title: 'Remove ${product.name}?',
      message:
          'Customers will no longer see it. To sell it again you will have to add it as a new product.',
      confirmLabel: 'Yes, remove it',
      dangerous: true,
    );
    if (!sure || !context.mounted) return;
    await _save(
      context,
      ref,
      (doc) => doc.delete(),
      '${product.name} was removed.',
    );
  }

  Future<void> _save(
    BuildContext context,
    WidgetRef ref,
    Future<void> Function(DocumentReference<Map<String, dynamic>> doc) write,
    String message,
  ) async {
    // This row may be gone by the time the change is saved.
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      await write(
        FirebaseFirestore.instance.collection('products').doc(product.id),
      );
      await container.read(productRepositoryProvider).clearCache();
      container.invalidate(allProductsProvider);
      messenger.showSnackBar(SnackBar(content: Text(message)));
    } catch (error) {
      debugPrint('Product change failed: $error');
      messenger.showSnackBar(
        const SnackBar(
          content: Text('That did not save. Check your internet and try again.'),
        ),
      );
    }
  }
}

class _PriceDialog extends StatefulWidget {
  final Product product;

  const _PriceDialog({required this.product});

  @override
  State<_PriceDialog> createState() => _PriceDialogState();
}

class _PriceDialogState extends State<_PriceDialog> {
  final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final price = int.tryParse(_controller.text);
    if (price == null || price <= 0) {
      setState(() => _error = 'Type the new price, for example 5000');
      return;
    }
    Navigator.pop(context, price);
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    return AlertDialog(
      title: Text('New price for ${product.name}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'It costs ${formatUgx(product.price)} ${product.perUnit} now.',
            style: const TextStyle(fontSize: 15),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onSubmitted: (_) => _submit(),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            decoration: InputDecoration(
              labelText: 'New price',
              prefixText: 'UGX ',
              errorText: _error,
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('No, go back'),
        ),
        FilledButton(
          onPressed: _submit,
          style: FilledButton.styleFrom(backgroundColor: adminGreen),
          child: const Text('Save price'),
        ),
      ],
    );
  }
}
