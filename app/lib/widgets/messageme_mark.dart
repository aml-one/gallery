import 'package:flutter/material.dart';

/// Full MessageMe light family icon (glass tile + bubble).
class MessageMeMark extends StatelessWidget {
  const MessageMeMark({super.key, this.size = 46});

  final double size;

  static const asset = 'assets/icon/messageme.png';

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      asset,
      width: size,
      height: size,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      errorBuilder: (context, error, stack) {
        return Icon(
          Icons.chat_bubble_rounded,
          size: size * 0.62,
          color: const Color(0xFF7C6FF0),
        );
      },
    );
  }
}

/// MessageMe speech bubble only — no glass tile.
///
/// Omit [color] for the pearl glyph (viewer chrome). Pass a tint for pastel
/// plates, the same way [OneDropGlyph] does.
class MessageMeGlyph extends StatelessWidget {
  const MessageMeGlyph({super.key, this.size = 22, this.color});

  final double size;
  final Color? color;

  static const asset = 'assets/icon/messageme_glyph.png';

  @override
  Widget build(BuildContext context) {
    final ink = color ?? Colors.white;
    return Image.asset(
      asset,
      width: size,
      height: size,
      fit: BoxFit.contain,
      color: color,
      colorBlendMode: color == null ? BlendMode.srcOver : BlendMode.srcIn,
      filterQuality: FilterQuality.medium,
      errorBuilder: (context, error, stack) {
        return Icon(
          Icons.chat_bubble_rounded,
          size: size,
          color: ink,
        );
      },
    );
  }
}
