import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../models/coach_models.dart';
import '../../providers/data_providers.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/kit.dart';
import 'exam_screen.dart';
import 'student_widgets.dart';

/// The Coach — MindRion's flagship AI experience.
///
/// NOT a chatbot. This is a personal AI Cognitive Coach that continuously
/// understands, remembers, reasons, and guides the student.
///
/// Modes:
/// - Dashboard: personalized daily overview (default)
/// - Chat: context-aware conversation with the Coach
/// - Classroom: complete AI-powered structured lesson
/// - Whiteboard: step-by-step board-style explanation
enum _CoachView { dashboard, chat, lesson, whiteboard, flashcards, studyPlan }

class CoachScreen extends ConsumerStatefulWidget {
  const CoachScreen({super.key});

  @override
  ConsumerState<CoachScreen> createState() => _CoachScreenState();
}

class _CoachScreenState extends ConsumerState<CoachScreen> {
  _CoachView _view = _CoachView.dashboard;
  String _selectedTopic = '';

  void _switchView(_CoachView v) => setState(() => _view = v);

  void _openChat(String? topic) {
    setState(() {
      _selectedTopic = topic ?? '';
      _view = _CoachView.chat;
    });
  }

  void _openLesson(String topic) {
    setState(() {
      _selectedTopic = topic;
      _view = _CoachView.lesson;
    });
  }

  void _openWhiteboard(String concept) {
    setState(() {
      _selectedTopic = concept;
      _view = _CoachView.whiteboard;
    });
  }

  void _openStudyPlan() {
    setState(() {
      _selectedTopic = '';
      _view = _CoachView.studyPlan;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_view == _CoachView.chat) {
      return _CoachChat(
        topic: _selectedTopic,
        onBack: () => _switchView(_CoachView.dashboard),
        ref: ref,
      );
    }
    if (_view == _CoachView.lesson) {
      return _CoachLesson(
        topic: _selectedTopic,
        onBack: () => _switchView(_CoachView.dashboard),
        ref: ref,
      );
    }
    if (_view == _CoachView.whiteboard) {
      return _CoachWhiteboard(
        concept: _selectedTopic,
        onBack: () => _switchView(_CoachView.dashboard),
        ref: ref,
      );
    }
    if (_view == _CoachView.flashcards) {
      return _CoachFlashcards(
        concept: _selectedTopic,
        onBack: () => _switchView(_CoachView.dashboard),
        ref: ref,
      );
    }
    if (_view == _CoachView.studyPlan) {
      return _CoachStudyPlan(
        onBack: () => _switchView(_CoachView.dashboard),
        ref: ref,
      );
    }

    return _DashboardView(
      onOpenChat: _openChat,
      onOpenLesson: _openLesson,
      onOpenWhiteboard: _openWhiteboard,
      onOpenStudyPlan: _openStudyPlan,
      ref: ref,
    );
  }
}

// ===========================================================================
// Dashboard — never an empty chat
// ===========================================================================

class _DashboardView extends ConsumerWidget {
  const _DashboardView({
    required this.onOpenChat,
    required this.onOpenLesson,
    required this.onOpenWhiteboard,
    required this.onOpenStudyPlan,
    required this.ref,
  });

  final void Function(String?) onOpenChat;
  final void Function(String) onOpenLesson;
  final void Function(String) onOpenWhiteboard;
  final VoidCallback onOpenStudyPlan;
  final WidgetRef ref;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dashboard = ref.watch(coachDashboardProvider);
    final health = ref.watch(modelHealthProvider);
    final user = ref.watch(currentUserProvider);
    final studentDash = ref.watch(studentDashboardProvider);

