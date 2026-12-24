import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../theme/app_theme.dart';

/// Names a group of controls. Sentence case, as written.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 10, top: 2),
      child: Row(
        children: [
          Expanded(
            child: Semantics(header: true, child: Text(text, style: context.text.titleSmall)),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// The rounded surface most content sits on.
class MCard extends StatelessWidget {
  const MCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.onLongPress,
    this.color,
    this.borderColor,
    this.semanticLabel,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Color? color;
  final Color? borderColor;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // Dark themes separate the surface by tone alone; the light theme's
    // white-on-near-white needs a hairline.
    final side = borderColor != null
        ? BorderSide(color: borderColor!, width: 1.5)
        : c.isDark
        ? BorderSide.none
        : BorderSide(color: c.outline);
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: side);
    final body = Padding(padding: padding, child: child);
    return Material(
      color: color ?? c.card,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: onTap == null && onLongPress == null
          ? body
          : Semantics(
              label: semanticLabel,
              button: true,
              child: InkWell(onTap: onTap, onLongPress: onLongPress, child: body),
            ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // An empty bar on a staff, with the screen's icon resting on it.
            ExcludeSemantics(
              child: SizedBox(
                width: 132,
                height: 64,
                child: CustomPaint(
                  painter: _StaffPainter(c.textMuted.withValues(alpha: 0.55)),
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(color: c.bg, shape: BoxShape.circle),
                      child: Icon(icon, size: 30, color: c.primaryText),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(title, style: context.text.titleLarge, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Text(message, style: context.text.bodyMedium, textAlign: TextAlign.center),
            ),
            if (action != null) ...[const SizedBox(height: 20), action!],
          ],
        ),
      ),
    );
  }
}

/// Round avatar showing an emoji on a colour.
class EmojiAvatar extends StatelessWidget {
  const EmojiAvatar({super.key, required this.emoji, this.size = 44, this.color, this.radius});

  final String emoji;
  final double size;
  final Color? color;

  /// Corner radius; null makes a circle.
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final base = color ?? c.primary;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [base.withValues(alpha: 0.55), base.withValues(alpha: 0.22)],
          ),
          shape: radius == null ? BoxShape.circle : BoxShape.rectangle,
          borderRadius: radius == null ? null : BorderRadius.circular(radius!),
        ),
        child: Text(emoji, style: TextStyle(fontSize: size * 0.48)),
      ),
    );
  }
}

/// Small rounded tag: genre, "Demo", "Draft".
class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.color, this.icon});

  final String text;

  /// Text and tint colour; defaults to the readable brand violet.
  final Color? color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final fg = color ?? context.colors.primaryText;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: fg.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 12, color: fg), const SizedBox(width: 4)],
          Text(text, style: context.text.labelSmall!.copyWith(color: fg, fontSize: 11)),
        ],
      ),
    );
  }
}

/// The big round transport button used for play, stop and record.
class RoundButton extends StatelessWidget {
  const RoundButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.size = 56,
    this.background,
    this.foreground,
    this.glow = false,
    this.border,
  });

  final IconData icon;

  /// Spoken by screen readers and shown as a tooltip.
  final String label;
  final VoidCallback? onPressed;
  final double size;
  final Color? background;
  final Color? foreground;
  final bool glow;
  final Color? border;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final enabled = onPressed != null;
    final bg = enabled ? (background ?? c.primary) : c.elevated;
    final fg = enabled ? (foreground ?? c.onPrimary) : c.textMuted;
    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      label: label,
      // The label replaces the child's semantics, so the tap action has to
      // be given here too, or screen readers can't activate the button.
      onTap: onPressed,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child: AnimatedContainer(
          duration: context.reduceMotion ? Duration.zero : const Duration(milliseconds: 180),
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: bg,
            shape: BoxShape.circle,
            border: border == null ? null : Border.all(color: border!, width: 1.5),
            boxShadow: glow && enabled
                ? [BoxShadow(color: bg.withValues(alpha: 0.45), blurRadius: 18, spreadRadius: 1)]
                : null,
          ),
          child: Material(
            type: MaterialType.transparency,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPressed,
              child: Icon(icon, color: fg, size: size * 0.5),
            ),
          ),
        ),
      ),
    );
  }
}

