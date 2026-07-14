import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/ai_service.dart';
import '../../core/api_client.dart';
import '../../models/models.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';
import 'parent_widgets.dart';

/// The heart of the parent product.
///
/// Two sources sit on this screen and they are never blurred together:
///
///   * [childProgressProvider] — the facts. Classes, hand-ins, scores. The
///     database's word, shown quietly.
///   * [parentSummaryProvider] — Gemma's translation of those facts into plain
///     language. Null means nobody has asked for one yet: an empty state, not an
///     error, and never something to fill in with an invented paragraph.
///
/// The translation is the hero. The average score exists, and a parent may look
/// at it, but it is context — not the verdict.
class ChildDetailScreen extends ConsumerStatefulWidget {
  const ChildDetailScreen({super.key, required this.studentId});

  final String studentId;

  @override
  ConsumerState<ChildDetailScreen> createState() => _ChildDetailScreenState();
}

class _ChildDetailScreenState extends ConsumerState<ChildDetailScreen> {
  String _period = 'week';
  bool _generating = false;
  String? _generateError;

  Future<void> _generate(String firstName) async {
    setState(() {
      _generating = true;
      _generateError = null;
    });

    try {
      await ref
          .read(parentActionsProvider)
          .generateSummary(widget.studentId, period: _period);
      if (mounted) {
        showDone(context, 'Gemma has read $firstName\'s work.');
      }
    } on AIException catch (error) {
      // Gemma is unreachable or unconfigured. Say so; never paper over it.
      if (mounted) {
        setState(() => _generateError = error.message);
        showError(context, error);
      }
    } on ApiException catch (error) {
      // 422 when there is nothing honest to report yet. The server's wording is
      // already warm and specific — use it.
      if (mounted) {
        setState(() => _generateError = error.message);
        showError(context, error);
      }
    } catch (error) {
      if (mounted) {
        setState(() => _generateError = '$error');
        showError(context, error);
      }
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = ref.watch(childProgressProvider(widget.studentId));
    final summary = ref.watch(
      parentSummaryProvider((studentId: widget.studentId, period: _period)),
    );

    Future<void> refresh() async {
      ref
        ..invalidate(childProgressProvider(widget.studentId))
        ..invalidate(parentSummaryProvider(
            (studentId: widget.studentId, period: _period)));
      await ref.read(childProgressProvider(widget.studentId).future);
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(progress.valueOrNull?.child.firstName ?? 'Your child'),
      ),
      body: progress.when(
        loading: () => const Loading(message: 'Gathering their work…'),
        error: (error, _) => ErrorView(error: error, onRetry: refresh),
        data: (data) => RefreshIndicator(
          onRefresh: refresh,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 56),
            children: [
              // 1 — who this is.
              Reveal(child: _ChildHeader(child: data.child)),
              Gap.xl,

              if (data.isEmpty)
                // 6 — nothing has happened yet. Say that, warmly. Showing a row
                // of zeros here would be a lie dressed as a measurement, and a
                // "generate" button that can only ever 422 would be a dead one.
                Reveal(index: 1, child: _NothingYet(child: data.child))
              else ...[
                // 2 — the window Gemma is being asked about.
                Reveal(
                  index: 1,
                  child: PeriodSelector(
                    value: _period,
                    onChanged: (period) => setState(() {
                      _period = period;
                      _generateError = null;
                    }),
                  ),
                ),
                Gap.xl,

                // 3 + 4 — the translation, and the button that asks for it.
                Reveal(
                  index: 2,
                  child: _SummarySection(
                    summary: summary,
                    child: data.child,
                    period: _period,
                    generating: _generating,
                    generateError: _generateError,
                    onGenerate: () => _generate(data.child.firstName),
                    onRetry: refresh,
                  ),
                ),
                Gap.xxl,

                // 5 — the facts, kept in their place: underneath.
                Reveal(index: 3, child: _Facts(progress: data)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 1 — Header
// ---------------------------------------------------------------------------

class _ChildHeader extends StatelessWidget {
  const _ChildHeader({required this.child});

  final Child child;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    final subtitle = [
      if (child.gradeLevel?.isNotEmpty == true) child.gradeLevel!,
      if (child.school?.isNotEmpty == true) child.school!,
    ].join(' · ');

    return Row(
      children: [
        ChildAvatar(child.initials, size: 62),
        Gap.l,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                child.name.isEmpty ? child.email : child.name,
                style: t.textTheme.headlineSmall,
              ),
              if (subtitle.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: t.textTheme.bodyMedium
                      ?.copyWith(color: scheme.onSurfaceVariant),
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
// 3 + 4 — Gemma's translation
// ---------------------------------------------------------------------------

class _SummarySection extends StatelessWidget {
  const _SummarySection({
    required this.summary,
    required this.child,
    required this.period,
    required this.generating,
    required this.generateError,
    required this.onGenerate,
    required this.onRetry,
  });

  final AsyncValue<ParentSummary?> summary;
  final Child child;
  final String period;
  final bool generating;
  final String? generateError;
  final Future<void> Function() onGenerate;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    // A model call takes seconds. A bare spinner would read as a hang.
    if (generating) {
      return Panel(
        padding: const EdgeInsets.symmetric(vertical: 44, horizontal: 20),
        child: AIThinking(
          message: 'Gemma is reviewing ${child.firstName}\'s work…',
        ),
      );
    }

    return summary.when(
      loading: () => const Panel(
        padding: EdgeInsets.symmetric(vertical: 44),
        child: Loading(),
      ),
      // A summary that cannot be fetched is an error worth showing honestly —
      // it is never quietly replaced with a cheerful placeholder.
      error: (error, _) => Panel(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: ErrorView(error: error, onRetry: onRetry),
      ),
      data: (data) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (data == null)
            _NoSummaryYet(child: child, period: period)
          else
            _SummaryBody(summary: data),
          Gap.l,
          BusyButton(
            onPressed: onGenerate,
            icon: data == null
                ? Icons.auto_awesome_rounded
                : Icons.refresh_rounded,
            label: data == null
                ? 'Get an update on ${child.firstName}'
                : 'Refresh this update',
          ),
          if (generateError != null) ...[
            Gap.m,
            SoftNote(
              text: generateError!,
              icon: Icons.hourglass_empty_rounded,
              color: scheme.warning,
            ),
          ],
        ],
      ),
    );
  }
}

/// Nobody has asked Gemma yet. Warm, not empty.
class _NoSummaryYet extends StatelessWidget {
  const _NoSummaryYet({required this.child, required this.period});

  final Child child;
  final String period;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    return Panel(
      filled: true,
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.auto_awesome_rounded, size: 26, color: scheme.primary),
          Gap.l,
          Text(
            'Get an update on ${child.firstName}',
            style: t.textTheme.headlineSmall,
          ),
          Gap.s,
          Text(
            'Gemma will read the work ${child.firstName} has handed in '
            '${PeriodSelector.label(period)} and explain, in plain language, what '
            'is going well, what is proving hard, and one thing you could do at '
            'home to help.',
            style: t.textTheme.bodyLarge?.copyWith(
              color: scheme.onSurface,
              height: 1.6,
            ),
          ),
        ],
      ),
    );
  }
}

/// The product itself.
class _SummaryBody extends StatelessWidget {
  const _SummaryBody({required this.summary});

  final ParentSummary summary;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The headline. Big, warm, given room to breathe.
        if (summary.headline.isNotEmpty) ...[
          Text(
            summary.headline,
            style: t.textTheme.headlineMedium?.copyWith(height: 1.25),
          ),
          Gap.l,
        ],

        // The explanation. This IS the product — the number turned into a
        // sentence a parent can do something with.
        if (summary.explanation.isNotEmpty) ...[
          Text(
            summary.explanation,
            style: t.textTheme.bodyLarge?.copyWith(
              fontSize: 16.5,
              height: 1.65,
              color: scheme.onSurface,
            ),
          ),
          Gap.xl,
        ],

        if (summary.doingWell.isNotEmpty) ...[
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Going well',
                  style: t.textTheme.titleMedium?.copyWith(color: scheme.success),
                ),
                Gap.s,
                for (final point in summary.doingWell)
                  WarmPoint(
                    text: point,
                    icon: Icons.trending_up_rounded,
                    color: scheme.success,
                  ),
              ],
            ),
          ),
          Gap.l,
        ],

        // Honest, but calm. `warning`, never `danger` — this is a child, not an
        // incident.
        if (summary.needsWork.isNotEmpty) ...[
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Needs more practice',
                  style: t.textTheme.titleMedium?.copyWith(color: scheme.warning),
                ),
                Gap.s,
                for (final point in summary.needsWork)
                  WarmPoint(
                    text: point,
                    icon: Icons.self_improvement_rounded,
                    color: scheme.warning,
                  ),
              ],
            ),
          ),
          Gap.l,
        ],

        // The most valuable thing on the screen.
        if (summary.howYouCanHelp.isNotEmpty) ...[
          HelpCard(advice: summary.howYouCanHelp),
          Gap.l,
        ],

        if (summary.focusAreas.isNotEmpty) ...[
          Text(
            'Worth focusing on',
            style: t.textTheme.titleSmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
          Gap.s,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final area in summary.focusAreas)
                Pill(area, color: scheme.primary),
            ],
          ),
          Gap.l,
        ],

        if (summary.summary.isNotEmpty) ...[
          Text(
            summary.summary,
            style: t.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.6,
            ),
          ),
          Gap.l,
        ],

        // Who wrote this, and when. The app never lets a model's words pass for
        // a teacher's.
        Row(
          children: [
            const AIBadge(),
            Gap.s,
            Expanded(
              child: Text(
                summary.createdAt == null
                    ? 'Written by Gemma'
                    : 'Written by Gemma ${friendlyDate(summary.createdAt!)}',
                style: t.textTheme.bodySmall
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 5 — The facts, gently
// ---------------------------------------------------------------------------

class _Facts extends StatelessWidget {
  const _Facts({required this.progress});

  final ChildProgress progress;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    final classNames = progress.classes
        .map((c) => '${c['name'] ?? ''}')
        .where((name) => name.isNotEmpty)
        .toList();

    final handedIn = progress.assignmentsTotal == 0
        ? 0.0
        : progress.submittedCount / progress.assignmentsTotal * 100;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(
          'The details',
          subtitle: 'The facts behind the summary, if you want them.',
        ),

        if (classNames.isNotEmpty) ...[
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Classes', style: t.textTheme.titleMedium),
                Gap.m,
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final name in classNames)
                      Pill(name, icon: Icons.school_outlined),
                  ],
                ),
              ],
            ),
          ),
          Gap.l,
        ],

        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: SoftStat(
                      icon: Icons.assignment_turned_in_outlined,
                      value: progress.assignmentsTotal == 0
                          ? '${progress.submittedCount}'
                          : '${progress.submittedCount} of '
                              '${progress.assignmentsTotal}',
                      label: 'Handed in',
                    ),
                  ),
                  Gap.l,
                  Expanded(
                    child: SoftStat(
                      icon: Icons.psychology_outlined,
                      value: '${progress.assessments.length}',
                      label: progress.assessments.length == 1
                          ? 'Assessment taken'
                          : 'Assessments taken',
                    ),
                  ),
                ],
              ),
              if (progress.assignmentsTotal > 0) ...[
                Gap.xl,
                Meter(
                  label: 'Work handed in',
                  value: handedIn,
                  trailing: '${handedIn.round()}%',
                  color: scheme.primary,
                ),
              ],
              if (progress.submittedCount > 0) ...[
                Gap.l,
                // Context, not a verdict. Tinted with the role's own colour
                // rather than a pass/fail red, and never given the top of the
                // screen.
                Meter(
                  label: 'Average score so far',
                  value: progress.averageScore,
                  trailing: '${progress.averageScore.round()}',
                  color: scheme.primary,
                ),
                Gap.s,
                Text(
                  'One number cannot say how a child is learning. The summary '
                  'above can.',
                  style: t.textTheme.bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ],
          ),
        ),

        if (progress.recentSubmissions.isNotEmpty) ...[
          Gap.l,
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Recently handed in', style: t.textTheme.titleMedium),
                Gap.s,
                for (final submission in progress.recentSubmissions.take(5))
                  SubmissionRow(data: submission),
              ],
            ),
          ),
        ],

        if (progress.assessments.isNotEmpty) ...[
          Gap.xxl,
          const SectionHeader(
            'Assessments',
            subtitle: 'Tap one to see what Gemma read into how they answered.',
          ),
          for (final assessment in progress.assessments) ...[
            AssessmentCard(assessment: assessment),
            Gap.m,
          ],
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 6 — Nothing yet
// ---------------------------------------------------------------------------

/// A newly-linked child with no activity. The most common first thing a parent
/// sees, so it has to feel like a beginning rather than a fault.
class _NothingYet extends StatelessWidget {
  const _NothingYet({required this.child});

  final Child child;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Panel(
          filled: true,
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.spa_outlined, size: 26, color: scheme.primary),
              Gap.l,
              Text(
                'Nothing to report yet',
                style: t.textTheme.headlineSmall,
              ),
              Gap.s,
              Text(
                '${child.firstName} has not handed in any work or taken an '
                'assessment yet, so there is nothing honest to tell you. Rather '
                'than show you a page of zeros, Mindrion would rather show you '
                'nothing at all.',
                style: t.textTheme.bodyLarge
                    ?.copyWith(height: 1.6, color: scheme.onSurface),
              ),
            ],
          ),
        ),
        Gap.xl,
        Text('What will appear here', style: t.textTheme.titleMedium),
        Gap.m,
        const _Coming(
          icon: Icons.auto_awesome_rounded,
          text: 'Gemma\'s plain-language read of how they are getting on — and '
              'one thing you can do this week to help.',
        ),
        const _Coming(
          icon: Icons.assignment_turned_in_outlined,
          text: 'The assignments they have handed in, and how they were marked.',
        ),
        const _Coming(
          icon: Icons.psychology_outlined,
          text: 'What their assessments show about how they learn — how quickly, '
              'how confidently, how consistently.',
        ),
        Gap.xl,
        SoftNote(
          text: 'Nothing here needs doing. It fills itself the moment '
              '${child.firstName} hands something in.',
          icon: Icons.schedule_rounded,
        ),
      ],
    );
  }
}

class _Coming extends StatelessWidget {
  const _Coming({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: scheme.onSurfaceVariant),
          Gap.m,
          Expanded(
            child: Text(
              text,
              style: t.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
