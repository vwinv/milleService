import 'package:flutter/material.dart';

class CustomButton extends StatelessWidget {
  final Widget title;
  final Color color;
  final Color borderColor;
  final double borderRadius;
  final double width;
  final double height;
  final VoidCallback? onTap;
  /// Spinner + blocage des taps pendant une action backend.
  final bool isLoading;
  final Color? loadingColor;

  const CustomButton({
    super.key,
    required this.title,
    required this.color,
    required this.borderColor,
    required this.borderRadius,
    required this.width,
    required this.height,
    this.onTap,
    this.isLoading = false,
    this.loadingColor,
  });

  @override
  Widget build(BuildContext context) {
    final blocked = isLoading || onTap == null;
    return Opacity(
      opacity: blocked ? 0.75 : 1,
      child: Material(
        color: color,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(borderRadius),
          side: BorderSide(color: borderColor),
        ),
        child: InkWell(
          onTap: blocked ? null : onTap,
          borderRadius: BorderRadius.circular(borderRadius),
          child: SizedBox(
            width: width,
            height: height,
            child: isLoading
                ? Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: loadingColor ?? Colors.white,
                      ),
                    ),
                  )
                : title,
          ),
        ),
      ),
    );
  }
}
