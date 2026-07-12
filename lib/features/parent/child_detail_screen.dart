import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../models/models.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';
import 'parent_widgets.dart';

/// One child's report.
///
/// The order of this screen is the whole product argument. What improved comes
/// first. What to do about it comes next. There is no mark anywhere on it, and
/// there is nothing to compare against another child — because the moment a
/// parent is handed a scoreboard, a learning tool becomes pressure at home, and
/// pressure is precisely what the wellbeing check exists to catch.
class ChildDetailScreen extends ConsumerStatefulWidget {
  const ChildDetailScreen({super.key, required this.studentId});

  final String studentId;

  @override
  ConsumerState<ChildDetailScreen> createState() => _ChildDetailScreenState();
}

class _ChildDetailScreenState extends ConsumerState<ChildDetailScreen> {
  static const _periods = {
    'week': 'This week',
    'month': 'This month',
    'term': 'This term',
  };

  String _period = 'week';
  bool _busy = false;

  Future<void> _refresh() async {
    ref
      ..invalidate(childReportProvider(widget.studentId))
      ..invalidate(childGrowthProvider(widget.studentId))
      ..invalidate(childWellbeingProvider(widget.studentId));
  }

  Future<void> _regenerate() async {
    if (_busy) return;
    setState(() => _busy = true);

    try {
      await ref
          .read(parentActionsProvider)
          .generateReport(widget.studentId, period: _period);

      // generateReport only invalidates the report itself; the growth history
      // and the wellbeing check are recomputed server-side too.
      ref
        ..invalidate(childGrowthProvider(widget.studentId))
        ..invalidate(childWellbeingProvider(widget.studentId));

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Updated — ${_periods[_period]!.toLowerCase()}')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$error')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _unlink(String name) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Unlink this child?'),
        content: Text(
          "You will stop seeing $name's growth and wellbeing. "
          'Their own account is untouched — nothing they have done is deleted.',
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(foregroundColor: AppTheme.critical),
            child: const Text('Unlink'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      await ref.read(parentActionsProvider).unlink(widget.studentId);
      if (!mounted) return;
      context.go('/parent');
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final report = ref.watch(childReportProvider(widget.studentId));
    final name = report.valueOrNull?.child.firstName;

    return Scaffold(
      appBar: AppBar(
        title: Text(name ?? 'Your child'),
        actions: [
          if (report.hasValue)
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_horiz_rounded),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              onSelected: (_) => _unlink(report.value!.child.firstName),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'unlink', child: Text('Unlink child')),
              ],
            ),
          const SizedBox(width: 6),
        ],
      ),
      body: report.when(
        loading: () => const Loading(message: 'Putting the report together…'),
        error: (error, _) => PullToRefresh(
          onRefresh: _refresh,
          child: ErrorState(error: error, onRetry: _refresh),
        ),
        data: (data) => PullToRefresh(
          onRefresh: _refresh,
          child: _Report(
            report: data,
            studentId: widget.studentId,
            period: _period,
            periods: _periods,
            busy: _busy,
            onPeriod: (value) => setState(() => _period = value),
            onRegenerate: _regenerate,
          ),
        ),
      ),
    );
  }
}

class _Report extends ConsumerWidget {
  const _Report({
    required this.report,
    required this.studentId,
    required this.period,
    required this.periods,
    required this.busy,
    required this.onPeriod,
    required this.onRegenerate,
  });

  final ChildReport report;
  final String studentId;
  final String period;
  final Map<String, String> periods;
  final bool busy;
  final ValueChanged<String> onPeriod;
  final VoidCallback onRegenerate;

  int _stat(String key) => (report.summary[key] as num?)?.toInt() ?? 0;

