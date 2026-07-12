import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../models/models.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';
import 'widgets/teacher_kit.dart';

/// One student, seen through the teacher's eyes.
///
/// Not a report card. The order here is deliberate: the shape of how they learn,
/// then the wrong RULES they keep applying (the only thing a teacher can
/// actually fix in a five-minute conversation), then what they are weakest at,
/// then what they are about to forget.
class StudentDetailScreen extends ConsumerWidget {
  const StudentDetailScreen({super.key, required this.studentId});

  final String studentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(studentDetailProvider(studentId));
    final name = asText(asMap(detail.valueOrNull?['student'])['name']);

    return Scaffold(
      appBar: AppBar(
        title: Text(name.isEmpty ? 'Student' : name),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.invalidate(studentDetailProvider(studentId)),
          ),
          Gap.s,
        ],
      ),
      body: detail.when(
        loading: () => const Loading(message: 'Opening their twin…'),
        error: (error, _) => ErrorState(
          error: error,
          onRetry: () => ref.invalidate(studentDetailProvider(studentId)),
        ),
        data: (json) => _StudentBody(json: json),
      ),
    );
  }
}

class _StudentBody extends StatelessWidget {
  const _StudentBody({required this.json});

  final Map<String, dynamic> json;

  @override
  Widget build(BuildContext context) {
    final student = asMap(json['student']);
    final name = asText(student['name']);
    final dna = LearningDNA.fromJson(asMap(json['dna']));

    final misconceptions =
        asMaps(json['misconceptions']).map(Misconception.fromJson).toList();

    // Weakest first — the strong concepts are not why the teacher opened this.
    final mastery = [...asMaps(json['mastery'])]..sort(
        (a, b) => (asScore(a['mastery']) ?? 0).compareTo(asScore(b['mastery']) ?? 0),
      );

    final forecasts = asMaps(json['forecasts'])
        .map(Forecast.fromJson)
        .where((f) => f.needsAttention)
        .toList();

    final nothingMeasured = mastery.isEmpty &&
        misconceptions.isEmpty &&
        forecasts.isEmpty &&
        dna.dataPoints == 0;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
      children: [
        _StudentHeader(student: student),
        Gap.xl,

        if (nothingMeasured) ...[
          EmptyState(
            icon: Icons.hourglass_empty_rounded,
            title: 'Nothing measured yet',
            message: name.isEmpty
                ? 'This student has not submitted a paper. Once they do, their learning '
                    'DNA, the wrong rules they hold and the concepts they are about to '
                    'forget all appear here.'
                : '$name has not submitted a paper yet. Once they do, their learning DNA, '
                    'the wrong rules they hold and the concepts they are about to forget '
                    'all appear here. Generate a class paper to get them started.',
          ),
        ] else ...[
          // ------------------------------------------------------------- DNA
          const SectionHeader(
            'How they learn',
            subtitle: 'Ten measures of the twin, not ten marks',
          ),
          Panel(
            child: Column(
              children: [
                DnaRadar(axes: dna.axes, color: AppTheme.teacher),
                if (dna.learningStyle.isNotEmpty &&
                    dna.learningStyle != 'unknown') ...[
                  Gap.m,
                  Pill(
                    'Learns best: ${dna.learningStyle}',
                    icon: Icons.auto_awesome_rounded,
                    color: AppTheme.teacher,
                  ),
                ],
                Gap.l,
                ModelConfidenceNote(
                  confidence: dna.modelConfidence,
                  dataPoints: dna.dataPoints,
                ),
              ],
            ),
          ),
          Gap.xxl,

          // --------------------------------------------------- misconceptions
          SectionHeader(
            'The rules they keep getting wrong',
            subtitle: misconceptions.isEmpty
                ? null
                : 'Not wrong answers — wrong rules. This is what you can fix.',
          ),
          if (misconceptions.isEmpty)
            const QuietNote(
              'No active misconceptions. Nothing here is a wrong rule they are '
              'repeating — their errors so far look like slips, not beliefs.',
              icon: Icons.check_circle_outline_rounded,
            )
          else
            for (final item in misconceptions) ...[
              _MisconceptionCard(item),
              Gap.m,
            ],
          Gap.xl,

          // ----------------------------------------------------- weak concepts
          const SectionHeader(
            'Weakest concepts',
            subtitle: 'Measured from what they actually answered',
          ),
          if (mastery.isEmpty)
            const QuietNote('No concepts measured yet.')
          else
            Panel(
              child: Column(
                children: [
                  for (var i = 0; i < mastery.length && i < 6; i++) ...[
                    if (i > 0) Gap.l,
                    _MasteryRow(mastery[i]),
                  ],
                ],
              ),
            ),
          Gap.xl,

          // --------------------------------------------------------- forecasts
          SectionHeader(
            'About to be forgotten',
            subtitle: forecasts.isEmpty
                ? null
                : 'Retention decays. These cross the line soonest.',
          ),
          if (forecasts.isEmpty)
            const QuietNote(
              'Nothing is close to being forgotten right now.',
              icon: Icons.psychology_rounded,
            )
          else
            for (final forecast in forecasts) ...[
              _ForecastCard(forecast),
              Gap.m,
            ],
        ],
      ],
    );
  }
}