    final gemmaConnected = health.whenOrNull(
          data: (h) => h['reachable'] == true && h['model_installed'] == true,
        ) ??
        false;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Coach'),
        actions: [_GemmaStatusBadge(isConnected: gemmaConnected)],
      ),
      body: SafeArea(
        top: false,
        child: dashboard.when(
          loading: () => const Loading(message: 'Your Coach is analyzing your learning profile…'),
          error: (e, _) => ErrorState(error: e, onRetry: () => ref.invalidate(coachDashboardProvider)),
          data: (data) {
            final firstName = user?.firstName ?? 'there';

            // Get weak/strong concepts from student dashboard
            final weakConcepts = studentDash.whenOrNull(
                  data: (sd) => sd.weakConcepts,
                ) ??
                <Map<String, dynamic>>[];
            final strongConcepts = studentDash.whenOrNull(
                  data: (sd) => sd.strongConcepts,
                ) ??
                <Map<String, dynamic>>[];

            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
              children: [
                // === Greeting ===
                _CoachGreeting(
                  name: firstName,
                  message: data.coachMessage,
                  gemmaConnected: gemmaConnected,
                ),
                Gap.l,

                // === Digital Twin Summary Card ===
                Reveal(child: _TwinSummaryCard(studentDash: studentDash)),
                Gap.l,

                // === Today's Recommendation ===
                if (data.recommendedTopic.isNotEmpty) ...[
                  Reveal(
                    delay: const Duration(milliseconds: 80),
                    child: _TodayRecommendation(data: data),
                  ),
                  Gap.l,
                ],

                // === AI Insight Card ===
                if (data.reasoning.isNotEmpty) ...[
                  Reveal(
                    delay: const Duration(milliseconds: 120),
                    child: _AIInsightCard(data: data),
                  ),
                  Gap.l,
                ],

                // === Coach Actions Grid ===
                Reveal(
                  delay: const Duration(milliseconds: 160),
                  child: _CoachActionsGrid(
                    recommendedTopic: data.recommendedTopic,
                    actions: data.actions,
                    onOpenChat: () => onOpenChat(data.recommendedTopic.isNotEmpty ? data.recommendedTopic : null),
                    onOpenLesson: () => onOpenLesson(data.recommendedTopic),
                    onOpenWhiteboard: () => onOpenWhiteboard(data.recommendedTopic),
                    onOpenStudyPlan: onOpenStudyPlan,
                    ref: ref,
                  ),
                ),
                Gap.l,

                // === Weak/Strong Concepts ===
                Reveal(
                  delay: const Duration(milliseconds: 200),
                  child: _ConceptLists(
                    weakConcepts: weakConcepts,
                    strongConcepts: strongConcepts,
                    onTapConcept: onOpenLesson,
                  ),
                ),
                Gap.l,

                // === Memory Prediction ===
                if (data.memoryPrediction != null)
                  Reveal(
                    delay: const Duration(milliseconds: 240),
                    child: _MemoryPredictionCard(prediction: data.memoryPrediction!),
                  ),
                Gap.xl,

                // === Engine note ===
                if (data.note.isNotEmpty)
                  Reveal(
                    delay: const Duration(milliseconds: 260),
                    child: Panel(
                      tinted: true,
                      accent: AppTheme.warning,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.info_outline_rounded, size: 16, color: AppTheme.warning),
                          Gap.m,
                          Expanded(
                            child: Text(
                              data.note,
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.4),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

// ===========================================================================
// Gemma Status Badge
// ===========================================================================

class _GemmaStatusBadge extends StatelessWidget {
  const _GemmaStatusBadge({required this.isConnected});
  final bool isConnected;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Tooltip(
        message: isConnected ? 'Gemma 4 connected — personalized AI coach ready'
            : 'Gemma unavailable — using intelligent engine',
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: isConnected
                ? AppTheme.good.withValues(alpha: 0.10)
                : AppTheme.warning.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: isConnected ? AppTheme.good : AppTheme.warning,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
              Text(
                isConnected ? 'Gemma 4' : 'Engine',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: isConnected ? AppTheme.good : AppTheme.warning,
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ===========================================================================
// Coach Greeting — personalized, time-aware
// ===========================================================================

class _CoachGreeting extends StatelessWidget {
  const _CoachGreeting({
    required this.name,
    required this.message,
    required this.gemmaConnected,
  });

  final String name;
  final String message;
  final bool gemmaConnected;

  String get _timeOfDay => switch (DateTime.now().hour) {
        < 12 => 'Good morning',
        < 18 => 'Good afternoon',
        _ => 'Good evening',
      };

  @override
  Widget build(BuildContext context) {
    final firstLine = message.split('\n').firstOrNull ?? '$_timeOfDay, $name.';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: AppTheme.student.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.auto_awesome_rounded, size: 20, color: AppTheme.student),
            ),
            Gap.m,
            Expanded(
              child: Text(
                firstLine,
                style: Theme.of(context).textTheme.headlineMedium,
              ),
            ),
          ],
        ),
        Gap.s,
        Text(
          gemmaConnected
              ? 'Your AI Coach has analyzed your recent learning activity. Today\'s recommendation is ready.'
              : 'Here is what your learning data suggests for today.',
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: AppTheme.inkSoft),
        ),
      ],
    );
  }
}

// ===========================================================================
// Digital Twin Summary Card
// ===========================================================================

class _TwinSummaryCard extends StatelessWidget {
  const _TwinSummaryCard({required this.studentDash});
  final AsyncValue<StudentDashboard> studentDash;

  @override
  Widget build(BuildContext context) {
    final dna = studentDash.whenOrNull(data: (d) => d.dna);
    if (dna == null) {
      return Panel(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.hub_rounded, size: 20, color: AppTheme.student),
            Gap.m,
            Text('Digital Twin loading…', style: Theme.of(context).textTheme.bodyMedium),
          ],
        ),
      );
    }

    final text = Theme.of(context).textTheme;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: AppTheme.student.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.hub_rounded, size: 18, color: AppTheme.student),
              ),
              Gap.m,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Your Digital Twin', style: text.titleMedium),
                    const SizedBox(height: 2),
                    Text(
                      '${dna.learningStyle.toUpperCase()} learner · ${dna.dataPoints} data points',
                      style: text.labelSmall?.copyWith(color: AppTheme.inkFaint),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Gap.l,
          Row(
            children: [
              _TwinMetric(label: 'Learning\nScore', value: _avg(dna.learningSpeed, dna.criticalThinking), color: AppTheme.student),
              _TwinMetric(label: 'Confidence', value: dna.confidence, color: AppTheme.scale(dna.confidence)),
              _TwinMetric(label: 'Memory', value: dna.memoryRetention, color: AppTheme.scale(dna.memoryRetention)),
              _TwinMetric(label: 'Focus', value: dna.attentionSpan, color: AppTheme.scale(dna.attentionSpan)),
            ],
          ),
          Gap.s,
          Row(
            children: [
              _TwinMetric(label: 'Consistency', value: dna.consistency, color: AppTheme.scale(dna.consistency)),
              _TwinMetric(label: 'Knowledge\nGrowth', value: dna.learningSpeed, color: AppTheme.scale(dna.learningSpeed)),
              _TwinMetric(label: 'Revision', value: dna.revisionQuality, color: AppTheme.scale(dna.revisionQuality)),
              _TwinMetric(label: 'Streak', value: studentDash.whenOrNull(data: (d) => d.streak / 100.0) ?? 0.5, color: AppTheme.parent),
            ],
          ),
        ],
      ),
    );
  }

  double _avg(double a, double b) => (a + b) / 2;
}

