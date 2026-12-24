import 'package:cached_network_image/cached_network_image.dart';
import 'package:ezer_fresh/src/core/utils/product_thumbs.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

const _hostingUrl = 'https://ezerfresh-f87af.web.app';

/// The small copy of a product photo, or null when there is none.
String? productThumbUrl(String url) {
  final segments = Uri.tryParse(url)?.pathSegments;
  if (segments == null || segments.isEmpty) return null;
  // Storage URLs end in one encoded segment: "product_images%2F123.jpg".
  final name = segments.last.split('/').last;
  if (!productThumbs.contains(name)) return null;
  final origin = kIsWeb ? Uri.base.origin : _hostingUrl;
  return '$origin/thumbs/$name.webp';
}

/// A product photo. Shows the small copy when there is one, and falls back to
/// the original. With [fullSize] the original replaces the small copy once it
/// has loaded.
class ProductImage extends StatelessWidget {
  final String url;
  final double iconSize;
  final bool fullSize;

  const ProductImage(
    this.url, {
    super.key,
    this.iconSize = 24,
    this.fullSize = false,
  });

  @override
  Widget build(BuildContext context) {
    final trimmed = url.trim();
    if (trimmed.isEmpty || trimmed.contains('placeholder')) {
      return _icon(Icons.shopping_basket_outlined);
    }
    if (!trimmed.startsWith('http')) {
      return Image.asset(
        trimmed,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _icon(Icons.image_not_supported),
      );
    }

    final thumb = productThumbUrl(trimmed);
    if (thumb == null) return _original(trimmed, _background());
    if (fullSize) return _original(trimmed, _network(thumb, _background()));
    return _network(
      thumb,
      _background(),
      onError: () => _original(trimmed, _background()),
    );
  }

  Widget _original(String url, Widget placeholder) => _network(
    url,
    placeholder,
    onError: () => _icon(Icons.broken_image),
  );

  Widget _network(
    String url,
    Widget placeholder, {
    Widget Function()? onError,
  }) {
    return CachedNetworkImage(
      imageUrl: url,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      fadeInDuration: const Duration(milliseconds: 150),
      fadeOutDuration: const Duration(milliseconds: 150),
      // A still background: a spinner on every card redraws the whole grid.
      placeholder: (_, __) => placeholder,
      errorWidget: (_, __, ___) => onError?.call() ?? placeholder,
    );
  }

  Widget _background() => const ColoredBox(
    color: Color(0xFFF1F8F1),
    child: SizedBox.expand(),
  );

  Widget _icon(IconData icon) => ColoredBox(
    color: const Color(0xFFF1F8F1),
    child: Center(
      child: Icon(icon, size: iconSize, color: const Color(0xFFA5D6A7)),
    ),
  );
}
