import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../models/models.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';
import 'student_widgets.dart';

/// The Coach — "you have N minutes, here is what to do with them".
///
/// The list that matters most is the one every other study app omits: what NOT
/// to revise. Telling a student to skip a topic is only possible if you can
/// prove they own it, which is exactly what the twin can do — so it gets a card
/// of its own, above the plan.
enum _CoachMode { plan, explain, classroom }

class CoachScreen extends ConsumerStatefulWidget {
  const CoachScreen({super.key});

  @override
  ConsumerState<CoachScreen> createState() => _CoachScreenState();
}

class _CoachScreenState extends ConsumerState<CoachScreen> {
  _CoachMode _mode = _CoachMode.plan;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Coach')),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: SegmentedButton<_CoachMode>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: _CoachMode.plan,
                    label: Text('Plan'),
                    icon: Icon(Icons.bolt_rounded, size: 16),
                  ),
                  ButtonSegment(
                    value: _CoachMode.explain,
                    label: Text('Explain'),
                    icon: Icon(Icons.lightbulb_outline_rounded, size: 16),
                  ),
                  ButtonSegment(
                    value: _CoachMode.classroom,
                    label: Text('Classroom'),
                    icon: Icon(Icons.groups_rounded, size: 16),
                  ),
                ],
                selected: {_mode},
                onSelectionChanged: (s) => setState(() => _mode = s.first),
              ),
            ),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: switch (_mode) {
                  _CoachMode.plan => const _PlanTab(key: ValueKey('plan')),
                  _CoachMode.explain =>
                    const _ExplainTab(key: ValueKey('explain')),
                  _CoachMode.classroom =>
                    const _ClassroomTab(key: ValueKey('classroom')),
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ===========================================================================
// Plan
// ===========================================================================

const _minuteOptions = [15, 30, 45, 60, 90];

class _PlanTab extends ConsumerStatefulWidget {
  const _PlanTab({super.key});

  @override
  ConsumerState<_PlanTab> createState() => _PlanTabState();
}

class _PlanTabState extends ConsumerState<_PlanTab> {
  int _minutes = 30;
  bool _busy = false;
  String? _error;
  StudyPlan? _plan;
  final Set<int> _done = {};

  Future<void> _makePlan() async {
    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final plan = await ref.read(studentActionsProvider).plan(_minutes);
      if (!mounted) return;
      setState(() {
        _plan = plan;
        _done.clear();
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

  Future<void> _complete(int index, PlanBlock block) async {
    final plan = _plan;
    if (plan == null || _done.contains(index)) return;

    setState(() => _done.add(index));

    try {
      await ref.read(studentActionsProvider).logSession(
            actualMinutes: block.minutes,
            plannedMinutes: block.minutes,
            planId: plan.id,
            concept: block.concept,
            activity: block.kind,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Logged ${block.minutes} min · ${block.activity}')),
      );
    } catch (error) {
      if (!mounted) return;
      // The block stays un-ticked: the session was not recorded, so pretending
      // it was would corrupt the very history the twin is built on.
      setState(() => _done.remove(index));
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not log that: $error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final plan = _plan;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
      children: [
        Text('How long have you got?', style: text.headlineSmall),
        Gap.s,
        Text(
          'The plan changes completely depending on the answer. Ten minutes is '
          'not a small hour.',
          style: text.bodyMedium,
        ),
        Gap.l,
        ChoiceChips<int>(
          values: _minuteOptions,
          selected: _minutes,
          onChanged: (v) => setState(() => _minutes = v),
          label: (v) => '$v min',
        ),
        Gap.xl,
        BusyButton(
          label: 'Plan my $_minutes minutes',
          busyLabel: 'Thinking…',
          icon: Icons.bolt_rounded,
          busy: _busy,
          onPressed: _makePlan,
        ),
        if (_error != null) ...[
          Gap.l,
          InlineError(_error!, onRetry: _makePlan),
        ],
        Gap.xl,
        if (plan == null)
          const EmptyState(
            icon: Icons.bolt_rounded,
            title: 'No plan yet',
            message:
                'Pick the time you actually have and the coach will build a '
                'session around your weakest concepts — plus a list of what you '
                'can safely ignore.',
          )
        else
          _PlanView(
            plan: plan,
            done: _done,
            onComplete: _complete,
          ),
      ],
    );
  }
}

class _PlanView extends StatelessWidget {
  const _PlanView({
    required this.plan,
    required this.done,
    required this.onComplete,
  });

  final StudyPlan plan;
  final Set<int> done;
  final void Function(int index, PlanBlock block) onComplete;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Reveal(
          child: Panel(
            tinted: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Pill('${plan.totalMinutes} min',
                        color: AppTheme.student,
                        filled: true,
                        icon: Icons.schedule_rounded),
                    const Spacer(),
                    SourceBadge(plan.generatedBy),
                  ],
                ),
                if (plan.headline.isNotEmpty) ...[
                  Gap.l,
                  Text(
                    plan.headline,
                    style: text.headlineSmall?.copyWith(height: 1.35),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (plan.skip.isNotEmpty) ...[
          Gap.xl,
          Reveal(
            delay: const Duration(milliseconds: 80),
            child: _SkipCard(plan.skip),
          ),
        ],
        if (plan.blocks.isNotEmpty) ...[
          Gap.xl,
          Reveal(
            delay: const Duration(milliseconds: 140),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionHeader(
                  'Your session',
                  subtitle:
                      '${done.length} of ${plan.blocks.length} blocks done',
                ),
                for (var i = 0; i < plan.blocks.length; i++)
                  _BlockTile(
                    block: plan.blocks[i],
                    isLast: i == plan.blocks.length - 1,
                    done: done.contains(i),
                    onDone: () => onComplete(i, plan.blocks[i]),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Do NOT revise these.
///
/// A tinted panel would be too polite for this — it is the single most
/// counter-intuitive thing the product says, so it gets its own weight.
class _SkipCard extends StatelessWidget {
  const _SkipCard(this.skip);

  final List<Map<String, dynamic>> skip;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.good.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.good.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: AppTheme.good,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.do_not_disturb_on_rounded,
                    size: 18, color: Colors.white),
              ),
              Gap.m,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Do NOT revise these',
                        style: text.titleLarge?.copyWith(color: AppTheme.ink)),
                    const SizedBox(height: 2),
                    Text('You already own them. Spending tonight here would be '
                        'wasted time.', style: text.bodySmall),
                  ],
                ),
              ),
            ],
          ),
          Gap.l,
          for (var i = 0; i < skip.length; i++) ...[
            if (i > 0) ...[
              Gap.m,
              Divider(
                height: 1,
                color: AppTheme.good.withValues(alpha: 0.18),
              ),
              Gap.m,
            ],
            _SkipRow(skip[i]),
          ],
        ],
      ),
    );
  }
}

