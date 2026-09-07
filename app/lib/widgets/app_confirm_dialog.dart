import 'package:aml_ui/aml_ui.dart';
import 'package:flutter/material.dart';

import '../core/bottom_chrome.dart';

const Color _kDialogInk = Color(0xFF1A1430);
const Color _kDialogMutedInk = Color(0xFF6B6390);
const Color _kDialogStroke = Color(0xFFE9E4F5);
const double _kDialogRadius = 26;

enum AppDialogActionStyle { cancel, primary, destructive, text }

class AppDialogAction {
  const AppDialogAction({
    required this.label,
    required this.onPressed,
    this.style = AppDialogActionStyle.primary,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final AppDialogActionStyle style;
  final IconData? icon;
}

/// MessageMe-style pastel confirmation surface.
class AppDialog extends StatelessWidget {
  const AppDialog({
    super.key,
    required this.title,
    this.message,
    this.content,
    this.icon,
    this.hero,
    this.accent,
    this.actions = const [],
    this.destructive = false,
    this.fromBottom = false,
  });

  final String title;
  final String? message;
  final Widget? content;
  final IconData? icon;
  final Widget? hero;
  final Color? accent;
  final List<AppDialogAction> actions;
  final bool destructive;
  final bool fromBottom;

  Color get _accent {
    if (accent != null) return accent!;
    if (destructive) return const Color(0xFFE35D6A);
    return AmlTheme.violet;
  }

  @override
  Widget build(BuildContext context) {
    final accentColor = _accent;
    final soft = Color.lerp(Colors.white, accentColor, 0.14)!;
    final screenW = MediaQuery.sizeOf(context).width;
    final maxWidth = fromBottom
        ? bottomChromeMaxWidthFor(screenW)
        : (screenW - 56).clamp(260.0, 420.0);
    final pad = MediaQuery.paddingOf(context);
    final bottomPad = pad.bottom;

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      alignment: fromBottom ? Alignment.bottomLeft : Alignment.center,
      insetPadding: fromBottom
          ? EdgeInsets.fromLTRB(
              kBottomChromeSideInset + pad.left,
              48,
              kBottomChromeSideInset,
              bottomPad + 12,
            )
          : const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Material(
          color: Colors.transparent,
          elevation: 0,
          shadowColor: accentColor.withValues(alpha: 0.28),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(_kDialogRadius),
              boxShadow: [
                BoxShadow(
                  color: accentColor.withValues(alpha: 0.22),
                  blurRadius: 36,
                  offset: const Offset(0, 16),
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.06),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(_kDialogRadius),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Colors.white, soft, AmlTheme.pastels[0]],
                  ),
                  border: Border.all(color: _kDialogStroke, width: 1.2),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (hero != null) ...[
                        Center(child: hero!),
                        const SizedBox(height: 16),
                      ] else if (icon != null) ...[
                        Center(
                          child: _DialogHeroIcon(
                            icon: icon!,
                            accent: accentColor,
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                      Text(
                        title,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 18,
                          height: 1.25,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                          color: _kDialogInk,
                        ),
                      ),
                      if (message != null && message!.trim().isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          message!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.4,
                            fontWeight: FontWeight.w500,
                            color: _kDialogMutedInk.withValues(alpha: 0.95),
                          ),
                        ),
                      ],
                      if (content != null) ...[
                        const SizedBox(height: 14),
                        content!,
                      ],
                      if (actions.isNotEmpty) ...[
                        const SizedBox(height: 20),
                        _DialogActionRow(actions: actions),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DialogHeroIcon extends StatelessWidget {
  const _DialogHeroIcon({required this.icon, required this.accent});

  final IconData icon;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final soft = Color.lerp(Colors.white, accent, 0.18)!;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(Colors.white, soft, 0.55)!,
            Color.lerp(soft, accent, 0.28)!,
          ],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: accent.withValues(alpha: 0.24)),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.20),
            blurRadius: 16,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: SizedBox(
        width: 56,
        height: 56,
        child: Icon(icon, size: 28, color: accent),
      ),
    );
  }
}

class _DialogActionRow extends StatelessWidget {
  const _DialogActionRow({required this.actions});

  final List<AppDialogAction> actions;

  @override
  Widget build(BuildContext context) {
    if (actions.length == 1) {
      return _DialogActionButton(action: actions.first, expanded: true);
    }
    if (actions.length == 2) {
      return Row(
        children: [
          Expanded(
            child: _DialogActionButton(action: actions[0], expanded: true),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _DialogActionButton(action: actions[1], expanded: true),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < actions.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          _DialogActionButton(action: actions[i], expanded: true),
        ],
      ],
    );
  }
}

class _DialogActionButton extends StatelessWidget {
  const _DialogActionButton({required this.action, required this.expanded});

  final AppDialogAction action;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final enabled = action.onPressed != null;
    final (bg, fg, border, elevation) = switch (action.style) {
      AppDialogActionStyle.cancel => (
        Colors.white.withValues(alpha: 0.96),
        _kDialogMutedInk,
        _kDialogStroke,
        0.0,
      ),
      AppDialogActionStyle.text => (
        Colors.transparent,
        _kDialogMutedInk,
        Colors.transparent,
        0.0,
      ),
      AppDialogActionStyle.primary => (
        AmlTheme.violet,
        Colors.white,
        Colors.transparent,
        1.5,
      ),
      AppDialogActionStyle.destructive => (
        const Color(0xFFE35D6A),
        Colors.white,
        Colors.transparent,
        1.5,
      ),
    };

    final radius = BorderRadius.circular(16);
    final label = Text(
      action.label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 14.5,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.1,
        color: enabled ? fg : fg.withValues(alpha: 0.45),
      ),
    );

