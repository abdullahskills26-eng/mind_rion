import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../models/models.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';
import 'student_widgets.dart';

/// The adaptive assessment.
///
/// One screen, one state machine: setup → question → answered → … → profile.
/// The point is that Gemma writes each question after seeing the last answer, so
/// every step costs a few seconds of model time. The UI says which step it is on
/// and why it is waiting; it never fakes a question and never fakes a profile.
enum _Phase { setup, starting, question, checking, answered, finishing, result }

class AssessmentScreen extends ConsumerStatefulWidget {
  const AssessmentScreen({super.key});

  @override
  ConsumerState<AssessmentScreen> createState() => _AssessmentScreenState();
}

class _AssessmentScreenState extends ConsumerState<AssessmentScreen> {
  final _subject = TextEditingController(text: 'General');

  _Phase _phase = _Phase.setup;
  int _count = 8;

  AssessmentQuestion? _question;
  AnswerResult? _answer;
  int? _selected;
  AssessmentResult? _result;
  Object? _error;

  @override
  void dispose() {
    _subject.dispose();
    super.dispose();
  }

  void _reset() {
    setState(() {
      _phase = _Phase.setup;
      _question = null;
      _answer = null;
      _selected = null;
      _result = null;
      _error = null;
    });
  }

  Future<void> _start() async {
    final subject = _subject.text.trim();
    setState(() {
      _phase = _Phase.starting;
      _error = null;
    });

    try {
      final first = await ai.startAssessment(
        subject: subject.isEmpty ? 'General' : subject,
        questionCount: _count,
      );
      if (!mounted) return;
      setState(() {
        _question = first;
        _phase = _Phase.question;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error);
    }
  }

  Future<void> _answerWith(int index) async {
    final question = _question;
    if (question == null) return;

    setState(() {
      _selected = index;
      _phase = _Phase.checking;
      _error = null;
    });

    try {
      final result = await ai.answerQuestion(
        assessmentId: question.assessmentId,
        itemId: question.itemId,
        answerIndex: index,
      );
      if (!mounted) return;
      setState(() {
        _answer = result;
        _phase = _Phase.answered;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error);
    }
  }

  Future<void> _next() async {
    final answer = _answer;
    final question = _question;
    if (answer == null || question == null) return;

    final next = answer.nextQuestion;
    if (!answer.finished && next != null) {
      setState(() {
        _question = next;
        _answer = null;
        _selected = null;
        _phase = _Phase.question;
      });
      return;
    }

    setState(() {
      _phase = _Phase.finishing;
      _error = null;
    });

    try {
      final result = await ai.finishAssessment(question.assessmentId);
      if (!mounted) return;
      setState(() {
        _result = result;
        _phase = _Phase.result;
      });
      await ref.read(studentActionsProvider).refreshAfterAssessment();
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error);
    }
  }

  Future<void> _abandon() async {
    final question = _question;
    if (question == null) {
      _reset();
      return;
    }

    final quit = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Leave this assessment?'),
        content: const Text(
          'Your answers so far are discarded and no profile is built. You can '
          'start a fresh one whenever you like.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep going'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Leave'),
          ),
        ],
      ),
    );
    if (quit != true) return;

    try {
      await ai.abandonAssessment(question.assessmentId);
    } catch (_) {
      // Abandoning is best-effort — the student is leaving either way.
    }
    if (!mounted) return;
    _reset();
  }

  bool get _inProgress =>
      _phase == _Phase.question ||
      _phase == _Phase.checking ||
      _phase == _Phase.answered;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('AI Assessment'),
        actions: [
          if (_inProgress)
            TextButton(onPressed: _abandon, child: const Text('Leave')),
          if (!_inProgress) const ProfileAction(),
        ],
      ),
      body: _body(),
    );
  }

  Widget _body() {
    final error = _error;
    if (error != null) {
      return ErrorView(
        error: error,
        onRetry: () {
          // A failure mid-run cannot be resumed honestly — start clean.
          _reset();
        },
      );
    }

    return switch (_phase) {
      _Phase.setup => _Setup(
          subject: _subject,
          count: _count,
          onCount: (c) => setState(() => _count = c),
          onStart: _start,
        ),
      _Phase.starting =>
        const AIThinking(message: 'Gemma is writing your first question…'),
      _Phase.checking =>
        const AIThinking(message: 'Gemma is checking your answer…'),
      _Phase.finishing =>
        const AIThinking(message: 'Gemma is building your profile…'),
      _Phase.question || _Phase.answered => _QuestionView(
          question: _question!,
          answer: _answer,
          selected: _selected,
          onSelect: _answerWith,
          onNext: _next,
        ),
      _Phase.result => _ResultView(result: _result!, onDone: _reset),
    };
  }
}

