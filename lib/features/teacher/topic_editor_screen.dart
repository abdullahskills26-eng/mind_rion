import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../models/models.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';
import 'teacher_widgets.dart';

/// Write, or rewrite, the material for one topic.
///
/// There is no single-topic endpoint, so an edit loads the class's topics and
/// finds this one. A topic that has since been deleted is an honest empty state,
/// not a crash.
class TopicEditorScreen extends ConsumerWidget {
  const TopicEditorScreen({super.key, required this.classId, this.topicId});

  final String classId;
  final String? topicId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (topicId == null) {
      return _TopicForm(classId: classId);
    }

    final topics = ref.watch(teacherTopicsProvider(classId));

    return topics.when(
      loading: () => const Scaffold(
        body: SafeArea(child: Loading(message: 'Loading the topic…')),
      ),
      error: (error, _) => Scaffold(
        appBar: AppBar(),
        body: ErrorView(
          error: error,
          onRetry: () => ref.invalidate(teacherTopicsProvider(classId)),
        ),
      ),
      data: (list) {
        final matches = list.where((t) => t.id == topicId).toList();
        final topic = matches.isEmpty ? null : matches.first;
        if (topic == null) {
          return Scaffold(
            appBar: AppBar(),
            body: EmptyState(
              icon: Icons.search_off_rounded,
              title: 'Topic not found',
              message: 'It may have been deleted from another device.',
              action: OutlinedButton(
                onPressed: () => context.pop(),
                child: const Text('Back to the class'),
              ),
            ),
          );
        }
        return _TopicForm(
          key: ValueKey(topic.id),
          classId: classId,
          topic: topic,
        );
      },
    );
  }
}

class _TopicForm extends ConsumerStatefulWidget {
  const _TopicForm({super.key, required this.classId, this.topic});

  final String classId;
  final Topic? topic;

  @override
  ConsumerState<_TopicForm> createState() => _TopicFormState();
}

class _TopicFormState extends ConsumerState<_TopicForm> {
  late final _title = TextEditingController(text: widget.topic?.title ?? '');
  late final _content = TextEditingController(text: widget.topic?.content ?? '');
  late final _resource =
      TextEditingController(text: widget.topic?.resourceUrl ?? '');

  final _form = GlobalKey<FormState>();

  bool get _isEdit => widget.topic != null;

  @override
  void dispose() {
    _title.dispose();
    _content.dispose();
    _resource.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final actions = ref.read(teacherActionsProvider);

    try {
      if (_isEdit) {
        await actions.updateTopic(
          widget.topic!.id,
          widget.classId,
          title: _title.text.trim(),
          content: _content.text.trim(),
          resourceUrl: _resource.text.trim(),
        );
      } else {
        await actions.createTopic(
          widget.classId,
          title: _title.text.trim(),
          content: _content.text.trim(),
          resourceUrl: _resource.text.trim(),
        );
      }

      if (!mounted) return;
      context.pop();
      showDone(context, _isEdit ? 'Topic saved' : 'Topic added');
    } catch (error) {
      if (!mounted) return;
      showError(context, error);
    }
  }

  Future<void> _delete() async {
    final ok = await confirm(
      context,
      title: 'Delete "${widget.topic!.title}"?',
      message: 'Students lose access to this material. Assignments that point '
          'at it stay, but lose their context.',
      confirmLabel: 'Delete topic',
      danger: true,
    );
    if (!ok || !mounted) return;

    try {
      await ref
          .read(teacherActionsProvider)
          .deleteTopic(widget.topic!.id, widget.classId);
      if (!mounted) return;
      context.pop();
      showDone(context, 'Topic deleted');
    } catch (error) {
      if (!mounted) return;
      showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? 'Edit topic' : 'New topic'),
        actions: [
          if (_isEdit)
            IconButton(
              onPressed: _delete,
              icon: const Icon(Icons.delete_outline_rounded),
              color: scheme.error,
              tooltip: 'Delete topic',
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
          children: [
            Reveal(
              child: Text(
                'This is the material students read — your notes, the '
                'explanation, the worked examples. Gemma reads it too when it '
                'grades work linked to this topic.',
                style: t.textTheme.bodyMedium
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
            Gap.xl,
            Reveal(
              index: 1,
              child: TextFormField(
                controller: _title,
                autofocus: !_isEdit,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Title',
                  hintText: 'e.g. Newton\'s Second Law',
                  prefixIcon: Icon(Icons.title_rounded),
                ),
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Give the topic a title' : null,
              ),
            ),
            Gap.l,
            Reveal(
              index: 2,
              child: TextFormField(
                controller: _content,
                minLines: 10,
                maxLines: 24,
                textCapitalization: TextCapitalization.sentences,
                keyboardType: TextInputType.multiline,
                decoration: const InputDecoration(
                  labelText: 'Study material',
                  alignLabelWithHint: true,
                  hintText:
                      'Write the lecture notes here. The more complete this is, '
                      'the better the AI understands what you actually taught.',
                ),
              ),
            ),
            Gap.l,
            Reveal(
              index: 3,
              child: TextFormField(
                controller: _resource,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Resource link (optional)',
                  hintText: 'https://…',
                  prefixIcon: Icon(Icons.link_rounded),
                ),
              ),
            ),
            Gap.xl,
            BusyButton(
              onPressed: _save,
              icon: Icons.check_rounded,
              label: _isEdit ? 'Save changes' : 'Add topic',
            ),
          ],
        ),
      ),
    );
  }
}
