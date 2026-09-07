import 'package:aml_ui/aml_ui.dart';
import 'package:flutter/material.dart';

const kEditorToolbarInsets = EdgeInsets.fromLTRB(18, 10, 18, 16);
const kEditorCropInsets = EdgeInsets.all(32);

class EditorRoundButton extends StatelessWidget {
  const EditorRoundButton({
    super.key,
    required this.icon,
    this.onPressed,
    this.selected = false,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? Colors.white.withValues(alpha: 0.22)
          : const Color(0xFF3A3A3C),
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Icon(icon, color: Colors.white, size: 26),
        ),
      ),
    );
  }
}

class EditorBusyScrim extends StatelessWidget {
  const EditorBusyScrim({super.key});

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: Color(0x88000000),
      child: Center(child: BirdLoader(size: 72)),
    );
  }
}

class EditorToolChip extends StatelessWidget {
  const EditorToolChip({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF2C2C2E),
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: AmlTheme.sky),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
