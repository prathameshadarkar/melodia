import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import 'profile_logic.dart';

/// A full-screen form for the user's display name, handle, bio, avatar
/// emoji and avatar colour. Saving writes them to settings and closes the
/// page with `true`; closing any other way changes nothing.
class EditProfilePage extends ConsumerStatefulWidget {
  const EditProfilePage({super.key});

  @override
  ConsumerState<EditProfilePage> createState() => _EditProfilePageState();
}

class _EditProfilePageState extends ConsumerState<EditProfilePage> {
  final GlobalKey<FormState> _form = GlobalKey<FormState>();
  final ScrollController _scroll = ScrollController();
  late final TextEditingController _name;
  late final TextEditingController _handle;
  late final TextEditingController _bio;
  late String _emoji;
  late int _color;

  /// What was saved when the page opened. It may predate the lists of
  /// choices (an older install, a restored backup), so it stays on offer.
  late final String _savedEmoji;
  late final int _savedColor;

  @override
  void initState() {
    super.initState();
    final settings = ref.read(settingsProvider);
    _name = TextEditingController(text: settings.displayName);
    _handle = TextEditingController(text: sanitizeHandleBody(settings.handle));
    _bio = TextEditingController(text: settings.bio);
    _emoji = _savedEmoji = settings.avatarEmoji;
    _color = _savedColor = settings.avatarColor;
  }

  @override
  void dispose() {
    _scroll.dispose();
    _name.dispose();
    _handle.dispose();
    _bio.dispose();
    super.dispose();
  }

