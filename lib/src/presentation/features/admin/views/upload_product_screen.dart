import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:ezer_fresh/src/core/providers/product_provider.dart';
import 'package:ezer_fresh/src/domain/models/product_model.dart';
import 'package:ezer_fresh/src/presentation/features/admin/widgets/admin_ui.dart';
import 'package:ezer_fresh/src/presentation/widgets/product_image.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

/// Adds a product, or edits one when [productToEdit] or [productId] is given.
class UploadProductScreen extends ConsumerStatefulWidget {
  final Product? productToEdit;
  final String? productId;

  const UploadProductScreen({super.key, this.productToEdit, this.productId});

  @override
  ConsumerState<UploadProductScreen> createState() =>
      _UploadProductScreenState();
}

class _UploadProductScreenState extends ConsumerState<UploadProductScreen> {
  static const _categories = {
    '1': 'Vegetables',
    '2': 'Fruits',
    '3': 'Herbs',
    '4': 'Spices',
  };
  static const _commonUnits = ['kg', 'piece', 'bundle', 'packet'];

  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _priceController = TextEditingController();
  final _unitController = TextEditingController(text: 'kg');

  String? _categoryId;
  XFile? _newPhoto;
  Uint8List? _newPhotoBytes;
  String _currentPhotoUrl = '';
  String? _editingId;

  bool _saving = false;
  bool _photoMissing = false;
  bool _categoryMissing = false;

  bool get _isEditing => _editingId != null || widget.productId != null;

  @override
  void initState() {
    super.initState();
    if (widget.productToEdit case final product?) _fillForm(product);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    _priceController.dispose();
    _unitController.dispose();
    super.dispose();
  }

  void _fillForm(Product product) {
    if (_editingId == product.id) return;
    _editingId = product.id;
    _nameController.text = product.name;
    _descriptionController.text = product.description;
    _priceController.text = product.price.toStringAsFixed(0);
    // Stored as "/ kg"; people only need to see "kg".
    _unitController.text = product.unit.replaceFirst(RegExp(r'^\s*/\s*'), '');
    _categoryId = product.categoryId;
    _currentPhotoUrl = product.imageUrl.trim();
  }