class _SkipRow extends StatelessWidget {
  const _SkipRow(this.entry);

  final Map<String, dynamic> entry;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final concept =
        pickString(entry, ['concept', 'topic', 'name', 'title', 'skip']);
    final reason =
        pickString(entry, ['reason', 'why', 'because', 'detail', 'evidence']);
    final mastery = pickDouble(entry, ['mastery', 'retention', 'score']);

    if (concept == null && reason == null) {
      final rows = remainingEntries(entry, const {});
      if (rows.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [for (final row in rows) FactRow(row.key, row.value)],
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 2),
          child: Icon(Icons.check_circle_rounded,
              size: 17, color: AppTheme.good),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      concept ?? 'This topic',
                      style: text.titleMedium,
                    ),
                  ),
                  if (mastery != null) ...[
                    const SizedBox(width: 8),
                    Pill('${(mastery * 100).round()}% mastered',
                        color: AppTheme.good),
                  ],
                ],
              ),
              if (reason != null) ...[
                const SizedBox(height: 3),
                Text(reason, style: text.bodyMedium),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _BlockTile extends StatelessWidget {
  const _BlockTile({
    required this.block,
    required this.isLast,
    required this.done,
    required this.onDone,
  });

  final PlanBlock block;
  final bool isLast;
  final bool done;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final tint = blockColor(block.kind);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The spine.
          Column(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: done ? tint : tint.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(
                    color: done ? tint : tint.withValues(alpha: 0.26),
                  ),
                ),
                child: Icon(
                  done ? Icons.check_rounded : blockIcon(block.kind),
                  size: 17,
                  color: done ? Colors.white : tint,
                ),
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
              padding: EdgeInsets.only(bottom: isLast ? 0 : 16),
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 220),
                opacity: done ? 0.55 : 1,
                child: block.isBreak
                    ? _BreakBody(block: block, done: done, onDone: onDone)
                    : _WorkBody(block: block, done: done, onDone: onDone, tint: tint),
              ),
            ),
          ),
        ],
      ),
    );
  }

}