class _TwinMetric extends StatelessWidget {
  const _TwinMetric({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(
            '${(value * 100).round()}%',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w800,
                ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(fontSize: 9),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

// ===========================================================================
// Today's Recommendation
// ===========================================================================

class _TodayRecommendation extends StatelessWidget {
  const _TodayRecommendation({required this.data});
  final CoachDashboardData data;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final difficultyColor = data.difficulty == 'Hard'
        ? AppTheme.critical
        : data.difficulty == 'Easy'
            ? AppTheme.good
            : AppTheme.warning;

    return Panel(
      tinted: true,
      accent: AppTheme.student,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppTheme.student.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  data.byGemma ? 'Gemma Recommendation' : 'Today\'s Focus',
                  style: text.labelSmall?.copyWith(
                    color: AppTheme.student,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const Spacer(),
              if (data.byGemma)
                Text('Powered by Gemma 4', style: text.labelSmall?.copyWith(color: AppTheme.inkFaint)),
            ],
          ),
          Gap.l,
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Text(
                  data.recommendedTopic,
                  style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: difficultyColor.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  data.difficulty,
                  style: text.labelSmall?.copyWith(
                    color: difficultyColor,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          Gap.m,
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppTheme.card,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Why this matters', style: text.labelSmall?.copyWith(
                  color: AppTheme.student,
                  fontWeight: FontWeight.w800,
                )),
                Gap.s,
                Text(data.reasoning, style: text.bodySmall?.copyWith(height: 1.4)),
              ],
            ),
          ),
          Gap.m,
          Row(
            children: [
              _MiniStat(icon: Icons.timer_outlined, label: '${data.estimatedTime} min'),
              Gap.m,
              _MiniStat(icon: Icons.trending_up_rounded, label: '+${data.confidenceChange}% confidence'),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: AppTheme.inkFaint),
        const SizedBox(width: 4),
        Text(label, style: Theme.of(context).textTheme.labelSmall),
      ],
    );
  }
}

// ===========================================================================
// AI Insight Card — Gemma explains its reasoning
// ===========================================================================

class _AIInsightCard extends StatelessWidget {
  const _AIInsightCard({required this.data});
  final CoachDashboardData data;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Panel(
      tinted: true,
      accent: AppTheme.info,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: AppTheme.info.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.auto_awesome_rounded, size: 14, color: AppTheme.info),
              ),
              Gap.m,
              Text('AI Insight', style: text.titleMedium?.copyWith(color: AppTheme.info)),
            ],
          ),
          Gap.m,
          Text(data.reasoning, style: text.bodyMedium?.copyWith(height: 1.5, color: AppTheme.ink)),
          if (data.memoryPrediction != null) ...[
            Gap.m,
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.card,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Current retention', style: text.labelSmall),
                        Text('${data.memoryPrediction!.current}%',
                            style: text.titleMedium?.copyWith(
                              color: AppTheme.scale(data.memoryPrediction!.current / 100.0),
                            )),
                      ],
                    ),
                  ),
                  const Icon(Icons.arrow_forward_rounded, size: 18, color: AppTheme.inkFaint),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('After session', style: text.labelSmall),
                        Text('${data.memoryPrediction!.afterSession}%',
                            style: text.titleMedium?.copyWith(
                              color: AppTheme.scale(data.memoryPrediction!.afterSession / 100.0),
                            )),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ===========================================================================
// Coach Actions Grid — the main action buttons
// ===========================================================================

class _CoachActionsGrid extends StatelessWidget {
  const _CoachActionsGrid({
    required this.recommendedTopic,
    required this.actions,
    required this.onOpenChat,
    required this.onOpenLesson,
    required this.onOpenWhiteboard,
    required this.onOpenStudyPlan,
    required this.ref,
  });

  final String recommendedTopic;
  final List<CoachActionItem> actions;
  final VoidCallback onOpenChat;
  final VoidCallback onOpenLesson;
  final VoidCallback onOpenWhiteboard;
  final VoidCallback onOpenStudyPlan;
  final WidgetRef ref;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    // Map icons to actual IconData
    IconData _iconFor(String name) => switch (name) {
          'school' => Icons.school_rounded,
          'quiz' => Icons.quiz_outlined,
          'auto_awesome' => Icons.auto_awesome_rounded,
          'style' => Icons.style_rounded,
          'draw' => Icons.draw_rounded,
          'calendar_month' => Icons.calendar_month_rounded,
          'chat' => Icons.chat_rounded,
          'lightbulb' => Icons.lightbulb_outline_rounded,
          _ => Icons.circle_rounded,
        };

    Color _colorFor(String name) => switch (name) {
          'school' => AppTheme.teacher,
          'quiz' => AppTheme.info,
          'auto_awesome' => AppTheme.student,
          'style' => AppTheme.parent,
          'draw' => AppTheme.warning,
          'calendar_month' => AppTheme.good,
          'chat' => AppTheme.student,
          _ => AppTheme.inkFaint,
        };

