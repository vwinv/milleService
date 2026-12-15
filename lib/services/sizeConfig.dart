import 'dart:math';

import 'package:flutter/cupertino.dart';

class SizeConfig {
  static MediaQueryData _mediaQueryData = const MediaQueryData();
  static MediaQueryData _deviceMediaQuery = const MediaQueryData();
  static double screenWidth = 0.0;
  static double screenHeight = 0.0;
  static double blockSizeHorizontal = 0.0;
  static double blockSizeVertical = 0.0;
  static double safeBlockHorizontal = 0.0;
  static double safeBlockVertical = 0.0;
  static double safeAreaHorizontal = 0.0;
  static double safeAreaVertical = 0.0;

  /// Taille réelle de l'appareil, avant le cadre tablette ou la réduction Android.
  static void rememberDevice(MediaQueryData media) {
    _deviceMediaQuery = media;
  }

  void init(BuildContext context) {
    apply(MediaQuery.of(context));
  }

  static void apply(MediaQueryData media) {
    _mediaQueryData = media;
    screenWidth = _mediaQueryData.size.width;
    screenHeight = _mediaQueryData.size.height;
    safeAreaHorizontal =
        _mediaQueryData.padding.left + _mediaQueryData.padding.right;
    safeAreaVertical = _mediaQueryData.padding.top + _mediaQueryData.padding.bottom;
    blockSizeHorizontal = screenWidth / 100;
    blockSizeVertical = screenHeight / 100;
    safeBlockHorizontal = (screenWidth - safeAreaHorizontal) / 100;
    safeBlockVertical = (screenHeight - safeAreaVertical) / 100;
  }

  // Détection tablette basée sur la taille réelle de l'appareil.
  static bool isTablet() {
    final size = _deviceMediaQuery.size == Size.zero
        ? _mediaQueryData.size
        : _deviceMediaQuery.size;
    return size.shortestSide >= 600;
  }

  // Option diagonale plus précise (facultatif)
  static bool isTabletByDiagonal() {
    final media = _deviceMediaQuery.size == Size.zero
        ? _mediaQueryData
        : _deviceMediaQuery;
    final diagonalInInches =
        sqrt(
          pow(media.size.width / media.devicePixelRatio, 2) +
              pow(media.size.height / media.devicePixelRatio, 2),
        ) /
        160;
    return diagonalInInches >= 7;
  }

  /// Les tailles viennent déjà de la largeur de mise en page.
  /// Sur tablette, le cadre garde cette largeur proche du téléphone.
  static double fontSize(double phoneSize) {
    if (screenWidth <= 0) return phoneSize;
    if (screenWidth <= 480) return phoneSize;
    if (!isTablet()) return phoneSize;
    final scaled = phoneSize * (390 / screenWidth);
    if (scaled < phoneSize * 0.9) return phoneSize * 0.9;
    if (scaled > phoneSize) return phoneSize;
    return scaled;
  }
}