class _WorkBody extends StatelessWidget {
  const _WorkBody({
    required this.block,
    required this.done,
    required this.onDone,
    required this.tint,
  });

  final PlanBlock block;
  final bool done;
  final VoidCallback onDone;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    return Panel(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Pill('${block.minutes} min', color: tint),
              Gap.s,
              Pill(block.kind, color: tint, filled: true),
            ],
          ),
          Gap.m,
          Text(
            block.activity,
            style: text.titleMedium?.copyWith(
              decoration: done ? TextDecoration.lineThrough : null,
            ),
          ),
          if (block.concept != null && block.concept!.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(block.concept!, style: text.bodySmall),
          ],
          if (block.why.isNotEmpty) ...[
            Gap.m,
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.subdirectory_arrow_right_rounded,
                      size: 14, color: AppTheme.inkFaint),
                  const SizedBox(width: 8),
                  Expanded(child: Text(block.why, style: text.bodySmall)),
                ],
              ),
            ),
          ],
          Gap.m,
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: done ? null : onDone,
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 42)),
              icon: Icon(
                done ? Icons.check_circle_rounded : Icons.play_arrow_rounded,
                size: 17,
                color: done ? AppTheme.good : AppTheme.ink,
              ),
              label: Text(done ? 'Done — logged' : 'Mark done'),
            ),
          ),
        ],
      ),
    );
  }
}

/// A break is not a study block, and must not look like one — if it reads as a
/// task, students skip it, which is precisely the behaviour that burns them out.
class _BreakBody extends StatelessWidget {
  const _BreakBody({
    required this.block,
    required this.done,
    required this.onDone,
  });

  final PlanBlock block;
  final bool done;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    return DottedBorderBox(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.self_improvement_rounded,
                        size: 15, color: AppTheme.inkFaint),
                    const SizedBox(width: 6),
                    Text('${block.minutes} min break',
                        style: text.labelLarge
                            ?.copyWith(color: AppTheme.inkFaint)),
                  ],
                ),
                const SizedBox(height: 5),
                Text(block.activity, style: text.bodyMedium),
                if (block.why.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(block.why, style: text.bodySmall),
                ],
              ],
            ),
          ),
          IconButton(
            onPressed: done ? null : onDone,
            icon: Icon(
              done
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              color: done ? AppTheme.good : AppTheme.inkFaint,
            ),
          ),
        ],
      ),
    );
  }
}

class DottedBorderBox extends StatelessWidget {
  const DottedBorderBox({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppTheme.hairline,
          width: 1.4,
        ),
      ),
      child: child,
    );
  }
}

// ===========================================================================
// Explain
// ===========================================================================

class _ExplainTab extends ConsumerStatefulWidget {
  const _ExplainTab({super.key});

  @override
  ConsumerState<_ExplainTab> createState() => _ExplainTabState();
}

