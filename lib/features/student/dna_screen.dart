import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../models/models.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';
import 'student_widgets.dart';

/// The Learning DNA — what the twin currently believes about how you learn.
///
/// The confidence note sits at the very top, above the radar, on purpose. A
/// ten-axis polygon looks authoritative whether it was built from fifty
/// assessments or one; the note is the only thing standing between a sketch and
/// a student treating it as a verdict.
class DnaScreen extends ConsumerWidget {
  const DnaScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dna = ref.watch(studentDnaProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Your Learning DNA')),
      body: SafeArea(
        top: false,
        child: dna.when(
          loading: () => const Loading(message: 'Reading your twin…'),
          error: (error, _) => ErrorState(
            error: error,
            onRetry: () => ref.invalidate(studentDnaProvider),
          ),
          data: (data) => RefreshIndicator(
            onRefresh: () async => ref.invalidate(studentDnaProvider),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
              children: [
                ModelConfidenceNote(
                  confidence: data.modelConfidence,
                  dataPoints: data.dataPoints,
                ),
                if (data.modelConfidence <= 0.75) Gap.l,
                Reveal(child: _RadarCard(data)),
                Gap.xl,
                Reveal(
                  delay: const Duration(milliseconds: 80),
                  child: _Traits(data),
                ),
                Gap.xl,
                Reveal(
                  delay: const Duration(milliseconds: 120),
                  child: _Metrics(data),
                ),
                Gap.xl,
                Reveal(
                  delay: const Duration(milliseconds: 160),
                  child: const _Prediction(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class _RadarCard extends StatelessWidget {
  const _RadarCard(this.dna);

  final LearningDNA dna;

  @override
  Widget build(BuildContext context) {
    return Panel(
      padding: const EdgeInsets.fromLTRB(8, 20, 8, 8),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Ten measures, one shape',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Pill(
                  dna.isMeasured ? 'Measured' : 'Sketch',
                  color: dna.isMeasured ? AppTheme.good : AppTheme.warning,
                ),
              ],
            ),
          ),
          Gap.s,
          DnaRadar(axes: dna.axes, size: 280),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class _Traits extends StatelessWidget {
  const _Traits(this.dna);

  final LearningDNA dna;

  String _hour(int hour) {
    final suffix = hour < 12 ? 'am' : 'pm';
    final twelve = hour % 12 == 0 ? 12 : hour % 12;
    return '$twelve$suffix';
  }

  @override
  Widget build(BuildContext context) {
    final unknownStyle = dna.learningStyle == 'unknown' ||
        dna.learningStyle.isEmpty;

    return Row(
      children: [
        Expanded(
          child: StatTile(
            value: unknownStyle
                ? 'Unknown'
                : prettyKey(dna.learningStyle),
            label: 'Learning style',
            icon: Icons.style_rounded,
            color: AppTheme.student,
            caption: unknownStyle ? 'Needs more evidence' : null,
          ),
        ),
        Gap.m,
        Expanded(
          child: StatTile(
            value: dna.peakHour == null ? 'Unknown' : _hour(dna.peakHour!),
            label: 'Peak hour',
            icon: Icons.wb_twilight_rounded,
            color: AppTheme.info,
            caption: dna.peakHour == null
                ? 'Study at different times to find it'
                : 'You learn best around here',
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------

class _Metrics extends StatelessWidget {
  const _Metrics(this.dna);

  final LearningDNA dna;

  @override
  Widget build(BuildContext context) {
    final metrics = <(String, double, String)>[
      ('Learning speed', dna.learningSpeed, 'How fast a new idea sticks'),
      ('Critical thinking', dna.criticalThinking,
          'Reasoning past the obvious answer'),
      ('Memory retention', dna.memoryRetention,
          'How long you hold a concept without revising'),
      ('Revision quality', dna.revisionQuality,
          'Whether your revision actually moves mastery'),
      ('Attention span', dna.attentionSpan, 'Focus held across a session'),
      ('Consistency', dna.consistency, 'Showing up, not cramming'),
      ('Motivation', dna.motivation, 'Self-started effort'),
      ('Confidence', dna.confidence, 'Backing your own answer'),
      ('Resilience', dna.resilience, 'What you do after getting it wrong'),
      ('Exam readiness', dna.examReadiness, 'If the exam were tomorrow'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader('The ten measures'),
        Panel(
          child: Column(
            children: [
              for (var i = 0; i < metrics.length; i++) ...[
                if (i > 0) ...[
                  Gap.l,
                  const Divider(height: 1),
                  Gap.l,
                ],
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Meter(label: metrics[i].$1, value: metrics[i].$2),
                    const SizedBox(height: 6),
                    Text(
                      metrics[i].$3,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Predict my grade
// ---------------------------------------------------------------------------

const _horizons = [7, 14, 30, 60];
const _dailyMinutes = [15, 30, 45, 60];

class _Prediction extends ConsumerStatefulWidget {
  const _Prediction();

  @override
  ConsumerState<_Prediction> createState() => _PredictionState();
}

class _PredictionState extends ConsumerState<_Prediction> {
  int _days = 30;
  int _minutes = 30;
  bool _busy = false;
  String? _error;
  GradePrediction? _prediction;

  Future<void> _predict() async {
    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final prediction = await ref.read(studentActionsProvider).predict(
            daysUntilExam: _days,
            dailyMinutes: _minutes,
          );
      if (!mounted) return;
      setState(() {
        _prediction = prediction;
        _busy = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '$error';
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(
          'Predict my grade',
          subtitle: 'Where this trajectory lands you — and what would change it.',
        ),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Exam in', style: text.titleMedium),
              Gap.m,
              ChoiceChips<int>(
                values: _horizons,
                selected: _days,
                onChanged: (v) => setState(() => _days = v),
                label: (v) => '$v days',
              ),
              Gap.l,
              Text('Study each day', style: text.titleMedium),
              Gap.m,
              ChoiceChips<int>(
                values: _dailyMinutes,
                selected: _minutes,
                onChanged: (v) => setState(() => _minutes = v),
                label: (v) => '$v min',
              ),
              Gap.xl,
              BusyButton(
                label: 'Predict my grade',
                busyLabel: 'Running the model…',
                icon: Icons.insights_rounded,
                busy: _busy,
                onPressed: _predict,
              ),
              if (_error != null) ...[
                Gap.m,
                InlineError(_error!, onRetry: _predict),
              ],
            ],
          ),
        ),
        if (_prediction != null) ...[
          Gap.l,
          _PredictionResult(_prediction!),
        ],
      ],
    );
  }
}

class _PredictionResult extends StatelessWidget {
  const _PredictionResult(this.prediction);

  final GradePrediction prediction;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = prediction;

    return Reveal(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Panel(
            tinted: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Text(
                      p.grade,
                      style: text.displaySmall?.copyWith(
                        fontSize: 56,
                        color: AppTheme.student,
                        height: 1,
                      ),
                    ),
                    Gap.l,
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Predicted grade', style: text.titleMedium),
                          const SizedBox(height: 4),
                          if (p.score > 0)
                            Text('${p.score.round()}% projected score',
                                style: text.bodySmall),
                          if (p.confidence > 0) ...[
                            const SizedBox(height: 8),
                            Pill(
                              '${(p.confidence * 100).round()}% confidence',
                              color: AppTheme.scale(p.confidence),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                if (p.reasoning.isNotEmpty) ...[
                  Gap.l,
                  Text(p.reasoning,
                      style: text.bodyLarge?.copyWith(height: 1.55)),
                ],
              ],
            ),
          ),
          if (p.biggestLever.isNotEmpty) ...[
            Gap.m,
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppTheme.good.withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppTheme.good.withValues(alpha: 0.24)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.trending_up_rounded,
                      size: 18, color: AppTheme.good),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('YOUR BIGGEST LEVER',
                            style:
                                text.labelSmall?.copyWith(color: AppTheme.good)),
                        Gap.xs,
                        Text(
                          p.biggestLever,
                          style: text.bodyLarge?.copyWith(
                            color: AppTheme.ink,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (p.scenarios.isNotEmpty) ...[
            Gap.l,
            Text('If you change one thing', style: text.titleMedium),
            Gap.m,
            for (final scenario in p.scenarios) ...[
              _ScenarioCard(scenario: scenario, lever: p.biggestLever),
              Gap.s,
            ],
          ],
        ],
      ),
    );
  }
}

class _ScenarioCard extends StatelessWidget {
  const _ScenarioCard({required this.scenario, required this.lever});

  final Map<String, dynamic> scenario;
  final String lever;

  static const _actionKeys = [
    'if',
    'scenario',
    'action',
    'change',
    'do',
    'label',
    'name',
    'description',
  ];
  static const _outcomeKeys = [
    'then',
    'grade',
    'predicted_grade',
    'outcome',
    'result',
    'score',
  ];

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final action = pickString(scenario, _actionKeys);
    final outcome = pickString(scenario, _outcomeKeys);

    // If the shape is not what we expect, show what actually arrived rather than
    // inventing a sentence around it.
    if (action == null && outcome == null) {
      final rows = remainingEntries(scenario, const {});
      if (rows.isEmpty) return const SizedBox.shrink();
      return Panel(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [for (final row in rows) FactRow(row.key, row.value)],
        ),
      );
    }

    final isLever = lever.isNotEmpty &&
        action != null &&
        (action.toLowerCase().contains(lever.toLowerCase()) ||
            lever.toLowerCase().contains(action.toLowerCase()));

    return Panel(
      padding: const EdgeInsets.all(16),
      tinted: isLever,
      accent: AppTheme.good,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isLever) ...[
            const Pill('Biggest lever',
                color: AppTheme.good, icon: Icons.bolt_rounded),
            Gap.s,
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  action ?? 'This change',
                  style: text.bodyLarge?.copyWith(
                    color: AppTheme.ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (outcome != null) ...[
                const SizedBox(width: 12),
                const Icon(Icons.arrow_forward_rounded,
                    size: 16, color: AppTheme.inkFaint),
                const SizedBox(width: 12),
                Text(
                  outcome,
                  style: text.titleLarge?.copyWith(
                    color: isLever ? AppTheme.good : AppTheme.student,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