  List<Map<String, dynamic>> _subjects(String key) =>
      (report.summary[key] as List? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

  /// A newly-linked child who has not studied yet. Common at demo time, and it
  /// must read as "nothing has happened yet", never as "something is broken".
  bool get _noActivity =>
      report.progress.isEmpty &&
      report.growth.isEmpty &&
      report.headline.isEmpty &&
      _stat('minutes_last_7_days') == 0 &&
      _stat('sessions_last_7_days') == 0 &&
      _stat('concepts_mastered_30d') == 0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final child = report.child;
    final wellbeing = ref.watch(childWellbeingProvider(studentId));

    if (_noActivity) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Header(child: child),
            Gap.xl,
            EmptyState(
              icon: Icons.wb_twilight_rounded,
              title: 'Nothing to report yet',
              message:
                  '${child.firstName} has not studied on Mindrion yet — which '
                  'is completely normal for a new account.\n\n'
                  'As soon as they take a quiz or log a study session, this page '
                  'fills in: what is genuinely improving, the one area to focus '
                  'on, and one concrete thing you can do to help. A day or two of '
                  'activity is usually enough.',
            ),
            Gap.l,
            _Regenerate(
              period: period,
              periods: periods,
              busy: busy,
              onPeriod: onPeriod,
              onRegenerate: onRegenerate,
              generatedBy: report.generatedBy,
            ),
          ],
        ),
      );
    }

    final strong = _subjects('strong_subjects');
    final weak = _subjects('weak_subjects');
    final minutes = _stat('minutes_last_7_days');
    final sessions = _stat('sessions_last_7_days');
    final mastered = _stat('concepts_mastered_30d');
    final hasStats = minutes > 0 || sessions > 0 || mastered > 0;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Header(child: child),

          // 1. The headline. One warm sentence, and the room to breathe.
          if (report.headline.isNotEmpty) ...[
            Gap.xl,
            Text(
              report.headline,
              style: text.headlineMedium?.copyWith(height: 1.32),
            ),
            Gap.l,
            Row(
              children: [
                SourceBadge(report.generatedBy),
                Gap.s,
                Text(periods[period] ?? '', style: text.bodySmall),
              ],
            ),
          ],

          // 2. What improved. This leads, always.
          if (report.progress.isNotEmpty) ...[
            Gap.xxl,
            SectionHeader(
              'What is going well',
              subtitle: 'The things ${child.firstName} genuinely got better at.',
            ),
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final item in report.progress) GrowthRow(item),
                ],
              ),
            ),
          ],

          // 3. Movement per metric. Not a score — a direction.
          Gap.xxl,
          const SectionHeader(
            'Growth this month',
            subtitle: 'How they learn is shifting — this is movement, not marks.',
          ),
          Panel(
            child: report.growth.isEmpty
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.timeline_rounded,
                          size: 18, color: AppTheme.inkFaint),
                      Gap.m,
                      Expanded(
                        child: Text(
                          'There is not enough history yet to measure growth. '
                          'We need a few weeks of activity to compare against — '
                          'we would rather show you nothing than invent a number.',
                          style: text.bodyMedium,
                        ),
                      ),
                    ],
                  )
                : GrowthBars(growth: report.growth),
          ),

          // 4. The one thing to work on. Calmly.
          if (report.focusArea.isNotEmpty) ...[
            Gap.xxl,
            const SectionHeader('One thing to focus on'),
            Panel(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: AppTheme.info.withValues(alpha: 0.10),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.center_focus_weak_rounded,
                        size: 17, color: AppTheme.info),
                  ),
                  Gap.l,
                  Expanded(
                    child: Text(
                      report.focusArea,
                      style: text.bodyLarge?.copyWith(height: 1.5),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // 5. The most valuable thing on the screen.
          if (report.howToHelp.isNotEmpty) ...[
            Gap.xxl,
            Panel(
              tinted: true,
              accent: AppTheme.parent,
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: AppTheme.parent.withValues(alpha: 0.15),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.lightbulb_rounded,
                            size: 17, color: AppTheme.parent),
                      ),
                      Gap.m,
                      Expanded(
                        child: Text(
                          'What you can do this week',
                          style: text.titleLarge,
                        ),
                      ),
                    ],
                  ),
                  Gap.l,
                  Text(
                    report.howToHelp,
                    style: text.bodyLarge?.copyWith(height: 1.6),
                  ),
                ],
              ),
            ),
          ],

          // 6. Wellbeing. Quiet when fine, unmissable when not.
          Gap.xxl,
          wellbeing.when(
            loading: () => const Panel(child: SizedBox(height: 72, child: Loading())),
            error: (_, __) => report.wellbeingNote.isEmpty
                ? const SizedBox.shrink()
                : Panel(child: Text(report.wellbeingNote, style: text.bodyMedium)),
            data: (data) => WellbeingCard(
              wellbeing: data,
              childName: child.firstName,
              note: report.wellbeingNote,
            ),
          ),

          // 7. Effort, not attainment. Minutes and sessions are things a child
          //    controls; a mark is not, which is why only these are here.
          if (hasStats) ...[
            Gap.xxl,
            const SectionHeader(
              'The last week',
              subtitle: 'Effort, not attainment.',
            ),
            Row(
              children: [
                Expanded(
                  child: StatTile(
                    value: '$minutes',
                    label: 'Minutes studied',
                    icon: Icons.schedule_rounded,
                    color: AppTheme.parent,
                  ),
                ),
                Gap.m,
                Expanded(
                  child: StatTile(
                    value: '$sessions',
                    label: 'Study sessions',
                    icon: Icons.event_available_rounded,
                    color: AppTheme.parent,
                  ),
                ),
                Gap.m,
                Expanded(
                  child: StatTile(
                    value: '$mastered',
                    label: 'Topics mastered',
                    icon: Icons.workspace_premium_rounded,
                    color: AppTheme.good,
                    caption: '30 days',
                  ),
                ),
              ],
            ),
          ],

          // Subject names, and a soft word about each. Never the mastery number —
          // a parent does not need a percentage to know where to sit down and help.
          if (strong.isNotEmpty || weak.isNotEmpty) ...[
            Gap.xl,
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (strong.isNotEmpty)
                    _Subjects(
                      title: 'Solid',
                      subjects: strong,
                      color: AppTheme.good,
                      icon: Icons.check_circle_rounded,
                    ),
                  if (strong.isNotEmpty && weak.isNotEmpty) Gap.l,
                  if (weak.isNotEmpty)
                    _Subjects(
                      title: 'Needs attention',
                      subjects: weak,
                      color: AppTheme.warning,
                      icon: Icons.brightness_1_rounded,
                    ),
                ],
              ),
            ),
          ],

          // 8. The long view.
          _History(studentId: studentId),

          // 9. Ask for a fresh read.
          Gap.xxl,
          _Regenerate(
            period: period,
            periods: periods,
            busy: busy,
            onPeriod: onPeriod,
            onRegenerate: onRegenerate,
            generatedBy: report.generatedBy,
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.child});

  final Child child;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    final subtitle = [
      if (child.gradeLevel != null && child.gradeLevel!.isNotEmpty)
        child.gradeLevel!,
      if (child.school != null && child.school!.isNotEmpty) child.school!,
    ].join(' · ');

    return Row(
      children: [
        ChildAvatar(child.initials, size: 46),
        Gap.l,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(child.name, style: text.titleLarge),
              if (subtitle.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(subtitle, style: text.bodySmall),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _Subjects extends StatelessWidget {
  const _Subjects({
    required this.title,
    required this.subjects,
    required this.color,
    required this.icon,
  });

  final String title;
  final List<Map<String, dynamic>> subjects;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final names = subjects
        .map((s) => '${s['subject'] ?? ''}'.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    if (names.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color),
        ),
        Gap.s,
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final name in names) Pill(name, color: color, icon: icon),
          ],
        ),
      ],
    );
  }
}

