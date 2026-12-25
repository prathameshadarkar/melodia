import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/music/quantize.dart';
import '../../core/music/tempo.dart';
import '../../core/providers.dart';
import '../../core/router/routes.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../onboarding/permission_gateway.dart';
import 'app_info.dart';
import 'backup_files.dart';
import 'backup_service.dart';
import 'reminder_service.dart';

/// Settings: appearance, sound, recording, the daily reminder, backups and
/// the about section.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

enum _ImportMode { merge, replace }

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final GlobalKey _exportKey = GlobalKey();
  bool _reminderBusy = false;
  bool _backupBusy = false;

  void _update(AppSettings Function(AppSettings s) change) =>
      ref.read(settingsProvider.notifier).update(change);

  String _time(int hour, int minute) => TimeOfDay(hour: hour, minute: minute).format(context);

  // ---- reminders --------------------------------------------------------

  Future<void> _setReminder(bool on) async {
    if (_reminderBusy) return;
    setState(() => _reminderBusy = true);
    final service = ref.read(reminderServiceProvider);
    try {
      if (on) {
        final allowed = await service.requestPermission();
        if (!mounted) return;
        if (!allowed) {
          _explainNotificationsOff();
          return;
        }
        final s = ref.read(settingsProvider);
        await service.scheduleDaily(hour: s.reminderHour, minute: s.reminderMinute);
        if (!mounted) return;
        _update((s) => s.copyWith(reminderEnabled: true));
        showSnack(
          context,
          'Reminder set for ${_time(s.reminderHour, s.reminderMinute)} every day.',
        );
      } else {
        await service.cancel();
        if (!mounted) return;
        _update((s) => s.copyWith(reminderEnabled: false));
      }
    } catch (_) {
      if (mounted) {
        showSnack(context, on ? 'Could not set the reminder.' : 'Could not turn the reminder off.');
      }
    } finally {
      if (mounted) setState(() => _reminderBusy = false);
    }
  }

  void _explainNotificationsOff() {
    showSnack(
      context,
      'Notifications are turned off for Melodia. Allow them in your system '
      'settings to get reminders.',
      action: SnackBarAction(label: 'Open settings', onPressed: _openSystemSettings),
    );
  }

  Future<void> _openSystemSettings() async {
    var opened = false;
    try {
      opened = await ref.read(permissionGatewayProvider).openSettings();
    } catch (_) {
      opened = false;
    }
    if (!opened && mounted) {
      showSnack(context, 'Could not open settings. Look for Melodia in your system settings.');
    }
  }

  Future<void> _pickReminderTime() async {
    final s = ref.read(settingsProvider);
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: s.reminderHour, minute: s.reminderMinute),
      helpText: 'Reminder time',
    );
    if (picked == null || !mounted) return;
    _update((s) => s.copyWith(reminderHour: picked.hour, reminderMinute: picked.minute));
    if (!ref.read(settingsProvider).reminderEnabled) return;
    try {
      await ref
          .read(reminderServiceProvider)
          .scheduleDaily(hour: picked.hour, minute: picked.minute);
      if (mounted) {
        showSnack(context, 'Reminder moved to ${_time(picked.hour, picked.minute)}.');
      }
    } catch (_) {
      if (mounted) showSnack(context, 'Could not move the reminder.');
    }
  }

  Future<void> _sendTestNotification() async {
    final service = ref.read(reminderServiceProvider);
    try {
      final allowed = await service.requestPermission();
      if (!mounted) return;
      if (!allowed) {
        _explainNotificationsOff();
        return;
      }
      await service.showTest();
      if (mounted) showSnack(context, 'Test notification sent.');
    } catch (_) {
      if (mounted) showSnack(context, 'Could not send a test notification.');
    }
  }

  // ---- backup -----------------------------------------------------------

  Future<void> _exportBackup() async {
    if (_backupBusy) return;
    setState(() => _backupBusy = true);
    try {
      final json = await ref.read(backupServiceProvider).exportJson();
      // The share sheet on a tablet points at the row that was tapped.
      final box = _exportKey.currentContext?.findRenderObject();
      final origin = box is RenderBox && box.hasSize
          ? box.localToGlobal(Offset.zero) & box.size
          : null;
      await ref
          .read(backupFilesProvider)
          .shareJson(
            fileName: backupFileName(DateTime.now()),
            contents: const JsonEncoder.withIndent(' ').convert(json),
            origin: origin,
          );
    } catch (_) {
      if (mounted) showSnack(context, 'Could not export the backup.');
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _importBackup() async {
    if (_backupBusy) return;
    setState(() => _backupBusy = true);
    try {
      await _runImport();
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _runImport() async {
    final service = ref.read(backupServiceProvider);
    final Map<String, Object?> json;
    final BackupContents contents;
    try {
      final picked = await ref.read(backupFilesProvider).pickJson();
      if (picked == null) return;
      json = _decode(picked.contents);
      contents = service.read(json);
    } on FormatException catch (e) {
      if (mounted) showSnack(context, e.message);
      return;
    } catch (_) {
      if (mounted) showSnack(context, 'Could not open that file.');
      return;
    }
    if (!mounted) return;
    if (contents.counts.isEmpty) {
      showSnack(context, 'That backup is empty, so there is nothing to import.');
      return;
    }

    final mode = await showDialog<_ImportMode>(
      context: context,
      builder: (context) => _ImportDialog(contents: contents),
    );
    if (mode == null || !mounted) return;
    if (mode == _ImportMode.replace) {
      final sure = await confirm(
        context,
        title: 'Replace what is on this device?',
        message:
            'This deletes the compositions, collections, comments, practice '
            'history and likes on this device'
            '${contents.settings.isEmpty ? '' : ', and resets your settings'}, '
            'then puts the backup in their place. Voice memos are kept. '
            'This cannot be undone.',
        confirmLabel: 'Replace',
        destructive: true,
      );
      if (!sure || !mounted) return;
    }

    final reminderWasOn = ref.read(settingsProvider).reminderEnabled;
    final BackupImportResult result;
    try {
      result = await service.importJson(json, replace: mode == _ImportMode.replace);
    } on FormatException catch (e) {
      if (mounted) showSnack(context, e.message);
      return;
    } catch (_) {
      if (mounted) {
        showSnack(context, 'The import failed. Nothing on this device was changed.');
      }
      return;
    }
    if (result.imported.settings > 0) await _applyImportedSettings(reminderWasOn);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => _ImportedDialog(result: result),
    );
  }

  static Map<String, Object?> _decode(String text) {
    Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      decoded = null;
    }
    if (decoded is! Map<String, Object?>) {
      throw const FormatException('This file is not a Melodia backup.');
    }
    return decoded;
  }

  /// Makes the running app match the settings an import just wrote: the
  /// theme and other choices straight away, and the reminder on this device.
  Future<void> _applyImportedSettings(bool reminderWasOn) async {
    final db = ref.read(databaseProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final reminders = ref.read(reminderServiceProvider);
    // Being in Settings means setup is finished, whatever the backup says.
    await db.writeSetting('onboarded', 'true');
    final stored = await db.readAllSettings();
    notifier.update((_) => AppSettings.fromMap(stored));

    final s = ref.read(settingsProvider);
    try {
      if (s.reminderEnabled) {
        // The schedule lives on the device, not in the backup.
        if (await reminders.requestPermission()) {
          await reminders.scheduleDaily(hour: s.reminderHour, minute: s.reminderMinute);
        } else {
          notifier.update((s) => s.copyWith(reminderEnabled: false));
        }
      } else if (reminderWasOn) {
        await reminders.cancel();
      }
    } catch (_) {
      notifier.update((s) => s.copyWith(reminderEnabled: false));
    }
  }

  // ---- quantize ---------------------------------------------------------

  Future<void> _pickLevel(SkillLevel current) async {
    final level = await showModalBottomSheet<SkillLevel>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final level in SkillLevel.values)
              ListTile(
                title: Text(level.label),
                subtitle: Text(level.description),
                selected: level == current,
                trailing: level == current
                    ? const Icon(Icons.check_rounded, semanticLabel: 'Current')
                    : null,
                onTap: () => Navigator.pop(context, level),
              ),
          ],
        ),
      ),
    );
    if (level != null) _update((s) => s.copyWith(skillLevel: level));
  }

  Future<void> _pickQuantize() async {
    final current = ref.read(settingsProvider).recordQuantize;
    final picked = await showDialog<QuantizeGrid>(
      context: context,
      builder: (context) => _QuantizeDialog(current: current),
    );
    if (picked != null) _update((s) => s.copyWith(recordQuantize: picked));
  }

  // ---- build ------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final c = context.colors;
    final quantize = settings.recordQuantize;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: ContentWidth(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              _Group(
                title: 'Appearance',
                children: [
                  RadioGroup<AppThemeMode>(
                    groupValue: settings.themeMode,
                    onChanged: (mode) {
                      if (mode != null) _update((s) => s.copyWith(themeMode: mode));
                    },
                    child: Column(
                      children: [
                        for (final mode in AppThemeMode.values)
                          RadioListTile<AppThemeMode>(
                            value: mode,
                            title: Text(mode.label),
                            subtitle: Text(mode.description),
                          ),
                      ],
                    ),
                  ),
                  SwitchListTile(
                    secondary: const Icon(Icons.animation_rounded),
                    title: const Text('Reduce motion'),
                    subtitle: const Text('Shortens or skips animations'),
                    value: settings.reduceMotion,
                    onChanged: (v) => _update((s) => s.copyWith(reduceMotion: v)),
                  ),
                ],
              ),
              _Group(
                title: 'Sound',
                children: [
                  ListTile(
                    leading: const Icon(Icons.piano_rounded),
                    title: const Text('Default instrument'),
                    subtitle: Text(settings.defaultInstrument.label),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push(Routes.instruments),
                  ),
                  _TempoSetting(
                    bpm: settings.defaultBpm,
                    onChanged: (bpm) => _update((s) => s.copyWith(defaultBpm: bpm)),
                  ),
                  ListTile(
                    leading: const Icon(Icons.timer_outlined),
                    title: const Text('Latency'),
                    subtitle: const Text(
                      'Lines up recordings and practice scores with what you hear',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Semantics(
                          label: '${settings.latencyMs} milliseconds',
                          excludeSemantics: true,
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(text: '${settings.latencyMs}', style: context.numeral(15)),
                                TextSpan(text: ' ms', style: context.text.labelMedium),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(Icons.chevron_right_rounded),
                      ],
                    ),
                    onTap: () => context.push(Routes.latency),
                  ),
                ],
              ),
              _Group(
                title: 'Recording',
                children: [
                  SwitchListTile(
                    secondary: const Icon(Icons.looks_one_outlined),
                    title: const Text('Count-in'),
                    subtitle: const Text('One bar of clicks before recording starts'),
                    value: settings.countIn,
                    onChanged: (v) => _update((s) => s.copyWith(countIn: v)),
                  ),
                  SwitchListTile(
                    secondary: const Icon(Icons.av_timer_rounded),
                    title: const Text('Metronome while recording'),
                    subtitle: const Text('Keeps the click going as you play'),
                    value: settings.recordMetronome,
                    onChanged: (v) => _update((s) => s.copyWith(recordMetronome: v)),
                  ),
                  ListTile(
                    leading: const Icon(Icons.grid_on_rounded),
                    title: const Text('Quantize recordings'),
                    subtitle: Text(_quantizeDetail(quantize)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(quantize.label, style: context.numeral(15)),
                        const SizedBox(width: 4),
                        const Icon(Icons.chevron_right_rounded),
                      ],
                    ),
                    onTap: _pickQuantize,
                  ),
                ],
              ),
              _Group(
                title: 'Practice',
                children: [
                  ListTile(
                    leading: const Icon(Icons.school_outlined),
                    title: const Text('Level'),
                    subtitle: const Text('Sets how hard ear training is'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(settings.skillLevel.label, style: context.text.labelLarge),
                        const SizedBox(width: 4),
                        const Icon(Icons.chevron_right_rounded),
                      ],
                    ),
                    onTap: () => _pickLevel(settings.skillLevel),
                  ),
                ],
              ),
              _Group(
                title: 'Reminders',
                children: [
                  SwitchListTile(
                    secondary: const Icon(Icons.notifications_outlined),
                    title: const Text('Practice reminder'),
                    subtitle: const Text('One notification a day'),
                    value: settings.reminderEnabled,
                    onChanged: _reminderBusy ? null : _setReminder,
                  ),
                  ListTile(
                    leading: const Icon(Icons.schedule_rounded),
                    title: const Text('Reminder time'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _time(settings.reminderHour, settings.reminderMinute),
                          style: context.numeral(15),
                        ),
                        const SizedBox(width: 4),
                        const Icon(Icons.chevron_right_rounded),
                      ],
                    ),
                    onTap: _pickReminderTime,
                  ),
                  ListTile(
                    leading: const Icon(Icons.notification_add_outlined),
                    title: const Text('Send a test notification'),
                    subtitle: const Text('Shows what the reminder looks like'),
                    onTap: _sendTestNotification,
                  ),
                ],
              ),
              _Group(
                title: 'Data',
                children: [
                  ListTile(
                    key: _exportKey,
                    leading: const Icon(Icons.ios_share_rounded),
                    title: const Text('Export backup'),
                    subtitle: const Text(
                      'Saves your compositions, collections, comments, practice '
                      'history, likes and settings as one file. Voice memo '
                      'recordings are not included.',
                    ),
                    enabled: !_backupBusy,
                    onTap: _exportBackup,
                  ),
                  ListTile(
                    leading: const Icon(Icons.file_open_outlined),
                    title: const Text('Import backup'),
                    subtitle: const Text(
                      'Brings back a Melodia backup file. Voice memos are not '
                      'imported.',
                    ),
                    enabled: !_backupBusy,
                    onTap: _importBackup,
                  ),
                ],
              ),
              _Group(
                title: 'About',
                children: [
                  ListTile(
                    leading: const Icon(Icons.music_note_rounded),
                    title: Text(kAppName, style: context.serif(19)),
                    subtitle: const Text('Version $kAppVersion'),
                  ),
                  Semantics(
                    container: true,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                      child: Text(
                        'All sounds are synthesized by the app. The Inter and DM '
                        'Serif Display fonts, and the Bravura music font used for '
                        'sheet music, are used under the SIL Open Font License.',
                        style: context.text.bodySmall!.copyWith(color: c.textSecondary),
                      ),
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.description_outlined),
                    title: const Text('Open-source licences'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => showLicensePage(
                      context: context,
                      applicationName: kAppName,
                      applicationVersion: kAppVersion,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What each quantize choice does to a recording, in words.
String _quantizeDetail(QuantizeGrid grid) => switch (grid) {
  QuantizeGrid.off => 'Notes stay exactly where you played them',
  QuantizeGrid.whole => 'Notes snap to whole bars',
  QuantizeGrid.half => 'Notes snap to half notes',
  QuantizeGrid.quarter => 'Notes snap to the beat',
  QuantizeGrid.eighth => 'Notes snap to eighth notes',
  QuantizeGrid.eighthTriplet => 'Notes snap to eighth-note triplets',
  QuantizeGrid.sixteenth => 'Notes snap to sixteenth notes',
  QuantizeGrid.thirtySecond => 'Notes snap to thirty-second notes',
};

/// A titled group of settings in one card, rows divided by hairlines.
class _Group extends StatelessWidget {
  const _Group({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionLabel(title),
          MCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, child) in children.indexed) ...[
                  if (i > 0) const Divider(indent: 16, endIndent: 16),
                  child,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The default tempo, written like a score: the Italian marking beside the
/// number, with a slider and one-step buttons.
class _TempoSetting extends StatelessWidget {
  const _TempoSetting({required this.bpm, required this.onChanged});

  static const int _min = 30;
  static const int _max = 300;

  final int bpm;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final listTile = ListTileTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 4, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MergeSemantics(
            child: Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.speed_rounded, color: c.textSecondary),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Styled as a ListTile styles its own title and subtitle.
                        Text(
                          'Default tempo',
                          style: listTile.titleTextStyle?.copyWith(color: listTile.textColor),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'New compositions and the metronome start here',
                          style: listTile.subtitleTextStyle?.copyWith(color: listTile.textColor),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Semantics(
                    label: '${tempoMarking(bpm)}, $bpm beats per minute',
                    excludeSemantics: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text('$bpm', style: context.numeral(20)),
                        Text(tempoMarking(bpm), style: context.marking()),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Row(
            children: [
              IconButton(
                tooltip: 'Slower',
                onPressed: bpm > _min ? () => onChanged(bpm - 1) : null,
                icon: const Icon(Icons.remove_rounded),
              ),
              Expanded(
                // Named for screen readers: "Default tempo, 120 beats per
                // minute, slider".
                child: MergeSemantics(
                  child: Semantics(
                    label: 'Default tempo',
                    child: Slider(
                      value: bpm.clamp(_min, _max).toDouble(),
                      min: _min.toDouble(),
                      max: _max.toDouble(),
                      divisions: _max - _min,
                      semanticFormatterCallback: (v) => '${v.round()} beats per minute',
                      onChanged: (v) => onChanged(v.round()),
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Faster',
                onPressed: bpm < _max ? () => onChanged(bpm + 1) : null,
                icon: const Icon(Icons.add_rounded),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Choosing the quantize grid for recordings.
class _QuantizeDialog extends StatelessWidget {
  const _QuantizeDialog({required this.current});

  final QuantizeGrid current;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Quantize recordings'),
      contentPadding: const EdgeInsets.fromLTRB(0, 12, 0, 0),
      scrollable: true,
      content: RadioGroup<QuantizeGrid>(
        groupValue: current,
        onChanged: (grid) => Navigator.pop(context, grid),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final grid in QuantizeGrid.values)
              RadioListTile<QuantizeGrid>(
                value: grid,
                title: Text(grid.label),
                subtitle: Text(_quantizeDetail(grid)),
              ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel'))],
    );
  }
}

/// The counts in [counts] that are above zero, as "3 compositions" lines.
List<(int, String)> _countLines(BackupCounts counts) => [
  (counts.compositions, counts.compositions == 1 ? 'composition' : 'compositions'),
  (counts.collections, counts.collections == 1 ? 'collection' : 'collections'),
  (counts.comments, counts.comments == 1 ? 'comment' : 'comments'),
  (counts.sessions, counts.sessions == 1 ? 'practice session' : 'practice sessions'),
  (counts.likes, counts.likes == 1 ? 'liked post' : 'liked posts'),
  (counts.settings, counts.settings == 1 ? 'setting' : 'settings'),
].where((line) => line.$1 > 0).toList();

class _CountList extends StatelessWidget {
  const _CountList({required this.counts});

  final BackupCounts counts;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (count, label) in _countLines(counts))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: MergeSemantics(
              child: Row(
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 44),
                    child: Text('$count', style: context.numeral(16), textAlign: TextAlign.end),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      label,
                      style: context.text.bodyMedium!.copyWith(color: context.colors.text),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

String _memoNote(int memos) => memos == 1
    ? 'The file also lists 1 voice memo. Recordings are not part of a backup, '
          'so it is not imported.'
    : 'The file also lists $memos voice memos. Recordings are not part of a '
          'backup, so they are not imported.';

/// Shows what a backup holds and asks whether to merge it or replace with it.
class _ImportDialog extends StatelessWidget {
  const _ImportDialog({required this.contents});

  final BackupContents contents;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final exportedAt = contents.exportedAt;
    final counts = contents.counts;
    return AlertDialog(
      title: const Text('Import this backup?'),
      scrollable: true,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            exportedAt == null
                ? 'This backup contains:'
                : 'This backup was made on '
                      '${MaterialLocalizations.of(context).formatMediumDate(exportedAt.toLocal())}. '
                      'It contains:',
          ),
          const SizedBox(height: 10),
          _CountList(counts: counts),
          if (counts.memos > 0) ...[
            const SizedBox(height: 10),
            Text(_memoNote(counts.memos), style: context.text.bodySmall),
          ],
          const SizedBox(height: 14),
          const Text(
            'Merge adds these to what is on this device and updates anything '
            'that is already here. Replace deletes what is on this device first.',
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        TextButton(
          onPressed: () => Navigator.pop(context, _ImportMode.replace),
          style: TextButton.styleFrom(foregroundColor: c.danger),
          child: const Text('Replace'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _ImportMode.merge),
          child: const Text('Merge'),
        ),
      ],
    );
  }
}

/// Reports what an import wrote.
class _ImportedDialog extends StatelessWidget {
  const _ImportedDialog({required this.result});

  final BackupImportResult result;

  @override
  Widget build(BuildContext context) {
    final counts = result.imported;
    return AlertDialog(
      title: const Text('Backup imported'),
      scrollable: true,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            result.replaced
                ? 'What was on this device has been replaced with:'
                : 'Added to this device, or updated:',
          ),
          const SizedBox(height: 10),
          _CountList(counts: counts),
          if (counts.memos > 0) ...[
            const SizedBox(height: 10),
            Text(_memoNote(counts.memos), style: context.text.bodySmall),
          ],
        ],
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))],
    );
  }
}
