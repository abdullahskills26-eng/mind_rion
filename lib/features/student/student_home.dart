import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../models/models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';
import 'exam_screen.dart';
import 'student_widgets.dart';

/// The daily landing page.
///
/// The order of this screen is the argument the product is making: the thing you
/// are about to FORGET outranks anything you have achieved. So the forgetting
/// alert comes before the stats, and the wrong rule you keep applying comes
/// before the count of how many concepts you have mastered.
class StudentHome extends ConsumerWidget {
  const StudentHome({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dashboard = ref.watch(studentDashboardProvider);
    final user = ref.watch(currentUserProvider);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: dashboard.when(
          loading: () => const Loading(message: 'Reading your twin…'),
          error: (error, _) => ErrorState(
            error: error,
            onRetry: () => ref.invalidate(studentDashboardProvider),
          ),
          data: (data) => RefreshIndicator(
            onRefresh: () async => ref.invalidate(studentDashboardProvider),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
              children: [
                _Greeting(name: user?.firstName ?? 'there', motivation: data.motivation),
                Gap.xl,
                if (data.isEmpty)
                  const _FirstRun()
                else
                  ..._loaded(context, ref, data),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _loaded(BuildContext context, WidgetRef ref, StudentDashboard d) {
    final urgent = d.mostUrgent;

    return [
      if (urgent != null) ...[
        Reveal(child: _ForgettingHero(urgent)),
        Gap.xl,
      ],
      if (!d.wellbeing.isHealthy) ...[
        Reveal(
          delay: const Duration(milliseconds: 60),
          child: _WellbeingBanner(d.wellbeing),
        ),
        Gap.xl,
      ],
      Reveal(
        delay: const Duration(milliseconds: 120),
        child: _Stats(d),
      ),
      Gap.xl,
      if (d.misconceptions.isNotEmpty) ...[
        Reveal(
          delay: const Duration(milliseconds: 180),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHeader(
                'What you are getting wrong',
                subtitle: 'Not slips — rules you keep applying. Fix these first.',
              ),
              for (final m in d.misconceptions) ...[
                MisconceptionCard(m),
                Gap.m,
              ],
            ],
          ),
        ),
        Gap.s,
      ],
      Reveal(
        delay: const Duration(milliseconds: 240),
        child: _QuickActions(),
      ),
    ];
  }
}

// ---------------------------------------------------------------------------

class _Greeting extends ConsumerWidget {
  const _Greeting({required this.name, required this.motivation});

  final String name;
  final String motivation;

  String get _timeOfDay {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 18) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$_timeOfDay, $name',
                  style: Theme.of(context).textTheme.headlineMedium),
              if (motivation.isNotEmpty) ...[
                Gap.s,
                Text(motivation,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: AppTheme.inkSoft,
                        )),
              ],
            ],
          ),
        ),
        Gap.m,
        PopupMenuButton<String>(
          tooltip: 'Account',
          offset: const Offset(0, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: AppTheme.hairline),
          ),
          onSelected: (value) {
            if (value == 'signout') ref.read(authProvider.notifier).signOut();
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'signout', child: Text('Sign out')),
          ],
          child: CircleAvatar(
            radius: 22,
            backgroundColor: AppTheme.student.withValues(alpha: 0.12),
            child: Text(
              ref.watch(currentUserProvider)?.initials ?? '?',
              style: const TextStyle(
                color: AppTheme.student,
                fontWeight: FontWeight.w800,
                fontSize: 14,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// The hero: what you are about to forget.
// ---------------------------------------------------------------------------

class _ForgettingHero extends ConsumerWidget {
  const _ForgettingHero(this.forecast);

  final Forecast forecast;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tint = urgencyColor(forecast.urgency);
    final text = Theme.of(context).textTheme;
    final days = forecast.daysUntilForgotten;

    return Panel(
      tinted: true,
      accent: tint,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Pill(
                urgencyLabel(forecast.urgency),
                color: tint,
                filled: true,
                icon: Icons.warning_amber_rounded,
              ),
              const Spacer(),
              if (forecast.subject.isNotEmpty)
                Text(forecast.subject, style: text.labelSmall),
            ],
          ),
          Gap.l,
          Text(forecast.concept, style: text.headlineSmall),
          if (forecast.alert.isNotEmpty) ...[
            Gap.s,
            Text(
              forecast.alert,
              style: text.bodyLarge?.copyWith(color: AppTheme.inkSoft),
            ),
          ],
          Gap.l,
          DecayCurve(
            retentionNow: forecast.retention,
            daysUntilForgotten: days,
          ),
          Gap.m,
          Row(
            children: [
              _Metric(
                value: '${(forecast.retention * 100).round()}%',
                label: 'Retained now',
                color: AppTheme.scale(forecast.retention),
              ),
              Container(
                width: 1,
                height: 34,
                margin: const EdgeInsets.symmetric(horizontal: 18),
                color: tint.withValues(alpha: 0.20),
              ),
              _Metric(
                value: days <= 0
                    ? 'Today'
                    : '${days.round()} day${days.round() == 1 ? '' : 's'}',
                label: 'Until forgotten',
                color: tint,
              ),
            ],
          ),
          Gap.l,
          Row(
            children: [
              Expanded(
                child: _PractiseNowButton(subject: forecast.subject),
              ),
              Gap.m,
              Expanded(
                child: OutlinedButton(
                  onPressed: () =>
                      ref.read(studentTabProvider.notifier).state = tabCoach,
                  child: const Text('Plan a session'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.value, required this.label, required this.color});

  final String value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: Theme.of(context)
              .textTheme
              .titleLarge
              ?.copyWith(color: color, fontWeight: FontWeight.w800),
        ),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

/// Generates a paper on the fading subject and hands the student straight to the
/// Exam tab — one tap between "you are forgetting this" and doing something.
class _PractiseNowButton extends ConsumerStatefulWidget {
  const _PractiseNowButton({required this.subject});

  final String subject;

  @override
  ConsumerState<_PractiseNowButton> createState() => _PractiseNowButtonState();
}

class _PractiseNowButtonState extends ConsumerState<_PractiseNowButton> {
  bool _busy = false;

  Future<void> _go() async {
    setState(() => _busy = true);
    await ref.read(examControllerProvider.notifier).generate(
          subject: widget.subject.isEmpty ? 'Mixed' : widget.subject,
          questionCount: 8,
        );
    if (!mounted) return;
    setState(() => _busy = false);
    ref.read(studentTabProvider.notifier).state = tabExam;
  }

  @override
  Widget build(BuildContext context) {
    return BusyButton(
      label: 'Practise now',
      busyLabel: 'Building…',
      icon: Icons.play_arrow_rounded,
      busy: _busy,
      onPressed: _go,
    );
  }
}

// ---------------------------------------------------------------------------

class _WellbeingBanner extends ConsumerWidget {
  const _WellbeingBanner(this.wellbeing);

  final Wellbeing wellbeing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tint = wellbeingColor(wellbeing.status);
    final text = Theme.of(context).textTheme;

    return Panel(
      tinted: true,
      accent: tint,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.favorite_rounded, size: 17, color: tint),
              const SizedBox(width: 8),
              Text(
                wellbeing.isAtRisk ? 'Take this seriously' : 'Worth a look',
                style: text.titleMedium?.copyWith(color: tint),
              ),
            ],
          ),
          if (wellbeing.message.isNotEmpty) ...[
            Gap.m,
            Text(wellbeing.message,
                style: text.bodyLarge?.copyWith(color: AppTheme.ink)),
          ],
          if (wellbeing.action.isNotEmpty) ...[
            Gap.m,
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.card,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.arrow_forward_rounded, size: 16, color: tint),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(wellbeing.action, style: text.bodyMedium),
                  ),
                ],
              ),
            ),
          ],
          if (wellbeing.signals.isNotEmpty) ...[
            Gap.m,
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final signal in wellbeing.signals)
                  Pill(signal.replaceAll('_', ' '), color: tint),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class _Stats extends StatelessWidget {
  const _Stats(this.dashboard);

  final StudentDashboard dashboard;

  @override
  Widget build(BuildContext context) {
    final d = dashboard;

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: StatTile(
                value: '${d.conceptsMastered}',
                label: 'Concepts mastered',
                icon: Icons.verified_rounded,
                color: AppTheme.good,
                caption: d.conceptsTracked > 0
                    ? 'of ${d.conceptsTracked} tracked'
                    : null,
              ),
            ),
            Gap.m,
            Expanded(
              child: StatTile(
                value: '${d.misconceptions.length}',
                label: 'Active misconceptions',
                icon: Icons.psychology_alt_rounded,
                color: d.misconceptions.isEmpty
                    ? AppTheme.good
                    : AppTheme.critical,
              ),
            ),
          ],
        ),
        Gap.m,
        Row(
          children: [
            Expanded(
              child: StatTile(
                value: '${d.minutesThisWeek}',
                label: 'Minutes this week',
                icon: Icons.schedule_rounded,
                color: AppTheme.info,
              ),
            ),
            Gap.m,
            Expanded(
              child: StatTile(
                value: '${d.streak}',
                label: 'Day study streak',
                icon: Icons.local_fire_department_rounded,
                color: AppTheme.parent,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------

class _QuickActions extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader('Jump in'),
        Row(
          children: [
            Expanded(
              child: QuickAction(
                icon: Icons.auto_awesome_rounded,
                label: 'Dream Exam',
                onTap: () =>
                    ref.read(studentTabProvider.notifier).state = tabExam,
              ),
            ),
            Gap.m,
            Expanded(
              child: QuickAction(
                icon: Icons.bolt_rounded,
                label: 'Coach',
                color: AppTheme.info,
                onTap: () =>
                    ref.read(studentTabProvider.notifier).state = tabCoach,
              ),
            ),
            Gap.m,
            Expanded(
              child: QuickAction(
                icon: Icons.draw_rounded,
                label: 'Notes',
                color: AppTheme.teacher,
                onTap: () => context.push('/student/notes'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Day one.
//
// A brand-new student has no mastery, no forecasts, no misconceptions. Ten 50%
// bars would be a lie dressed as a dashboard, so we show none of it — just what
// the twin will learn, and the one action that starts it.
// ---------------------------------------------------------------------------

class _FirstRun extends ConsumerStatefulWidget {
  const _FirstRun();

  @override
  ConsumerState<_FirstRun> createState() => _FirstRunState();
}

class _FirstRunState extends ConsumerState<_FirstRun> {
  bool _busy = false;

  Future<void> _baseline() async {
    setState(() => _busy = true);
    await ref.read(examControllerProvider.notifier).generate(
          subject: 'Mixed',
          questionCount: 8,
          paperType: 'baseline',
        );
    if (!mounted) return;
    setState(() => _busy = false);
    ref.read(studentTabProvider.notifier).state = tabExam;
  }

  @override
  Widget build(BuildContext context) {
    return Reveal(
      child: Column(
        children: [
          EmptyState(
            icon: Icons.hub_rounded,
            title: 'Your twin has nothing to read yet',
            message:
                'Mindrion does not guess at who you are. Take one baseline '
                'assessment and the twin starts measuring — everything below '
                'appears from your own answers, not from an average.',
            action: SizedBox(
              width: 260,
              child: BusyButton(
                label: 'Take my baseline assessment',
                busyLabel: 'Writing your paper…',
                icon: Icons.auto_awesome_rounded,
                busy: _busy,
                onPressed: _baseline,
              ),
            ),
          ),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('What appears after your first paper',
                    style: Theme.of(context).textTheme.titleMedium),
                Gap.l,
                const _Promise(
                  icon: Icons.trending_down_rounded,
                  color: AppTheme.critical,
                  title: 'A forgetting forecast',
                  body:
                      'The date each concept drops out of your memory — and a '
                      'nudge the day before it does.',
                ),
                Gap.l,
                const _Promise(
                  icon: Icons.psychology_alt_rounded,
                  color: AppTheme.warning,
                  title: 'The wrong rules you apply',
                  body:
                      'Not "you got question 3 wrong", but the belief that made '
                      'you get it wrong.',
                ),
                Gap.l,
                const _Promise(
                  icon: Icons.hub_rounded,
                  color: AppTheme.student,
                  title: 'Your Learning DNA',
                  body:
                      'Ten measures of how you actually learn, with an honest '
                      'note about how much evidence sits behind them.',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Promise extends StatelessWidget {
  const _Promise({
    required this.icon,
    required this.color,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 17, color: color),
        ),
        Gap.m,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: Theme.of(context)
                      .textTheme
                      .bodyLarge
                      ?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(body, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ],
    );
  }
}
