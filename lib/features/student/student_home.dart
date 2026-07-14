import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../models/models.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';
import 'student_widgets.dart';

/// Home — what a student needs in the first three seconds.
///
/// For a brand-new account that is exactly one thing: join a class. Everything
/// else on this screen is downstream of that, so when there are no classes the
/// join panel IS the screen.
class StudentHome extends ConsumerWidget {
  const StudentHome({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dashboard = ref.watch(studentDashboardProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mindrion'),
        actions: const [ProfileAction()],
      ),
      body: dashboard.when(
        loading: () => const Loading(message: 'Loading your work…'),
        error: (error, _) => ErrorView(
          error: error,
          onRetry: () => ref.invalidate(studentDashboardProvider),
        ),
        data: (data) => RefreshIndicator(
          onRefresh: () async => ref.invalidate(studentDashboardProvider),
          child: _Home(dashboard: data),
        ),
      ),
    );
  }
}

class _Home extends ConsumerWidget {
  const _Home({required this.dashboard});

  final StudentDashboard dashboard;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
      children: [
        Reveal(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${greetingFor(DateTime.now().hour)},',
                style: t.textTheme.bodyLarge
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
              Text(dashboard.user.firstName, style: t.textTheme.headlineMedium),
            ],
          ),
        ),
        Gap.xl,

        // A student in no class has nothing else to do here. Say so, loudly.
        if (dashboard.needsClass) ...[
          const Reveal(
            index: 1,
            child: Panel(
              filled: true,
              padding: EdgeInsets.symmetric(vertical: 8),
              child: JoinClassPanel(),
            ),
          ),
          Gap.xl,
          Reveal(index: 2, child: _ProfileCard(profile: dashboard.latestProfile)),
        ] else ...[
          Reveal(index: 1, child: _Stats(dashboard: dashboard)),
          Gap.xl,
          Reveal(index: 2, child: _Upcoming(assignments: dashboard.upcoming)),
          Gap.xl,
          Reveal(
            index: 3,
            child: _Recent(submissions: dashboard.recentSubmissions),
          ),
          Gap.xl,
          Reveal(index: 4, child: _ProfileCard(profile: dashboard.latestProfile)),
        ],
      ],
    );
  }
}

class _Stats extends StatelessWidget {
  const _Stats({required this.dashboard});

  final StudentDashboard dashboard;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final scored = dashboard.averageScore > 0;

    return Row(
      children: [
        Expanded(
          child: StatTile(
            value: '${dashboard.assignmentsTotal}',
            label: 'Assignments',
            icon: Icons.assignment_outlined,
          ),
        ),
        Gap.m,
        Expanded(
          child: StatTile(
            value: '${dashboard.submittedCount}',
            label: 'Submitted',
            icon: Icons.task_alt_rounded,
            color: scheme.success,
          ),
        ),
        Gap.m,
        Expanded(
          child: StatTile(
            value: scored ? '${dashboard.averageScore.round()}' : '—',
            label: scored ? 'Average score' : 'No scores yet',
            icon: Icons.trending_up_rounded,
            color: scored ? scheme.forScore(dashboard.averageScore) : null,
          ),
        ),
      ],
    );
  }
}

class _Upcoming extends StatelessWidget {
  const _Upcoming({required this.assignments});

  final List<Assignment> assignments;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final overdue = assignments.where((a) => a.isOverdue).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          'Upcoming',
          subtitle: assignments.isEmpty
              ? null
              : '${assignments.length} still to hand in',
          action: overdue > 0
              ? Pill('$overdue overdue',
                  color: scheme.danger, icon: Icons.warning_amber_rounded)
              : null,
        ),
        if (assignments.isEmpty)
          Panel(
            child: Row(
              children: [
                Icon(Icons.check_circle_outline_rounded,
                    color: scheme.success, size: 22),
                Gap.m,
                Expanded(
                  child: Text(
                    'Nothing due. Everything your teachers have set is handed in.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          )
        else
          for (final a in assignments)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AssignmentTile(
                assignment: a,
                onTap: () => context.push('/student/assignments/${a.id}'),
              ),
            ),
      ],
    );
  }
}

class _Recent extends StatelessWidget {
  const _Recent({required this.submissions});

  final List<Submission> submissions;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader('Recent feedback',
            subtitle: 'What Gemma said about your work'),
        if (submissions.isEmpty)
          Panel(
            child: Row(
              children: [
                Icon(Icons.rate_review_outlined,
                    color: t.colorScheme.onSurfaceVariant, size: 22),
                Gap.m,
                Expanded(
                  child: Text(
                    'Hand in an assignment and Gemma marks it straight away — '
                    'score, mistakes, and what to do next.',
                    style: t.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          )
        else
          for (final s in submissions)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SubmissionTile(
                submission: s,
                onTap: () => _openFeedback(context, s),
              ),
            ),
      ],
    );
  }

  void _openFeedback(BuildContext context, Submission submission) {
    // Nothing to show yet — send them to the assignment, which knows how to
    // explain a failed or pending marking run and offer a retry.
    if (submission.feedback == null) {
      context.push('/student/assignments/${submission.assignmentId}');
      return;
    }

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.85,
        maxChildSize: 0.95,
        builder: (_, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
          children: [
            Text(
              submission.assignmentTitle.isEmpty
                  ? 'Feedback'
                  : submission.assignmentTitle,
              style: Theme.of(sheetContext).textTheme.headlineSmall,
            ),
            Gap.l,
            FeedbackView(
              feedback: submission.feedback!,
              score: submission.aiScore,
            ),
            Gap.l,
            OutlinedButton.icon(
              onPressed: () {
                Navigator.of(sheetContext).pop();
                context.push('/student/assignments/${submission.assignmentId}');
              },
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              label: const Text('Open assignment'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Either a compact read of their learning profile, or the invitation to create
/// one. Both tap through to the Assess tab.
class _ProfileCard extends ConsumerWidget {
  const _ProfileCard({required this.profile});

  final LearningProfile? profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    void toAssess() =>
        ref.read(studentTabProvider.notifier).state = StudentTab.assess;

    final p = profile;

    if (p == null) {
      return Panel(
        filled: true,
        onTap: toAssess,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const AIBadge(),
                const Spacer(),
                Icon(Icons.chevron_right_rounded, color: scheme.primary),
              ],
            ),
            Gap.m,
            Text('Find out how you learn', style: t.textTheme.titleLarge),
            Gap.s,
            Text(
              'Take an adaptive assessment. Gemma writes each question from how '
              'you answered the last one, then reads the whole run and tells you '
              'where your thinking is strong and where it slips.',
              style: t.textTheme.bodyMedium
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
            Gap.l,
            FilledButton.icon(
              onPressed: toAssess,
              icon: const Icon(Icons.play_arrow_rounded, size: 20),
              label: const Text('Start your first assessment'),
            ),
          ],
        ),
      );
    }

    final ranked = p.metrics.toList()..sort((a, b) => b.$2.compareTo(a.$2));
    final highlights = ranked.take(3).toList();

    return Panel(
      onTap: toAssess,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const AIBadge(),
              const Spacer(),
              Text(
                '${p.questionsAnswered} questions',
                style: t.textTheme.bodySmall
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
              Gap.s,
              Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
            ],
          ),
          Gap.m,
          Text('Your learning profile', style: t.textTheme.titleLarge),
          if (p.summary.isNotEmpty) ...[
            Gap.s,
            Text(
              p.summary,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: t.textTheme.bodyMedium
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
          Gap.l,
          for (final (label, value) in highlights)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Meter(label: label, value: value),
            ),
        ],
      ),
    );
  }
}
