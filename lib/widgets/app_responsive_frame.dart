import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:milleservices/router/app_routes.dart';
import 'package:milleservices/services/sizeConfig.dart';

/// Garde le design téléphone sur les grands écrans, et évite le zoom
/// excessif de certains Android (largeur logique trop petite).
class AppResponsiveFrame extends StatefulWidget {
  const AppResponsiveFrame({
    super.key,
    required this.router,
    required this.child,
  });

  /// Largeur de référence du design téléphone.
  static const double designWidth = 390;

  /// Au-delà, le contenu reste à la largeur téléphone, centré.
  static const double frameAbove = 520;

  /// En dessous, la mise en page est celle du design puis réduite.
  static const double zoomBelow = 360;

  final GoRouter router;
  final Widget child;

  @override
  State<AppResponsiveFrame> createState() => _AppResponsiveFrameState();
}

class _AppResponsiveFrameState extends State<AppResponsiveFrame> {
  @override
  void initState() {
    super.initState();
    widget.router.routerDelegate.addListener(_onRouteChanged);
  }

  @override
  void didUpdateWidget(covariant AppResponsiveFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.router != widget.router) {
      oldWidget.router.routerDelegate.removeListener(_onRouteChanged);
      widget.router.routerDelegate.addListener(_onRouteChanged);
    }
  }

  @override
  void dispose() {
    widget.router.routerDelegate.removeListener(_onRouteChanged);
    super.dispose();
  }

  void _onRouteChanged() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    SizeConfig.rememberDevice(media);

    final textScaler = media.textScaler.clamp(
      minScaleFactor: 0.9,
      maxScaleFactor: 1.1,
    );
    final path = widget.router.routerDelegate.currentConfiguration.uri.path;
    final splash = path.isEmpty || path == AppRoutes.loading;
    final gutter = splash
        ? const Color(0xFF020B51)
        : const Color(0xFFF5F6FB);

    final width = media.size.width;
    final height = media.size.height;
    final framed = !splash && width > AppResponsiveFrame.frameAbove;
    final layoutWidth = framed ? AppResponsiveFrame.designWidth : width;

    Widget content = widget.child;
    var layoutMedia = media.copyWith(textScaler: textScaler);

    if (framed) {
      layoutMedia = layoutMedia.copyWith(
        size: Size(layoutWidth, height),
        padding: media.padding.copyWith(left: 0, right: 0),
        viewPadding: media.viewPadding.copyWith(left: 0, right: 0),
      );
      content = ColoredBox(
        color: gutter,
        child: Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: layoutWidth,
            height: height,
            child: MediaQuery(data: layoutMedia, child: content),
          ),
        ),
      );
    } else if (width > 0 && width < AppResponsiveFrame.zoomBelow) {
      final scale = width / AppResponsiveFrame.designWidth;
      final layoutHeight = height / scale;
      layoutMedia = layoutMedia.copyWith(
        size: Size(AppResponsiveFrame.designWidth, layoutHeight),
        padding: _scaleInsets(media.padding, scale),
        viewPadding: _scaleInsets(media.viewPadding, scale),
        viewInsets: _scaleInsets(media.viewInsets, scale),
        systemGestureInsets: _scaleInsets(media.systemGestureInsets, scale),
      );
      content = MediaQuery(
        data: layoutMedia,
        child: FittedBox(
          fit: BoxFit.fill,
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: AppResponsiveFrame.designWidth,
            height: layoutHeight,
            child: content,
          ),
        ),
      );
    } else {
      content = MediaQuery(data: layoutMedia, child: content);
    }

    SizeConfig.apply(layoutMedia);
    return content;
  }

  static EdgeInsets _scaleInsets(EdgeInsets insets, double scale) {
    if (scale <= 0) return insets;
    return EdgeInsets.fromLTRB(
      insets.left / scale,
      insets.top / scale,
      insets.right / scale,
      insets.bottom / scale,
    );
  }
}