    VoidCallback? _actionFor(String name) => switch (name) {
          'school' when recommendedTopic.isNotEmpty => onOpenLesson,
          'chat' => onOpenChat,
          'draw' when recommendedTopic.isNotEmpty => onOpenWhiteboard,
          'calendar_month' => onOpenStudyPlan,
          'quiz' when recommendedTopic.isNotEmpty => () => ref.read(studentTabProvider.notifier).state = tabExam,
          'auto_awesome' => () => ref.read(studentTabProvider.notifier).state = tabExam,
          _ => null,
        };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            SectionHeader(
              'Coach Actions',
              subtitle: actions.isNotEmpty ? actions.first.description : '',
            ),
          ],
        ),
        Gap.m,
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: actions.map((action) {
            final icon = _iconFor(action.icon);
            final color = _colorFor(action.icon);
            final onTap = _actionFor(action.icon);
            return _ActionChip(
              icon: icon,
              label: action.label,
              color: color,
              onTap: onTap ?? onOpenChat,
            );
          }).toList(),
        ),
      ],
    );
  }
}

class _ActionChip extends StatelessWidget {
  const _ActionChip({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.15)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 6),
            Text(label, style: Theme.of(context).textTheme.labelLarge?.copyWith(color: color)),
          ],
        ),
      ),
    );
  }
}

// ===========================================================================
// Weak/Strong Concepts
// ===========================================================================

class _ConceptLists extends StatelessWidget {
  const _ConceptLists({
    required this.weakConcepts,
    required this.strongConcepts,
    required this.onTapConcept,
  });

  final List<Map<String, dynamic>> weakConcepts;
  final List<Map<String, dynamic>> strongConcepts;
  final void Function(String) onTapConcept;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (weakConcepts.isNotEmpty) ...[
          SectionHeader('Weak Concepts', subtitle: 'Focus on these'),
          Gap.s,
          for (final w in weakConcepts.take(4)) ...[
            GestureDetector(
              onTap: () => onTapConcept(w['concept'] as String? ?? ''),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: AppTheme.critical.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppTheme.critical.withValues(alpha: 0.12)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.info_outline_rounded, size: 14, color: AppTheme.critical),
                    Gap.m,
                    Expanded(
                      child: Text(
                        w['concept'] as String? ?? '',
                        style: text.titleSmall,
                      ),
                    ),
                    Text(
                      '${((w['mastery'] as num?)?.toDouble() ?? 0.0 * 100).round()}%',
                      style: text.labelSmall?.copyWith(
                        color: AppTheme.critical,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Gap.s,
          ],
        ],
        if (strongConcepts.isNotEmpty) ...[
          Gap.l,
          SectionHeader('Strong Concepts', subtitle: 'You\'ve mastered these'),
          Gap.s,
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: strongConcepts.take(6).map((s) {
              final name = s['concept'] as String? ?? '';
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: AppTheme.good.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppTheme.good.withValues(alpha: 0.15)),
                ),
                child: Text(name, style: text.labelSmall?.copyWith(color: AppTheme.good)),
              );
            }).toList(),
          ),
        ],
      ],
    );
  }
}

// ===========================================================================
// Memory Prediction Card
// ===========================================================================

class _MemoryPredictionCard extends StatelessWidget {
  const _MemoryPredictionCard({required this.prediction});
  final CoachMemoryPrediction prediction;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.memory_rounded, size: 16, color: AppTheme.info),
              Gap.m,
              Text('Memory Retention', style: text.titleSmall),
            ],
          ),
          Gap.m,
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: prediction.current / 100.0,
              minHeight: 8,
              backgroundColor: AppTheme.info.withValues(alpha: 0.12),
              valueColor: AlwaysStoppedAnimation(AppTheme.info),
            ),
          ),
          Gap.s,
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Current: ${prediction.current}%', style: text.labelSmall),
              Text('After session: ${prediction.afterSession}%', style: text.labelSmall?.copyWith(color: AppTheme.good)),
            ],
          ),
        ],
      ),
    );
  }
}

// ===========================================================================
// AI Chat — context-aware conversation
// ===========================================================================

class _CoachChat extends StatefulWidget {
  const _CoachChat({
    required this.topic,
    required this.onBack,
    required this.ref,
  });

  final String topic;
  final VoidCallback onBack;
  final WidgetRef ref;

  @override
  State<_CoachChat> createState() => _CoachChatState();
}

class _CoachChatState extends State<_CoachChat> {
  final _messages = <_ChatEntry>[];
  final _controller = TextEditingController();
  final _scroll = ScrollController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.topic.isNotEmpty) {
      _addBotMessage(
        'I see you\'re working on ${widget.topic}. What would you like to know about it?',
      );
    } else {
      _addBotMessage(
        'Hello! I\'m your AI Coach. Ask me anything about your studies — '
        'I already know your learning profile.',
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _addBotMessage(String text) =>
      setState(() => _messages.add(_ChatEntry(text: text, isUser: false)));

  void _addUserMessage(String text) =>
      setState(() => _messages.add(_ChatEntry(text: text, isUser: true)));

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _busy) return;
    _controller.clear();
    _addUserMessage(text);

    setState(() => _busy = true);
    _addBotMessage('Thinking…');

    try {
      final result = await widget.ref.read(coachActionsProvider).chat(
            text,
            concept: widget.topic.isNotEmpty ? widget.topic : null,
          );
      if (!mounted) return;
      setState(() {
        _messages.removeLast();
        _messages.add(_ChatEntry(text: result.coachMessage, isUser: false));
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _messages.removeLast();
        _messages.add(_ChatEntry(
          text: 'I\'m having trouble connecting. Please try again in a moment.',
          isUser: false,
        ));
        _busy = false;
      });
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ask Coach'),
        leading: IconButton(icon: const Icon(Icons.arrow_back_rounded), onPressed: widget.onBack),
      ),
      body: Column(
        children: [
          // Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            decoration: BoxDecoration(
              color: AppTheme.student.withValues(alpha: 0.04),
              border: Border(bottom: BorderSide(color: AppTheme.hairline)),
            ),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: AppTheme.student.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.auto_awesome_rounded, size: 16, color: AppTheme.student),
                ),
                Gap.m,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('AI Coach — personalised to your learning profile',
                          style: text.labelSmall?.copyWith(fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          // Messages
          Expanded(
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.all(16),
              itemCount: _messages.length,
              itemBuilder: (_, i) {
                final msg = _messages[i];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _ChatBubble(entry: msg),
                );
              },
            ),
          ),
          // Input
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
            decoration: BoxDecoration(
              color: Theme.of(context).scaffoldBackgroundColor,
              border: Border(top: BorderSide(color: AppTheme.hairline)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    decoration: InputDecoration(
                      hintText: 'Ask about any topic…',
                      filled: true,
                      fillColor: AppTheme.card,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    ),
                  ),
                ),
                Gap.m,
                GestureDetector(
                  onTap: _busy ? null : _send,
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: _busy ? AppTheme.inkFaint : AppTheme.student,
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: _busy
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                          )
                        : const Icon(Icons.arrow_upward_rounded, color: Colors.white, size: 20),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ChatEntry {
  const _ChatEntry({required this.text, required this.isUser});
  final String text;
  final bool isUser;
}