/// Icon over a caption, for secondary transport actions (undo, redo, …).
class LabeledIconButton extends StatelessWidget {
  const LabeledIconButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.active = false,
    this.color,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool active;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final enabled = onPressed != null;
    final fg = !enabled
        ? c.textMuted.withValues(alpha: 0.5)
        : color ?? (active ? c.primaryText : c.textSecondary);
    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      toggled: active ? true : null,
      label: label,
      onTap: onPressed,
      excludeSemantics: true,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 52, minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: active ? c.primary.withValues(alpha: 0.22) : null,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: 22, color: fg),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  style: context.text.labelSmall!.copyWith(color: fg, fontSize: 11.5),
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.fade,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A label, a value and an icon in a compact tile.
class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.label, required this.value, this.icon});

  final String label;
  final String value;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(12)),
        child: Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 16, color: c.primaryText),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: context.text.labelSmall, maxLines: 1),
                  Text(
                    value,
                    style: context.text.titleSmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Centres content and caps its width, so screens don't stretch edge to edge
/// on tablets and in landscape.
class ContentWidth extends StatelessWidget {
  const ContentWidth({super.key, required this.child, this.maxWidth = 720});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}

extension EntranceAnimation on Widget {
  /// A brief fade as content first appears. Deliberately plain: no slide and
  /// no stagger, and nothing at all when the user asked for reduced motion.
  /// [index] is accepted for call-site compatibility and ignored.
  Widget entrance(BuildContext context, {int index = 0}) {
    if (context.reduceMotion) return this;
    return animate().fadeIn(duration: 180.ms, curve: Curves.easeOut);
  }
}

void showSnack(BuildContext context, String message, {SnackBarAction? action}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        action: action,
        // A message with an action would otherwise stay until dismissed.
        persist: false,
        duration: Duration(seconds: action == null ? 3 : 6),
      ),
    );
}

/// Asks before doing something that can't be undone.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  bool destructive = false,
}) async {
  final c = context.colors;
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          style: destructive ? TextButton.styleFrom(foregroundColor: c.danger) : null,
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Asks for one line of text. Returns null if cancelled.
Future<String?> promptText(
  BuildContext context, {
  required String title,
  String initial = '',
  String? hint,
  String confirmLabel = 'Save',
  int maxLength = 60,
}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        maxLength: maxLength,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: hint),
        onSubmitted: (v) => Navigator.pop(context, v.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        TextButton(
          onPressed: () => Navigator.pop(context, controller.text.trim()),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
}

/// Five staff lines with a bar line at each end.
class _StaffPainter extends CustomPainter {
  const _StaffPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.2;
    const lines = 5;
    final gap = (size.height - 16) / (lines - 1);
    for (var i = 0; i < lines; i++) {
      final y = 8 + i * gap;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
    paint.strokeWidth = 1.6;
    canvas.drawLine(const Offset(0, 8), Offset(0, size.height - 8), paint);
    canvas.drawLine(Offset(size.width, 8), Offset(size.width, size.height - 8), paint);
  }

  @override
  bool shouldRepaint(_StaffPainter old) => old.color != color;
}

/// The heading of a tab's root screen: a large serif title, an optional line
/// under it, and actions on the right.
class PageHeader extends StatelessWidget {
  const PageHeader({super.key, required this.title, this.subtitle, this.actions = const []});

  final String title;
  final String? subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 8, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(header: true, child: Text(title, style: context.text.headlineMedium)),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: context.text.bodyMedium),
                ],
              ],
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}

/// A row in a programme-style list: flat, separated from its neighbours by
/// a hairline rather than boxed.
class ListRow extends StatelessWidget {
  const ListRow({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
    this.semanticLabel,
    this.divider = true,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final String? semanticLabel;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final body = Padding(padding: padding, child: child);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: divider ? Border(bottom: BorderSide(color: context.colors.outline)) : null,
      ),
      child: onTap == null
          ? body
          : Semantics(
              label: semanticLabel,
              button: true,
              child: InkWell(onTap: onTap, child: body),
            ),
    );
  }
}
