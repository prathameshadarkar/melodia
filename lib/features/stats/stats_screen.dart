import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/data/activity_repositories.dart';
import '../../core/db/database.dart';
import '../../core/router/routes.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import 'stats_logic.dart';

/// The current time for the stats screen. Tests pin it so "today" is fixed.
final statsClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Practice history: the streak, totals, the last seven days as a bar
/// chart, a calendar of the days practised and the most recent sessions.
class StatsScreen extends ConsumerStatefulWidget {
  const StatsScreen({super.key});

  @override
  ConsumerState<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends ConsumerState<StatsScreen> {
  /// How many sessions the list at the bottom shows.
  static const _recentCount = 20;

  /// Month the calendar shows; null until moved, meaning the current month.
  DateTime? _month;

  @override
  Widget build(BuildContext context) {
    final sessions = ref.watch(sessionsProvider);
    final now = ref.watch(statsClockProvider)();

    return Scaffold(
      appBar: AppBar(title: const Text('Stats and streaks')),
      body: SafeArea(
        child: sessions.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => EmptyState(
            icon: Icons.error_outline_rounded,
            title: 'Could not load your practice history',
            message: 'Nothing has been lost. Try loading it again.',
            action: OutlinedButton(
              onPressed: () => ref.invalidate(sessionsProvider),
              child: const Text('Try again'),
            ),
          ),
          data: (rows) => rows.isEmpty
              ? EmptyState(
                  icon: Icons.insights_rounded,
                  title: 'No practice yet',
                  message:
                      'Play a melody in the Practice tab. Your minutes, accuracy '
                      'and streak will appear here.',
                  action: FilledButton(
                    onPressed: () => context.go(Routes.practice),
                    child: const Text('Go to Practice'),
                  ),
                )
              : _content(context, rows, now),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, List<PracticeSessionRow> rows, DateTime now) {
    final stats = summarizeSessions(rows, now);
    final today = dayOf(now);
    final month = _month ?? DateTime(today.year, today.month);

    final chart = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionLabel('Last 7 days'),
        MCard(
          child: _WeekChart(days: stats.week, today: today),
        ),
      ],
    );
    final calendar = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionLabel('Practice calendar'),
        MCard(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 14),
          child: _StreakCalendar(
            month: month,
            today: today,
            practised: stats.practisedDays,
            onPrevious: () => setState(() => _month = addMonths(month, -1)),
            onNext: sameMonth(month, today)
                ? null
                : () => setState(() => _month = addMonths(month, 1)),
          ),
        ),
      ],
    );
    final recent = rows.take(_recentCount).toList();

    return ContentWidth(
      child: ListView(
        padding: const EdgeInsets.only(top: 8, bottom: 24),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _StreakCard(stats: stats, practisedToday: stats.practisedDays.contains(today)),
                const SizedBox(height: 12),
                MCard(child: _Figures(stats: stats)),
                const SizedBox(height: 22),
                LayoutBuilder(
                  builder: (context, constraints) => constraints.maxWidth >= 640
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: chart),
                            const SizedBox(width: 16),
                            Expanded(child: calendar),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [chart, const SizedBox(height: 22), calendar],
                        ),
                ),
                const SizedBox(height: 22),
                const SectionLabel('Recent sessions'),
              ],
            ),
          ),
          for (final (i, row) in recent.indexed)
            _SessionRow(session: row, today: today, divider: i < recent.length - 1),
        ],
      ),
    );
  }
}

String _plural(int n, String one, String many) => n == 1 ? '$n $one' : '$n $many';

final NumberFormat _grouped = NumberFormat.decimalPattern('en_US');

/// The streak, set large: the one figure this screen is about.
class _StreakCard extends StatelessWidget {
  const _StreakCard({required this.stats, required this.practisedToday});

  final StatsSummary stats;
  final bool practisedToday;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final streak = stats.currentStreak;
    final nudge = streak == 0
        ? 'Practise today to start a streak.'
        : practisedToday
        ? 'Today is counted.'
        : 'Practise today to keep it going.';
    return MCard(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            container: true,
            label: 'Current streak: ${_plural(streak, 'day', 'days')}.',
            excludeSemantics: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Current streak', style: context.text.labelMedium),
                const SizedBox(height: 2),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text('$streak', style: context.numeral(46, weight: FontWeight.w700)),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        streak == 1 ? 'day in a row' : 'days in a row',
                        style: context.text.titleMedium,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 18,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Semantics(
                container: true,
                label: 'Best streak: ${_plural(stats.bestStreak, 'day', 'days')}.',
                excludeSemantics: true,
                child: Text.rich(
                  TextSpan(
                    style: context.text.labelMedium,
                    children: [
                      const TextSpan(text: 'Best '),
                      TextSpan(text: '${stats.bestStreak}', style: context.numeral(15)),
                      TextSpan(text: stats.bestStreak == 1 ? ' day' : ' days'),
                    ],
                  ),
                ),
              ),
              Text(nudge, style: context.text.bodySmall!.copyWith(color: c.textSecondary)),
            ],
          ),
        ],
      ),
    );
  }
}

