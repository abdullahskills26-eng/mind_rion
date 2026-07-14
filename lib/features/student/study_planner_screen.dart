import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../models/models.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';
import 'student_widgets.dart';

/// The study planner.
///
/// A student says what they are studying, what they are weak at, and how long
/// they have. Gemma writes the week: what to do, in what order, with breaks in
/// it. No plan exists until they ask for one — that is an empty state, not an
/// error, and never a fabricated timetable.
class StudyPlannerScreen extends ConsumerStatefulWidget {
  const StudyPlannerScreen({super.key});

  @override
  ConsumerState<StudyPlannerScreen> createState() => _StudyPlannerScreenState();
}

class _StudyPlannerScreenState extends ConsumerState<StudyPlannerScreen> {
  final _subjectInput = TextEditingController();
  final _goals = TextEditingController();

  final List<String> _subjects = [];
  final Set<String> _weak = {};
  double _hours = 2;
  DateTime? _examDate;

  bool _editing = false;
  bool _generating = false;
  Object? _error;

  @override
  void dispose() {
    _subjectInput.dispose();
    _goals.dispose();
    super.dispose();
  }

  void _addSubject([String? raw]) {
    final value = (raw ?? _subjectInput.text).trim();
    if (value.isEmpty) return;
    if (_subjects.any((s) => s.toLowerCase() == value.toLowerCase())) {
      _subjectInput.clear();
      return;
    }
    setState(() {
      _subjects.add(value);
      _subjectInput.clear();
    });
  }

  void _removeSubject(String subject) {
    setState(() {
      _subjects.remove(subject);
      _weak.remove(subject);
    });
  }

