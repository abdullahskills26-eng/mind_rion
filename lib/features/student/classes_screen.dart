import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../models/models.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';
import 'student_widgets.dart';

/// The classes tab — every class this student has joined, and the way into the
/// teacher's topics for each one.
class ClassesScreen extends ConsumerWidget {
  const ClassesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final classes = ref.watch(studentClassesProvider);

    Future<void> join() async {
      final joined = await showJoinClassDialog(context);
      if (joined != null && context.mounted) {
        showDone(context, 'Joined ${joined.name}');
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Classes'),
        actions: const [ProfileAction()],
      ),
      body: classes.when(
        loading: () => const Loading(message: 'Loading your classes…'),
        error: (error, _) => ErrorView(
          error: error,
          onRetry: () => ref.invalidate(studentClassesProvider),
        ),
        data: (data) {
          if (data.isEmpty) {
            return const SingleChildScrollView(
              physics: AlwaysScrollableScrollPhysics(),
              child: JoinClassPanel(),
            );
          }

          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(studentClassesProvider),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
              children: [
                for (var i = 0; i < data.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Reveal(
                      index: i,
                      child: _ClassCard(schoolClass: data[i]),
                    ),
                  ),
                Gap.s,
                OutlinedButton.icon(
                  onPressed: join,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Join another class'),
                ),
              ],
            ),
          );
        },
      ),
      floatingActionButton: classes.valueOrNull?.isNotEmpty == true
          ? null
          : FloatingActionButton.extended(
              onPressed: join,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Join a class'),
            ),
    );
  }
}

class _ClassCard extends ConsumerWidget {
  const _ClassCard({required this.schoolClass});

  final StudentClass schoolClass;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    return Panel(
      onTap: () =>
          context.push('/student/classes/${schoolClass.id}/topics'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(Icons.menu_book_rounded,
                    size: 22, color: scheme.onPrimaryContainer),
              ),
              Gap.m,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(schoolClass.name, style: t.textTheme.titleLarge),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if (schoolClass.subject.isNotEmpty)
                          Pill(schoolClass.subject, color: scheme.primary),
                        if (schoolClass.teacherName.isNotEmpty)
                          Pill(schoolClass.teacherName,
                              icon: Icons.person_outline_rounded),
                      ],
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'Class options',
                icon: Icon(Icons.more_vert_rounded,
                    color: scheme.onSurfaceVariant),
                onSelected: (value) {
                  if (value == 'leave') _confirmLeave(context, ref);
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'leave',
                    child: Row(
                      children: [
                        Icon(Icons.logout_rounded,
                            size: 18, color: scheme.danger),
                        const SizedBox(width: 10),
                        Text('Leave class',
                            style: TextStyle(color: scheme.danger)),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          if (schoolClass.description?.isNotEmpty == true) ...[
            Gap.m,
            Text(
              schoolClass.description!,
              style: t.textTheme.bodyMedium
                  ?.copyWith(color: scheme.onSurfaceVariant),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          Gap.m,
          Row(
            children: [
              Icon(Icons.article_outlined,
                  size: 15, color: scheme.onSurfaceVariant),
              const SizedBox(width: 6),
              Text(
                'Open topics',
                style: t.textTheme.bodySmall?.copyWith(color: scheme.primary),
              ),
              const Spacer(),
              Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _confirmLeave(BuildContext context, WidgetRef ref) async {
    final scheme = Theme.of(context).colorScheme;

    final leave = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Leave ${schoolClass.name}?'),
        content: const Text(
          'You will stop seeing this class\'s topics and assignments. Your '
          'teacher can give you the join code again if you change your mind.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Stay'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: scheme.danger),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Leave'),
          ),
        ],
      ),
    );

    if (leave != true || !context.mounted) return;

    try {
      await ref.read(studentActionsProvider).leaveClass(schoolClass.id);
      if (context.mounted) showDone(context, 'Left ${schoolClass.name}');
    } catch (error) {
      if (context.mounted) showError(context, error);
    }
  }
}

// ---------------------------------------------------------------------------
// One class's topics
// ---------------------------------------------------------------------------

/// The teacher's lecture notes for one class, in the order they set.
class ClassTopicsScreen extends ConsumerWidget {
  const ClassTopicsScreen({super.key, required this.classId});

  final String classId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final topics = ref.watch(classTopicsProvider(classId));
    final known = (ref.watch(studentClassesProvider).valueOrNull ?? const [])
        .where((c) => c.id == classId)
        .toList();
    final title = known.isEmpty ? 'Topics' : known.first.name;

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: topics.when(
        loading: () => const Loading(message: 'Loading topics…'),
        error: (error, _) => ErrorView(
          error: error,
          onRetry: () => ref.invalidate(classTopicsProvider(classId)),
        ),
        data: (data) {
          if (data.isEmpty) {
            return const EmptyState(
              icon: Icons.article_outlined,
              title: 'No topics yet',
              message:
                  'Your teacher has not published any lecture notes for this '
                  'class. They appear here as soon as they do.',
            );
          }

          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(classTopicsProvider(classId)),
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
              itemCount: data.length,
              separatorBuilder: (_, __) => Gap.m,
              itemBuilder: (context, i) {
                final topic = data[i];
                return Reveal(
                  index: i,
                  child: _TopicTile(topic: topic, index: i, classId: classId),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _TopicTile extends StatelessWidget {
  const _TopicTile({
    required this.topic,
    required this.index,
    required this.classId,
  });

  final Topic topic;
  final int index;
  final String classId;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    return Panel(
      onTap: () => context.push(
        '/student/topics/${topic.id}?classId=$classId',
        extra: topic,
      ),
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Text(
              '${index + 1}',
              style: t.textTheme.titleMedium?.copyWith(color: scheme.primary),
            ),
          ),
          Gap.m,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(topic.title,
                    style: t.textTheme.titleMedium,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis),
                if (topic.content.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    topic.content.replaceAll(RegExp(r'\s+'), ' ').trim(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
        ],
      ),
    );
  }
}
