import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../models/models.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';
import 'student_widgets.dart';

/// The Dream Exam.
///
/// The differentiator is not that a model wrote the questions — anything can do
/// that. It is that the paper can explain itself: why these questions, and what
/// it deliberately left OUT because you already own it. So the rationale is shown
/// before the first question, not buried in a settings page.

enum ExamPhase { setup, briefing, taking, result }

class ExamState {
  const ExamState({
    this.phase = ExamPhase.setup,
    this.paper,
    this.answers = const [],
    this.index = 0,
    this.result,
    this.busy = false,
    this.error,
    this.startedAt,
  });

  final ExamPhase phase;
  final Paper? paper;

  /// -1 means unanswered. Kept as a dense list because that is exactly the shape
  /// the submit endpoint wants.
  final List<int> answers;
  final int index;
  final AttemptResult? result;
  final bool busy;
  final String? error;
  final DateTime? startedAt;

  int get answered => answers.where((a) => a >= 0).length;

  bool get allAnswered =>
      answers.isNotEmpty && answers.every((a) => a >= 0);
}

class ExamController extends StateNotifier<ExamState> {
  ExamController(this.ref) : super(const ExamState());

  final Ref ref;

  Future<void> generate({
    String subject = 'Mixed',
    int questionCount = 8,
    String paperType = 'dream_exam',
  }) async {
    state = const ExamState(busy: true);

    try {
      final paper = await ref.read(studentActionsProvider).generatePaper(
            subject: subject,
            questionCount: questionCount,
            paperType: paperType,
          );

      if (!mounted) return;

      if (paper.questions.isEmpty) {
        state = const ExamState(
          error: 'The server returned a paper with no questions.',
        );
        return;
      }

      state = ExamState(
        phase: ExamPhase.briefing,
        paper: paper,
        answers: List<int>.filled(paper.questions.length, -1),
      );
    } catch (error) {
      if (!mounted) return;
      state = ExamState(error: '$error');
    }
  }

  Future<void> openAssigned(String paperId) async {
    state = const ExamState(busy: true);
    try {
      final paper = await ref.read(studentActionsProvider).loadPaper(paperId);
      if (!mounted) return;
      if (paper.questions.isEmpty) {
        state = const ExamState(error: 'This class assessment has no questions.');
        return;
      }
      state = ExamState(
        phase: ExamPhase.briefing,
        paper: paper,
        answers: List<int>.filled(paper.questions.length, -1),
      );
    } catch (error) {
      if (!mounted) return;
      state = ExamState(error: '$error');
    }
  }

  void start() {
    final paper = state.paper;
    if (paper == null) return;
    state = ExamState(
      phase: ExamPhase.taking,
      paper: paper,
      answers: state.answers,
      startedAt: DateTime.now(),
    );
  }

  void choose(int option) {
    final paper = state.paper;
    if (paper == null || state.phase != ExamPhase.taking) return;

    final answers = [...state.answers];
    answers[state.index] = option;
    state = _taking(answers: answers);
  }

  void move(int delta) {
    final paper = state.paper;
    if (paper == null) return;
    final next = (state.index + delta).clamp(0, paper.questions.length - 1);
    state = _taking(index: next);
  }

  Future<void> submit() async {
    final paper = state.paper;
    if (paper == null || state.busy) return;

    final started = state.startedAt;
    final seconds =
        started == null ? 0 : DateTime.now().difference(started).inSeconds;

    state = _taking(busy: true, clearError: true);

    try {
      final result = await ref.read(studentActionsProvider).submit(
            paper.id,
            state.answers,
            durationSeconds: seconds,
          );

      if (!mounted) return;
      state = ExamState(
        phase: ExamPhase.result,
        paper: paper,
        answers: state.answers,
        result: result,
      );
    } catch (error) {
      if (!mounted) return;
      state = _taking(error: '$error');
    }
  }

  void reset() => state = const ExamState();