  Future<void> _pickExamDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _examDate ?? now.add(const Duration(days: 14)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 365 * 2)),
    );
    if (picked != null) setState(() => _examDate = picked);
  }

  Future<void> _generate() async {
    if (_subjects.isEmpty) {
      showError(context, 'Add at least one subject to plan around.');
      return;
    }

    setState(() {
      _generating = true;
      _error = null;
    });

    try {
      await ref.read(studentActionsProvider).createPlan(
            subjects: _subjects,
            weakSubjects: _weak.toList(),
            dailyHours: _hours,
            examDate: _examDate,
            goals: _goals.text,
          );
      if (!mounted) return;
      setState(() {
        _generating = false;
        _editing = false;
      });
      showDone(context, 'Your plan is ready');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _generating = false;
        _error = error;
      });
    }
  }

  void _openForm(StudyPlan? existing) {
    if (existing != null && _subjects.isEmpty) {
      _subjects.addAll(existing.prioritySubjects);
      if (existing.dailyHours > 0) _hours = existing.dailyHours.clamp(0.5, 12);
    }
    setState(() {
      _editing = true;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final latest = ref.watch(latestStudyPlanProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Study Plan'),
        actions: const [ProfileAction()],
      ),
      body: _generating
          ? const AIThinking(message: 'Gemma is building your study plan…')
          : latest.when(
              loading: () => const Loading(message: 'Looking for your plan…'),
              error: (error, _) => ErrorView(
                error: error,
                onRetry: () => ref.invalidate(latestStudyPlanProvider),
              ),
              data: (plan) {
                if (_error != null) {
                  return ErrorView(
                    error: _error!,
                    onRetry: () => setState(() => _error = null),
                  );
                }
                if (plan == null || plan.isEmpty || _editing) {
                  return _PlanForm(
                    subjectInput: _subjectInput,
                    goals: _goals,
                    subjects: _subjects,
                    weak: _weak,
                    hours: _hours,
                    examDate: _examDate,
                    hasExistingPlan: plan != null && !plan.isEmpty,
                    onAdd: _addSubject,
                    onRemove: _removeSubject,
                    onToggleWeak: (s) => setState(() {
                      if (!_weak.remove(s)) _weak.add(s);
                    }),
                    onHours: (h) => setState(() => _hours = h),
                    onPickDate: _pickExamDate,
                    onClearDate: () => setState(() => _examDate = null),
                    onGenerate: _generate,
                    onCancel: plan == null || plan.isEmpty
                        ? null
                        : () => setState(() => _editing = false),
                  );
                }
                return _PlanView(plan: plan, onRegenerate: () => _openForm(plan));
              },
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// The form
// ---------------------------------------------------------------------------

class _PlanForm extends StatelessWidget {
  const _PlanForm({
    required this.subjectInput,
    required this.goals,
    required this.subjects,
    required this.weak,
    required this.hours,
    required this.examDate,
    required this.hasExistingPlan,
    required this.onAdd,
    required this.onRemove,
    required this.onToggleWeak,
    required this.onHours,
    required this.onPickDate,
    required this.onClearDate,
    required this.onGenerate,
    this.onCancel,
  });

  final TextEditingController subjectInput;
  final TextEditingController goals;
  final List<String> subjects;
  final Set<String> weak;
  final double hours;
  final DateTime? examDate;
  final bool hasExistingPlan;
  final void Function([String? value]) onAdd;
  final ValueChanged<String> onRemove;
  final ValueChanged<String> onToggleWeak;
  final ValueChanged<double> onHours;
  final Future<void> Function() onPickDate;
  final VoidCallback onClearDate;
  final Future<void> Function() onGenerate;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
      children: [
        if (!hasExistingPlan)
          Reveal(
            child: Panel(
              filled: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const AIBadge(),
                  Gap.m,
                  Text('Tell Gemma what you are up against',
                      style: t.textTheme.titleLarge),
                  Gap.s,
                  Text(
                    'It turns your subjects, your weak spots and the hours you '
                    'actually have into a day-by-day plan — with breaks in it, '
                    'because a plan you cannot follow is not a plan.',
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
              const SectionHeader('Subjects',
                  subtitle: 'At least one. Add as many as you are juggling.'),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: subjectInput,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.done,
                      onSubmitted: onAdd,
                      decoration: const InputDecoration(
                        hintText: 'e.g. Chemistry',
                        prefixIcon: Icon(Icons.book_outlined),
                      ),
                    ),
                  ),
                  Gap.m,
                  SizedBox(
                    height: 52,
                    child: FilledButton(
                      onPressed: () => onAdd(),
                      child: const Text('Add'),
                    ),
                  ),
                ],
              ),
              if (subjects.isNotEmpty) ...[
                Gap.m,
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in subjects)
                      InputChip(
                        label: Text(s),
                        onDeleted: () => onRemove(s),
                        deleteIcon: const Icon(Icons.close_rounded, size: 15),
                      ),
                  ],
                ),
              ],
              if (subjects.isNotEmpty) ...[
                Gap.xl,
                const SectionHeader('Weak subjects',
                    subtitle: 'These get the most time and the hardest hours.'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in subjects)
                      FilterChip(
                        label: Text(s),
                        selected: weak.contains(s),
                        onSelected: (_) => onToggleWeak(s),
                        selectedColor: scheme.warning.withValues(alpha: 0.18),
                        checkmarkColor: scheme.warning,
                      ),
                  ],
                ),
              ],
              Gap.xl,
              SectionHeader(
                'Daily study hours',
                subtitle: 'Be honest — Gemma plans to what you can keep up.',
                action: Pill(
                  '${hours.toStringAsFixed(1)} h',
                  color: scheme.primary,
                  filled: true,
                ),
              ),
              Slider(
                value: hours,
                min: 0.5,
                max: 12,
                divisions: 23,
                label: '${hours.toStringAsFixed(1)} hours',
                onChanged: onHours,
              ),
              Gap.l,
              const SectionHeader('Exam date',
                  subtitle: 'Optional. With one, the plan counts down to it.'),
              Panel(
                onTap: onPickDate,
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Icon(Icons.calendar_month_rounded,
                        size: 19, color: scheme.primary),
                    Gap.m,
                    Expanded(
                      child: Text(
                        examDate == null
                            ? 'No exam date set'
                            : formatDate(examDate!),
                        style: t.textTheme.bodyLarge?.copyWith(
                          color: examDate == null
                              ? scheme.onSurfaceVariant
                              : scheme.onSurface,
                        ),
                      ),
                    ),
                    if (examDate != null)
                      IconButton(
                        tooltip: 'Clear',
                        onPressed: onClearDate,
                        icon: const Icon(Icons.close_rounded, size: 18),
                      )
                    else
                      Icon(Icons.chevron_right_rounded,
                          color: scheme.onSurfaceVariant),
                  ],
                ),
              ),
              Gap.xl,
              const SectionHeader('Goals',
                  subtitle: 'Optional. What does a good week look like?'),
              TextField(
                controller: goals,
                minLines: 3,
                maxLines: 6,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  hintText:
                      'e.g. Finish organic chemistry and stop losing marks on '
                      'balancing equations.',
                  alignLabelWithHint: true,
                ),
              ),
              Gap.xl,
              BusyButton(
                onPressed: onGenerate,
                label: hasExistingPlan ? 'Regenerate plan' : 'Build my plan',
                icon: Icons.auto_awesome_rounded,
              ),
              if (onCancel != null) ...[
                Gap.s,
                TextButton(
                  onPressed: onCancel,
                  child: const Text('Keep my current plan'),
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
// The plan
// ---------------------------------------------------------------------------

class _PlanView extends StatelessWidget {
  const _PlanView({required this.plan, required this.onRegenerate});

  final StudyPlan plan;
  final VoidCallback onRegenerate;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 48),
      children: [
        Reveal(
          child: Panel(
            filled: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const AIBadge(),
                    const Spacer(),
                    if (plan.daysUntilExam != null)
                      Pill(
                        '${plan.daysUntilExam} days to exam',
                        icon: Icons.event_rounded,
                        color: scheme.warning,
                      ),
                  ],
                ),
                Gap.m,
                Text(
                  plan.overview.isEmpty ? 'Your study plan' : plan.overview,
                  style: t.textTheme.bodyLarge?.copyWith(height: 1.55),
                ),
                if (plan.dailyHours > 0) ...[
                  Gap.m,
                  Text(
                    '${plan.dailyHours.toStringAsFixed(1)} hours a day'
                    '${plan.createdAt == null ? '' : ' · written ${formatDay(plan.createdAt!)}'}',
                    style: t.textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (plan.prioritySubjects.isNotEmpty) ...[
          Gap.m,
          Reveal(
            index: 1,
            child: Panel(
              child: LabelledSection(
                title: 'Priority subjects',
                icon: Icons.priority_high_rounded,
                color: scheme.warning,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in plan.prioritySubjects)
                      Pill(s, color: scheme.warning),
                  ],
                ),
              ),
            ),
          ),
        ],
        if (plan.dailySchedule.isNotEmpty) ...[
          Gap.xl,
          const SectionHeader('Your week', subtitle: 'Day by day, block by block'),
          for (var i = 0; i < plan.dailySchedule.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Reveal(index: i, child: _DayCard(day: plan.dailySchedule[i])),
            ),
        ],
        if (plan.revisionPlan.isNotEmpty) ...[
          Gap.l,
          Panel(
            child: LabelledSection(
              title: 'Revision',
              icon: Icons.replay_rounded,
              color: scheme.primary,
              child: BulletList(items: plan.revisionPlan),
            ),
          ),
        ],
        if (plan.practiceSessions.isNotEmpty) ...[
          Gap.m,
          Panel(
            child: LabelledSection(
              title: 'Practice sessions',
              icon: Icons.fitness_center_rounded,
              color: scheme.tertiary,
              child: BulletList(items: plan.practiceSessions, color: scheme.tertiary),
            ),
          ),
        ],
        if (plan.weeklyGoals.isNotEmpty) ...[
          Gap.m,
          Panel(
            child: LabelledSection(
              title: 'Weekly goals',
              icon: Icons.flag_outlined,
              color: scheme.success,
              child: BulletList(
                items: plan.weeklyGoals,
                icon: Icons.check_rounded,
                color: scheme.success,
              ),
            ),
          ),
        ],
        if (plan.breakAdvice.isNotEmpty) ...[
          Gap.m,
          Panel(
            child: LabelledSection(
              title: 'Breaks',
              icon: Icons.self_improvement_rounded,
              color: scheme.onSurfaceVariant,
              child: Text(plan.breakAdvice, style: t.textTheme.bodyMedium),
            ),
          ),
        ],
        if (plan.motivation.isNotEmpty) ...[
          Gap.m,
          Panel(
            filled: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.bolt_rounded, color: scheme.primary),
                Gap.m,
                Expanded(
                  child: Text(
                    plan.motivation,
                    style: t.textTheme.titleMedium?.copyWith(height: 1.45),
                  ),
                ),
              ],
            ),
          ),
        ],
        Gap.xl,
        OutlinedButton.icon(
          onPressed: onRegenerate,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(double.infinity, 52),
          ),
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: const Text('Regenerate plan'),
        ),
      ],
    );
  }
}

