import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../models/models.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';
import 'teacher_widgets.dart';

/// One class, in three parts: what you taught (Topics), what you asked for
/// (Assignments), and who is in the room (Students).
///
/// The join code and the AI report sit above the tabs, because they are the two
/// things a teacher comes back to this screen for.
class ClassDetailScreen extends ConsumerWidget {
  const ClassDetailScreen({super.key, required this.classId});

  final String classId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cls = ref.watch(teacherClassProvider(classId));

    Future<void> refresh() async {
      ref
        ..invalidate(teacherClassProvider(classId))
        ..invalidate(teacherTopicsProvider(classId))
        ..invalidate(teacherAssignmentsProvider(classId))
        ..invalidate(classStudentsProvider(classId));
      await ref.read(teacherClassProvider(classId).future);
    }

    return cls.when(
      loading: () => const Scaffold(
        body: SafeArea(child: Loading(message: 'Opening the class…')),
      ),
      error: (error, _) => Scaffold(
        appBar: AppBar(),
        body: ErrorView(error: error, onRetry: refresh),
      ),
      data: (data) => _ClassView(cls: data, onRefresh: refresh),
    );
  }
}

class _ClassView extends ConsumerWidget {
  const _ClassView({required this.cls, required this.onRefresh});

  final SchoolClass cls;
  final Future<void> Function() onRefresh;

