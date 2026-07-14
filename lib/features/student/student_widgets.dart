import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../models/models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';

/// Student-only widgets.
///
/// The shared kit (`widgets/kit.dart`) owns everything all three products use.
/// This file owns the pieces only a student ever sees: their feedback, their
/// learning profile, their join-a-class flow. Every colour still comes from the
/// scheme, so dark mode needs no special case here either.

// ---------------------------------------------------------------------------
// Tab state — shared so Home can send the student to another tab
// ---------------------------------------------------------------------------

/// Which of the five student tabs is showing. A provider rather than shell
/// state so Home's "take an assessment" card can actually move the tab bar.
final studentTabProvider = StateProvider<int>((ref) => 0);

class StudentTab {
  const StudentTab._();
  static const home = 0;
  static const classes = 1;
  static const assess = 2;
  static const plan = 3;
  static const tutor = 4;
}

// ---------------------------------------------------------------------------
// Formatting
// ---------------------------------------------------------------------------

String formatDay(DateTime d) => DateFormat('d MMM').format(d);
String formatDate(DateTime d) => DateFormat('d MMM y').format(d);
String formatDateTime(DateTime d) => DateFormat('d MMM, h:mm a').format(d);

/// Human urgency, not a raw timestamp. "3 days left" is actionable; an ISO
/// string is not.
String dueLabel(Assignment a) {
  final due = a.dueAt;
  if (due == null) return 'No deadline';

  if (a.isOverdue) {
    final late = -(a.daysLeft ?? 0);
    if (late <= 0) return 'Overdue';
    return late == 1 ? 'Overdue by 1 day' : 'Overdue by $late days';
  }

  if (a.isSubmitted) return 'Due ${formatDay(due)}';

  final left = a.daysLeft ?? 0;
  if (left <= 0) return 'Due today';
  if (left == 1) return 'Due tomorrow';
  return '$left days left';
}

Color dueColor(ColorScheme scheme, Assignment a) {
  if (a.isOverdue) return scheme.danger;
  if (!a.isSubmitted && a.dueAt != null && (a.daysLeft ?? 99) <= 1) {
    return scheme.warning;
  }
  return scheme.onSurfaceVariant;
}

String greetingFor(int hour) {
  if (hour < 12) return 'Good morning';
  if (hour < 17) return 'Good afternoon';
  return 'Good evening';
}

// ---------------------------------------------------------------------------
// Profile / settings
// ---------------------------------------------------------------------------