class _ChatBubble extends StatelessWidget {
  const _ChatBubble({required this.entry});
  final _ChatEntry entry;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      mainAxisAlignment: entry.isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!entry.isUser) ...[
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: AppTheme.student.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(Icons.auto_awesome_rounded, size: 14, color: AppTheme.student),
          ),
          const SizedBox(width: 8),
        ],
        Flexible(
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: entry.isUser ? AppTheme.student.withValues(alpha: 0.10) : AppTheme.card,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(16),
                topRight: const Radius.circular(16),
                bottomLeft: Radius.circular(entry.isUser ? 16 : 4),
                bottomRight: Radius.circular(entry.isUser ? 4 : 16),
              ),
              border: entry.isUser ? null : Border.all(color: AppTheme.hairline),
            ),
            child: Text(
              entry.text,
              style: text.bodyMedium?.copyWith(
                height: 1.5,
                color: entry.isUser ? AppTheme.ink : AppTheme.inkSoft,
              ),
            ),
          ),
        ),
        if (entry.isUser) ...[
          const SizedBox(width: 8),
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: AppTheme.student.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(Icons.person_rounded, size: 14, color: AppTheme.student),
          ),
        ],
      ],
    );
  }
}

// ===========================================================================
// AI Classroom — structured lesson
// ===========================================================================

class _CoachLesson extends StatefulWidget {
  const _CoachLesson({
    required this.topic,
    required this.onBack,
    required this.ref,
  });

  final String topic;
  final VoidCallback onBack;
  final WidgetRef ref;

  @override
  State<_CoachLesson> createState() => _CoachLessonState();
}

