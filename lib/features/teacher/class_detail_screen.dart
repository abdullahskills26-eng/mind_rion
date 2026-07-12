import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../models/models.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';
import 'widgets/teacher_kit.dart';

/// One class, and the heatmap is the hero.
///
/// The rows are sorted worst-first by the database, so the top of this screen is
/// literally the news. Where a row is a class-wide gap AND the class shares one
/// wrong rule, that rule is printed under the bar — because thirty students
/// holding the same wrong rule is a fact about the teaching, not about them.
class ClassDetailScreen extends ConsumerWidget {
  const ClassDetailScreen({super.key, required this.classId});

  final String classId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(classDetailProvider(classId));
    final loaded = detail.valueOrNull;

    return Scaffold(
      appBar: AppBar(
        title: Text(loaded?.schoolClass.name ?? 'Class'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.invalidate(classDetailProvider(classId)),
          ),
          Gap.s,
        ],
      ),
      body: detail.when(
        loading: () => const Loading(message: 'Reading the class…'),
        error: (error, _) => ErrorState(
          error: error,
          onRetry: () => ref.invalidate(classDetailProvider(classId)),
        ),
        data: (data) => _ClassBody(classId: classId, detail: data),
      ),
    );
  }
}

class _ClassBody extends StatelessWidget {
  const _ClassBody({required this.classId, required this.detail});

  final String classId;
  final ClassDetail detail;

  @override
  Widget build(BuildContext context) {
    final schoolClass = detail.schoolClass;

    // Weakest first. The strongest student is never the news.
    final roster = [...detail.roster]
      ..sort((a, b) => a.averageMastery.compareTo(b.averageMastery));

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
      children: [
        _ClassSummary(schoolClass: schoolClass),
        Gap.xl,

        if (detail.headline.isNotEmpty) ...[
          Panel(
            tinted: true,
            accent: AppTheme.teacher,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.bolt_rounded, size: 18, color: AppTheme.teacher),
                Gap.m,
                Expanded(
                  child: Text(
                    detail.headline,
                    style: Theme.of(context)
                        .textTheme
                        .titleLarge
                        ?.copyWith(height: 1.4),
                  ),
                ),
              ],
            ),
          ),
          Gap.xl,
        ],

        // ---------------------------------------------------------------- heatmap
        const SectionHeader(
          'Where the class is losing it',
          subtitle: 'Worst concept first. Bar width and colour are the class average.',
        ),
        if (detail.heatmap.isEmpty)
          _NoAssessments(classId: classId, schoolClass: schoolClass)
        else
          for (final row in detail.heatmap) ...[
            HeatmapBar(row),
            Gap.m,
          ],

        if (detail.heatmap.isNotEmpty) ...[
          Gap.l,
          _AssignPaperPanel(classId: classId, schoolClass: schoolClass),
        ],

        // ---------------------------------------------------------------- actions
        if (detail.reteach.isNotEmpty) ...[
          Gap.xxl,
          const SectionHeader(
            'Re-teach these',
            subtitle: 'The rule to fix, not just the topic to repeat',
          ),
          for (final item in detail.reteach) ...[
            ReteachCard(item),
            Gap.m,
          ],
        ],

        if (detail.groups.isNotEmpty) ...[
          Gap.xl,
          const SectionHeader(
            'Intervention groups',
            subtitle: 'Who to pull aside, and what to do with them',
          ),
          for (final group in detail.groups) ...[
            InterventionGroupCard(group),
            Gap.m,
          ],
        ],

        // ---------------------------------------------------------------- roster
        Gap.xxl,
        SectionHeader(
          'Roster',
          subtitle: roster.isEmpty ? null : 'Weakest first — tap a student for their twin',
        ),
        if (roster.isEmpty)
          _NoStudents(schoolClass: schoolClass)
        else
          for (final entry in roster) ...[
            _RosterTile(entry),
            Gap.m,
          ],
      ],
    );
  }
}

class _ClassSummary extends StatelessWidget {
  const _ClassSummary({required this.schoolClass});

  final SchoolClass schoolClass;

