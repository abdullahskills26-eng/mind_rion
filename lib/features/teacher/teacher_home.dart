import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../models/models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';
import 'widgets/teacher_kit.dart';

/// The Classes tab.
///
/// A teacher cannot hold two hundred student models in their head, so this page
/// refuses to try. It opens with the ONE thing that changes what they teach
/// tomorrow, then the four numbers that frame it, then their classes — each with
/// the join code, because a class with no students tells you nothing.
class TeacherHome extends ConsumerWidget {
  const TeacherHome({super.key, this.onOpenInsights});

  /// Jumps to the Insights tab. Owned by the shell — the home page only asks.
  final VoidCallback? onOpenInsights;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dashboard = ref.watch(teacherDashboardProvider);
    final user = ref.watch(currentUserProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(user == null ? 'Your classes' : 'Hi, ${user.firstName}'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.invalidate(teacherDashboardProvider),
          ),
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout_rounded),
            onPressed: () => ref.read(authProvider.notifier).signOut(),
          ),
          Gap.s,
        ],
      ),
      floatingActionButton: dashboard.maybeWhen(
        data: (data) => data.isEmpty
            ? null
            : FloatingActionButton.extended(
                onPressed: () => createClassDialog(context, ref),
                backgroundColor: AppTheme.teacher,
                foregroundColor: Colors.white,
                icon: const Icon(Icons.add_rounded),
                label: const Text('New class'),
              ),
        orElse: () => null,
      ),
      body: dashboard.when(
        loading: () => const Loading(message: 'Reading your classes…'),
        error: (error, _) => ErrorState(
          error: error,
          onRetry: () => ref.invalidate(teacherDashboardProvider),
        ),
        data: (data) {
          if (data.isEmpty) {
            return EmptyState(
              icon: Icons.groups_2_outlined,
              title: 'Create your first class',
              message:
                  'Every class gets a join code. Students type that code into their '
                  'Mindrion app to enrol — and from their very first paper this page '
                  'fills up: which concepts the class has not got, the wrong rule they '
                  'share, and who to pull aside.',
              action: ElevatedButton.icon(
                onPressed: () => createClassDialog(context, ref),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Create a class'),
              ),
            );
          }

          final struggling = data.classes
              .fold<int>(0, (sum, item) => sum + item.strugglingCount);
          final misconceptions = data.classes
              .fold<int>(0, (sum, item) => sum + item.activeMisconceptions);

          return RefreshIndicator(
            color: AppTheme.teacher,
            onRefresh: () async => ref.invalidate(teacherDashboardProvider),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 110),
              children: [
                if (data.headline.isNotEmpty) ...[
                  _Headline(
                    headline: data.headline,
                    topGap: data.reteach.isEmpty ? null : data.reteach.first,
                    onOpenInsights: onOpenInsights,
                  ),
                  Gap.xl,
                ],

                // The four numbers that frame everything below them.
                Row(
                  children: [
                    Expanded(
                      child: StatTile(
                        value: '${data.classes.length}',
                        label: 'Classes',
                        icon: Icons.class_outlined,
                        color: AppTheme.teacher,
                      ),
                    ),
                    Gap.m,
                    Expanded(
                      child: StatTile(
                        value: '${data.totalStudents}',
                        label: 'Students',
                        icon: Icons.school_outlined,
                        color: AppTheme.info,
                      ),
                    ),
                  ],
                ),
                Gap.m,
                Row(
                  children: [
                    Expanded(
                      child: StatTile(
                        value: '$struggling',
                        label: 'Students struggling',
                        icon: Icons.trending_down_rounded,
                        color: AppTheme.warning,
                      ),
                    ),
                    Gap.m,
                    Expanded(
                      child: StatTile(
                        value: '$misconceptions',
                        label: 'Active misconceptions',
                        icon: Icons.psychology_alt_outlined,
                        color: AppTheme.critical,
                      ),
                    ),
                  ],
                ),
                Gap.xl,

                SectionHeader(
                  'Your classes',
                  subtitle: 'Tap a class for its concept heatmap',
                  action: TextButton.icon(
                    onPressed: () => createClassDialog(context, ref),
                    icon: const Icon(Icons.add_rounded, size: 17),
                    label: const Text('New'),
                  ),
                ),
                for (final schoolClass in data.classes) ...[
                  _ClassCard(schoolClass),
                  Gap.m,
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

/// The Insights tab: the whole class collapsed into what to do about it.
class TeacherInsights extends ConsumerWidget {
  const TeacherInsights({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dashboard = ref.watch(teacherDashboardProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Insights'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.invalidate(teacherDashboardProvider),
          ),
          Gap.s,
        ],
      ),
      body: dashboard.when(
        loading: () => const Loading(message: 'Looking across your classes…'),
        error: (error, _) => ErrorState(
          error: error,
          onRetry: () => ref.invalidate(teacherDashboardProvider),
        ),
        data: (data) {
          if (data.isEmpty) {
            return const EmptyState(
              icon: Icons.insights_outlined,
              title: 'No classes yet',
              message:
                  'Insights are built from what your students actually get wrong. '
                  'Create a class on the Classes tab, share the join code, and the '
                  'first submitted paper fills this page in.',
            );
          }

          final hasInsight = data.headline.isNotEmpty ||
              data.reteach.isNotEmpty ||
              data.groups.isNotEmpty ||
              data.doingWell.isNotEmpty;

          if (!hasInsight) {
            return const EmptyState(
              icon: Icons.hourglass_empty_rounded,
              title: 'Nothing measured yet',
              message:
                  'Your classes have not been assessed. Open a class and generate a '
                  'paper — once students submit, this page tells you which concepts '
                  'to re-teach, the wrong rule the class shares, and who to group.',
            );
          }

          return RefreshIndicator(
            color: AppTheme.teacher,
            onRefresh: () async => ref.invalidate(teacherDashboardProvider),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
              children: [
                if (data.headline.isNotEmpty) ...[
                  _Headline(headline: data.headline),
                  Gap.xl,
                ],

                // The point of the product: many students, one wrong rule.
                SectionHeader(
                  'Re-teach these',
                  subtitle: data.reteach.isEmpty
                      ? null
                      : 'A shared wrong rule is a teaching gap, not a weak class',
                ),
                if (data.reteach.isEmpty)
                  const QuietNote(
                    'Nothing is failing across the class right now. When a concept '
                    'drops below the line it appears here, with the wrong rule behind it.',
                    icon: Icons.check_circle_outline_rounded,
                  )
                else
                  for (final item in data.reteach) ...[
                    ReteachCard(item),
                    Gap.m,
                  ],
                Gap.l,

                SectionHeader(
                  'Intervention groups',
                  subtitle: data.groups.isEmpty
                      ? null
                      : 'Who to pull aside, and what to do with them',
                ),
                if (data.groups.isEmpty)
                  const QuietNote(
                    'No group needs pulling aside yet. Groups appear once enough '
                    'students share the same gap to be worth teaching together.',
                    icon: Icons.group_outlined,
                  )
                else
                  for (final group in data.groups) ...[
                    InterventionGroupCard(group),
                    Gap.m,
                  ],

                if (data.doingWell.isNotEmpty) ...[
                  Gap.l,
                  const SectionHeader('Doing well'),
                  DoingWellPanel(data.doingWell),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Pieces
// ---------------------------------------------------------------------------

/// The one thing they need to know, given the space that claim deserves — plus
/// the single biggest teaching gap sitting right underneath it.
class _Headline extends StatelessWidget {
  const _Headline({
    required this.headline,
    this.topGap,
    this.onOpenInsights,
  });

  final String headline;
  final Map<String, dynamic>? topGap;
  final VoidCallback? onOpenInsights;

  @override
  Widget build(BuildContext context) {
    final gap = topGap;
    final concept = gap == null ? '' : asText(gap['concept']);
    final why = gap == null ? '' : asText(gap['why_they_are_failing']);

    return Panel(
      tinted: true,
      accent: AppTheme.teacher,
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.bolt_rounded, size: 16, color: AppTheme.teacher),
              const SizedBox(width: 6),
              Text(
                'THE ONE THING TODAY',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppTheme.teacher,
                      fontWeight: FontWeight.w800,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            headline,
            style: Theme.of(context)
                .textTheme
                .headlineSmall
                ?.copyWith(height: 1.32),
          ),
          if (concept.isNotEmpty) ...[
            const SizedBox(height: 18),
            const Divider(color: AppTheme.hairline),
            const SizedBox(height: 14),
            Text(
              'BIGGEST TEACHING GAP',
              style: Theme.of(context).textTheme.labelSmall,
            ),
            const SizedBox(height: 5),
            Text(concept, style: Theme.of(context).textTheme.titleLarge),
            if (why.isNotEmpty) ...[
              Gap.m,
              SharedBeliefBlock(why),
            ],
          ],
          if (onOpenInsights != null) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: onOpenInsights,
                iconAlignment: IconAlignment.end,
                icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                label: const Text('See all insights'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ClassCard extends StatelessWidget {
  const _ClassCard(this.schoolClass);

  final SchoolClass schoolClass;

  @override
  Widget build(BuildContext context) {
    final grade = schoolClass.gradeLevel ?? '';
    final subtitle =
        [schoolClass.subject, grade].where((s) => s.isNotEmpty).join(' · ');

    // A brand-new class has no assessments. A 0% average is not a measurement,
    // so we say so instead of drawing an empty red bar.
    final assessed = schoolClass.studentCount > 0 && schoolClass.averageMastery > 0;

    return Panel(
      onTap: () => context.push('/teacher/classes/${schoolClass.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppTheme.teacher.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Icon(Icons.groups_2_rounded,
                    size: 21, color: AppTheme.teacher),
              ),
              Gap.m,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(schoolClass.name,
                        style: Theme.of(context).textTheme.titleLarge),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(subtitle,
                          style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: AppTheme.inkFaint),
            ],
          ),
          Gap.l,
          if (schoolClass.studentCount == 0)
            Text(
              'No students yet — share the join code below and they enrol themselves.',
              style: Theme.of(context).textTheme.bodyMedium,
            )
          else if (!assessed)
            Text(
              'No assessments yet — the class average appears the moment the first '
              'paper is submitted.',
              style: Theme.of(context).textTheme.bodyMedium,
            )
          else
            Meter(
              label: 'Class average mastery',
              value: schoolClass.averageMastery,
            ),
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
              if (schoolClass.strugglingCount > 0)
                Pill(
                  '${schoolClass.strugglingCount} struggling',
                  icon: Icons.trending_down_rounded,
                  color: AppTheme.critical,
                ),
              if (schoolClass.activeMisconceptions > 0)
                Pill(
                  '${schoolClass.activeMisconceptions} misconception'
                  '${schoolClass.activeMisconceptions == 1 ? '' : 's'}',
                  icon: Icons.psychology_alt_rounded,
                  color: AppTheme.warning,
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

// ---------------------------------------------------------------------------
// Create a class
// ---------------------------------------------------------------------------

Future<void> createClassDialog(BuildContext context, WidgetRef ref) async {
  final created = await showDialog<SchoolClass>(
    context: context,
    builder: (_) => const _CreateClassDialog(),
  );

  if (created == null || !context.mounted) return;

  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          '${created.name} created. Students join with ${created.joinCode}',
        ),
        action: SnackBarAction(
          label: 'Copy code',
          textColor: Colors.white,
          onPressed: () => copyCode(context, created.joinCode),
        ),
      ),
    );
}

class _CreateClassDialog extends ConsumerStatefulWidget {
  const _CreateClassDialog();

  @override
  ConsumerState<_CreateClassDialog> createState() => _CreateClassDialogState();
}

class _CreateClassDialogState extends ConsumerState<_CreateClassDialog> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _subject = TextEditingController();
  final _grade = TextEditingController();

  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _subject.dispose();
    _grade.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final created = await ref.read(teacherActionsProvider).createClass(
            name: _name.text.trim(),
            subject: _subject.text.trim(),
            gradeLevel: _grade.text.trim(),
          );
      if (!mounted) return;
      Navigator.of(context).pop(created);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '$error';
      });
    }
  }

  String? _required(String? value) =>
      (value == null || value.trim().isEmpty) ? 'Required' : null;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppTheme.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      title: const Text('New class'),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Mindrion gives the class a join code. Students type it into their '
                'app to enrol — you do not have to add anyone by hand.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              Gap.l,
              TextFormField(
                controller: _name,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                validator: _required,
                decoration: const InputDecoration(
                  labelText: 'Class name',
                  hintText: 'Year 10 Set 2',
                ),
              ),
              Gap.m,
              TextFormField(
                controller: _subject,
                textCapitalization: TextCapitalization.words,
                validator: _required,
                decoration: const InputDecoration(
                  labelText: 'Subject',
                  hintText: 'Mathematics',
                ),
              ),
              Gap.m,
              TextFormField(
                controller: _grade,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Grade level (optional)',
                  hintText: 'Year 10',
                ),
              ),
              if (_error != null) ...[
                Gap.m,
                Text(
                  _error!,
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: AppTheme.critical),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: Colors.white,
                  ),
                )
              : const Text('Create class'),
        ),
      ],
    );
  }
}