  ExamState _taking({
    List<int>? answers,
    int? index,
    bool busy = false,
    String? error,
    bool clearError = false,
  }) {
    return ExamState(
      phase: ExamPhase.taking,
      paper: state.paper,
      answers: answers ?? state.answers,
      index: index ?? state.index,
      startedAt: state.startedAt,
      busy: busy,
      error: clearError ? null : (error ?? state.error),
    );
  }
}

final examControllerProvider =
    StateNotifierProvider<ExamController, ExamState>(ExamController.new);

// ---------------------------------------------------------------------------

class ExamScreen extends ConsumerStatefulWidget {
  const ExamScreen({super.key});

  @override
  ConsumerState<ExamScreen> createState() => _ExamScreenState();
}

class _ExamScreenState extends ConsumerState<ExamScreen> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    // Only redraws the clock. The elapsed time itself is derived from startedAt,
    // so a paused isolate or a backgrounded app cannot drift it.
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && ref.read(examControllerProvider).phase == ExamPhase.taking) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(examControllerProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Dream Exam'),
        actions: [
          if (state.phase == ExamPhase.briefing ||
              state.phase == ExamPhase.result)
            TextButton(
              onPressed: () =>
                  ref.read(examControllerProvider.notifier).reset(),
              child: const Text('New paper'),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: switch (state.phase) {
            ExamPhase.setup => _Setup(key: const ValueKey('setup'), state: state),
            ExamPhase.briefing =>
              _Briefing(key: const ValueKey('briefing'), state: state),
            ExamPhase.taking =>
              _Taking(key: const ValueKey('taking'), state: state),
            ExamPhase.result =>
              _Result(key: const ValueKey('result'), state: state),
          },
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// (a) Setup
// ---------------------------------------------------------------------------

const _defaultSubjects = [
  'Mixed',
  'Mathematics',
  'Physics',
  'Chemistry',
  'Biology',
  'English',
  'History',
];

const _counts = [5, 8, 10, 15];

class _Setup extends ConsumerStatefulWidget {
  const _Setup({super.key, required this.state});

  final ExamState state;

  @override
  ConsumerState<_Setup> createState() => _SetupState();
}

class _SetupState extends ConsumerState<_Setup> {
  String _subject = 'Mixed';
  int _count = 8;

  List<String> _buildSubjects(List<Map<String, dynamic>> classes) {
    if (classes.isEmpty) return _defaultSubjects;
    final classSubjects = classes
        .map((c) => (c['subject'] as String?)?.trim() ?? '')
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList();
    final result = <String>['Mixed'];
    for (final s in classSubjects) {
      if (!result.contains(s)) result.add(s);
    }
    for (final s in _defaultSubjects) {
      if (!result.contains(s)) result.add(s);
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final assigned = ref.watch(assignedPapersProvider);
    final classesAsync = ref.watch(classesProvider);
    final subjects = classesAsync.maybeWhen(
      data: _buildSubjects,
      orElse: () => _defaultSubjects,
    );
    if (!subjects.contains(_subject)) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) { if (mounted) setState(() => _subject = 'Mixed'); },
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
      children: [
        Reveal(
          child: Panel(
            tinted: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Pill('Built for you alone',
                    color: AppTheme.student,
                    filled: true,
                    icon: Icons.auto_awesome_rounded),
                Gap.m,
                Text('Not a past paper. Your paper.', style: text.headlineSmall),
                Gap.s,
                Text(
                  'Every question targets a gap your twin has actually measured. '
                  'Anything you have already mastered is deliberately left out — '
                  'and the paper will tell you what it left out, and why.',
                  style: text.bodyMedium,
                ),
              ],
            ),
          ),
        ),
        Gap.xl,
        if (widget.state.error != null) ...[
          InlineError(widget.state.error!),
          Gap.l,
        ],
        const SectionHeader(
          'From your classes',
          subtitle: 'Teacher-assigned assessments feed back into your class heatmap.',
        ),
        assigned.when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Loading(message: 'Checking your classes…'),
          ),
          error: (error, _) => const HonestNote(
            'Your class assessments could not be loaded yet. Pull to refresh and try again.',
            title: 'Class assessments unavailable',
          ),
          data: (papers) {
            if (papers.isEmpty) {
              return const HonestNote(
                'No class assessments are waiting. When your teacher assigns one, it appears here.',
                title: 'No class assessments yet',
              );
            }
            return Column(
              children: [
                for (final paper in papers) ...[
                  _AssignedPaperTile(paper: paper),
                  Gap.m,
                ],
              ],
            );
          },
        ),
        Gap.xxl,
        Text('Subject', style: text.titleMedium),
        Gap.m,
        ChoiceChips<String>(
          values: subjects,
          selected: _subject,
          onChanged: (v) => setState(() => _subject = v),
          label: (v) => v,
        ),
        Gap.xl,
        Text('Questions', style: text.titleMedium),
        Gap.m,
        ChoiceChips<int>(
          values: _counts,
          selected: _count,
          onChanged: (v) => setState(() => _count = v),
          label: (v) => '$v',
        ),
        Gap.xxl,
        BusyButton(
          label: 'Generate my Dream Exam',
          busyLabel: 'Writing your paper…',
          icon: Icons.auto_awesome_rounded,
          busy: widget.state.busy,
          onPressed: () => ref.read(examControllerProvider.notifier).generate(
                subject: _subject,
                questionCount: _count,
              ),
        ),
        Gap.m,
        Text(
          'This takes a few seconds — the twin is choosing questions, not '
          'pulling them off a shelf.',
          textAlign: TextAlign.center,
          style: text.bodySmall,
        ),
      ],
    );
  }
}