  Future<void> _edit(BuildContext context) async {
    await showClassForm(context, existing: cls);
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final ok = await confirm(
      context,
      title: 'Delete ${cls.name}?',
      message: 'The topics, assignments and every submission in this class go '
          'with it. This cannot be undone.',
      confirmLabel: 'Delete class',
      danger: true,
    );
    if (!ok || !context.mounted) return;

    try {
      await ref.read(teacherActionsProvider).deleteClass(cls.id);
      if (!context.mounted) return;
      context.go('/teacher');
      showDone(context, 'Class deleted');
    } catch (error) {
      if (!context.mounted) return;
      showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Text(cls.name),
          actions: [
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert_rounded),
              onSelected: (value) {
                if (value == 'edit') _edit(context);
                if (value == 'delete') _delete(context, ref);
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'edit',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.edit_outlined),
                    title: Text('Edit class'),
                  ),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.delete_outline_rounded,
                        color: scheme.error),
                    title: Text('Delete class',
                        style: TextStyle(color: scheme.error)),
                  ),
                ),
              ],
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Reveal(
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            cls.gradeLevel?.isNotEmpty == true
                                ? '${cls.subject} • ${cls.gradeLevel}'
                                : cls.subject,
                            style: t.textTheme.bodyMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        CountChip(
                          icon: Icons.person_outline_rounded,
                          label:
                              '${cls.studentCount} student${cls.studentCount == 1 ? '' : 's'}',
                        ),
                      ],
                    ),
                  ),
                  Gap.m,
                  Reveal(index: 1, child: JoinCode(cls.joinCode)),
                  Gap.m,
                  Reveal(index: 2, child: _ReportCard(cls: cls)),
                ],
              ),
            ),
            TabBar(
              tabs: [
                Tab(text: 'Topics (${cls.topicCount})'),
                Tab(text: 'Work (${cls.assignmentCount})'),
                Tab(text: 'Students (${cls.studentCount})'),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _TopicsTab(classId: cls.id),
                  _AssignmentsTab(classId: cls.id),
                  _StudentsTab(cls: cls),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// The AI report entry point — the reason a teacher opens this app on a Sunday
// ---------------------------------------------------------------------------

class _ReportCard extends StatelessWidget {
  const _ReportCard({required this.cls});

  final SchoolClass cls;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final ready = cls.hasSubmissions;

    return Panel(
      filled: ready,
      onTap: ready ? () => context.push('/teacher/classes/${cls.id}/report') : null,
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: ready
                  ? scheme.primary.withValues(alpha: 0.16)
                  : scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(
              Icons.auto_awesome_rounded,
              size: 21,
              color: ready ? scheme.primary : scheme.onSurfaceVariant,
            ),
          ),
          Gap.l,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        'AI class report',
                        style: t.textTheme.titleMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    const AIBadge(compact: true),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  ready
                      ? 'Gemma reads all ${cls.submissionCount} submission${cls.submissionCount == 1 ? '' : 's'} and tells you who is weak, in what, and why.'
                      : 'Locked until students submit work — Gemma has nothing to read yet.',
                  style: t.textTheme.bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          if (ready) ...[
            Gap.s,
            Icon(Icons.chevron_right_rounded, color: scheme.primary),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Topics
// ---------------------------------------------------------------------------

class _TopicsTab extends ConsumerWidget {
  const _TopicsTab({required this.classId});

  final String classId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final topics = ref.watch(teacherTopicsProvider(classId));
    final t = Theme.of(context);

    Future<void> refresh() async {
      ref.invalidate(teacherTopicsProvider(classId));
      await ref.read(teacherTopicsProvider(classId).future);
    }

    void newTopic() => context.push('/teacher/classes/$classId/topics/new');

    return topics.when(
      loading: () => const Loading(),
      error: (error, _) => ErrorView(error: error, onRetry: refresh),
      data: (list) => RefreshIndicator(
        onRefresh: refresh,
        child: list.isEmpty
            ? ListView(
                children: [
                  EmptyState(
                    icon: Icons.menu_book_rounded,
                    title: 'No topics yet',
                    message:
                        'A topic is the material itself — your lecture notes, the '
                        'explanation, the worked examples. Students read it, and '
                        'you can point an assignment at it.',
                    action: FilledButton.icon(
                      onPressed: newTopic,
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Add a topic'),
                    ),
                  ),
                ],
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: newTopic,
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('New topic'),
                    ),
                  ),
                  Gap.l,
                  for (final (i, topic) in list.indexed) ...[
                    Reveal(
                      index: i,
                      child: Panel(
                        onTap: () => context
                            .push('/teacher/classes/$classId/topics/${topic.id}'),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(topic.title,
                                      style: t.textTheme.titleMedium),
                                ),
                                Icon(Icons.edit_outlined,
                                    size: 17,
                                    color: t.colorScheme.onSurfaceVariant),
                              ],
                            ),
                            if (topic.content.trim().isNotEmpty) ...[
                              Gap.s,
                              Text(
                                topic.content.trim(),
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: t.textTheme.bodySmall?.copyWith(
                                    color: t.colorScheme.onSurfaceVariant),
                              ),
                            ] else ...[
                              Gap.s,
                              Text(
                                'No material written yet — students see an empty topic.',
                                style: t.textTheme.bodySmall
                                    ?.copyWith(color: t.colorScheme.warning),
                              ),
                            ],
                            if (topic.resourceUrl?.isNotEmpty == true) ...[
                              Gap.s,
                              Row(
                                children: [
                                  Icon(Icons.link_rounded,
                                      size: 14,
                                      color: t.colorScheme.onSurfaceVariant),
                                  const SizedBox(width: 5),
                                  Expanded(
                                    child: Text(
                                      topic.resourceUrl!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: t.textTheme.bodySmall?.copyWith(
                                          color: t.colorScheme.primary),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    Gap.m,
                  ],
                ],
              ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Assignments
// ---------------------------------------------------------------------------

class _AssignmentsTab extends ConsumerWidget {
  const _AssignmentsTab({required this.classId});

  final String classId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final assignments = ref.watch(teacherAssignmentsProvider(classId));
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    Future<void> refresh() async {
      ref.invalidate(teacherAssignmentsProvider(classId));
      await ref.read(teacherAssignmentsProvider(classId).future);
    }

    void newAssignment() =>
        context.push('/teacher/classes/$classId/assignments/new');

    Future<void> remove(Assignment a) async {
      final ok = await confirm(
        context,
        title: 'Delete "${a.title}"?',
        message: 'Every submission and every piece of feedback on it is deleted '
            'too. This cannot be undone.',
        confirmLabel: 'Delete',
        danger: true,
      );
      if (!ok || !context.mounted) return;
      try {
        await ref
            .read(teacherActionsProvider)
            .deleteAssignment(a.id, classId);
        if (!context.mounted) return;
        showDone(context, 'Assignment deleted');
      } catch (error) {
        if (!context.mounted) return;
        showError(context, error);
      }
    }

    return assignments.when(
      loading: () => const Loading(),
      error: (error, _) => ErrorView(error: error, onRetry: refresh),
      data: (list) => RefreshIndicator(
        onRefresh: refresh,
        child: list.isEmpty
            ? ListView(
                children: [
                  EmptyState(
                    icon: Icons.assignment_rounded,
                    title: 'No assignments yet',
                    message:
                        'Set work, and Gemma grades every answer the moment it '
                        'arrives — a score, the misconception behind each '
                        'mistake, and what the student should do next.',
                    action: FilledButton.icon(
                      onPressed: newAssignment,
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Create an assignment'),
                    ),
                  ),
                ],
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: newAssignment,
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('New assignment'),
                    ),
                  ),
                  Gap.l,
                  for (final (i, a) in list.indexed) ...[
                    Reveal(
                      index: i,
                      child: Panel(
                        onTap: () => context
                            .push('/teacher/assignments/${a.id}/submissions'),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Text(a.title,
                                      style: t.textTheme.titleMedium),
                                ),
                                IconButton(
                                  onPressed: () => remove(a),
                                  icon: const Icon(Icons.delete_outline_rounded),
                                  iconSize: 18,
                                  visualDensity: VisualDensity.compact,
                                  color: scheme.onSurfaceVariant,
                                  tooltip: 'Delete assignment',
                                ),
                              ],
                            ),
                            if (a.instructions.trim().isNotEmpty) ...[
                              Text(
                                a.instructions.trim(),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: t.textTheme.bodySmall
                                    ?.copyWith(color: scheme.onSurfaceVariant),
                              ),
                              Gap.m,
                            ],
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                Pill(
                                  dueLabel(a.dueAt),
                                  icon: Icons.event_rounded,
                                  color: isOverdue(a.dueAt)
                                      ? scheme.onSurfaceVariant
                                      : scheme.primary,
                                ),
                                Pill(
                                  a.submissionCount == 0
                                      ? 'No submissions'
                                      : '${a.submissionCount} submission${a.submissionCount == 1 ? '' : 's'}',
                                  icon: Icons.inbox_rounded,
                                  color: a.submissionCount == 0
                                      ? scheme.onSurfaceVariant
                                      : scheme.success,
                                ),
                                Pill('${a.maxPoints} pts'),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    Gap.m,
                  ],
                ],
              ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Students
// ---------------------------------------------------------------------------

class _StudentsTab extends ConsumerWidget {
  const _StudentsTab({required this.cls});

  final SchoolClass cls;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final students = ref.watch(classStudentsProvider(cls.id));
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    Future<void> refresh() async {
      ref.invalidate(classStudentsProvider(cls.id));
      await ref.read(classStudentsProvider(cls.id).future);
    }

    return students.when(
      loading: () => const Loading(),
      error: (error, _) => ErrorView(error: error, onRetry: refresh),
      data: (list) => RefreshIndicator(
        onRefresh: refresh,
        child: list.isEmpty
            ? ListView(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                children: [
                  EmptyState(
                    icon: Icons.person_add_alt_1_rounded,
                    title: 'Nobody has joined yet',
                    message:
                        'Students enrol themselves. Give them the code below — '
                        'they enter it once in Mindrion and they appear here.',
                    action: JoinCode(cls.joinCode),
                  ),
                ],
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
                children: [
                  for (final (i, s) in list.indexed) ...[
                    Reveal(
                      index: i,
                      child: Panel(
                        onTap: () => _showStudent(context, s),
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          children: [
                            InitialsAvatar(s.initials),
                            Gap.l,
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(s.name, style: t.textTheme.titleMedium),
                                  const SizedBox(height: 2),
                                  Text(
                                    s.submissionCount == 0
                                        ? 'No submissions yet'
                                        : '${s.submissionCount} submission${s.submissionCount == 1 ? '' : 's'}',
                                    style: t.textTheme.bodySmall
                                        ?.copyWith(color: scheme.onSurfaceVariant),
                                  ),
                                ],
                              ),
                            ),
                            if (s.averageScore != null)
                              ScoreBadge(s.averageScore!, size: 46, label: 'AVG')
                            else
                              Pill('—', color: scheme.onSurfaceVariant),
                          ],
                        ),
                      ),
                    ),
                    Gap.m,
                  ],
                ],
              ),
      ),
    );
  }
}

/// A student, as their teacher sees them. Pulled live from the server — nothing
/// here is cached or guessed.
void _showStudent(BuildContext context, ClassMember member) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.92,
      builder: (context, controller) =>
          _StudentSheet(member: member, controller: controller),
    ),
  );
}

class _StudentSheet extends ConsumerWidget {
  const _StudentSheet({required this.member, required this.controller});

  final ClassMember member;
  final ScrollController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final detail = ref.watch(teacherStudentProvider(member.id));

    return ListView(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
      children: [
        Row(
          children: [
            InitialsAvatar(member.initials, size: 52),
            Gap.l,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(member.name, style: t.textTheme.titleLarge),
                  if (member.email.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      member.email,
                      style: t.textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        Gap.xl,
        detail.when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: Loading(),
          ),
          error: (error, _) => ErrorView(
            error: error,
            onRetry: () => ref.invalidate(teacherStudentProvider(member.id)),
          ),
          data: (json) => _StudentBody(json: json),
        ),
      ],
    );
  }
}

class _StudentBody extends StatelessWidget {
  const _StudentBody({required this.json});

  final Map<String, dynamic> json;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    final total = (json['assignments_total'] as num?)?.toInt() ?? 0;
    final submitted = (json['submitted_count'] as num?)?.toInt() ?? 0;
    final average = (json['average_score'] as num?)?.toDouble() ?? 0;

    final recent = (json['recent_submissions'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => Submission.fromJson(Map<String, dynamic>.from(e)))
        .toList();

    if (submitted == 0) {
      return EmptyState(
        icon: Icons.inbox_rounded,
        title: 'Nothing handed in yet',
        message:
            'Once they submit, Gemma grades it and everything it learns about '
            'this student shows up here and in the class report.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: StatTile(
                value: '$submitted/$total',
                label: 'Submitted',
                icon: Icons.task_alt_rounded,
              ),
            ),
            Gap.m,
            Expanded(
              child: StatTile(
                value: average.round().toString(),
                label: 'Average score',
                icon: Icons.insights_rounded,
                color: scheme.forScore(average),
              ),
            ),
          ],
        ),
        if (recent.isNotEmpty) ...[
          Gap.xl,
          const SectionHeader('Recent work'),
          for (final s in recent)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Panel(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            s.assignmentTitle.isEmpty
                                ? 'Submission'
                                : s.assignmentTitle,
                            style: t.textTheme.titleMedium,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (s.submittedAt != null) ...[
                            const SizedBox(height: 2),
                            Text(
                              dateFull(s.submittedAt!),
                              style: t.textTheme.bodySmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ],
                      ),
                    ),
                    Gap.m,
                    if (s.aiScore != null)
                      ScoreBadge(s.aiScore!, size: 42)
                    else
                      Pill(
                        s.failed ? 'Grading failed' : 'Pending',
                        color: s.failed ? scheme.danger : scheme.warning,
                      ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }
}
