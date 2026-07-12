import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';
import 'student_widgets.dart';

/// The Memory Timeline.
///
/// Learned → forgot → revised → mastered, with real dates. Most apps show a
/// student what they did; this shows them what happened to what they knew — and
/// forgetting is a first-class event on it, not a gap in the record.
class TimelineScreen extends ConsumerWidget {
  const TimelineScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final timeline = ref.watch(timelineProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Memory Timeline')),
      body: SafeArea(
        top: false,
        child: timeline.when(
          loading: () => const Loading(message: 'Reading your history…'),
          error: (error, _) => ErrorState(
            error: error,
            onRetry: () => ref.invalidate(timelineProvider),
          ),
          data: (data) {
            final events = (data['events'] as List? ?? [])
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
            final history = (data['dna_history'] as List? ?? [])
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();

            if (events.isEmpty && history.isEmpty) {
              return RefreshIndicator(
                onRefresh: () async => ref.invalidate(timelineProvider),
                child: ListView(
                  children: [
                    SizedBox(
                        height: MediaQuery.sizeOf(context).height * 0.12),
                    EmptyState(
                      icon: Icons.timeline_rounded,
                      title: 'Nothing to remember yet',
                      message:
                          'Every concept you learn, forget, revise and finally '
                          'master lands here with the date it happened. Sit one '
                          'paper and the first entries appear.',
                      action: OutlinedButton.icon(
                        onPressed: () => ref
                            .read(studentTabProvider.notifier)
                            .state = tabExam,
                        icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                        label: const Text('Take a Dream Exam'),
                      ),
                    ),
                  ],
                ),
              );
            }

            return RefreshIndicator(
              onRefresh: () async => ref.invalidate(timelineProvider),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
                children: [
                  if (history.length >= 2) ...[
                    Reveal(child: _Growth(history)),
                    Gap.xl,
                  ],
                  if (events.isNotEmpty)
                    Reveal(
                      delay: const Duration(milliseconds: 80),
                      child: _Events(events),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Growth
// ---------------------------------------------------------------------------

const _trackedMetrics = <(String, String, Color)>[
  ('exam_readiness', 'Exam readiness', AppTheme.student),
  ('confidence', 'Confidence', AppTheme.info),
  ('memory_retention', 'Memory retention', AppTheme.good),
  ('consistency', 'Consistency', AppTheme.parent),
];

class _Growth extends StatelessWidget {
  const _Growth(this.history);

  final List<Map<String, dynamic>> history;

  List<double> _series(String key) => [
        for (final entry in history)
          if (entry[key] is num) (entry[key] as num).toDouble(),
      ];

  @override
  Widget build(BuildContext context) {
    final series = <(String, List<double>, Color)>[
      for (final (key, label, color) in _trackedMetrics)
        if (_series(key).length >= 2) (label, _series(key), color),
    ];

    if (series.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          'How you have changed',
          subtitle: 'Across ${history.length} snapshots of your twin',
        ),
        for (final (label, values, color) in series) ...[
          Panel(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(label,
                          style: Theme.of(context).textTheme.titleMedium),
                    ),
                    _Delta(values: values, color: color),
                  ],
                ),
                TrendLine(values: values, color: color, height: 64),
              ],
            ),
          ),
          Gap.m,
        ],
      ],
    );
  }
}

class _Delta extends StatelessWidget {
  const _Delta({required this.values, required this.color});

  final List<double> values;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final change = (values.last - values.first) * 100;
    final rounded = change.round();
    final up = rounded > 0;
    final flat = rounded == 0;