class _AssignedPaperTile extends ConsumerWidget {
  const _AssignedPaperTile({required this.paper});

  final Map<String, dynamic> paper;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = paper['id'] as String?;
    final title = paper['title'] as String? ?? 'Class assessment';
    final className = paper['class_name'] as String? ?? 'Your class';
    final subject = paper['subject'] as String? ?? '';
    final count = (paper['question_count'] as num?)?.toInt() ?? 0;
    final minutes = (paper['time_limit_minutes'] as num?)?.toInt() ?? 0;
    return Panel(
      padding: const EdgeInsets.all(16),
      onTap: id == null
          ? null
          : () => ref.read(examControllerProvider.notifier).openAssigned(id),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppTheme.teacher.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.assignment_rounded, color: AppTheme.teacher),
          ),
          Gap.m,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 3),
                Text(
                  [className, subject, if (count > 0) '$count questions', if (minutes > 0) '$minutes min']
                      .where((value) => value.isNotEmpty)
                      .join(' · '),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: AppTheme.inkFaint),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// (b) Briefing — the rationale, before a single question.
// ---------------------------------------------------------------------------

class _Briefing extends ConsumerWidget {
  const _Briefing({super.key, required this.state});

  final ExamState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final paper = state.paper;
    if (paper == null) return const SizedBox.shrink();