  void _save() {
    if (!_form.currentState!.validate()) {
      // The text fields are at the top; bring their messages into view.
      if (_scroll.hasClients && _scroll.offset > 0) {
        if (context.reduceMotion) {
          _scroll.jumpTo(0);
        } else {
          _scroll.animateTo(0, duration: const Duration(milliseconds: 240), curve: Curves.easeOut);
        }
      }
      return;
    }
    ref
        .read(settingsProvider.notifier)
        .update(
          (s) => s.copyWith(
            displayName: _name.text.trim(),
            handle: normalizeHandle(_handle.text),
            bio: _bio.text.trim(),
            avatarEmoji: _emoji,
            avatarColor: _color,
          ),
        );
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final emojis = [if (!kAvatarEmojis.contains(_savedEmoji)) _savedEmoji, ...kAvatarEmojis];
    final colors = [
      if (!kAvatarColors.any((c) => c.value == _savedColor))
        AvatarColor(_savedColor, 'Current colour'),
      ...kAvatarColors,
    ];

    final preview = Center(
      child: EmojiAvatar(emoji: _emoji, size: 88, color: Color(_color)),
    );
    // "8/30" under each field, in figures that keep their width as they change.
    final counterStyle = context.numeral(
      12,
      weight: FontWeight.w500,
      color: context.colors.textMuted,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Edit profile'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(onPressed: _save, child: const Text('Save changes')),
          ),
        ],
      ),
      body: SafeArea(
        child: ContentWidth(
          child: LayoutBuilder(
            builder: (context, body) {
              // With room to spare the preview stays put above the form, so
              // it can be watched while choosing further down. When there is
              // little (a phone on its side, a keyboard on a small screen) it
              // scrolls with the form instead.
              final pinPreview = body.maxHeight >= 300;
              return Column(
                children: [
                  if (pinPreview)
                    Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 12), child: preview),
                  Expanded(
                    child: Form(
                      key: _form,
                      // Not a lazy list: every field stays mounted, so saving
                      // checks all of them wherever the form is scrolled to.
                      child: SingleChildScrollView(
                        controller: _scroll,
                        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (!pinPreview) ...[preview, const SizedBox(height: 20)],
                            _Labelled(
                              key: const ValueKey('profile-name'),
                              label: 'Display name',
                              child: TextFormField(
                                controller: _name,
                                maxLength: kDisplayNameMaxLength,
                                textCapitalization: TextCapitalization.words,
                                textInputAction: TextInputAction.next,
                                autovalidateMode: AutovalidateMode.onUserInteraction,
                                validator: (value) => validateDisplayName(value ?? ''),
                                decoration: InputDecoration(
                                  hintText: 'What to call you',
                                  counterStyle: counterStyle,
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            _Labelled(
                              key: const ValueKey('profile-handle'),
                              label: 'Handle',
                              child: TextFormField(
                                controller: _handle,
                                // The "@" is fixed in front, so it can't be typed away.
                                maxLength: kHandleMaxLength - 1,
                                inputFormatters: const [HandleInputFormatter()],
                                autocorrect: false,
                                enableSuggestions: false,
                                textCapitalization: TextCapitalization.none,
                                textInputAction: TextInputAction.next,
                                autovalidateMode: AutovalidateMode.onUserInteraction,
                                validator: (value) => validateHandle(normalizeHandle(value ?? '')),
                                decoration: InputDecoration(
                                  prefixText: '@',
                                  helperText: 'Lower-case letters, digits, dots and underscores',
                                  helperMaxLines: 2,
                                  counterStyle: counterStyle,
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            _Labelled(
                              key: const ValueKey('profile-bio'),
                              label: 'Bio',
                              child: TextFormField(
                                controller: _bio,
                                maxLength: kBioMaxLength,
                                minLines: 2,
                                maxLines: 4,
                                textCapitalization: TextCapitalization.sentences,
                                decoration: InputDecoration(
                                  hintText: 'A line or two about your music',
                                  counterStyle: counterStyle,
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            const SectionLabel('Avatar'),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final emoji in emojis)
                                  _EmojiChoice(
                                    emoji: emoji,
                                    selected: emoji == _emoji,
                                    onTap: () => setState(() => _emoji = emoji),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 20),
                            const SectionLabel('Colour'),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final color in colors)
                                  _ColorChoice(
                                    color: color,
                                    selected: color.value == _color,
                                    onTap: () => setState(() => _color = color.value),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// A text field with its name written above it. The name is read out as
/// part of the field, not as a separate line.
class _Labelled extends StatelessWidget {
  const _Labelled({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 6),
            child: Text(label, style: context.text.labelMedium),
          ),
          child,
        ],
      ),
    );
  }
}

/// The tick that marks the chosen emoji or colour, readable on any swatch
/// because it brings its own background.
class _SelectedTick extends StatelessWidget {
  const _SelectedTick();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        color: c.primary,
        shape: BoxShape.circle,
        border: Border.all(color: c.bg, width: 2),
      ),
      child: Icon(Icons.check_rounded, size: 12, color: c.onPrimary),
    );
  }
}

class _EmojiChoice extends StatelessWidget {
  const _EmojiChoice({required this.emoji, required this.selected, required this.onTap});

  final String emoji;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final shape = BorderRadius.circular(16);
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: 'Avatar $emoji',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: selected ? c.primary.withValues(alpha: c.isDark ? 0.28 : 0.14) : c.card,
        shape: RoundedRectangleBorder(
          borderRadius: shape,
          side: BorderSide(color: selected ? c.primaryText : c.outline, width: selected ? 2 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 56,
            height: 56,
            child: Stack(
              children: [
                Center(child: Text(emoji, style: const TextStyle(fontSize: 26))),
                if (selected) const Positioned(top: 3, right: 3, child: _SelectedTick()),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ColorChoice extends StatelessWidget {
  const _ColorChoice({required this.color, required this.selected, required this.onTap});

  final AvatarColor color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: color.name,
      excludeSemantics: true,
      onTap: onTap,
      child: Tooltip(
        message: color.name,
        child: InkResponse(
          onTap: onTap,
          radius: 30,
          child: SizedBox(
            width: 56,
            height: 56,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // A ring in the text colour around the chosen swatch.
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: selected ? c.text : Colors.transparent, width: 2),
                  ),
                ),
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: Color(color.value),
                    shape: BoxShape.circle,
                    border: Border.all(color: c.outline),
                  ),
                ),
                if (selected) const Positioned(top: 2, right: 2, child: _SelectedTick()),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