class _StudentHeader extends StatelessWidget {
  const _StudentHeader({required this.student});

  final Map<String, dynamic> student;

  @override
  Widget build(BuildContext context) {
    final name = asText(student['name']);
    final email = asText(student['email']);
    final grade = asText(student['grade_level']);

    return Panel(
      child: Row(
        children: [
          Avatar(name, size: 52),
          Gap.l,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name.isEmpty ? 'Student' : name,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                if (email.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(email, style: Theme.of(context).textTheme.bodySmall),
                ],
                if (grade.isNotEmpty) ...[
                  const SizedBox(height: 9),
                  Pill(grade, icon: Icons.school_rounded, color: AppTheme.inkSoft),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MisconceptionCard extends StatelessWidget {
  const _MisconceptionCard(this.misconception);

  final Misconception misconception;

  @override
  Widget build(BuildContext context) {
    final severity = misconception.severity;
    final severityColor = switch (severity) {
      'high' => AppTheme.critical,
      'low' => AppTheme.info,
      _ => AppTheme.warning,
    };

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      misconception.concept.isEmpty
                          ? 'Concept'
                          : misconception.concept,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (misconception.subject.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(misconception.subject,
                          style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ],
                ),
              ),
              if (severity.isNotEmpty) ...[
                const SizedBox(width: 8),
                Pill(severity, color: severityColor),
              ],
            ],
          ),
          Gap.l,
          SharedBeliefBlock(misconception.wrongRule, label: 'They believe'),
          if (misconception.correction.isNotEmpty) ...[
            Gap.m,
            CorrectionBlock(misconception.correction),
          ],
          if (misconception.evidence.isNotEmpty) ...[
            Gap.m,
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.fact_check_outlined,
                    size: 15, color: AppTheme.inkFaint),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    misconception.evidence,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _MasteryRow extends StatelessWidget {
  const _MasteryRow(this.row);

  final Map<String, dynamic> row;

  @override
  Widget build(BuildContext context) {
    final concept = asText(row['concept']);
    final subject = asText(row['subject']);
    final mastery = asScore(row['mastery']);
    final attempts = asCount(row['attempts']);

    if (mastery == null) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Meter(
          label: concept.isEmpty ? 'Concept' : concept,
          value: mastery,
        ),
        if (subject.isNotEmpty || (attempts != null && attempts > 0)) ...[
          const SizedBox(height: 5),
          Text(
            [
              if (subject.isNotEmpty) subject,
              if (attempts != null && attempts > 0)
                '$attempts attempt${attempts == 1 ? '' : 's'}',
            ].join(' · '),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ],
    );
  }
}

class _ForecastCard extends StatelessWidget {
  const _ForecastCard(this.forecast);

  final Forecast forecast;

  @override
  Widget build(BuildContext context) {
    final urgent = forecast.isCritical;
    final days = forecast.daysUntilForgotten;

    return Panel(
      tinted: urgent,
      accent: AppTheme.critical,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      forecast.concept.isEmpty ? 'Concept' : forecast.concept,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (forecast.subject.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(forecast.subject,
                          style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Pill(
                forecast.urgency,
                color: urgent ? AppTheme.critical : AppTheme.warning,
                filled: urgent,
              ),
            ],
          ),
          Gap.m,
          DecayCurve(
            retentionNow: forecast.retention,
            daysUntilForgotten: days,
            height: 70,
          ),
          Gap.s,
          Row(
            children: [
              Text(
                '${percentOf(forecast.retention)} retained now',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppTheme.scale(forecast.retention),
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const Spacer(),
              Text(
                days <= 0
                    ? 'Already forgotten'
                    : 'Forgotten in ${days.round()} day${days.round() == 1 ? '' : 's'}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          if (forecast.alert.isNotEmpty) ...[
            Gap.m,
            Text(forecast.alert, style: Theme.of(context).textTheme.bodyMedium),
          ],
        ],
      ),
    );
  }
}