  Future<void> _pickPhoto() async {
    final photo = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      // Phone photos are several MB. This is plenty for the product page.
      maxWidth: 1000,
      maxHeight: 1000,
      imageQuality: 80,
    );
    if (photo == null) return;
    final bytes = await photo.readAsBytes();
    if (!mounted) return;
    setState(() {
      _newPhoto = photo;
      _newPhotoBytes = bytes;
      _photoMissing = false;
    });
  }

  Future<String> _uploadPhoto(XFile photo, Uint8List bytes) async {
    final name = photo.name;
    final extension = name.contains('.')
        ? name.split('.').last.toLowerCase()
        : 'jpg';
    final contentType = switch (extension) {
      'png' => 'image/png',
      'gif' => 'image/gif',
      'webp' => 'image/webp',
      'bmp' => 'image/bmp',
      _ => 'image/jpeg',
    };
    final file = FirebaseStorage.instance
        .ref()
        .child('product_images')
        .child('${DateTime.now().millisecondsSinceEpoch}.$extension');
    await file.putData(
      bytes,
      SettableMetadata(
        contentType: contentType,
        cacheControl: 'public, max-age=31536000',
      ),
    );
    return file.getDownloadURL();
  }

  Future<void> _save() async {
    final fieldsOk = _formKey.currentState!.validate();
    setState(() {
      _photoMissing = _newPhoto == null && _currentPhotoUrl.isEmpty;
      _categoryMissing = _categoryId == null;
    });
    if (!fieldsOk || _photoMissing || _categoryMissing) {
      showAdminMessage(context, 'Please fill in the parts marked in red.');
      return;
    }

    setState(() => _saving = true);
    try {
      final photo = _newPhoto;
      final imageUrl = photo == null
          ? _currentPhotoUrl
          : await _uploadPhoto(photo, _newPhotoBytes!);
      final name = _nameController.text.trim();
      final description = _descriptionController.text.trim();
      final data = {
        'name': name,
        'description': description.isEmpty
            ? 'Fresh $name from Ezer Fresh.'
            : description,
        'price': int.parse(_priceController.text),
        'unit': '/ ${_unitController.text.trim()}',
        'imageUrl': imageUrl,
        'categoryId': _categoryId,
        'categoryName': _categories[_categoryId] ?? 'Produce',
        'updatedAt': FieldValue.serverTimestamp(),
      };

      final products = FirebaseFirestore.instance.collection('products');
      if (_editingId case final id?) {
        await products.doc(id).update(data);
      } else {
        await products.add({
          ...data,
          'createdAt': FieldValue.serverTimestamp(),
        });
      }
      await ref.read(productRepositoryProvider).clearCache();
      ref.invalidate(allProductsProvider);

      if (!mounted) return;
      showAdminMessage(
        context,
        _isEditing ? '$name was saved.' : '$name is now in the shop.',
      );
      _close();
    } catch (error) {
      debugPrint('Saving product failed: $error');
      if (!mounted) return;
      setState(() => _saving = false);
      showAdminMessage(
        context,
        'That did not save. Check your internet and try again. Nothing you typed is lost.',
      );
    }
  }

  void _close() {
    if (Navigator.of(context).canPop()) {
      Navigator.pop(context);
    } else {
      context.go('/admin/products');
    }
  }

  @override
  Widget build(BuildContext context) {
    final productId = widget.productId;
    if (widget.productToEdit == null && productId != null) {
      return ref
          .watch(productByIdProvider(productId))
          .when(
            data: (product) {
              if (product == null) {
                return _scaffold(
                  const AdminNotice(
                    icon: Icons.search_off,
                    title: 'This product was removed',
                  ),
                );
              }
              _fillForm(product);
              return _scaffold(_buildForm());
            },
            loading: () =>
                _scaffold(const Center(child: CircularProgressIndicator())),
            error: (_, __) => _scaffold(
              AdminNotice.loadFailed(
                onRetry: () => ref.invalidate(productByIdProvider(productId)),
              ),
            ),
          );
    }
    return _scaffold(_buildForm());
  }

  Widget _scaffold(Widget body) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAF8),
      appBar: AppBar(
        leading: BackButton(onPressed: _close),
        title: Text(_isEditing ? 'Edit product' : 'Add a new product'),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
      ),
      body: body,
    );
  }

  Widget _buildForm() {
    return Form(
      key: _formKey,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _label('1. Photo'),
                _buildPhoto(),
                _error(_photoMissing ? 'Add a photo of the product' : null),
                _label('2. Name'),
                TextFormField(
                  controller: _nameController,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: _decoration('For example: Tomatoes'),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Type the name of the product'
                      : null,
                ),
                _label('3. Which group is it in?'),
                AdminChoiceBar<String>(
                  options: _categories,
                  selected: _categoryId ?? '',
                  onSelected: (id) => setState(() {
                    _categoryId = id;
                    _categoryMissing = false;
                  }),
                ),
                _error(_categoryMissing ? 'Choose one group' : null),
                _label('4. Price in UGX'),
                TextFormField(
                  controller: _priceController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: _decoration('For example: 5000'),
                  validator: (value) => (int.tryParse(value ?? '') ?? 0) <= 0
                      ? 'Type the price, for example 5000'
                      : null,
                ),
                _label('5. The price is for one...'),
                AdminChoiceBar<String>(
                  options: {for (final unit in _commonUnits) unit: unit},
                  selected: _unitController.text.trim().toLowerCase(),
                  onSelected: (unit) =>
                      setState(() => _unitController.text = unit),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _unitController,
                  onChanged: (_) => setState(() {}),
                  decoration: _decoration('Or type your own, like 500g'),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Choose or type what the price is for'
                      : null,
                ),
                _label('6. Description (you can skip this)'),
                TextFormField(
                  controller: _descriptionController,
                  minLines: 2,
                  maxLines: 4,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: _decoration('Tell customers about it'),
                ),
                const SizedBox(height: 28),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  style: adminPrimaryButton(),
                  child: Text(
                    _saving
                        ? 'Saving, please wait...'
                        : _isEditing
                        ? 'Save changes'
                        : 'Put it in the shop',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPhoto() {
    final bytes = _newPhotoBytes;
    final hasPhoto = bytes != null || _currentPhotoUrl.isNotEmpty;
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: _photoMissing
              ? const Color(0xFFC62828)
              : const Color(0xFFD5DDD5),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _saving ? null : _pickPhoto,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (hasPhoto)
              SizedBox(
                height: 240,
                child: bytes != null
                    ? Image.memory(bytes, fit: BoxFit.cover)
                    : ProductImage(_currentPhotoUrl, fullSize: true),
              ),
            Padding(
              padding: EdgeInsets.symmetric(vertical: hasPhoto ? 14 : 44),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.add_a_photo_outlined, color: adminGreen),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      hasPhoto ? 'Change the photo' : 'Tap to add a photo',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: adminGreen,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 8),
    child: Text(
      text,
      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
    ),
  );

  /// Always in the list, even when empty: adding it later would shift the
  /// fields below and make them forget their own error messages.
  Widget _error(String? text) => text == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            text,
            style: const TextStyle(color: Color(0xFFC62828), fontSize: 13),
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