class _CoachLessonState extends State<_CoachLesson> {
  bool _busy = false;
  bool _started = false;
  CoachLessonData? _result;
  String? _error;
  bool _quizRevealed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _started = true;
      _error = null;
    });
    try {
      final result = await widget.ref.read(coachActionsProvider).startLesson(widget.topic);
      if (mounted) setState(() {
        _result = result;
        _busy = false;
      });
    } catch (e) {
      if (mounted) setState(() {
        _error = '$e';
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('AI Classroom'),
        leading: IconButton(icon: const Icon(Icons.close_rounded), onPressed: widget.onBack),
      ),
      body: _busy
          ? const Loading(message: 'Gemma 4 is preparing your lesson…')
          : _error != null
              ? ErrorState(error: _error!, onRetry: _start)
              : _result == null
                  ? const Loading()
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                      children: [
                        // Topic header
                        Panel(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: AppTheme.teacher.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: Text(
                                      'LESSON',
                                      style: text.labelSmall?.copyWith(
                                        color: AppTheme.teacher,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  if (_result!.byGemma) ...[
                                    Gap.m,
                                    Text('Gemma 4', style: text.labelSmall?.copyWith(color: AppTheme.inkFaint)),
                                  ],
                                ],
                              ),
                              Gap.m,
                              Text(_result!.topic, style: text.headlineSmall),
                            ],
                          ),
                        ),
                        Gap.l,

                        // Introduction
                        if (_result!.introduction.isNotEmpty)
                          Panel(
                            tinted: true,
                            accent: AppTheme.student,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(children: [
                                  const Icon(Icons.mic_rounded, size: 15, color: AppTheme.student),
                                  Gap.s,
                                  Text('Teacher Says', style: text.labelSmall?.copyWith(
                                    color: AppTheme.student, fontWeight: FontWeight.w800)),
                                ]),
                                Gap.s,
                                Text(_result!.introduction, style: text.bodyLarge?.copyWith(height: 1.5)),
                              ],
                            ),
                          ),
                        if (_result!.introduction.isNotEmpty) Gap.l,

                        // Real-world example
                        if (_result!.realWorldExample.isNotEmpty) ...[
                          _SectionCard(
                            icon: Icons.public_rounded,
                            label: 'Real-World Example',
                            color: AppTheme.info,
                            body: _result!.realWorldExample,
                          ),
                          Gap.l,
                        ],

                        // Visual explanation
                        if (_result!.visualExplanation.isNotEmpty) ...[
                          _SectionCard(
                            icon: Icons.remove_red_eye_rounded,
                            label: 'Visual Explanation',
                            color: AppTheme.parent,
                            body: _result!.visualExplanation,
                          ),
                          Gap.l,
                        ],

                        // Lesson turns
                        if (_result!.turns.isNotEmpty) ...[
                          Panel(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Row(children: [
                                  Icon(Icons.meeting_room_rounded, size: 15, color: AppTheme.teacher),
                                  SizedBox(width: 6),
                                  Text('LESSON IN PROGRESS'),
                                ]),
                                Gap.l,
                                for (final turn in _result!.turns) ...[
                                  _LessonTurnWidget(turn: turn),
                                  Gap.s,
                                ],
                              ],
                            ),
                          ),
                          Gap.l,
                        ],

                        // Interactive questions
                        if (_result!.questions.isNotEmpty && !_quizRevealed) ...[
                          Panel(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Row(children: [
                                  Icon(Icons.quiz_outlined, size: 15, color: AppTheme.student),
                                  SizedBox(width: 6),
                                  Text('CHECK YOUR UNDERSTANDING'),
                                ]),
                                Gap.l,
                                for (final q in _result!.questions)
                                  _LessonQuestionCard(question: q),
                                Gap.m,
                                SizedBox(
                                  width: double.infinity,
                                  child: ElevatedButton.icon(
                                    onPressed: () => setState(() => _quizRevealed = true),
                                    icon: const Icon(Icons.check_rounded, size: 17),
                                    label: const Text('Complete quiz'),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Gap.l,
                        ],

                        // Summary & Flashcards (shown after quiz or if no quiz)
                        if (_quizRevealed || _result!.questions.isEmpty) ...[
                          if (_result!.summary.isNotEmpty)
                            Panel(
                              tinted: true,
                              accent: AppTheme.good,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Row(children: [
                                    Icon(Icons.auto_awesome_rounded, size: 15, color: AppTheme.good),
                                    SizedBox(width: 6),
                                    Text('KEY TAKEAWAY'),
                                  ]),
                                  Gap.s,
                                  Text(_result!.summary,
                                      style: text.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
                                ],
                              ),
                            ),
                          Gap.l,

                          // Flashcards
                          if (_result!.flashcards.isNotEmpty) ...[
                            _FlashcardList(flashcards: _result!.flashcards),
                            Gap.l,
                          ],

                          // Dream exam recommendation
                          if (_result!.dreamExamRecommendation.isNotEmpty)
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                onPressed: () => widget.ref.read(studentTabProvider.notifier).state = tabExam,
                                icon: const Icon(Icons.auto_awesome_rounded, size: 17),
                                label: Text(_result!.dreamExamRecommendation),
                              ),
                            ),
                        ],
                      ],
                    ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.icon,
    required this.label,
    required this.color,
    required this.body,
  });

  final IconData icon;
  final String label;
  final Color color;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 6),
            Text(label, style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: color, fontWeight: FontWeight.w800)),
          ]),
          Gap.s,
          Text(body, style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.5)),
        ],
      ),
    );
  }
}