    return Row(
      children: [
        Text(
          '${(values.last * 100).round()}%',
          style: Theme.of(context)
              .textTheme
              .titleMedium
              ?.copyWith(color: color, fontWeight: FontWeight.w800),
        ),
        const SizedBox(width: 8),
        Pill(
          flat ? 'no change' : '${up ? '+' : ''}$rounded pts',
          color: flat
              ? AppTheme.inkFaint
              : (up ? AppTheme.good : AppTheme.critical),
          icon: flat
              ? null
              : (up
                  ? Icons.arrow_upward_rounded
                  : Icons.arrow_downward_rounded),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Events
// ---------------------------------------------------------------------------

(IconData, Color, String) _eventVisual(String event) => switch (event) {
      'learned' => (Icons.school_rounded, AppTheme.student, 'Learned'),
      'practised' => (Icons.edit_note_rounded, AppTheme.info, 'Practised'),
      'forgot' => (Icons.trending_down_rounded, AppTheme.critical, 'Forgot'),
      'revised' => (Icons.history_rounded, AppTheme.warning, 'Revised'),
      'mastered' => (Icons.verified_rounded, AppTheme.good, 'Mastered'),
      'misconception' => (
          Icons.psychology_alt_rounded,
          AppTheme.critical,
          'Misconception'
        ),
      _ => (Icons.circle_outlined, AppTheme.inkFaint, prettyKey(event)),
    };

class _Events extends StatelessWidget {
  const _Events(this.events);

  final List<Map<String, dynamic>> events;

  @override
  Widget build(BuildContext context) {
    // Newest first, undated last — an event without a date cannot be placed on a
    // timeline, so it is shown but never given a month it did not happen in.
    final dated = <(DateTime, Map<String, dynamic>)>[];
    final undated = <Map<String, dynamic>>[];

    for (final event in events) {
      final raw = pickString(event, ['occurred_at', 'created_at', 'date']);
      final when = raw == null ? null : DateTime.tryParse(raw);
      if (when == null) {
        undated.add(event);
      } else {
        dated.add((when, event));
      }
    }
    dated.sort((a, b) => b.$1.compareTo(a.$1));

    final months = <String, List<(DateTime, Map<String, dynamic>)>>{};
    final monthFormat = DateFormat('MMMM yyyy');
    for (final entry in dated) {
      months.putIfAbsent(monthFormat.format(entry.$1), () => []).add(entry);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          'What happened to what you knew',
          subtitle: '${events.length} events, newest first',
        ),
        for (final month in months.entries) ...[
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 12),
            child: Row(
              children: [
                Text(
                  month.key.toUpperCase(),
                  style: Theme.of(context).textTheme.labelSmall,
                ),
                const SizedBox(width: 12),
                const Expanded(child: Divider(height: 1)),
              ],
            ),
          ),
          for (var i = 0; i < month.value.length; i++)
            _EventTile(
              when: month.value[i].$1,
              event: month.value[i].$2,
              isLast: i == month.value.length - 1,
            ),
        ],
        if (undated.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 12),
            child: Row(
              children: [
                Text('UNDATED',
                    style: Theme.of(context).textTheme.labelSmall),
                const SizedBox(width: 12),
                const Expanded(child: Divider(height: 1)),
              ],
            ),
          ),
          for (var i = 0; i < undated.length; i++)
            _EventTile(
              when: null,
              event: undated[i],
              isLast: i == undated.length - 1,
            ),
        ],
      ],
    );
  }
}

class _EventTile extends StatelessWidget {
  const _EventTile({
    required this.when,
    required this.event,
    required this.isLast,
  });

  final DateTime? when;
  final Map<String, dynamic> event;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final kind = pickString(event, ['event', 'type', 'kind']) ?? 'event';
    final (icon, tint, label) = _eventVisual(kind);
    final concept = pickString(event, ['concept', 'topic']);
    final detail = pickString(event, ['detail', 'description', 'message']);
    final mastery = pickDouble(event, ['mastery_after']);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: tint.withValues(alpha: 0.26)),
                ),
                child: Icon(icon, size: 16, color: tint),
              ),
              if (!isLast)
                Expanded(
                  child: Container(
                    width: 2,
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    color: AppTheme.hairline,
                  ),
                ),
            ],
          ),
          Gap.m,
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 4 : 14),
              child: Panel(
                padding: const EdgeInsets.all(15),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Pill(label, color: tint),
                        const Spacer(),
                        if (when != null)
                          Text(DateFormat('d MMM').format(when!),
                              style: text.bodySmall),
                      ],
                    ),
                    if (concept != null) ...[
                      Gap.s,
                      Text(concept, style: text.titleMedium),
                    ],
                    if (detail != null) ...[
                      const SizedBox(height: 3),
                      Text(detail, style: text.bodySmall),
                    ],
                    if (mastery != null) ...[
                      Gap.m,
                      Meter(
                        label: 'Mastery after',
                        value: mastery,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
