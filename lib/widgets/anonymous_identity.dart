import 'dart:ui';

import 'package:flutter/material.dart';

/// Flou identité anonyme (avis) — valeurs partagées pour un rendu cohérent.
abstract final class AnonymousIdentityBlur {
  static const double nameSigma = 3.5;
  static const double avatarSigma = 4;
}

/// Texte éventuellement flouté quand [anonyme] est vrai.
class AnonymousBlurredText extends StatelessWidget {
  const AnonymousBlurredText({
    super.key,
    required this.text,
    required this.anonyme,
    this.style,
    this.maxLines,
    this.overflow,
  });

  final String text;
  final bool anonyme;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  Widget build(BuildContext context) {
    final child = Text(
      text,
      style: style,
      maxLines: maxLines,
      overflow: overflow,
    );
    if (!anonyme) return child;
    return ImageFiltered(
      imageFilter: ImageFilter.blur(
        sigmaX: AnonymousIdentityBlur.nameSigma,
        sigmaY: AnonymousIdentityBlur.nameSigma,
      ),
      child: child,
    );
  }
}

/// Avatar circulaire, flouté si [anonyme].
class AnonymousAvatar extends StatelessWidget {
  const AnonymousAvatar({
    super.key,
    required this.name,
    required this.anonyme,
    this.avatarUrl,
    this.size = 36,
    this.fallbackBackground = const Color(0xFFEEF0FA),
    this.initialsColor = const Color(0xFF020B51),
    this.initialsSize = 12,
  });

  final String name;
  final bool anonyme;
  final String? avatarUrl;
  final double size;
  final Color fallbackBackground;
  final Color initialsColor;
  final double initialsSize;

  @override
  Widget build(BuildContext context) {
    final initials = name.trim().isEmpty
        ? '?'
        : name
            .trim()
            .split(RegExp(r'\s+'))
            .where((e) => e.isNotEmpty)
            .take(2)
            .map((e) => e.substring(0, 1).toUpperCase())
            .join();
    final url = avatarUrl?.trim();
    Widget child;
    if (url != null && url.isNotEmpty) {
      child = Image.network(url, fit: BoxFit.cover);
    } else {
      child = Container(
        color: fallbackBackground,
        alignment: Alignment.center,
        child: Text(
          initials,
          style: TextStyle(
            color: initialsColor,
            fontWeight: FontWeight.w800,
            fontSize: initialsSize,
          ),
        ),
      );
    }
    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: anonyme
            ? ImageFiltered(
                imageFilter: ImageFilter.blur(
                  sigmaX: AnonymousIdentityBlur.avatarSigma,
                  sigmaY: AnonymousIdentityBlur.avatarSigma,
                ),
                child: child,
              )
            : child,
      ),
    );
  }
}