class _LessonTurnWidget extends StatelessWidget {
  const _LessonTurnWidget({required this.turn});
  final CoachLessonTurn turn;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final tint = turn.isTeacher ? AppTheme.student : AppTheme.info;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: tint.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(
            turn.isTeacher ? Icons.school_rounded : Icons.person_rounded,
            size: 15,
            color: tint,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(turn.isTeacher ? 'Teacher' : 'You',
                  style: text.labelSmall?.copyWith(color: tint, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: turn.isTeacher ? AppTheme.card : tint.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: turn.isTeacher ? AppTheme.hairline : tint.withValues(alpha: 0.15)),
                ),
                child: Text(turn.text, style: text.bodyMedium?.copyWith(height: 1.4)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LessonQuestionCard extends StatelessWidget {
  const _LessonQuestionCard({required this.question});
  final CoachLessonQuestion question;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(question.text, style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          for (final opt in question.options)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  const Icon(Icons.circle_outlined, size: 10, color: AppTheme.inkFaint),
                  const SizedBox(width: 8),
                  Expanded(child: Text(opt, style: Theme.of(context).textTheme.bodySmall)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// ===========================================================================
// Whiteboard Mode — step-by-step explanation
// ===========================================================================

class _CoachWhiteboard extends StatefulWidget {
  const _CoachWhiteboard({
    required this.concept,
    required this.onBack,
    required this.ref,
  });

  final String concept;
  final VoidCallback onBack;
  final WidgetRef ref;

  @override
  State<_CoachWhiteboard> createState() => _CoachWhiteboardState();
}

class _CoachWhiteboardState extends State<_CoachWhiteboard> {
  bool _busy = false;
  CoachWhiteboardData? _result;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _busy = true; _error = null; });
    try {
      final result = await widget.ref.read(coachActionsProvider).generateWhiteboard(widget.concept);
      if (mounted) setState(() { _result = result; _busy = false; });
    } catch (e) {
      if (mounted) setState(() { _error = '$e'; _busy = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Whiteboard'),
        leading: IconButton(icon: const Icon(Icons.close_rounded), onPressed: widget.onBack),
      ),
      body: _busy
          ? const Loading(message: 'Preparing your whiteboard lesson…')
          : _error != null
              ? ErrorState(error: _error!, onRetry: _load)
              : _result == null
                  ? const Loading()
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                      children: [
                        Panel(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: AppTheme.warning.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text('WHITEBOARD', style: text.labelSmall?.copyWith(
                                    color: AppTheme.warning, fontWeight: FontWeight.w800)),
                                ),
                              ]),
                              Gap.m,
                              Text(_result!.title.isNotEmpty ? _result!.title : _result!.concept,
                                  style: text.headlineSmall),
                            ],
                          ),
                        ),
                        Gap.l,
                        for (final step in _result!.steps)
                          _WhiteboardStepCard(step: step),
                        if (_result!.summary.isNotEmpty) ...[
                          Gap.l,
                          Panel(
                            tinted: true,
                            accent: AppTheme.student,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Summary', style: text.titleMedium),
                                Gap.s,
                                Text(_result!.summary, style: text.bodyLarge?.copyWith(height: 1.5)),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
    );
  }
}

class _WhiteboardStepCard extends StatelessWidget {
  const _WhiteboardStepCard({required this.step});
  final CoachWhiteboardStep step;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Panel(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: AppTheme.warning.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Center(
                child: Text('${step.step}',
                    style: text.titleSmall?.copyWith(color: AppTheme.warning, fontWeight: FontWeight.w800)),
              ),
            ),
            Gap.m,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (step.title.isNotEmpty)
                    Text(step.title, style: text.titleSmall),
                  if (step.content.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(step.content, style: text.bodyMedium?.copyWith(height: 1.5)),
                  ],
                  if (step.formula.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppTheme.surface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppTheme.hairline),
                      ),
                      child: Text(step.formula, style: text.bodyMedium?.copyWith(
                        fontFamily: 'monospace', fontWeight: FontWeight.w600)),
                    ),
                  ],
                  if (step.visualHint.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Icon(Icons.visibility_outlined, size: 14, color: AppTheme.info),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(step.visualHint, style: text.bodySmall?.copyWith(
                            color: AppTheme.info, fontStyle: FontStyle.italic)),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ===========================================================================
// Flashcards Mode
// ===========================================================================

class _CoachFlashcards extends StatefulWidget {
  const _CoachFlashcards({
    required this.concept,
    required this.onBack,
    required this.ref,
  });

  final String concept;
  final VoidCallback onBack;
  final WidgetRef ref;

  @override
  State<_CoachFlashcards> createState() => _CoachFlashcardsState();
}

class _CoachFlashcardsState extends State<_CoachFlashcards> {
  bool _busy = false;
  CoachFlashcardData? _result;
  String? _error;
  int _currentIndex = 0;
  bool _flipped = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _busy = true; _error = null; });
    try {
      final result = await widget.ref.read(coachActionsProvider).generateFlashcards(widget.concept);
      if (mounted) setState(() { _result = result; _busy = false; });
    } catch (e) {
      if (mounted) setState(() { _error = '$e'; _busy = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Flashcards'),
        leading: IconButton(icon: const Icon(Icons.close_rounded), onPressed: widget.onBack),
      ),
      body: _busy
          ? const Loading(message: 'Generating flashcards…')
          : _error != null
              ? ErrorState(error: _error!, onRetry: _load)
              : _result == null
                  ? const Loading()
                  : (_result!.flashcards.isEmpty
                      ? const Center(child: Text('No flashcards generated yet.'))
                      : Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(20),
                              child: Column(
                                children: [
                                  Text('${_currentIndex + 1} of ${_result!.flashcards.length}',
                                      style: text.bodyMedium),
                                  Gap.m,
                                  GestureDetector(
                                    onTap: () => setState(() => _flipped = !_flipped),
                                    child: AnimatedContainer(
                                      duration: const Duration(milliseconds: 300),
                                      width: double.infinity,
                                      height: 220,
                                      decoration: BoxDecoration(
                                        color: AppTheme.card,
                                        borderRadius: BorderRadius.circular(20),
                                        border: Border.all(color: AppTheme.hairline),
                                        boxShadow: [
                                          BoxShadow(
                                            color: AppTheme.student.withValues(alpha: 0.06),
                                            blurRadius: 12,
                                            offset: const Offset(0, 4),
                                          ),
                                        ],
                                      ),
                                      child: Center(
                                        child: Padding(
                                          padding: const EdgeInsets.all(24),
                                          child: Text(
                                            _flipped
                                                ? _result!.flashcards[_currentIndex]['back'] ?? ''
                                                : _result!.flashcards[_currentIndex]['front'] ?? '',
                                            style: text.titleLarge?.copyWith(height: 1.4),
                                            textAlign: TextAlign.center,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Gap.m,
                                  Text(
                                    'Tap to ${_flipped ? 'see question' : 'reveal answer'}',
                                    style: text.labelSmall?.copyWith(color: AppTheme.inkFaint),
                                  ),
                                ],
                              ),
                            ),
                            const Spacer(),
                            Padding(
                              padding: const EdgeInsets.all(20),
                              child: Row(
                                children: [
                                  if (_currentIndex > 0)
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        onPressed: () => setState(() {
                                          _currentIndex--;
                                          _flipped = false;
                                        }),
                                        icon: const Icon(Icons.arrow_back_rounded, size: 17),
                                        label: const Text('Previous'),
                                      ),
                                    ),
                                  if (_currentIndex > 0) Gap.m,
                                  Expanded(
                                    child: ElevatedButton.icon(
                                      onPressed: () => setState(() {
                                        if (_currentIndex < _result!.flashcards.length - 1) {
                                          _currentIndex++;
                                          _flipped = false;
                                        }
                                      }),
                                      icon: Icon(
                                        _currentIndex >= _result!.flashcards.length - 1
                                            ? Icons.check_rounded
                                            : Icons.arrow_forward_rounded,
                                        size: 17,
                                      ),
                                      label: Text(_currentIndex >= _result!.flashcards.length - 1
                                          ? 'Done'
                                          : 'Next'),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        )),
    );
  }
}

// ===========================================================================
// Study Plan Mode
// ===========================================================================

class _CoachStudyPlan extends StatefulWidget {
  const _CoachStudyPlan({
    required this.onBack,
    required this.ref,
  });

  final VoidCallback onBack;
  final WidgetRef ref;

  @override
  State<_CoachStudyPlan> createState() => _CoachStudyPlanState();
}

class _CoachStudyPlanState extends State<_CoachStudyPlan> {
  bool _busy = false;
  int _days = 7;
  int _minutesPerDay = 30;
  CoachStudyPlanData? _result;
  String? _error;
  int _selectedDay = 0;

  Future<void> _generate() async {
    setState(() { _busy = true; _error = null; });
    try {
      final result = await widget.ref.read(coachActionsProvider).createStudyPlan(
        days: _days,
        minutesPerDay: _minutesPerDay,
      );
      if (mounted) setState(() { _result = result; _busy = false; });
    } catch (e) {
      if (mounted) setState(() { _error = '$e'; _busy = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    if (_result == null && !_busy) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Study Plan'),
          leading: IconButton(icon: const Icon(Icons.close_rounded), onPressed: widget.onBack),
        ),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Icon(Icons.calendar_month_rounded, size: 48, color: AppTheme.good),
            Gap.l,
            Text('Create Your Study Plan', style: text.headlineSmall),
            Gap.m,
            Text('Tell me your available time and I will build a personalized plan.',
                style: text.bodyLarge),
            Gap.xl,
            Row(
              children: [
                Text('Days:', style: text.bodyLarge),
                Gap.m,
                SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 3, label: Text('3')),
                    ButtonSegment(value: 7, label: Text('7')),
                    ButtonSegment(value: 14, label: Text('14')),
                  ],
                  selected: {_days},
                  onSelectionChanged: (v) => setState(() => _days = v.first),
                ),
              ],
            ),
            Gap.l,
            Row(
              children: [
                Text('Minutes/day:', style: text.bodyLarge),
                Gap.m,
                SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 15, label: Text('15')),
                    ButtonSegment(value: 30, label: Text('30')),
                    ButtonSegment(value: 60, label: Text('60')),
                  ],
                  selected: {_minutesPerDay},
                  onSelectionChanged: (v) => setState(() => _minutesPerDay = v.first),
                ),
              ],
            ),
            Gap.xl,
            BusyButton(
              label: 'Generate Study Plan',
              busyLabel: 'Creating your plan…',
              icon: Icons.auto_awesome_rounded,
              busy: _busy,
              onPressed: _generate,
            ),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Study Plan'),
        leading: IconButton(icon: const Icon(Icons.close_rounded), onPressed: widget.onBack),
      ),
      body: _busy
          ? const Loading(message: 'Creating your personalized study plan…')
          : _error != null
              ? ErrorState(error: _error!, onRetry: _generate)
              : _result == null
                  ? const Loading()
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                      children: [
                        Panel(
                          tinted: true,
                          accent: AppTheme.good,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(children: [
                                const Icon(Icons.auto_awesome_rounded, size: 16, color: AppTheme.good),
                                Gap.s,
                                Expanded(
                                  child: Text(_result!.headline, style: text.titleMedium),
                                ),
                              ]),
                              Gap.s,
                              Text(
                                '${_result!.days.length} days · ${_result!.totalMinutes} total minutes',
                                style: text.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        Gap.l,
                        Row(
                          children: [
                            const SectionHeader('Your Plan'),
                            Gap.m,
                            Text('${_result!.totalMinutes} min total',
                                style: text.labelSmall?.copyWith(color: AppTheme.inkFaint)),
                          ],
                        ),
                        Gap.m,
                        for (final day in _result!.days)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Panel(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        width: 32,
                                        height: 32,
                                        decoration: BoxDecoration(
                                          color: AppTheme.good.withValues(alpha: 0.10),
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Center(
                                          child: Text('${day.day}',
                                              style: text.titleSmall?.copyWith(
                                                  color: AppTheme.good, fontWeight: FontWeight.w800)),
                                        ),
                                      ),
                                      Gap.m,
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(day.focus, style: text.titleSmall),
                                            Text('${day.estimatedMinutes} min',
                                                style: text.labelSmall),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (day.activities.isNotEmpty) ...[
                                    Gap.m,
                                    for (final activity in day.activities)
                                      Padding(
                                        padding: const EdgeInsets.only(bottom: 4),
                                        child: Row(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            const Icon(Icons.check_circle_outline_rounded,
                                                size: 14, color: AppTheme.good),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Text(activity, style: text.bodySmall),
                                            ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
    );
  }
}

// ===========================================================================
// Reusable Flashcards display (for within lesson)
// ===========================================================================

class _FlashcardList extends StatelessWidget {
  const _FlashcardList({required this.flashcards});
  final List<Map<String, String>> flashcards;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          const Icon(Icons.style_rounded, size: 15, color: AppTheme.parent),
          const SizedBox(width: 6),
          Text('KEY FLASHCARDS',
              style: text.labelSmall?.copyWith(color: AppTheme.parent, fontWeight: FontWeight.w800)),
        ]),
        Gap.m,
        for (final card in flashcards) ...[
          Container(
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: AppTheme.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.hairline),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(card['front'] ?? '',
                    style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text(card['back'] ?? '',
                    style: text.bodySmall?.copyWith(color: AppTheme.inkFaint)),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