    final child = action.icon == null
        ? label
        : Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                action.icon,
                size: 18,
                color: enabled ? fg : fg.withValues(alpha: 0.45),
              ),
              const SizedBox(width: 8),
              Flexible(child: label),
            ],
          );

    return Material(
      color: bg,
      elevation: elevation,
      shadowColor: action.style == AppDialogActionStyle.destructive
          ? const Color(0xFFE35D6A).withValues(alpha: 0.35)
          : AmlTheme.violet.withValues(alpha: 0.28),
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(
          color: border,
          width: border == Colors.transparent ? 0 : 1.1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: action.onPressed,
        splashColor:
            action.style == AppDialogActionStyle.cancel ||
                action.style == AppDialogActionStyle.text
            ? AmlTheme.violet.withValues(alpha: 0.08)
            : Colors.white.withValues(alpha: 0.18),
        child: SizedBox(
          height: 48,
          width: expanded ? double.infinity : null,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

Future<bool?> showAppConfirmDialog({
  required BuildContext context,
  required String title,
  String? message,
  Widget? content,
  String? cancelLabel,
  String? confirmLabel,
  IconData? icon,
  Color? accent,
  bool destructive = false,
  bool barrierDismissible = true,
  bool useRootNavigator = false,
  bool fromBottom = false,
}) {
  final material = MaterialLocalizations.of(context);
  final cancel = cancelLabel ?? material.cancelButtonLabel;
  final confirm = confirmLabel ?? material.okButtonLabel;
  final resolvedIcon =
      icon ??
      (destructive ? Icons.warning_amber_rounded : Icons.help_outline_rounded);

  return showDialog<bool>(
    context: context,
    barrierDismissible: barrierDismissible,
    useRootNavigator: useRootNavigator,
    barrierColor: Colors.black.withValues(alpha: 0.42),
    builder: (ctx) => AppDialog(
      title: title,
      message: message,
      content: content,
      icon: resolvedIcon,
      accent: accent,
      destructive: destructive,
      fromBottom: fromBottom,
      actions: [
        AppDialogAction(
          label: cancel,
          style: AppDialogActionStyle.cancel,
          onPressed: () => Navigator.pop(ctx, false),
        ),
        AppDialogAction(
          label: confirm,
          style: destructive
              ? AppDialogActionStyle.destructive
              : AppDialogActionStyle.primary,
          onPressed: () => Navigator.pop(ctx, true),
        ),
      ],
    ),
  );
}

Future<T?> showAppDialog<T>({
  required BuildContext context,
  required String title,
  String? message,
  Widget? content,
  required List<AppDialogAction> actions,
  IconData? icon,
  Color? accent,
  bool destructive = false,
  bool barrierDismissible = true,
  bool useRootNavigator = false,
}) {
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    useRootNavigator: useRootNavigator,
    barrierColor: Colors.black.withValues(alpha: 0.42),
    builder: (ctx) => AppDialog(
      title: title,
      message: message,
      content: content,
      icon: icon,
      accent: accent,
      destructive: destructive,
      actions: actions,
    ),
  );
}

Future<String?> showAppTextPrompt({
  required BuildContext context,
  required String title,
  String? message,
  String? initial,
  String confirmLabel = 'Save',
  String hint = '',
  IconData icon = Icons.edit_rounded,
  Color? accent,
  String? Function(String value)? validate,
}) {
  return showDialog<String>(
    context: context,
    barrierDismissible: true,
    barrierColor: Colors.black.withValues(alpha: 0.42),
    builder: (ctx) => _AppTextPromptDialog(
      title: title,
      message: message,
      initial: initial,
      confirmLabel: confirmLabel,
      hint: hint,
      icon: icon,
      accent: accent ?? AmlTheme.violet,
      validate: validate,
    ),
  );
}

class _AppTextPromptDialog extends StatefulWidget {
  const _AppTextPromptDialog({
    required this.title,
    required this.confirmLabel,
    required this.hint,
    required this.icon,
    required this.accent,
    this.message,
    this.initial,
    this.validate,
  });

  final String title;
  final String? message;
  final String? initial;
  final String confirmLabel;
  final String hint;
  final IconData icon;
  final Color accent;
  final String? Function(String value)? validate;

  @override
  State<_AppTextPromptDialog> createState() => _AppTextPromptDialogState();
}

class _AppTextPromptDialogState extends State<_AppTextPromptDialog> {
  late final TextEditingController _ctrl;
  String? _error;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial ?? '';
    _ctrl = TextEditingController(text: initial);
    if (initial.isNotEmpty) {
      _ctrl.selection = TextSelection(
        baseOffset: 0,
        extentOffset: initial.length,
      );
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _ctrl.text.trim();
    if (trimmed.isEmpty) return;
    final error = widget.validate?.call(trimmed);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.pop(context, trimmed);
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: widget.title,
      message: widget.message,
      icon: widget.icon,
      accent: widget.accent,
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.done,
        maxLength: 48,
        onSubmitted: (_) => _submit(),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        decoration: InputDecoration(
          hintText: widget.hint,
          errorText: _error,
          counterText: '',
          filled: true,
          fillColor: AmlTheme.fieldOf(context),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 14,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide(
              color: AmlTheme.strokeOf(context),
              width: 0.5,
            ),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide(
              color: AmlTheme.strokeOf(context),
              width: 0.5,
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide(
              color: AmlTheme.strokeOf(context),
              width: 0.5,
            ),
          ),
        ),
      ),
      actions: [
        AppDialogAction(
          label: 'Cancel',
          style: AppDialogActionStyle.cancel,
          onPressed: () => Navigator.pop(context),
        ),
        AppDialogAction(
          label: widget.confirmLabel,
          style: AppDialogActionStyle.primary,
          onPressed: _submit,
        ),
      ],
    );
  }
}