  @override
  Widget build(BuildContext context) {
    final grade = schoolClass.gradeLevel ?? '';
    final subtitle =
        [schoolClass.subject, grade].where((s) => s.isNotEmpty).join(' · ');
    final assessed = schoolClass.averageMastery > 0;

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (subtitle.isNotEmpty)
            Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
          Gap.m,
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              Pill(
                '${schoolClass.studentCount} student'
                '${schoolClass.studentCount == 1 ? '' : 's'}',
                icon: Icons.person_rounded,
                color: AppTheme.inkSoft,
              ),
              if (assessed)
                Pill(
                  '${percentOf(schoolClass.averageMastery)} average mastery',
                  icon: Icons.speed_rounded,
                  color: AppTheme.scale(schoolClass.averageMastery),
                ),
              if (schoolClass.strugglingCount > 0)
                Pill(
                  '${schoolClass.strugglingCount} struggling',
                  icon: Icons.trending_down_rounded,
                  color: AppTheme.critical,
                ),
            ],
          ),
          Gap.l,
          JoinCode(schoolClass.joinCode),
        ],
      ),
    );
  }
}

/// A class with no assessments is the normal state on day one. Say what will
/// appear, and give them the one button that makes it appear.
class _NoAssessments extends StatelessWidget {
  const _NoAssessments({required this.classId, required this.schoolClass});

  final String classId;
  final SchoolClass schoolClass;

  @override
  Widget build(BuildContext context) {
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppTheme.teacher.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.grid_view_rounded,
                    size: 19, color: AppTheme.teacher),
              ),
              Gap.m,
              Expanded(
                child: Text(
                  'No concepts measured yet',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ],
          ),
          Gap.l,
          Text(
            schoolClass.studentCount == 0
                ? 'Nobody has joined this class yet. Share the join code above — then '
                    'assign a paper, and every concept the class touches appears here as '
                    'a bar, worst first, with the wrong rule they share underneath it.'
                : 'Your students have not been assessed yet. Assign a paper — as soon as '
                    'they submit, every concept they touched appears here as a bar, worst '
                    'first, with the wrong rule they share underneath it.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          Gap.l,
          _AssignPaperButton(classId: classId, schoolClass: schoolClass),
        ],
      ),
    );
  }
}

class _NoStudents extends StatelessWidget {
  const _NoStudents({required this.schoolClass});

  final SchoolClass schoolClass;

  @override
  Widget build(BuildContext context) {
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Nobody has joined yet',
              style: Theme.of(context).textTheme.titleMedium),
          Gap.s,
          Text(
            'Read out the join code below. A student enters it in their Mindrion app '
            'and appears here — with their mastery, their misconceptions and their '
            'wellbeing — from their first submitted paper.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          Gap.l,
          JoinCode(schoolClass.joinCode),
        ],
      ),
    );
  }
}

class _RosterTile extends StatelessWidget {
  const _RosterTile(this.entry);

  final RosterEntry entry;

  @override
  Widget build(BuildContext context) {
    return Panel(
      padding: const EdgeInsets.all(16),
      onTap: () => context.push('/teacher/students/${entry.id}'),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Avatar(entry.name),
          Gap.m,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        entry.name,
                        style: Theme.of(context).textTheme.titleMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (entry.isAtRisk) ...[
                      const SizedBox(width: 8),
                      const Pill(
                        'At risk',
                        color: AppTheme.critical,
                        icon: Icons.favorite_rounded,
                        filled: true,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 9),
                if (entry.attempts == 0)
                  Text(
                    'No attempts yet',
                    style: Theme.of(context).textTheme.bodySmall,
                  )
                else
                  Meter(label: 'Average mastery', value: entry.averageMastery),
                if (entry.activeMisconceptions > 0) ...[
                  const SizedBox(height: 9),
                  Pill(
                    '${entry.activeMisconceptions} misconception'
                    '${entry.activeMisconceptions == 1 ? '' : 's'}',
                    icon: Icons.psychology_alt_rounded,
                    color: AppTheme.warning,
                  ),
                ],
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.only(left: 4, top: 8),
            child: Icon(Icons.chevron_right_rounded, color: AppTheme.inkFaint),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Generate a class paper — aimed at the class's MEASURED weak concepts.
// ---------------------------------------------------------------------------

class _AssignPaperPanel extends StatelessWidget {
  const _AssignPaperPanel({required this.classId, required this.schoolClass});

  final String classId;
  final SchoolClass schoolClass;

  @override
  Widget build(BuildContext context) {
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Act on this', style: Theme.of(context).textTheme.titleLarge),
          Gap.s,
          Text(
            'A class paper is built from the red concepts above — the ones this class '
            'has actually failed — not from the next page of the syllabus. Every '
            'submission sharpens the heatmap.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          Gap.l,
          _AssignPaperButton(classId: classId, schoolClass: schoolClass),
        ],
      ),
    );
  }
}

class _AssignPaperButton extends ConsumerStatefulWidget {
  const _AssignPaperButton({required this.classId, required this.schoolClass});

  final String classId;
  final SchoolClass schoolClass;

  @override
  ConsumerState<_AssignPaperButton> createState() => _AssignPaperButtonState();
}

class _AssignPaperButtonState extends ConsumerState<_AssignPaperButton> {
  bool _busy = false;

  Future<void> _run() async {
    final options = await showDialog<_PaperOptions>(
      context: context,
      builder: (_) => _AssignPaperDialog(
        subject: widget.schoolClass.subject.isEmpty
            ? 'Mixed'
            : widget.schoolClass.subject,
      ),
    );
    if (options == null || !mounted) return;

    setState(() => _busy = true);

    try {
      final result = await ref.read(teacherActionsProvider).assignPaper(
            classId: widget.classId,
            subject: options.subject,
            questionCount: options.questionCount,
          );
      if (!mounted) return;
      setState(() => _busy = false);
      await showDialog<void>(
        context: context,
        builder: (_) => _PaperResultDialog(result),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        onPressed: _busy ? null : _run,
        icon: _busy
            ? const SizedBox(
                width: 17,
                height: 17,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: Colors.white,
                ),
              )
            : const Icon(Icons.description_outlined, size: 18),
        label: Text(_busy ? 'Building the paper…' : 'Generate a class paper'),
      ),
    );
  }
}

class _PaperOptions {
  const _PaperOptions(this.subject, this.questionCount);

