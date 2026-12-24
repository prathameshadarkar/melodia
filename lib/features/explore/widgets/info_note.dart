import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

/// A short plain-language notice with an icon, for things the user should
/// know about a screen: "these are sample posts", "saved on this device".
/// Flat; wrap it in an `MCard` where it should stand out.
class InfoNote extends StatelessWidget {
  const InfoNote(this.text, {super.key, this.icon = Icons.info_outline_rounded});

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: ExcludeSemantics(child: Icon(icon, size: 18, color: c.primaryText)),
        ),
        const SizedBox(width: 12),
        Expanded(child: Text(text, style: context.text.bodyMedium)),
      ],
    );
  }
}
