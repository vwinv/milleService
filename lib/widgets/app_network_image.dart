import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// Image réseau mise en cache disque (évite de recharger à chaque lancement).
class AppNetworkImage extends StatelessWidget {
  const AppNetworkImage({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.width,
    this.height,
    this.errorBuilder,
    this.placeholder,
  });

  final String url;
  final BoxFit fit;
  final Alignment alignment;
  final double? width;
  final double? height;
  final Widget Function(BuildContext context, String url, Object error)?
      errorBuilder;
  final Widget? placeholder;

  @override
  Widget build(BuildContext context) {
    return CachedNetworkImage(
      imageUrl: url,
      fit: fit,
      alignment: alignment,
      width: width,
      height: height,
      fadeInDuration: const Duration(milliseconds: 150),
      placeholder: (context, _) =>
          placeholder ??
          const Center(
            child: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
      errorWidget: (context, imageUrl, error) {
        if (errorBuilder != null) {
          return errorBuilder!(context, imageUrl, error);
        }
        return const Icon(Icons.broken_image_outlined);
      },
    );
  }
}