/// Confidence and memory over time. The curve behind "+18%".
class _History extends ConsumerWidget {
  const _History({required this.studentId});

  final String studentId;

  List<double> _series(List<Map<String, dynamic>> history, String key) => history
      .map((snapshot) => (snapshot[key] as num?)?.toDouble())
      .whereType<double>()
      .toList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final growth = ref.watch(childGrowthProvider(studentId));
    final history = growth.valueOrNull;

    // Silent on loading and on failure. The report above it is the point; a
    // missing chart is not worth an error message to a parent.
    if (history == null || history.length < 2) return const SizedBox.shrink();

    final sorted = [...history]..sort((a, b) {
        final left = '${a['date'] ?? a['captured_at'] ?? a['created_at'] ?? ''}';
        final right = '${b['date'] ?? b['captured_at'] ?? b['created_at'] ?? ''}';
        return left.compareTo(right);
      });

    final confidence = _series(sorted, 'confidence');
    final memory = _series(sorted, 'memory_retention');

    if (confidence.length < 2 && memory.length < 2) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Gap.xxl,
        const SectionHeader(
          'Over time',
          subtitle: 'The shape of the last few weeks.',
        ),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (confidence.length >= 2) ...[
                Text(
                  metricLabel('confidence'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Gap.s,
                TrendLine(values: confidence, color: AppTheme.parent),
              ],
              if (confidence.length >= 2 && memory.length >= 2) Gap.xl,
              if (memory.length >= 2) ...[
                Text(
                  metricLabel('memory_retention'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Gap.s,
                TrendLine(values: memory, color: AppTheme.good),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _Regenerate extends StatelessWidget {
  const _Regenerate({
    required this.period,
    required this.periods,
    required this.busy,
    required this.onPeriod,
    required this.onRegenerate,
    required this.generatedBy,
  });

  final String period;
  final Map<String, String> periods;
  final bool busy;
  final ValueChanged<String> onPeriod;
  final VoidCallback onRegenerate;
  final String generatedBy;

  @override
  Widget build(BuildContext context) {
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader(
            'Ask for a fresh report',
            subtitle: 'Choose how far back to look.',
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final entry in periods.entries)
                ChoiceChip(
                  label: Text(entry.value),
                  selected: period == entry.key,
                  onSelected: busy ? null : (_) => onPeriod(entry.key),
                  selectedColor: AppTheme.parent.withValues(alpha: 0.14),
                  showCheckmark: false,
                  labelStyle: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: period == entry.key ? AppTheme.parent : AppTheme.inkSoft,
                  ),
                  side: BorderSide(
                    color: period == entry.key
                        ? AppTheme.parent.withValues(alpha: 0.35)
                        : AppTheme.hairline,
                  ),
                ),
            ],
          ),
          Gap.l,
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: busy ? null : onRegenerate,
              icon: busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.auto_awesome_rounded, size: 18),
              label: Text(busy ? 'Writing the report…' : 'Refresh report'),
            ),
          ),
          Gap.m,
          Row(
            children: [
              SourceBadge(generatedBy),
              Gap.s,
              Expanded(
                child: Text(
                  'No marks, no rankings — growth and wellbeing only.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
