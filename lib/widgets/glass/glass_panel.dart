import 'dart:ui';
import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';

/// Reusable iOS-inspired "Liquid Glass" panel backed by [AppTheme] tokens.
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.strength = GlassStrength.standard,
    this.blurSigma,
    this.borderRadius,
    this.padding,
    this.margin,
    this.heroSpecular = false,
    this.elevated = false,
    this.enableBlur = true,
    this.tintColor,
  });

  final Widget child;
  final GlassStrength strength;
  final double? blurSigma;
  final BorderRadius? borderRadius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final bool heroSpecular;
  final bool elevated;
  final bool enableBlur;
  final Color? tintColor;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final radius = borderRadius ?? BorderRadius.circular(AppTheme.glassRadiusCard);
    final sigma = blurSigma ??
        (strength == GlassStrength.subtle
            ? AppTheme.glassBlurSmall
            : strength == GlassStrength.strong
                ? AppTheme.glassBlurLarge
                : AppTheme.glassBlurMedium);

    final fill = tintColor ?? AppTheme.glassFill(isDark, strength);
    final topHighlight = AppTheme.glassHighlightTop(isDark);
    final hairline = AppTheme.glassBorderHairline(isDark);

    Widget content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: radius,
        border: Border.all(color: hairline, width: 0.8),
        gradient: heroSpecular
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.white.withValues(alpha: isDark ? 0.16 : 0.34),
                  Colors.white.withValues(alpha: 0.02),
                  AppTheme.corporateBlue.withValues(alpha: isDark ? 0.10 : 0.04),
                ],
                stops: const [0.0, 0.48, 1.0],
              )
            : null,
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: radius,
        border: Border(
          top: BorderSide(color: topHighlight, width: 1.0),
        ),
      ),
      child: child,
    );

    if (enableBlur && sigma > 0) {
      content = ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          child: content,
        ),
      );
    } else {
      content = ClipRRect(
        borderRadius: radius,
        child: content,
      );
    }

    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: AppTheme.glassShadow(isDark, elevated: elevated),
      ),
      child: content,
    );
  }
}

/// Fully rounded Liquid Glass pill/chip.
class GlassPill extends StatelessWidget {
  const GlassPill({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    this.tintColor,
    this.enableBlur = true,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? tintColor;
  final bool enableBlur;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      strength: GlassStrength.subtle,
      blurSigma: AppTheme.glassBlurSmall,
      borderRadius: BorderRadius.circular(AppTheme.glassRadiusPill),
      padding: padding,
      tintColor: tintColor,
      enableBlur: enableBlur,
      child: child,
    );
  }
}

/// Subtle 0.97 press-scale wrapper that respects reduced-motion settings.
class GlassPressScale extends StatefulWidget {
  const GlassPressScale({
    super.key,
    required this.child,
    this.onTap,
  });

  final Widget child;
  final VoidCallback? onTap;

  @override
  State<GlassPressScale> createState() => _GlassPressScaleState();
}

class _GlassPressScaleState extends State<GlassPressScale> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onTap == null ? null : (_) => setState(() => _pressed = true),
      onTapUp: widget.onTap == null ? null : (_) => setState(() => _pressed = false),
      onTapCancel: widget.onTap == null ? null : () => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: (!reduceMotion && _pressed) ? 0.97 : 1.0,
        duration: reduceMotion ? Duration.zero : AppTheme.glassMotionFast,
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}