/// The totals, as a grid of quiet label-and-number pairs in one card.
class _Figures extends StatelessWidget {
  const _Figures({required this.stats});

  final StatsSummary stats;

  @override
  Widget build(BuildContext context) {
    final accuracy = stats.averageAccuracy;
    final figures = [
      _Figure(
        label: 'This week',
        value: _grouped.format(stats.weekMinutes),
        unit: 'min',
        spoken: _plural(stats.weekMinutes, 'minute', 'minutes'),
      ),
      _Figure(
        label: 'All time',
        value: _grouped.format(stats.totalMinutes),
        unit: 'min',
        spoken: _plural(stats.totalMinutes, 'minute', 'minutes'),
      ),
      _Figure(label: 'Sessions', value: _grouped.format(stats.sessionCount)),
      _Figure(label: 'Notes played', value: _grouped.format(stats.notesPlayed)),
      accuracy == null
          ? const _Figure(label: 'Average accuracy', value: 'None', unit: 'scored yet')
          : _Figure(
              label: 'Average accuracy',
              value: '${(accuracy * 100).round()}',
              unit: '%',
              spoken: '${(accuracy * 100).round()} percent',
            ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 600
            ? 5
            : constraints.maxWidth >= 420
            ? 3
            : 2;
        const gap = 12.0;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: 16,
          children: [for (final figure in figures) SizedBox(width: width, child: figure)],
        );
      },
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.value, this.unit, this.spoken});

  final String label;
  final String value;
  final String? unit;

  /// How a screen reader should say the value, when the short form on
  /// screen would not read well.
  final String? spoken;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: '$label: ${spoken ?? [value, ?unit].join(' ')}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: context.text.labelSmall),
          const SizedBox(height: 4),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(text: value, style: context.numeral(22)),
                if (unit != null) TextSpan(text: ' $unit', style: context.text.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Minutes per day as thin bars: the number on top, the day's initial below.
class _WeekChart extends StatelessWidget {
  const _WeekChart({required this.days, required this.today});

  final List<DayMinutes> days;
  final DateTime today;

  /// Height of the tallest bar.
  static const double _barMax = 112;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final narrow = MaterialLocalizations.of(context).narrowWeekdays;
    final most = days.fold(0, (m, d) => math.max(m, d.minutes));
    // Room for the number above the tallest bar, at the user's text size.
    final labelBand = MediaQuery.textScalerOf(context).scale(13) * 1.1 + 6;

    return Column(
      children: [
        SizedBox(
          height: _barMax + labelBand,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final day in days)
                Expanded(
                  child: _Bar(
                    day: day,
                    isToday: day.day == today,
                    height: day.minutes == 0 ? 0 : math.max(4, _barMax * day.minutes / most),
                  ),
                ),
            ],
          ),
        ),
        Container(height: 1, color: c.outline),
        const SizedBox(height: 8),
        ExcludeSemantics(
          child: Row(
            children: [
              for (final day in days)
                Expanded(
                  child: Text(
                    narrow[day.day.weekday % 7],
                    textAlign: TextAlign.center,
                    style: day.day == today
                        ? context.text.labelMedium!.copyWith(
                            color: c.text,
                            fontWeight: FontWeight.w700,
                          )
                        : context.text.labelSmall,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.day, required this.isToday, required this.height});

  final DayMinutes day;
  final bool isToday;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final description =
        '${DateFormat.EEEE('en_US').format(day.day)}${isToday ? ', today' : ''}, '
        '${_plural(day.minutes, 'minute', 'minutes')}';
    return Tooltip(
      message: description,
      excludeFromSemantics: true,
      child: Semantics(
        container: true,
        label: description,
        excludeSemantics: true,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Text(
              '${day.minutes}',
              maxLines: 1,
              style: context.numeral(
                13,
                weight: day.minutes == 0 ? FontWeight.w500 : FontWeight.w600,
                color: day.minutes == 0 ? c.textMuted : c.text,
              ),
            ),
            const SizedBox(height: 4),
            Container(
              width: 22,
              height: height,
              decoration: BoxDecoration(
                color: c.primaryMark,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A month grid: a filled circle on each day practised, a ring round today.
class _StreakCalendar extends StatelessWidget {
  const _StreakCalendar({
    required this.month,
    required this.today,
    required this.practised,
    required this.onPrevious,
    required this.onNext,
  });

  final DateTime month;
  final DateTime today;
  final Set<DateTime> practised;
  final VoidCallback onPrevious;

  /// Null in the current month: there is nothing later to show.
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final localizations = MaterialLocalizations.of(context);
    final firstDay = localizations.firstDayOfWeekIndex;
    final cells = monthCells(month, firstDayOfWeek: firstDay);

    return Column(
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Previous month',
              onPressed: onPrevious,
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            Expanded(
              child: Semantics(
                container: true,
                liveRegion: true,
                child: Text(
                  localizations.formatMonthYear(month),
                  textAlign: TextAlign.center,
                  style: context.text.titleMedium,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Next month',
              onPressed: onNext,
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ExcludeSemantics(
          child: Row(
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: Text(
                    localizations.narrowWeekdays[(firstDay + i) % 7],
                    textAlign: TextAlign.center,
                    style: context.text.labelSmall,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        for (var row = 0; row < cells.length ~/ 7; row++)
          Row(
            children: [
              for (final day in cells.sublist(row * 7, row * 7 + 7))
                Expanded(
                  child: day == null
                      ? const SizedBox(height: _DayCell.height)
                      : _DayCell(
                          day: day,
                          practised: practised.contains(day),
                          isToday: day == today,
                          isFuture: day.isAfter(today),
                        ),
                ),
            ],
          ),
        const SizedBox(height: 10),
        const Wrap(
          spacing: 20,
          runSpacing: 6,
          alignment: WrapAlignment.center,
          children: [
            _LegendItem(label: 'Practised', practised: true),
            _LegendItem(label: 'Today', today: true),
          ],
        ),
      ],
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.practised,
    required this.isToday,
    required this.isFuture,
  });

  static const double height = 44;

  final DateTime day;
  final bool practised;
  final bool isToday;
  final bool isFuture;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final date = MaterialLocalizations.of(context).formatFullDate(day);
    final label = [
      date,
      if (isToday) 'today',
      if (!isFuture) practised ? 'practised' : 'no practice',
    ].join(', ');
    return Semantics(
      container: true,
      label: label,
      excludeSemantics: true,
      child: SizedBox(
        height: height,
        child: Center(
          child: _DayMark(
            practised: practised,
            today: isToday,
            size: 38,
            child: Text(
              '${day.day}',
              style: context.numeral(
                13.5,
                weight: practised || isToday ? FontWeight.w700 : FontWeight.w500,
                color: practised
                    ? c.onPrimary
                    : isFuture
                    ? c.textMuted
                    : c.text,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The mark behind a day number: a filled disc when practised, an outer
/// ring for today. The two differ in shape, not only in colour.
class _DayMark extends StatelessWidget {
  const _DayMark({required this.practised, required this.today, required this.size, this.child});

  final bool practised;
  final bool today;
  final double size;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ring = size * 0.055;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: today ? Border.all(color: c.text, width: math.max(1.5, ring)) : null,
      ),
      child: Container(
        width: size * 0.78,
        height: size * 0.78,
        alignment: Alignment.center,
        // The lighter edge keeps the disc distinct on a card, where the
        // fill alone is close to the surface.
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: practised ? c.primary : null,
          border: practised ? Border.all(color: c.primaryMark, width: 1.5) : null,
        ),
        child: child,
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.label, this.practised = false, this.today = false});

  final String label;
  final bool practised;
  final bool today;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: _DayMark(practised: practised, today: today, size: 16),
        ),
        const SizedBox(width: 8),
        Text(label, style: context.text.bodySmall),
      ],
    );
  }
}

/// One logged session, as a flat row: what it was, then its facts.
class _SessionRow extends StatelessWidget {
  const _SessionRow({required this.session, required this.today, required this.divider});

  final PracticeSessionRow session;
  final DateTime today;
  final bool divider;

  static const _icons = {
    SessionKind.practice: Icons.piano_rounded,
    SessionKind.ear: Icons.hearing_rounded,
    SessionKind.compose: Icons.edit_note_rounded,
  };

  String _date(BuildContext context) {
    final day = dayOf(session.startedAt);
    if (day == today) return 'Today';
    if (day == addDays(today, -1)) return 'Yesterday';
    final localizations = MaterialLocalizations.of(context);
    return day.year == today.year
        ? localizations.formatShortMonthDay(day)
        : localizations.formatMediumDate(day);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final kind = SessionKind.byName(session.kind);
    final label = session.label.trim();
    final accuracy = session.accuracy;
    final length = session.durationSeconds < 60
        ? 'Under 1 min'
        : '${minutesFromSeconds(session.durationSeconds)} min';

    final lengthText = Text(length, style: context.numeral(14));
    final accuracyText = accuracy == null
        ? null
        : Text(
            '${(accuracy * 100).round()}% accuracy',
            style: context.numeral(13, weight: FontWeight.w500, color: c.textSecondary),
          );

    return MergeSemantics(
      child: ListRow(
        divider: divider,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: LayoutBuilder(
          builder: (context, constraints) {
            // The figures sit in a column on the right when there is room;
            // on a narrow screen or with large text they go under the title.
            final roomy = constraints.maxWidth >= MediaQuery.textScalerOf(context).scale(300);
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: ExcludeSemantics(
                    child: Icon(_icons[kind], size: 22, color: c.textSecondary),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // A session logged without a title is named after its kind.
                      Text(
                        label.isEmpty ? kind.label : label,
                        style: context.serif(17.5),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 14,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (label.isNotEmpty) Text(kind.label, style: context.text.labelMedium),
                          Text(_date(context), style: context.text.bodySmall),
                          if (!roomy) ...[lengthText, ?accuracyText],
                        ],
                      ),
                    ],
                  ),
                ),
                if (roomy) ...[
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      lengthText,
                      if (accuracyText != null) ...[const SizedBox(height: 4), accuracyText],
                    ],
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