// ---------------------------------------------------------------------------
// (a) Setup
// ---------------------------------------------------------------------------

class _Setup extends ConsumerWidget {
  const _Setup({
    required this.subject,
    required this.count,
    required this.onCount,
    required this.onStart,
  });

  final TextEditingController subject;
  final int count;
  final ValueChanged<int> onCount;
  final Future<void> Function() onStart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final history = ref.watch(assessmentHistoryProvider);

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
      children: [
        Reveal(
          child: Panel(
            filled: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const AIBadge(),
                Gap.m,
                Text('An assessment that adapts to you',
                    style: t.textTheme.titleLarge),
                Gap.s,
                Text(
                  'Gemma writes each question after seeing how you answered the '
                  'last one — get it right and it pushes harder, get it wrong '
                  'and it probes what you actually misunderstood. At the end it '
                  'reads the whole run and writes your learning profile.',
                  style: t.textTheme.bodyMedium
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
        Gap.xl,
        Reveal(
          index: 1,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHeader('Subject',
                  subtitle: 'What should it ask you about?'),
              TextField(
                controller: subject,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  hintText: 'e.g. Physics, Algebra, English Literature',
                  prefixIcon: Icon(Icons.subject_rounded),
                ),
              ),
              Gap.xl,
              const SectionHeader('Questions',
                  subtitle: 'Each one takes a few seconds to write.'),
              Wrap(
                spacing: 10,
                children: [
                  for (final option in [5, 8, 12])
                    ChoiceChip(
                      label: Text('$option questions'),
                      selected: count == option,
                      onSelected: (_) => onCount(option),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                    ),
                ],
              ),
              Gap.xl,
              BusyButton(
                onPressed: onStart,
                label: 'Start assessment',
                icon: Icons.play_arrow_rounded,
              ),
            ],
          ),
        ),
        Gap.xxl,
        Reveal(
          index: 2,
          child: history.when(
            loading: () => const SizedBox.shrink(),
            error: (error, _) => ErrorView(
              error: error,
              onRetry: () => ref.invalidate(assessmentHistoryProvider),
            ),
            data: (data) {
              if (data.isEmpty) return const SizedBox.shrink();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionHeader('Past assessments',
                      subtitle: 'Tap one to reread its profile'),
                  for (final summary in data)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _HistoryTile(summary: summary),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({required this.summary});

  final AssessmentSummary summary;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final completed = summary.completedAt;
    final profile = summary.profile;

    return Panel(
      padding: const EdgeInsets.all(16),
      onTap: profile == null
          ? null
          : () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                showDragHandle: true,
                builder: (_) => DraggableScrollableSheet(
                  expand: false,
                  initialChildSize: 0.85,
                  maxChildSize: 0.95,
                  builder: (sheetContext, controller) => ListView(
                    controller: controller,
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
                    children: [
                      Text(
                        summary.subject.isEmpty ? 'Assessment' : summary.subject,
                        style: Theme.of(sheetContext).textTheme.headlineSmall,
                      ),
                      Gap.s,
                      Text(
                        '${summary.correct} of ${summary.asked} correct'
                        '${completed == null ? '' : ' · ${formatDate(completed)}'}',
                        style: Theme.of(sheetContext)
                            .textTheme
                            .bodyMedium
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                      Gap.l,
                      LearningProfileView(profile: profile),
                    ],
                  ),
                ),
              ),
      child: Row(
        children: [
          ScoreBadge(summary.accuracy, size: 46),
          Gap.m,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  summary.subject.isEmpty ? 'Assessment' : summary.subject,
                  style: t.textTheme.titleMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 3),
                Text(
                  '${summary.correct}/${summary.asked} correct'
                  '${completed == null ? '' : ' · ${formatDay(completed)}'}',
                  style: t.textTheme.bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          if (profile == null)
            Pill(
              summary.status == 'active' ? 'Unfinished' : 'No profile',
              color: scheme.onSurfaceVariant,
            )
          else
            Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// (b) Question + immediate feedback
// ---------------------------------------------------------------------------

class _QuestionView extends StatelessWidget {
  const _QuestionView({
    required this.question,
    required this.answer,
    required this.selected,
    required this.onSelect,
    required this.onNext,
  });

  final AssessmentQuestion question;
  final AnswerResult? answer;
  final int? selected;
  final ValueChanged<int> onSelect;
  final Future<void> Function() onNext;

  Color _difficultyColor(ColorScheme scheme) => switch (question.difficulty) {
        'easy' => scheme.success,
        'hard' => scheme.danger,
        _ => scheme.warning,
      };

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final result = answer;
    final answered = result != null;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'Question ${question.position} of ${question.total}',
                    style: t.textTheme.titleMedium,
                  ),
                  const Spacer(),
                  Pill(
                    question.difficulty,
                    color: _difficultyColor(scheme),
                    icon: Icons.speed_rounded,
                  ),
                ],
              ),
              Gap.m,
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: (question.position - 1) / question.total.clamp(1, 999),
                  minHeight: 6,
                  backgroundColor: scheme.surfaceContainerHighest,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              if (question.concept.isNotEmpty) ...[
                Pill(question.concept, icon: Icons.tag_rounded),
                Gap.m,
              ],
              Text(
                question.question,
                style: t.textTheme.headlineSmall?.copyWith(height: 1.35),
              ),
              Gap.xl,
              for (var i = 0; i < question.options.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _OptionCard(
                    label: String.fromCharCode(65 + i),
                    text: question.options[i],
                    selected: selected == i,
                    correct: answered ? result.correctIndex == i : null,
                    enabled: !answered,
                    onTap: () => onSelect(i),
                  ),
                ),
              if (answered) ...[
                Gap.l,
                Panel(
                  filled: true,
                  tint: result.isCorrect ? scheme.success : scheme.danger,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            result.isCorrect
                                ? Icons.check_circle_rounded
                                : Icons.cancel_rounded,
                            color: result.isCorrect
                                ? scheme.success
                                : scheme.danger,
                          ),
                          Gap.s,
                          Text(
                            result.isCorrect ? 'Correct' : 'Not quite',
                            style: t.textTheme.titleLarge?.copyWith(
                              color: result.isCorrect
                                  ? scheme.success
                                  : scheme.danger,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '${result.correct}/${result.asked}',
                            style: t.textTheme.bodyMedium
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                      if (result.explanation.isNotEmpty) ...[
                        Gap.m,
                        Text(result.explanation,
                            style: t.textTheme.bodyMedium
                                ?.copyWith(height: 1.55)),
                      ],
                    ],
                  ),
                ),
                Gap.l,
                BusyButton(
                  onPressed: onNext,
                  label: result.finished || result.nextQuestion == null
                      ? 'See my profile'
                      : 'Next question',
                  icon: result.finished || result.nextQuestion == null
                      ? Icons.insights_rounded
                      : Icons.arrow_forward_rounded,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _OptionCard extends StatelessWidget {
  const _OptionCard({
    required this.label,
    required this.text,
    required this.selected,
    required this.correct,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final String text;
  final bool selected;

  /// Null until the answer comes back.
  final bool? correct;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    Color? tint;
    if (correct == true) {
      tint = scheme.success;
    } else if (selected && correct == false) {
      tint = scheme.danger;
    } else if (selected) {
      tint = scheme.primary;
    }

    return Panel(
      onTap: enabled ? onTap : null,
      tint: tint,
      filled: tint != null,
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: (tint ?? scheme.onSurfaceVariant).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Text(
              label,
              style: t.textTheme.labelLarge
                  ?.copyWith(color: tint ?? scheme.onSurfaceVariant),
            ),
          ),
          Gap.m,
          Expanded(child: Text(text, style: t.textTheme.bodyLarge)),
          if (correct == true)
            Icon(Icons.check_rounded, size: 19, color: scheme.success)
          else if (selected && correct == false)
            Icon(Icons.close_rounded, size: 19, color: scheme.danger),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// (d) Result
// ---------------------------------------------------------------------------

class _ResultView extends StatelessWidget {
  const _ResultView({required this.result, required this.onDone});

  final AssessmentResult result;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final score =
        result.asked == 0 ? 0.0 : result.correct / result.asked * 100;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 48),
      children: [
        Reveal(
          child: Panel(
            filled: true,
            tint: scheme.forScore(score),
            child: Row(
              children: [
                ScoreBadge(score, size: 76, label: '%'),
                Gap.l,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${result.correct} of ${result.asked} correct',
                          style: t.textTheme.titleLarge),
                      const SizedBox(height: 3),
                      Text(
                        result.subject.isEmpty
                            ? 'Assessment complete'
                            : result.subject,
                        style: t.textTheme.bodyMedium
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Gap.xl,
        Reveal(index: 1, child: LearningProfileView(profile: result.profile)),
        if (result.items.isNotEmpty) ...[
          Gap.xxl,
          const SectionHeader('Question by question',
              subtitle: 'What you picked, and what was right'),
          for (var i = 0; i < result.items.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Reveal(
                index: i,
                child: _ReviewTile(item: result.items[i]),
              ),
            ),
        ],
        Gap.xl,
        FilledButton.icon(
          onPressed: onDone,
          icon: const Icon(Icons.done_rounded, size: 18),
          label: const Text('Done'),
        ),
      ],
    );
  }
}

class _ReviewTile extends StatelessWidget {
  const _ReviewTile({required this.item});

  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    final isCorrect = item['is_correct'] == true;
    final options = (item['options'] as List? ?? const [])
        .map((e) => '$e')
        .toList(growable: false);
    final correctIndex = item['correct_index'] is num
        ? (item['correct_index'] as num).toInt()
        : -1;
    final answerIndex =
        item['answer_index'] is num ? (item['answer_index'] as num).toInt() : -1;

    String option(int i) =>
        i >= 0 && i < options.length ? options[i] : 'Not answered';

    final explanation = '${item['explanation'] ?? ''}';

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                isCorrect ? Icons.check_circle_rounded : Icons.cancel_rounded,
                size: 19,
                color: isCorrect ? scheme.success : scheme.danger,
              ),
              Gap.s,
              Expanded(
                child: Text('${item['question'] ?? ''}',
                    style: t.textTheme.titleMedium),
              ),
            ],
          ),
          Gap.m,
          _AnswerRow(
            label: 'You',
            text: option(answerIndex),
            color: isCorrect ? scheme.success : scheme.danger,
          ),
          if (!isCorrect) ...[
            const SizedBox(height: 6),
            _AnswerRow(
              label: 'Correct',
              text: option(correctIndex),
              color: scheme.success,
            ),
          ],
          if (explanation.isNotEmpty) ...[
            Gap.m,
            Text(
              explanation,
              style: t.textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant, height: 1.5),
            ),
          ],
        ],
      ),
    );
  }
}

class _AnswerRow extends StatelessWidget {
  const _AnswerRow({
    required this.label,
    required this.text,
    required this.color,
  });

  final String label;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 62,
          child: Text(
            label.toUpperCase(),
            style: t.textTheme.labelSmall
                ?.copyWith(color: color, fontWeight: FontWeight.w800),
          ),
        ),
        Expanded(child: Text(text, style: t.textTheme.bodyMedium)),
      ],
    );
  }
}