  final String subject;
  final int questionCount;
}

class _AssignPaperDialog extends StatefulWidget {
  const _AssignPaperDialog({required this.subject});

  final String subject;

  @override
  State<_AssignPaperDialog> createState() => _AssignPaperDialogState();
}

class _AssignPaperDialogState extends State<_AssignPaperDialog> {
  late final TextEditingController _subject =
      TextEditingController(text: widget.subject);
  int _count = 10;

  @override
  void dispose() {
    _subject.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppTheme.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      title: const Text('Generate a class paper'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'The questions target this class\'s measured weak concepts — the ones '
              'sitting red in the heatmap.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            Gap.l,
            TextField(
              controller: _subject,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Subject'),
            ),
            Gap.l,
            Text('Questions', style: Theme.of(context).textTheme.labelLarge),
            Gap.s,
            Wrap(
              spacing: 8,
              children: [
                for (final count in [5, 10, 15, 20])
                  ChoiceChip(
                    label: Text('$count'),
                    selected: _count == count,
                    onSelected: (_) => setState(() => _count = count),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () {
            final subject =
                _subject.text.trim().isEmpty ? 'Mixed' : _subject.text.trim();
            Navigator.of(context).pop(_PaperOptions(subject, _count));
          },
          child: const Text('Generate'),
        ),
      ],
    );
  }
}

/// The rationale is the point: the teacher can audit WHY these questions.
class _PaperResultDialog extends StatelessWidget {
  const _PaperResultDialog(this.result);

  final Map<String, dynamic> result;

  @override
  Widget build(BuildContext context) {
    final title = asText(result['title']);
    final rationale = asText(result['rationale']);
    final generatedBy = asText(result['generated_by']);
    final questions = asCount(result['question_count']) ?? 0;
    final assignedTo = asCount(result['assigned_to']) ?? 0;

    return AlertDialog(
      backgroundColor: AppTheme.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      title: const Text('Paper assigned'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title.isNotEmpty) ...[
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              Gap.m,
            ],
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (questions > 0)
                  Pill('$questions questions',
                      icon: Icons.help_outline_rounded, color: AppTheme.inkSoft),
                if (assignedTo > 0)
                  Pill('$assignedTo student${assignedTo == 1 ? '' : 's'}',
                      icon: Icons.people_alt_outlined, color: AppTheme.teacher),
                if (generatedBy.isNotEmpty) SourceBadge(generatedBy),
              ],
            ),
            if (rationale.isNotEmpty) ...[
              Gap.l,
              Text('WHY THESE QUESTIONS',
                  style: Theme.of(context).textTheme.labelSmall),
              const SizedBox(height: 6),
              Text(rationale, style: Theme.of(context).textTheme.bodyMedium),
            ],
            Gap.l,
            Text(
              'It is now waiting in each student\'s app. Their answers feed straight '
              'back into the heatmap.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Done'),
        ),
      ],
    );
  }
}