/// The app-bar entry into profile + theme + sign out. On every student screen,
/// so the switch is never more than one tap away.
class ProfileAction extends ConsumerWidget {
  const ProfileAction({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final user = ref.watch(currentUserProvider);

    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: IconButton(
        tooltip: 'Profile and settings',
        onPressed: () => showProfileSheet(context),
        icon: CircleAvatar(
          radius: 16,
          backgroundColor: scheme.primaryContainer,
          child: Text(
            user?.initials ?? '?',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: scheme.onPrimaryContainer,
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showProfileSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _ProfileSheet(),
    );

class _ProfileSheet extends ConsumerWidget {
  const _ProfileSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final user = ref.watch(currentUserProvider);
    final mode = ref.watch(themeModeProvider);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 26,
                  backgroundColor: scheme.primaryContainer,
                  child: Text(
                    user?.initials ?? '?',
                    style: t.textTheme.titleMedium?.copyWith(
                      color: scheme.onPrimaryContainer,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Gap.l,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(user?.name ?? 'Signed in',
                          style: t.textTheme.titleLarge),
                      const SizedBox(height: 2),
                      Text(
                        user?.email ?? '',
                        style: t.textTheme.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Gap.m,
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                const Pill('Student', icon: Icons.school_rounded),
                if (user?.gradeLevel?.isNotEmpty == true)
                  Pill(user!.gradeLevel!, icon: Icons.grade_rounded),
                if (user?.school?.isNotEmpty == true)
                  Pill(user!.school!, icon: Icons.location_city_rounded),
              ],
            ),
            Gap.xl,
            Text('Appearance', style: t.textTheme.titleMedium),
            Gap.s,
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<ThemeMode>(
                segments: const [
                  ButtonSegment(
                    value: ThemeMode.light,
                    icon: Icon(Icons.light_mode_rounded, size: 17),
                    label: Text('Light'),
                  ),
                  ButtonSegment(
                    value: ThemeMode.system,
                    icon: Icon(Icons.brightness_auto_rounded, size: 17),
                    label: Text('System'),
                  ),
                  ButtonSegment(
                    value: ThemeMode.dark,
                    icon: Icon(Icons.dark_mode_rounded, size: 17),
                    label: Text('Dark'),
                  ),
                ],
                selected: {mode},
                showSelectedIcon: false,
                onSelectionChanged: (s) =>
                    ref.read(themeModeProvider.notifier).set(s.first),
              ),
            ),
            Gap.xl,
            OutlinedButton.icon(
              onPressed: () async {
                final navigator = Navigator.of(context);
                await ref.read(authProvider.notifier).signOut();
                if (navigator.canPop()) navigator.pop();
              },
              style: OutlinedButton.styleFrom(
                foregroundColor: scheme.danger,
                side: BorderSide(color: scheme.danger.withValues(alpha: 0.4)),
                minimumSize: const Size(double.infinity, 52),
              ),
              icon: const Icon(Icons.logout_rounded, size: 18),
              label: const Text('Sign out'),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Joining a class
// ---------------------------------------------------------------------------

/// The hero for a student with no classes. Not a dead end — the input is right
/// there, because typing the code their teacher gave them is the entire task.
class JoinClassPanel extends ConsumerStatefulWidget {
  const JoinClassPanel({super.key, this.onJoined});

  final void Function(StudentClass joined)? onJoined;

  @override
  ConsumerState<JoinClassPanel> createState() => _JoinClassPanelState();
}

class _JoinClassPanelState extends ConsumerState<JoinClassPanel> {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _join() async {
    final code = _code.text.trim();
    if (code.isEmpty) {
      showError(context, 'Enter the join code your teacher gave you.');
      return;
    }

    try {
      final joined = await ref.read(studentActionsProvider).joinClass(code);
      if (!mounted) return;
      _code.clear();
      showDone(context, 'Joined ${joined.name}');
      widget.onJoined?.call(joined);
    } catch (error) {
      if (!mounted) return;
      showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    return EmptyState(
      icon: Icons.school_rounded,
      title: 'Join your class',
      message:
          'Your teacher has a join code for the class. Enter it here and your '
          'topics, assignments and feedback all appear.',
      action: SizedBox(
        width: 320,
        child: Column(
          children: [
            TextField(
              controller: _code,
              textCapitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.go,
              onSubmitted: (_) => _join(),
              decoration: const InputDecoration(
                labelText: 'Join code',
                hintText: 'e.g. 7QK3ZP',
                prefixIcon: Icon(Icons.key_rounded),
              ),
            ),
            Gap.m,
            BusyButton(
              onPressed: _join,
              label: 'Join class',
              icon: Icons.login_rounded,
            ),
          ],
        ),
      ),
    );
  }
}

/// The same flow, as a dialog, for a student who already has one class and
/// wants another.
Future<StudentClass?> showJoinClassDialog(BuildContext context) =>
    showDialog<StudentClass>(
      context: context,
      builder: (_) => const _JoinClassDialog(),
    );

class _JoinClassDialog extends ConsumerStatefulWidget {
  const _JoinClassDialog();

  @override
  ConsumerState<_JoinClassDialog> createState() => _JoinClassDialogState();
}

class _JoinClassDialogState extends ConsumerState<_JoinClassDialog> {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _join() async {
    final code = _code.text.trim();
    if (code.isEmpty) {
      showError(context, 'Enter a join code.');
      return;
    }

    try {
      final joined = await ref.read(studentActionsProvider).joinClass(code);
      if (!mounted) return;
      // The caller confirms — this context is about to be torn down.
      Navigator.of(context).pop(joined);
    } catch (error) {
      if (!mounted) return;
      showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Join a class'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Enter the code your teacher shared.',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
          Gap.l,
          TextField(
            controller: _code,
            autofocus: true,
            textCapitalization: TextCapitalization.characters,
            textInputAction: TextInputAction.go,
            onSubmitted: (_) => _join(),
            decoration: const InputDecoration(
              labelText: 'Join code',
              prefixIcon: Icon(Icons.key_rounded),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        BusyButton(
          onPressed: _join,
          label: 'Join',
          icon: Icons.login_rounded,
          expand: false,
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Lists
// ---------------------------------------------------------------------------

class AssignmentTile extends StatelessWidget {
  const AssignmentTile({super.key, required this.assignment, this.onTap});

  final Assignment assignment;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final urgency = dueColor(scheme, assignment);

    return Panel(
      onTap: onTap,
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: urgency.withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              assignment.isSubmitted
                  ? Icons.task_alt_rounded
                  : assignment.isOverdue
                      ? Icons.warning_amber_rounded
                      : Icons.assignment_outlined,
              size: 20,
              color: urgency,
            ),
          ),
          Gap.m,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  assignment.title,
                  style: t.textTheme.titleMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 3),
                Text(
                  [
                    if (assignment.className.isNotEmpty) assignment.className,
                    dueLabel(assignment),
                  ].join(' · '),
                  style: t.textTheme.bodySmall?.copyWith(color: urgency),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Gap.s,
          if (assignment.aiScore != null)
            ScoreBadge(assignment.aiScore!, size: 42)
          else if (assignment.gradingFailed)
            Pill('Not graded', color: scheme.danger)
          else if (assignment.isSubmitted)
            Pill('Submitted', color: scheme.success)
          else
            Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
        ],
      ),
    );
  }
}

class SubmissionTile extends StatelessWidget {
  const SubmissionTile({super.key, required this.submission, this.onTap});

  final Submission submission;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final at = submission.submittedAt;

    return Panel(
      onTap: onTap,
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          if (submission.aiScore != null)
            ScoreBadge(submission.aiScore!, size: 48)
          else
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: (submission.failed ? scheme.danger : scheme.primary)
                    .withValues(alpha: 0.13),
                shape: BoxShape.circle,
              ),
              child: Icon(
                submission.failed
                    ? Icons.error_outline_rounded
                    : Icons.hourglass_top_rounded,
                size: 20,
                color: submission.failed ? scheme.danger : scheme.primary,
              ),
            ),
          Gap.m,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  submission.assignmentTitle.isEmpty
                      ? 'Submission'
                      : submission.assignmentTitle,
                  style: t.textTheme.titleMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 3),
                Text(
                  submission.failed
                      ? 'Marking failed — open to retry'
                      : submission.isGraded
                          ? 'Marked${at == null ? '' : ' · ${formatDay(at)}'}'
                          : 'Waiting on marking',
                  style: t.textTheme.bodySmall?.copyWith(
                    color: submission.failed
                        ? scheme.danger
                        : scheme.onSurfaceVariant,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Gemma's output
// ---------------------------------------------------------------------------

/// A titled block. Used by every AI-written section so they all read alike.
class LabelledSection extends StatelessWidget {
  const LabelledSection({
    super.key,
    required this.title,
    required this.icon,
    required this.child,
    this.color,
  });

  final String title;
  final IconData icon;
  final Widget child;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tint = color ?? t.colorScheme.onSurfaceVariant;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 16, color: tint),
            const SizedBox(width: 7),
            Text(
              title.toUpperCase(),
              style: t.textTheme.labelMedium?.copyWith(
                color: tint,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.7,
              ),
            ),
          ],
        ),
        Gap.s,
        child,
      ],
    );
  }
}

class BulletList extends StatelessWidget {
  const BulletList({
    super.key,
    required this.items,
    this.icon = Icons.circle,
    this.color,
  });

  final List<String> items;
  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tint = color ?? t.colorScheme.primary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final item in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Icon(icon, size: icon == Icons.circle ? 7 : 15, color: tint),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(item, style: t.textTheme.bodyMedium)),
              ],
            ),
          ),
      ],
    );
  }
}