class _ExplainTabState extends ConsumerState<_ExplainTab> {
  final _controller = TextEditingController();
  bool _busy = false;
  String? _error;
  Map<String, dynamic>? _result;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _explain() async {
    final concept = _controller.text.trim();
    if (concept.isEmpty) return;

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final result = await ref.read(studentActionsProvider).explain(concept);
      if (!mounted) return;
      setState(() {
        _result = result;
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
    final result = _result;
    final note = result == null ? null : pickString(result, ['note']);

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
      children: [
        Text('Explain a concept', style: text.headlineSmall),
        Gap.s,
        Text(
          'Pitched at how you learn, not at the average of everyone.',
          style: text.bodyMedium,
        ),
        Gap.l,
        TextField(
          controller: _controller,
          textInputAction: TextInputAction.go,
          onSubmitted: (_) => _explain(),
          decoration: const InputDecoration(
            hintText: 'e.g. photosynthesis, quadratic formula',
            prefixIcon: Icon(Icons.search_rounded),
          ),
        ),
        Gap.m,
        BusyButton(
          label: 'Explain it',
          busyLabel: 'Thinking…',
          icon: Icons.lightbulb_outline_rounded,
          busy: _busy,
          onPressed: _explain,
        ),
        if (_error != null) ...[
          Gap.l,
          InlineError(_error!, onRetry: _explain),
        ],
        Gap.xl,
        if (result == null)
          const EmptyState(
            icon: Icons.lightbulb_outline_rounded,
            title: 'Ask for anything',
            message:
                'You will get a hook, the core idea, a worked example, and the '
                'trap most students fall into.',
          )
        else if (note != null)
          HonestNote(note, title: 'No model connected')
        else
          Reveal(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _ExplainSection(
                  icon: Icons.waving_hand_rounded,
                  title: 'The hook',
                  body: pickString(result, ['hook']),
                  color: AppTheme.parent,
                ),
                _ExplainSection(
                  icon: Icons.key_rounded,
                  title: 'The core idea',
                  body: pickString(result, ['core_idea', 'core']),
                  color: AppTheme.student,
                ),
                _ExplainSection(
                  icon: Icons.calculate_rounded,
                  title: 'Worked example',
                  body: pickString(result, ['worked_example', 'example']),
                  color: AppTheme.info,
                ),
                _ExplainSection(
                  icon: Icons.warning_amber_rounded,
                  title: 'The common trap',
                  body: pickString(result, ['common_trap', 'trap']),
                  color: AppTheme.critical,
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _ExplainSection extends StatelessWidget {
  const _ExplainSection({
    required this.icon,
    required this.title,
    required this.body,
    required this.color,
  });

  final IconData icon;
  final String title;
  final String? body;
  final Color color;

  @override
  Widget build(BuildContext context) {
    if (body == null) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 17, color: color),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(color: color),
                ),
              ],
            ),
            Gap.m,
            Text(
              body!,
              style: Theme.of(context)
                  .textTheme
                  .bodyLarge
                  ?.copyWith(height: 1.55, color: AppTheme.ink),
            ),
          ],
        ),
      ),
    );
  }
}

// ===========================================================================
// AI Classroom
// ===========================================================================

class _ClassroomTab extends ConsumerStatefulWidget {
  const _ClassroomTab({super.key});

  @override
  ConsumerState<_ClassroomTab> createState() => _ClassroomTabState();
}

class _ClassroomTabState extends ConsumerState<_ClassroomTab> {
  final _controller = TextEditingController();
  bool _busy = false;
  String? _error;
  Map<String, dynamic>? _result;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final topic = _controller.text.trim();
    if (topic.isEmpty) return;

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final result = await ref.read(studentActionsProvider).classroom(topic);
      if (!mounted) return;
      setState(() {
        _result = result;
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
    final result = _result;
    final note = result == null ? null : pickString(result, ['note']);

    final turns = result == null
        ? const <Map<String, dynamic>>[]
        : (result['turns'] as List? ?? [])
            .whereType<Map>()
            .map((t) => Map<String, dynamic>.from(t))
            .toList();

    final quiz = result == null
        ? const <Map<String, dynamic>>[]
        : (result['mini_quiz'] as List? ?? [])
            .whereType<Map>()
            .map((q) => Map<String, dynamic>.from(q))
            .toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
      children: [
        Text('AI Classroom', style: text.headlineSmall),
        Gap.s,
        Text(
          'Sit in on a lesson. A teacher explains, a classmate asks the question '
          'you were too shy to ask.',
          style: text.bodyMedium,
        ),
        Gap.l,
        TextField(
          controller: _controller,
          textInputAction: TextInputAction.go,
          onSubmitted: (_) => _run(),
          decoration: const InputDecoration(
            hintText: 'Topic — e.g. Newton\'s third law',
            prefixIcon: Icon(Icons.groups_rounded),
          ),
        ),
        Gap.m,
        BusyButton(
          label: 'Run the lesson',
          busyLabel: 'Class starting…',
          icon: Icons.play_arrow_rounded,
          busy: _busy,
          onPressed: _run,
        ),
        if (_error != null) ...[
          Gap.l,
          InlineError(_error!, onRetry: _run),
        ],
        Gap.xl,
        if (result == null)
          const EmptyState(
            icon: Icons.groups_rounded,
            title: 'The room is empty',
            message:
                'Name a topic and the classroom fills: a teacher, a classmate '
                'with good questions, and a short quiz at the end.',
          )
        else if (note != null && turns.isEmpty)
          HonestNote(note, title: 'No model connected')
        else ...[
          for (final turn in turns) _Turn(turn),
          if (quiz.isNotEmpty) ...[
            Gap.xl,
            const SectionHeader('Mini quiz'),
            for (var i = 0; i < quiz.length; i++) ...[
              _QuizCard(index: i, quiz: quiz[i]),
              Gap.m,
            ],
          ],
        ],
      ],
    );
  }
}