    final text = Theme.of(context).textTheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
      children: [
        Reveal(
          child: Row(
            children: [
              Expanded(child: Text(paper.title, style: text.headlineSmall)),
              Gap.s,
              SourceBadge(paper.generatedBy),
            ],
          ),
        ),
        Gap.m,
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            Pill(paper.subject, icon: Icons.menu_book_rounded),
            Pill('${paper.questions.length} questions',
                icon: Icons.format_list_numbered_rounded),
            Pill('${paper.timeLimitMinutes} min suggested',
                icon: Icons.schedule_rounded),
          ],
        ),
        Gap.xl,
        if (paper.rationale.isNotEmpty)
          Reveal(
            delay: const Duration(milliseconds: 80),
            child: Panel(
              tinted: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.psychology_rounded,
                          size: 18, color: AppTheme.student),
                      const SizedBox(width: 8),
                      Text('Why these questions',
                          style: text.titleMedium
                              ?.copyWith(color: AppTheme.student)),
                    ],
                  ),
                  Gap.m,
                  Text(
                    paper.rationale,
                    style: text.bodyLarge?.copyWith(height: 1.6),
                  ),
                ],
              ),
            ),
          )
        else
          const HonestNote(
            'This paper came back without a rationale, so there is nothing to '
            'show here. The questions below are still targeted at your measured '
            'gaps.',
          ),
        Gap.xl,
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('What it covers', style: text.titleMedium),
              Gap.m,
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final topic in {
                    for (final q in paper.questions) q.topic,
                  })
                    Pill(topic),
                ],
              ),
            ],
          ),
        ),
        Gap.xxl,
        BusyButton(
          label: 'Start the paper',
          icon: Icons.play_arrow_rounded,
          onPressed: () => ref.read(examControllerProvider.notifier).start(),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// (c) Taking
// ---------------------------------------------------------------------------

String _clock(Duration d) {
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  if (d.inHours > 0) return '${d.inHours}:$m:$s';
  return '$m:$s';
}

class _Taking extends ConsumerWidget {
  const _Taking({super.key, required this.state});

  final ExamState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final paper = state.paper;
    if (paper == null) return const SizedBox.shrink();

    final controller = ref.read(examControllerProvider.notifier);
    final question = paper.questions[state.index];
    final chosen = state.answers[state.index];
    final text = Theme.of(context).textTheme;
    final elapsed = state.startedAt == null
        ? Duration.zero
        : DateTime.now().difference(state.startedAt!);
    final isLast = state.index == paper.questions.length - 1;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Column(
            children: [
              Row(
                children: [
                  Text(
                    'Question ${state.index + 1} of ${paper.questions.length}',
                    style: text.labelLarge,
                  ),
                  const Spacer(),
                  const Icon(Icons.schedule_rounded,
                      size: 15, color: AppTheme.inkFaint),
                  const SizedBox(width: 5),
                  Text(_clock(elapsed), style: text.labelLarge),
                ],
              ),
              Gap.s,
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: (state.index + 1) / paper.questions.length,
                  minHeight: 6,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            children: [
              Row(
                children: [
                  Pill(question.topic),
                  Gap.s,
                  Pill(question.difficulty, color: AppTheme.inkFaint),
                ],
              ),
              Gap.l,
              Text(
                question.text,
                style: text.headlineSmall?.copyWith(height: 1.35),
              ),
              Gap.xl,
              for (var i = 0; i < question.options.length; i++) ...[
                _Option(
                  letter: String.fromCharCode(65 + i),
                  text: question.options[i],
                  selected: chosen == i,
                  onTap: () => controller.choose(i),
                ),
                Gap.m,
              ],
              if (state.error != null) ...[
                Gap.s,
                InlineError(state.error!),
              ],
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          decoration: const BoxDecoration(
            color: AppTheme.card,
            border: Border(top: BorderSide(color: AppTheme.hairline)),
          ),
          child: Column(
            children: [
              if (isLast && !state.allAnswered)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    '${paper.questions.length - state.answered} unanswered — '
                    'they will be marked wrong.',
                    style: text.bodySmall
                        ?.copyWith(color: AppTheme.warning),
                  ),
                ),
              Row(
                children: [
                  if (state.index > 0) ...[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => controller.move(-1),
                        child: const Text('Back'),
                      ),
                    ),
                    Gap.m,
                  ],
                  Expanded(
                    flex: 2,
                    child: isLast
                        ? BusyButton(
                            label: 'Submit paper',
                            busyLabel: 'Diagnosing…',
                            icon: Icons.done_all_rounded,
                            busy: state.busy,
                            onPressed: controller.submit,
                          )
                        : BusyButton(
                            label: 'Next',
                            onPressed:
                                chosen < 0 ? null : () => controller.move(1),
                          ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({
    required this.letter,
    required this.text,
    required this.selected,
    required this.onTap,
  });

  final String letter;
  final String text;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.07) : AppTheme.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? accent : AppTheme.hairline,
            width: selected ? 1.6 : 1,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected ? accent : AppTheme.surface,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: selected ? accent : AppTheme.hairline,
                ),
              ),
              child: Text(
                letter,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: selected ? Colors.white : AppTheme.inkSoft,
                ),
              ),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(
                  text,
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        color: AppTheme.ink,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                      ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// (d) Result — the score is the smallest thing on this screen.
// ---------------------------------------------------------------------------

class _Result extends ConsumerWidget {
  const _Result({super.key, required this.state});

  final ExamState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final result = state.result;
    if (result == null) return const SizedBox.shrink();

    final text = Theme.of(context).textTheme;
    final wrong = result.graded.where((g) => !g.isCorrect).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
      children: [
        Reveal(child: _ScoreStrip(result: result)),
        Gap.xl,
        if (result.summary.isNotEmpty) ...[
          Reveal(
            delay: const Duration(milliseconds: 80),
            child: Panel(
              tinted: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.biotech_rounded,
                          size: 18, color: AppTheme.student),
                      const SizedBox(width: 8),
                      Text('The diagnosis',
                          style: text.titleMedium
                              ?.copyWith(color: AppTheme.student)),
                    ],
                  ),
                  Gap.m,
                  Text(result.summary,
                      style: text.bodyLarge?.copyWith(height: 1.6)),
                ],
              ),
            ),
          ),
          Gap.xl,
        ],
        if (result.newMisconceptions.isNotEmpty) ...[
          const SectionHeader(
            'New wrong rules found',
            subtitle: 'These are now being tracked until you unlearn them.',
          ),
          for (final m in result.newMisconceptions) ...[
            MisconceptionCard(m),
            Gap.m,
          ],
          Gap.s,
        ],
        if (result.events.isNotEmpty) ...[
          const SectionHeader('What changed in your twin'),
          Panel(
            child: Column(
              children: [
                for (final event in result.events) _EventRow(event),
              ],
            ),
          ),
          Gap.xl,
        ],
        SectionHeader(
          'Question by question',
          subtitle: wrong.isEmpty
              ? 'Nothing wrong — here is the paper anyway.'
              : '${wrong.length} to look at. The diagnosis matters more than the mark.',
        ),
        for (var i = 0; i < result.graded.length; i++) ...[
          _GradedCard(index: i, graded: result.graded[i]),
          Gap.m,
        ],
        Gap.l,
        OutlinedButton.icon(
          onPressed: () => ref.read(examControllerProvider.notifier).reset(),
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: const Text('Generate another paper'),
        ),
      ],
    );
  }
}

