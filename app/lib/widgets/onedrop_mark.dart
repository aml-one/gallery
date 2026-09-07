import 'package:aml_ui/aml_ui.dart';
import 'package:flutter/material.dart';

/// Official One Drop family mark — the glass droplet tile, not a generic
/// tethering icon.
class OneDropMark extends StatelessWidget {
  const OneDropMark({super.key, this.size = 46});

  final double size;

  static const asset = 'assets/icon/onedrop.png';

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.28),
        boxShadow: [
          BoxShadow(
            color: AmlTheme.sky.withValues(alpha: 0.22),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Image.asset(
        asset,
        width: size,
        height: size,
        filterQuality: FilterQuality.medium,
        errorBuilder: (context, error, stack) {
          return Icon(
            Icons.water_drop_rounded,
            size: size * 0.62,
            color: AmlTheme.sky,
          );
        },
      ),
    );
  }
}

/// Solid droplet mask — no glass tile, no pearl shadow. [color] tints the
/// whole silhouette (viewer: white; selection dock: sky).
class OneDropGlyph extends StatelessWidget {
  const OneDropGlyph({super.key, this.size = 22, this.color = Colors.white});

  final double size;
  final Color color;

  static const asset = 'assets/icon/onedrop_glyph.png';

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      asset,
      width: size,
      height: size,
      fit: BoxFit.contain,
      color: color,
      colorBlendMode: BlendMode.srcIn,
      filterQuality: FilterQuality.medium,
      errorBuilder: (context, error, stack) {
        return Icon(
          Icons.water_drop_rounded,
          size: size,
          color: color,
        );
      },
    );
  }
}
