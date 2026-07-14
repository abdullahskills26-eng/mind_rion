import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../models/models.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';
import 'teacher_widgets.dart';

/// Everything handed in for one assignment, already graded.
///
/// The teacher is not being asked to mark anything here — Gemma did that when
/// the work landed. This screen is where they find out *what the class did not
/// understand*, one student at a time.
class SubmissionsScreen extends ConsumerWidget {
  const SubmissionsScreen({super.key, required this.assignmentId});

  final String assignmentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final submissions = ref.watch(assignmentSubmissionsProvider(assignmentId));

    Future<void> refresh() async {
      ref.invalidate(assignmentSubmissionsProvider(assignmentId));
      await ref.read(assignmentSubmissionsProvider(assignmentId).future);
    }

    final named = (submissions.valueOrNull ?? const <Submission>[])
        .where((s) => s.assignmentTitle.isNotEmpty)
        .toList();
    final title = named.isEmpty ? 'Submissions' : named.first.assignmentTitle;

    return Scaffold(
      appBar: AppBar(
        title: Text(title, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            onPressed: refresh,
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Refresh',
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: submissions.when(
        loading: () => const Loading(message: 'Loading submissions…'),
        error: (error, _) => ErrorView(error: error, onRetry: refresh),
        data: (list) => RefreshIndicator(
          onRefresh: refresh,
          child: list.isEmpty
              ? ListView(
                  children: const [
                    EmptyState(
                      icon: Icons.inbox_rounded,
                      title: 'No submissions yet',
                      message:
                          'Nobody has handed this in. The moment somebody does, '
                          'Gemma grades it and their feedback appears here — you '
                          'do not have to mark anything.',
                    ),
                  ],
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
                  children: [
                    for (final (i, s) in list.indexed) ...[
                      Reveal(index: i, child: _SubmissionCard(submission: s)),
                      Gap.m,
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}

class _SubmissionCard extends StatefulWidget {
  const _SubmissionCard({required this.submission});

  final Submission submission;

  @override
  State<_SubmissionCard> createState() => _SubmissionCardState();
}

class _SubmissionCardState extends State<_SubmissionCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final s = widget.submission;

    return Panel(
      padding: const EdgeInsets.all(16),
      onTap: () => setState(() => _open = !_open),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              InitialsAvatar(_initials(s.studentName), size: 40),
              Gap.m,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      s.studentName.isEmpty ? 'Student' : s.studentName,
                      style: t.textTheme.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        _StatusPill(submission: s),
                        if (s.submittedAt != null) ...[
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              dateShort(s.submittedAt!),
                              style: t.textTheme.bodySmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              Gap.s,
              if (s.aiScore != null)
                ScoreBadge(s.aiScore!, size: 50)
              else
                Icon(
                  s.failed
                      ? Icons.error_outline_rounded
                      : Icons.hourglass_empty_rounded,
                  color: s.failed ? scheme.danger : scheme.onSurfaceVariant,
                ),
              Gap.s,
              AnimatedRotation(
                turns: _open ? 0.5 : 0,
                duration: const Duration(milliseconds: 180),
                child: Icon(Icons.expand_more_rounded,
                    color: scheme.onSurfaceVariant),
              ),
            ],
          ),
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 220),
            sizeCurve: Curves.easeOutCubic,
            crossFadeState:
                _open ? CrossFadeState.showSecond : CrossFadeState.showFirst,
            firstChild: const SizedBox(width: double.infinity),
            secondChild: _Detail(submission: s),
          ),
        ],
      ),
    );
  }

  String _initials(String name) {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.submission});

  final Submission submission;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = submission;

    if (s.failed) {
      return Pill('Grading failed',
          icon: Icons.error_outline_rounded, color: scheme.danger);
    }
    if (s.isGraded) {
      return Pill('Graded',
          icon: Icons.auto_awesome_rounded, color: scheme.primary);
    }
    return Pill('Awaiting grading',
        icon: Icons.hourglass_empty_rounded, color: scheme.warning);
  }
}

// ---------------------------------------------------------------------------
// The expanded body: their words, then Gemma's
// ---------------------------------------------------------------------------

class _Detail extends StatelessWidget {
  const _Detail({required this.submission});

  final Submission submission;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final s = submission;
    final f = s.feedback;

    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(),
          Gap.l,

