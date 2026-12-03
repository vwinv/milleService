import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:image_picker/image_picker.dart';

/// Hauteur du bandeau photo sur la fiche détail.
const double kPrestataireBannerHeight = 250;

/// Padding horizontal de la fiche détail autour du bandeau.
const double kPrestataireBannerPagePadding = 20;

/// Rayon du bandeau photo fiche prestataire.
const double kPrestataireBannerRadius = 28;

/// Ratio largeur/hauteur du bandeau (fallback ~écran 390pt).
const double kPrestataireBannerAspectRatio = 1.4;

/// Ratio exact du bandeau pour l'écran courant (même largeur utile que la fiche).
double prestataireBannerAspectRatioForWidth(double screenWidth) {
  final contentW =
      math.max(1.0, screenWidth - (kPrestataireBannerPagePadding * 2));
  return contentW / kPrestataireBannerHeight;
}

/// Écran de rognage photo de profil (format bandeau fiche + zoom / dézoom).
class ProfileImageCropPage extends StatefulWidget {
  const ProfileImageCropPage({super.key, required this.imagePath});

  final String imagePath;

  @override
  State<ProfileImageCropPage> createState() => _ProfileImageCropPageState();
}

class _ProfileImageCropPageState extends State<ProfileImageCropPage> {
  static const _navy = Color(0xFF020B51);
  static const _gold = Color(0xFFFFC83A);
  static const _bg = Color(0xFF0B1230);
  static const _minScale = 1.0;
  static const _maxScale = 5.0;

  final _transform = TransformationController();
  final _cropKey = GlobalKey();

  Uint8List? _imageBytes;
  Size? _imagePixelSize;
  bool _loadingImage = true;
  bool _cropping = false;
  String? _error;
  double _scale = 1;
  Size _cropSize = const Size(280, 200);
  bool _centeredForCrop = false;

  @override
  void initState() {
    super.initState();
    _transform.addListener(_onTransformChanged);
    _loadImage();
  }

  @override
  void dispose() {
    _transform.removeListener(_onTransformChanged);
    _transform.dispose();
    super.dispose();
  }

  void _onTransformChanged() {
    final next = _transform.value.getMaxScaleOnAxis();
    if ((next - _scale).abs() > 0.01 && mounted) {
      setState(() => _scale = next);
    }
  }

  Future<void> _loadImage() async {
    try {
      final bytes = await File(widget.imagePath).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final pixelSize = Size(
        frame.image.width.toDouble(),
        frame.image.height.toDouble(),
      );
      frame.image.dispose();
      if (!mounted) return;
      setState(() {
        _imageBytes = bytes;
        _imagePixelSize = pixelSize;
        _loadingImage = false;
        _centeredForCrop = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingImage = false;
        _error = 'presta_photo_change_error'.tr();
      });
    }
  }

  Size _coverSizeFor(Size crop, Size image) {
    final scale = math.max(crop.width / image.width, crop.height / image.height);
    return Size(image.width * scale, image.height * scale);
  }

  void _centerCoverInCrop(Size crop, Size cover) {
    final dx = (crop.width - cover.width) / 2;
    final dy = (crop.height - cover.height) / 2;
    _transform.value = Matrix4.identity()
      ..translateByDouble(dx, dy, 0, 1);
    _scale = 1;
  }

  void _setScale(double target) {
    final current =
        _transform.value.getMaxScaleOnAxis().clamp(_minScale, _maxScale);
    final next = target.clamp(_minScale, _maxScale);
    if (current <= 0 || (next - current).abs() < 0.001) return;
    final applied = next / current;
    final center = Offset(_cropSize.width / 2, _cropSize.height / 2);
    final matrix = _transform.value.clone()
      ..translateByDouble(center.dx, center.dy, 0, 1)
      ..scaleByDouble(applied, applied, 1, 1)
      ..translateByDouble(-center.dx, -center.dy, 0, 1);
    _transform.value = matrix;
  }

  void _zoomBy(double factor) {
    final current =
        _transform.value.getMaxScaleOnAxis().clamp(_minScale, _maxScale);
    _setScale(current * factor);
  }