class _Turn extends StatelessWidget {
  const _Turn(this.turn);

  final Map<String, dynamic> turn;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final speaker =
        pickString(turn, ['speaker', 'role', 'who', 'name']) ?? 'teacher';
    final body = pickString(turn, ['text', 'content', 'message', 'says']);
    if (body == null) return const SizedBox.shrink();

    final isTeacher = speaker.toLowerCase().contains('teacher');
    final tint = isTeacher ? AppTheme.student : AppTheme.info;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment:
            isTeacher ? MainAxisAlignment.start : MainAxisAlignment.end,
        children: [
          if (isTeacher) ...[
            _Avatar(tint: tint, icon: Icons.school_rounded),
            const SizedBox(width: 10),
          ],
          Flexible(
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isTeacher
                    ? AppTheme.card
                    : tint.withValues(alpha: 0.07),
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(16),
                  topRight: const Radius.circular(16),
                  bottomLeft: Radius.circular(isTeacher ? 4 : 16),
                  bottomRight: Radius.circular(isTeacher ? 16 : 4),
                ),
                border: Border.all(
                  color: isTeacher
                      ? AppTheme.hairline
                      : tint.withValues(alpha: 0.20),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(prettyKey(speaker),
                      style: text.labelSmall?.copyWith(color: tint)),
                  const SizedBox(height: 4),
                  Text(body,
                      style: text.bodyMedium?.copyWith(color: AppTheme.ink)),
                ],
              ),
            ),
          ),
          if (!isTeacher) ...[
            const SizedBox(width: 10),
            _Avatar(tint: tint, icon: Icons.person_rounded),
          ],
        ],
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.tint, required this.icon});

  final Color tint;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, size: 16, color: tint),
    );
  }
}

class _QuizCard extends StatefulWidget {
  const _QuizCard({required this.index, required this.quiz});

  final int index;
  final Map<String, dynamic> quiz;

  @override
  State<_QuizCard> createState() => _QuizCardState();
}

class _QuizCardState extends State<_QuizCard> {
  bool _revealed = false;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final question =
        pickString(widget.quiz, ['question', 'text', 'prompt', 'q']);
    final answer =
        pickString(widget.quiz, ['answer', 'correct', 'solution', 'a']);

    if (question == null) return const SizedBox.shrink();

    return Panel(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('QUESTION ${widget.index + 1}', style: text.labelSmall),
          Gap.s,
          Text(question,
              style: text.bodyLarge?.copyWith(color: AppTheme.ink)),
          if (answer != null) ...[
            Gap.m,
            if (_revealed)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.good.withValues(alpha: 0.07),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Text(
                  answer,
                  style: text.bodyMedium
                      ?.copyWith(color: const Color(0xFF0F6E4E)),
                ),
              )
            else
              TextButton(
                onPressed: () => setState(() => _revealed = true),
                child: const Text('Reveal answer'),
              ),
          ],
        ],
      ),
    );
  }
}