          Text('THEIR ANSWER',
              style: t.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.9,
              )),
          Gap.s,
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              s.content.trim().isEmpty ? 'Blank submission.' : s.content.trim(),
              style: t.textTheme.bodyMedium,
            ),
          ),
          Gap.l,

          if (s.failed) ...[
            Panel(
              tint: scheme.danger,
              filled: true,
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.error_outline_rounded,
                      size: 17, color: scheme.danger),
                  Gap.m,
                  Expanded(
                    child: Text(
                      'Gemma could not grade this one. Nothing was invented in '
                      'its place — the student can resubmit and it will be '
                      'graded then.',
                      style: t.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          ] else if (f == null) ...[
            Panel(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.hourglass_empty_rounded,
                      size: 17, color: scheme.onSurfaceVariant),
                  Gap.m,
                  Expanded(
                    child: Text(
                      'Not graded yet. Pull down to refresh.',
                      style: t.textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
            ),
          ] else
            _Feedback(feedback: f),
        ],
      ),
    );
  }
}

class _Feedback extends StatelessWidget {
  const _Feedback({required this.feedback});

  final AIFeedback feedback;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final f = feedback;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('GEMMA\'S FEEDBACK',
                style: t.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.9,
                )),
            const Spacer(),
            const AIBadge(),
          ],
        ),
        Gap.s,

        if (f.verdict.isNotEmpty)
          Panel(
            filled: true,
            padding: const EdgeInsets.all(14),
            child: Text(
              f.verdict,
              style: t.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),

        if (f.accuracy.isNotEmpty || f.understanding.isNotEmpty) ...[
          Gap.l,
          if (f.accuracy.isNotEmpty)
            LabelledText(
              label: 'Accuracy',
              text: f.accuracy,
              icon: Icons.fact_check_outlined,
            ),
          if (f.accuracy.isNotEmpty && f.understanding.isNotEmpty) Gap.m,
          if (f.understanding.isNotEmpty)
            LabelledText(
              label: 'Understanding',
              text: f.understanding,
              icon: Icons.psychology_alt_outlined,
            ),
        ],

        if (f.strengths.isNotEmpty) ...[
          Gap.l,
          Text('WHAT THEY GOT RIGHT',
              style: t.textTheme.labelSmall?.copyWith(
                color: scheme.success,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.9,
              )),
          Gap.s,
          BulletList(items: f.strengths, color: scheme.success),
        ],

        if (f.weakConcepts.isNotEmpty) ...[
          Gap.l,
          Text('THE IDEA THEY ARE HOLDING WRONG',
              style: t.textTheme.labelSmall?.copyWith(
                color: scheme.warning,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.9,
              )),
          Gap.s,
          for (final w in f.weakConcepts)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Panel(
                tint: scheme.warning,
                filled: true,
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(w.concept,
                        style: t.textTheme.titleMedium
                            ?.copyWith(color: scheme.warning)),
                    if (w.why.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(w.why, style: t.textTheme.bodyMedium),
                    ],
                  ],
                ),
              ),
            ),
        ],

        if (f.mistakes.isNotEmpty) ...[
          Gap.l,
          Text('MISTAKES',
              style: t.textTheme.labelSmall?.copyWith(
                color: scheme.danger,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.9,
              )),
          Gap.s,
          for (final m in f.mistakes)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Panel(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.close_rounded, size: 15, color: scheme.danger),
                        Gap.s,
                        Expanded(
                          child: Text(
                            m.what,
                            style: t.textTheme.bodyMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                    if (m.whyWrong.isNotEmpty) ...[
                      Gap.s,
                      LabelledText(label: 'Why it is wrong', text: m.whyWrong),
                    ],
                    if (m.correction.isNotEmpty) ...[
                      Gap.s,
                      LabelledText(
                        label: 'Correction',
                        text: m.correction,
                        color: scheme.success,
                        icon: Icons.check_rounded,
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],

        if (f.suggestions.isNotEmpty) ...[
          Gap.l,
          Text('SUGGESTIONS',
              style: t.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.9,
              )),
          Gap.s,
          BulletList(
            items: f.suggestions,
            icon: Icons.arrow_forward_rounded,
            color: scheme.primary,
          ),
        ],

        if (f.nextStep.isNotEmpty) ...[
          Gap.l,
          Panel(
            filled: true,
            padding: const EdgeInsets.all(14),
            child: LabelledText(
              label: 'Next step for this student',
              text: f.nextStep,
              color: scheme.primary,
              icon: Icons.flag_rounded,
            ),
          ),
        ],
      ],
    );
  }
}