  Future<void> _validate() async {
    if (_cropping || _imageBytes == null) return;
    final boundary =
        _cropKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return;

    setState(() => _cropping = true);
    try {
      final image = await boundary.toImage(pixelRatio: 3);
      final byteData =
          await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (byteData == null) {
        throw StateError('crop empty');
      }
      final dir = await Directory.systemTemp.createTemp('ms_crop_');
      final out = File(
        '${dir.path}/profile_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await out.writeAsBytes(byteData.buffer.asUint8List(), flush: true);
      if (!mounted) return;
      Navigator.of(context).pop(XFile(out.path));
    } catch (_) {
      if (!mounted) return;
      setState(() => _cropping = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('presta_photo_change_error'.tr())),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewPaddingOf(context).bottom;

    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  Material(
                    color: Colors.white.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      onTap: _cropping
                          ? null
                          : () => Navigator.of(context).maybePop(),
                      borderRadius: BorderRadius.circular(14),
                      child: const SizedBox(
                        width: 40,
                        height: 40,
                        child: Icon(
                          Icons.close_rounded,
                          color: Colors.white,
                          size: 22,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'image_crop_title'.tr(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 22),
              child: Text(
                'image_crop_hint'.tr(),
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.72),
                  fontSize: 14,
                  height: 1.35,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(height: 18),
            Expanded(child: _buildCropArea()),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _ZoomButton(
                    icon: Icons.remove_rounded,
                    enabled: !_cropping && _scale > _minScale + 0.01,
                    onTap: () => _zoomBy(1 / 1.2),
                  ),
                  const SizedBox(width: 16),
                  SizedBox(
                    width: 160,
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        activeTrackColor: _gold,
                        inactiveTrackColor:
                            Colors.white.withValues(alpha: 0.2),
                        thumbColor: _gold,
                        overlayColor: _gold.withValues(alpha: 0.16),
                        trackHeight: 3,
                      ),
                      child: Slider(
                        value: _scale.clamp(_minScale, _maxScale),
                        min: _minScale,
                        max: _maxScale,
                        onChanged: _cropping ? null : _setScale,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  _ZoomButton(
                    icon: Icons.add_rounded,
                    enabled: !_cropping && _scale < _maxScale - 0.01,
                    onTap: () => _zoomBy(1.2),
                  ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(20, 14, 20, 12 + bottom),
              child: Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 54,
                      child: OutlinedButton(
                        onPressed: _cropping
                            ? null
                            : () => Navigator.of(context).maybePop(),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.35),
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: Text(
                          'image_crop_cancel'.tr(),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: SizedBox(
                      height: 54,
                      child: FilledButton(
                        onPressed: (_cropping || _imageBytes == null)
                            ? null
                            : _validate,
                        style: FilledButton.styleFrom(
                          backgroundColor: _gold,
                          foregroundColor: _navy,
                          disabledBackgroundColor:
                              _gold.withValues(alpha: 0.45),
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: _cropping
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  color: _navy,
                                ),
                              )
                            : Text(
                                'image_crop_done'.tr(),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                ),
                              ),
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

  Widget _buildCropArea() {
    if (_loadingImage) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }
    if (_error != null || _imageBytes == null || _imagePixelSize == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _error ?? 'presta_photo_change_error'.tr(),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70),
          ),
        ),
      );
    }

    final bannerAspect = prestataireBannerAspectRatioForWidth(
      MediaQuery.sizeOf(context).width,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = math.max(0.0, constraints.maxWidth - 24);
        final maxH = math.max(0.0, constraints.maxHeight - 8);
        var cropW = maxW;
        var cropH = cropW / bannerAspect;
        if (cropH > maxH) {
          cropH = maxH;
          cropW = cropH * bannerAspect;
        }
        final crop = Size(cropW, cropH);
        final cover = _coverSizeFor(crop, _imagePixelSize!);
        _cropSize = crop;

        if (!_centeredForCrop) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || _centeredForCrop) return;
            _centerCoverInCrop(crop, cover);
            setState(() => _centeredForCrop = true);
          });
        }

        final radius = BorderRadius.circular(kPrestataireBannerRadius);

        return Center(
          child: SizedBox(
            width: cropW,
            height: cropH,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                Container(
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.35),
                    borderRadius: radius,
                  ),
                ),
                RepaintBoundary(
                  key: _cropKey,
                  child: ClipRRect(
                    borderRadius: radius,
                    child: SizedBox(
                      width: cropW,
                      height: cropH,
                      child: InteractiveViewer(
                        transformationController: _transform,
                        minScale: _minScale,
                        maxScale: _maxScale,
                        panEnabled: !_cropping,
                        scaleEnabled: !_cropping,
                        boundaryMargin: EdgeInsets.symmetric(
                          horizontal: cover.width,
                          vertical: cover.height,
                        ),
                        constrained: false,
                        child: SizedBox(
                          width: cover.width,
                          height: cover.height,
                          child: Image.memory(
                            _imageBytes!,
                            fit: BoxFit.fill,
                            width: cover.width,
                            height: cover.height,
                            alignment: Alignment.center,
                            filterQuality: FilterQuality.high,
                            gaplessPlayback: true,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                IgnorePointer(
                  child: Container(
                    width: cropW,
                    height: cropH,
                    decoration: BoxDecoration(
                      borderRadius: radius,
                      border: Border.all(color: _gold, width: 2.5),
                    ),
                  ),
                ),
                IgnorePointer(
                  child: CustomPaint(
                    size: Size(cropW, cropH),
                    painter: _FrameDimPainter(
                      color: _bg.withValues(alpha: 0.72),
                      radius: kPrestataireBannerRadius,
                    ),
                  ),
                ),
                if (_cropping)
                  Container(
                    width: cropW,
                    height: cropH,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.25),
                      borderRadius: radius,
                    ),
                    alignment: Alignment.center,
                    child: const CircularProgressIndicator(color: _gold),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ZoomButton extends StatelessWidget {
  const _ZoomButton({
    required this.icon,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: enabled ? 0.14 : 0.06),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: enabled ? onTap : null,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Icon(
            icon,
            color: Colors.white.withValues(alpha: enabled ? 1 : 0.35),
            size: 24,
          ),
        ),
      ),
    );
  }
}

class _FrameDimPainter extends CustomPainter {
  _FrameDimPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final hole = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    final path = Path()
      ..addRect(Offset.zero & size)
      ..addRRect(hole)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _FrameDimPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}