class _DayCard extends StatelessWidget {
  const _DayCard({required this.day});

  final PlanDay day;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(day.day.isEmpty ? 'Day' : day.day, style: t.textTheme.titleLarge),
          if (day.focus.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              day.focus,
              style: t.textTheme.bodySmall?.copyWith(color: scheme.primary),
            ),
          ],
          if (day.blocks.isNotEmpty) ...[
            Gap.m,
            for (final block in day.blocks)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _BlockRow(block: block),
              ),
          ],
        ],
      ),
    );
  }
}

class _BlockRow extends StatelessWidget {
  const _BlockRow({required this.block});

  final PlanBlock block;

  Color _tint(ColorScheme scheme) => switch (block.type) {
        'break' => scheme.onSurfaceVariant,
        'practice' => scheme.tertiary,
        'revise' => scheme.warning,
        _ => scheme.primary,
      };

  IconData get _icon => switch (block.type) {
        'break' => Icons.coffee_rounded,
        'practice' => Icons.edit_note_rounded,
        'revise' => Icons.replay_rounded,
        _ => Icons.school_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final tint = _tint(scheme);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: block.isBreak
            ? scheme.surfaceContainerHighest.withValues(alpha: 0.5)
            : tint.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: block.isBreak
              ? scheme.outlineVariant
              : tint.withValues(alpha: 0.22),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(_icon, size: 17, color: tint),
          Gap.m,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  block.activity,
                  style: t.textTheme.bodyMedium?.copyWith(
                    fontWeight: block.isBreak ? FontWeight.w500 : FontWeight.w600,
                    fontStyle:
                        block.isBreak ? FontStyle.italic : FontStyle.normal,
                  ),
                ),
                if (block.subject.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    block.subject,
                    style: t.textTheme.bodySmall?.copyWith(color: tint),
                  ),
                ],
              ],
            ),
          ),
          if (block.time.isNotEmpty) ...[
            Gap.s,
            Text(
              block.time,
              style: t.textTheme.labelMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
