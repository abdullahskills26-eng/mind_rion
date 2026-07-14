import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../models/models.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';
import 'teacher_widgets.dart';

/// The teacher's first screen: who am I teaching, and what is waiting for me.
class TeacherHome extends ConsumerWidget {
  const TeacherHome({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dash = ref.watch(teacherDashboardProvider);

    Future<void> refresh() async {
      ref.invalidate(teacherDashboardProvider);
      await ref.read(teacherDashboardProvider.future);
    }

    Future<void> newClass() async {
      final created = await showClassForm(context);
      if (created != null && context.mounted) {
        context.push('/teacher/classes/${created.id}');
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mindrion'),
        actions: [
          IconButton(
            onPressed: refresh,
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Refresh',
          ),
          const SizedBox(width: 4),
        ],
      ),
      floatingActionButton: dash.hasValue
          ? FloatingActionButton.extended(
              onPressed: newClass,
              icon: const Icon(Icons.add_rounded),
              label: const Text('New class'),
            )
          : null,
      body: dash.when(
        loading: () => const Loading(message: 'Loading your classes…'),
        error: (error, _) => ErrorView(error: error, onRetry: refresh),
        data: (data) => RefreshIndicator(
          onRefresh: refresh,
          child: data.isEmpty
              ? ListView(
                  children: [
                    SizedBox(
                      height: MediaQuery.sizeOf(context).height * 0.62,
                      child: EmptyState(
                        icon: Icons.school_rounded,
                        title: 'Create your first class',
                        message:
                            'A class is where everything lives: your topics, your '
                            'assignments, and Gemma\'s read of who is struggling '
                            'and why.\n\nEvery class gets a join code. Students '
                            'type that code once and they are in — you never have '
                            'to add anyone by hand.',
                        action: FilledButton.icon(
                          onPressed: newClass,
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('Create a class'),
                        ),
                      ),
                    ),
                  ],
                )
              : _Dashboard(data: data),
        ),
      ),
    );
  }
}

class _Dashboard extends StatelessWidget {
  const _Dashboard({required this.data});

  final TeacherDashboard data;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 96),
      children: [
        Reveal(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Hello, ${data.user.firstName.isEmpty ? 'there' : data.user.firstName}',
                style: t.textTheme.headlineMedium,
              ),
              const SizedBox(height: 4),
              Text(
                data.ungradedCount > 0
                    ? '${data.ungradedCount} submission${data.ungradedCount == 1 ? '' : 's'} came in while you were away.'
                    : 'Everything that has come in is graded.',
                style: t.textTheme.bodyMedium
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        Gap.xl,

        Reveal(
          index: 1,
          child: Row(
            children: [
              Expanded(
                child: StatTile(
                  value: '${data.classes.length}',
                  label: data.classes.length == 1 ? 'Class' : 'Classes',
                  icon: Icons.groups_2_rounded,
                ),
              ),
              Gap.m,
              Expanded(
                child: StatTile(
                  value: '${data.totalStudents}',
                  label: data.totalStudents == 1 ? 'Student' : 'Students',
                  icon: Icons.person_rounded,
                ),
              ),
              Gap.m,
              Expanded(
                child: StatTile(
                  value: '${data.ungradedCount}',
                  label: 'Ungraded',
                  icon: Icons.pending_actions_rounded,
                  color: data.ungradedCount > 0
                      ? scheme.warning
                      : scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        Gap.xl,

        const SectionHeader(
          'Your classes',
          subtitle: 'Tap a class to open topics, assignments and the AI report.',
        ),

        for (final (i, cls) in data.classes.indexed) ...[
          Reveal(
            index: i + 2,
            child: _ClassCard(cls: cls),
          ),
          Gap.m,
        ],
      ],
    );
  }
}

class _ClassCard extends StatelessWidget {
  const _ClassCard({required this.cls});

  final SchoolClass cls;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    return Panel(
      onTap: () => context.push('/teacher/classes/${cls.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(cls.name, style: t.textTheme.titleLarge),
                    const SizedBox(height: 3),
                    Text(
                      cls.gradeLevel?.isNotEmpty == true
                          ? '${cls.subject} • ${cls.gradeLevel}'
                          : cls.subject,
                      style: t.textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
            ],
          ),
          Gap.m,
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              CountChip(
                icon: Icons.person_outline_rounded,
                label:
                    '${cls.studentCount} student${cls.studentCount == 1 ? '' : 's'}',
              ),
              CountChip(
                icon: Icons.menu_book_outlined,
                label: '${cls.topicCount} topic${cls.topicCount == 1 ? '' : 's'}',
              ),
              CountChip(
                icon: Icons.assignment_outlined,
                label:
                    '${cls.assignmentCount} assignment${cls.assignmentCount == 1 ? '' : 's'}',
              ),
            ],
          ),
          Gap.l,
          JoinCode(cls.joinCode),
          if (!cls.hasStudents) ...[
            Gap.s,
            Text(
              'Nobody has joined yet. Give this code to your students.',
              style: t.textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}