/// Everything Gemma said about one piece of work.
///
/// The order is deliberate: the verdict first, then what went wrong and WHY,
/// then the single next step. A score with no explanation teaches nothing.
class FeedbackView extends StatelessWidget {
  const FeedbackView({super.key, required this.feedback, this.score});

  final AIFeedback feedback;
  final double? score;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final value = score ?? feedback.score;
    final tint = scheme.forScore(value);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Reveal(
          child: Panel(
            filled: true,
            tint: tint,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ScoreBadge(value, size: 72, label: 'SCORE'),
                    Gap.l,
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const AIBadge(),
                          Gap.s,
                          Text(
                            feedback.verdict.isEmpty
                                ? 'Marked by Gemma.'
                                : feedback.verdict,
                            style: t.textTheme.titleMedium,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (feedback.accuracy.isNotEmpty ||
                    feedback.understanding.isNotEmpty) ...[
                  Gap.l,
                  Divider(color: tint.withValues(alpha: 0.25)),
                  Gap.m,
                  if (feedback.accuracy.isNotEmpty)
                    LabelledSection(
                      title: 'Accuracy',
                      icon: Icons.fact_check_outlined,
                      color: tint,
                      child: Text(feedback.accuracy,
                          style: t.textTheme.bodyMedium),
                    ),
                  if (feedback.accuracy.isNotEmpty &&
                      feedback.understanding.isNotEmpty)
                    Gap.l,
                  if (feedback.understanding.isNotEmpty)
                    LabelledSection(
                      title: 'Understanding',
                      icon: Icons.psychology_outlined,
                      color: tint,
                      child: Text(feedback.understanding,
                          style: t.textTheme.bodyMedium),
                    ),
                ],
              ],
            ),
          ),
        ),
        if (feedback.strengths.isNotEmpty) ...[
          Gap.m,
          Reveal(
            index: 1,
            child: Panel(
              child: LabelledSection(
                title: 'What you did well',
                icon: Icons.check_circle_outline_rounded,
                color: scheme.success,
                child: BulletList(
                  items: feedback.strengths,
                  icon: Icons.check_rounded,
                  color: scheme.success,
                ),
              ),
            ),
          ),
        ],
        if (feedback.weakConcepts.isNotEmpty) ...[
          Gap.m,
          Reveal(
            index: 2,
            child: Panel(
              child: LabelledSection(
                title: 'Concepts to revisit',
                icon: Icons.lightbulb_outline_rounded,
                color: scheme.warning,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final c in feedback.weakConcepts)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(c.concept,
                                style: t.textTheme.titleMedium
                                    ?.copyWith(color: scheme.warning)),
                            if (c.why.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Text(c.why, style: t.textTheme.bodyMedium),
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
        if (feedback.mistakes.isNotEmpty) ...[
          Gap.m,
          Reveal(
            index: 3,
            child: Panel(
              child: LabelledSection(
                title: 'Mistakes',
                icon: Icons.error_outline_rounded,
                color: scheme.danger,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final m in feedback.mistakes)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(m.what, style: t.textTheme.titleMedium),
                            if (m.whyWrong.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                m.whyWrong,
                                style: t.textTheme.bodyMedium
                                    ?.copyWith(color: scheme.onSurfaceVariant),
                              ),
                            ],
                            if (m.correction.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: scheme.success.withValues(alpha: 0.10),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color:
                                        scheme.success.withValues(alpha: 0.28),
                                  ),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(Icons.arrow_forward_rounded,
                                        size: 15, color: scheme.success),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(m.correction,
                                          style: t.textTheme.bodyMedium),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
        if (feedback.suggestions.isNotEmpty) ...[
          Gap.m,
          Reveal(
            index: 4,
            child: Panel(
              child: LabelledSection(
                title: 'Suggestions',
                icon: Icons.tips_and_updates_outlined,
                color: scheme.primary,
                child: BulletList(items: feedback.suggestions),
              ),
            ),
          ),
        ],
        if (feedback.nextStep.isNotEmpty) ...[
          Gap.m,
          Reveal(
            index: 5,
            child: Panel(
              filled: true,
              tint: scheme.primary,
              child: LabelledSection(
                title: 'Do this next',
                icon: Icons.flag_rounded,
                color: scheme.primary,
                child: Text(
                  feedback.nextStep,
                  style: t.textTheme.titleMedium?.copyWith(height: 1.45),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// The eight metrics Gemma scored, plus what it concluded. Nothing here is
/// computed by the app — every number is the model's.
class LearningProfileView extends StatelessWidget {
  const LearningProfileView({super.key, required this.profile, this.dense = false});

  final LearningProfile profile;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (profile.summary.isNotEmpty) ...[
          Panel(
            filled: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const AIBadge(),
                Gap.m,
                Text(profile.summary,
                    style: t.textTheme.bodyLarge?.copyWith(height: 1.5)),
              ],
            ),
          ),
          Gap.m,
        ],
        Panel(
          child: LabelledSection(
            title: 'How you learn',
            icon: Icons.insights_rounded,
            color: scheme.primary,
            child: Column(
              children: [
                for (final (label, value) in profile.metrics)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Meter(label: label, value: value),
                  ),
              ],
            ),
          ),
        ),
        if (!dense) ...[
          if (profile.strongSubjects.isNotEmpty ||
              profile.weakSubjects.isNotEmpty) ...[
            Gap.m,
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (profile.strongSubjects.isNotEmpty)
                    LabelledSection(
                      title: 'Strong in',
                      icon: Icons.trending_up_rounded,
                      color: scheme.success,
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final s in profile.strongSubjects)
                            Pill(s, color: scheme.success),
                        ],
                      ),
                    ),
                  if (profile.strongSubjects.isNotEmpty &&
                      profile.weakSubjects.isNotEmpty)
                    Gap.l,
                  if (profile.weakSubjects.isNotEmpty)
                    LabelledSection(
                      title: 'Needs work',
                      icon: Icons.trending_down_rounded,
                      color: scheme.warning,
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final s in profile.weakSubjects)
                            Pill(s, color: scheme.warning),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (profile.recommendations.isNotEmpty) ...[
            Gap.m,
            Panel(
              child: LabelledSection(
                title: 'What Gemma recommends',
                icon: Icons.tips_and_updates_outlined,
                color: scheme.primary,
                child: BulletList(items: profile.recommendations),
              ),
            ),
          ],
        ],
      ],
    );
  }
}