class _ScoreStrip extends StatelessWidget {
  const _ScoreStrip({required this.result});

  final AttemptResult result;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final tint = AppTheme.scale(result.accuracy);

    return Panel(
      child: Row(
        children: [
          SizedBox(
            width: 62,
            height: 62,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: 62,
                  height: 62,
                  child: CircularProgressIndicator(
                    value: result.accuracy.clamp(0.0, 1.0),
                    strokeWidth: 5,
                    backgroundColor: tint.withValues(alpha: 0.13),
                    valueColor: AlwaysStoppedAnimation(tint),
                  ),
                ),
                Text(
                  '${(result.accuracy * 100).round()}%',
                  style: text.titleMedium?.copyWith(color: tint),
                ),
              ],
            ),
          ),
          Gap.l,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${result.score} of ${result.total} correct',
                    style: text.headlineSmall),
                const SizedBox(height: 2),
                Text(
                  'The mark is the least interesting thing here. Read on.',
                  style: text.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EventRow extends StatelessWidget {
  const _EventRow(this.event);

  final Map<String, dynamic> event;

  @override
  Widget build(BuildContext context) {
    final kind = pickString(event, ['event', 'type', 'kind']) ?? 'update';
    final concept = pickString(event, ['concept', 'topic', 'subject']);
    final detail = pickString(event, ['detail', 'message', 'description']);

    final (icon, tint) = switch (kind) {
      'mastered' => (Icons.verified_rounded, AppTheme.good),
      'forgot' => (Icons.trending_down_rounded, AppTheme.critical),
      'revised' => (Icons.history_rounded, AppTheme.info),
      'misconception' => (Icons.psychology_alt_rounded, AppTheme.warning),
      'learned' => (Icons.school_rounded, AppTheme.student),
      _ => (Icons.circle_outlined, AppTheme.inkFaint),
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: tint),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  concept == null
                      ? prettyKey(kind)
                      : '${prettyKey(kind)} · $concept',
                  style: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.copyWith(color: AppTheme.ink, fontWeight: FontWeight.w700),
                ),
                if (detail != null)
                  Text(detail, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GradedCard extends StatelessWidget {
  const _GradedCard({required this.index, required this.graded});

  final int index;
  final GradedQuestion graded;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final tint = graded.isCorrect ? AppTheme.good : AppTheme.critical;
    final skipped = graded.chosenIndex < 0;

    return Panel(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                graded.isCorrect
                    ? Icons.check_circle_rounded
                    : Icons.cancel_rounded,
                size: 17,
                color: tint,
              ),
              const SizedBox(width: 8),
              Text('Question ${index + 1}', style: text.labelLarge),
              const Spacer(),
              Pill(graded.topic),
            ],
          ),
          Gap.m,
          Text(graded.text, style: text.bodyLarge?.copyWith(height: 1.45)),
          Gap.l,
          for (var i = 0; i < graded.options.length; i++)
            _ReviewOption(
              letter: String.fromCharCode(65 + i),
              text: graded.options[i],
              isCorrect: i == graded.correctIndex,
              isChosen: i == graded.chosenIndex,
            ),
          if (skipped) ...[
            Gap.m,
            Text('You left this one blank.',
                style: text.bodySmall?.copyWith(color: AppTheme.warning)),
          ],
          if (!graded.isCorrect && graded.diagnosis.isNotEmpty) ...[
            Gap.l,
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: AppTheme.critical.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(12),
                border:
                    Border.all(color: AppTheme.critical.withValues(alpha: 0.18)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('WHAT THAT ANSWER SAYS ABOUT YOU',
                      style: text.labelSmall
                          ?.copyWith(color: AppTheme.critical)),
                  Gap.s,
                  Text(graded.diagnosis,
                      style: text.bodyMedium?.copyWith(color: AppTheme.ink)),
                ],
              ),
            ),
          ],
          if (graded.explanation.isNotEmpty) ...[
            Gap.m,
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.lightbulb_outline_rounded,
                    size: 15, color: AppTheme.inkFaint),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(graded.explanation, style: text.bodySmall),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ReviewOption extends StatelessWidget {
  const _ReviewOption({
    required this.letter,
    required this.text,
    required this.isCorrect,
    required this.isChosen,
  });

  final String letter;
  final String text;
  final bool isCorrect;
  final bool isChosen;

  @override
  Widget build(BuildContext context) {
    final Color tint;
    if (isCorrect) {
      tint = AppTheme.good;
    } else if (isChosen) {
      tint = AppTheme.critical;
    } else {
      tint = AppTheme.inkFaint;
    }

    final highlighted = isCorrect || isChosen;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: highlighted ? tint.withValues(alpha: 0.07) : Colors.transparent,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: highlighted
                ? tint.withValues(alpha: 0.30)
                : AppTheme.hairline,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              letter,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: highlighted ? tint : AppTheme.inkFaint,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: highlighted ? AppTheme.ink : AppTheme.inkSoft,
                      fontWeight:
                          highlighted ? FontWeight.w600 : FontWeight.w500,
                    ),
              ),
            ),
            if (isChosen) ...[
              const SizedBox(width: 8),
              Pill(isCorrect ? 'Your answer' : 'You picked', color: tint),
            ] else if (isCorrect) ...[
              const SizedBox(width: 8),
              const Pill('Correct', color: AppTheme.good),
            ],
          ],
        ),
      ),
    );
  }
}
