import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../models/models.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';
import 'student_widgets.dart';

/// One assignment: the brief, the study material behind it, the answer box, and
/// — seconds after they hand it in — everything Gemma has to say about it.
///
/// The marking call is synchronous and slow. That wait is explained rather than
/// hidden behind a spinner, and nothing is ever rendered in its place: if the
/// model fails, the student is told it failed. They are never shown invented
/// feedback on their own work.
class AssignmentScreen extends ConsumerStatefulWidget {
  const AssignmentScreen({super.key, required this.assignmentId});

  final String assignmentId;

  @override
  ConsumerState<AssignmentScreen> createState() => _AssignmentScreenState();
}

class _AssignmentScreenState extends ConsumerState<AssignmentScreen> {
  final _answer = TextEditingController();

  bool _grading = false;
  bool _editing = false;
  Object? _error;

  @override
  void dispose() {
    _answer.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _answer.text.trim();
    if (text.isEmpty) {
      showError(context, 'Write your answer before handing it in.');
      return;
    }

    setState(() {
      _grading = true;
      _error = null;
    });

    try {
      await ref.read(studentActionsProvider).submit(widget.assignmentId, text);
      if (!mounted) return;
      setState(() {
        _grading = false;
        _editing = false;
      });
      showDone(context, 'Handed in and marked');
    } catch (error) {
      if (!mounted) return;
      // The answer stays in the box. Losing a student's typed work to a model
      // failure would be its own small disaster.
      setState(() {
        _grading = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(assignmentDetailProvider(widget.assignmentId));

    return Scaffold(
      appBar: AppBar(title: const Text('Assignment')),
      body: _grading
          ? const AIThinking(message: 'Gemma is marking your work…')
          : detail.when(
              loading: () => const Loading(message: 'Loading the assignment…'),
              error: (error, _) => ErrorView(
                error: error,
                onRetry: () =>
                    ref.invalidate(assignmentDetailProvider(widget.assignmentId)),
              ),
              data: _body,
            ),
    );
  }

  Widget _body(Map<String, dynamic> detail) {
    final assignment = Assignment.fromJson(
      Map<String, dynamic>.from(detail['assignment'] as Map? ?? const {}),
    );
    final topic = detail['topic'] is Map
        ? Topic.fromJson(Map<String, dynamic>.from(detail['topic'] as Map))
        : null;
    final submission = detail['submission'] is Map
        ? Submission.fromJson(
            Map<String, dynamic>.from(detail['submission'] as Map))
        : null;

    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final showComposer = submission == null || _editing;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 48),
      children: [
        Reveal(child: _Brief(assignment: assignment)),
        if (topic != null) ...[
          Gap.m,
          Reveal(index: 1, child: _StudyMaterial(topic: topic)),
        ],
        Gap.xl,

        if (_error != null) ...[
          Panel(
            tint: scheme.danger,
            filled: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Your work was not marked',
                    style: t.textTheme.titleMedium),
                Gap.s,
                Text(
                  '$_error',
                  style: t.textTheme.bodyMedium
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
                Gap.s,
                Text(
                  'Your answer is still in the box below — nothing was lost.',
                  style: t.textTheme.bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Gap.m,
        ],

        if (submission != null && submission.failed && !_editing) ...[
          Reveal(index: 2, child: _GradingFailed(
            submission: submission,
            onRetry: () {
              _answer.text = submission.content;
              setState(() => _editing = true);
            },
          )),
          Gap.m,
        ] else if (submission != null && !_editing) ...[
          Reveal(
            index: 2,
            child: _SubmittedView(
              submission: submission,
              onResubmit: () {
                _answer.text = submission.content;
                setState(() => _editing = true);
              },
            ),
          ),
        ],

        if (showComposer)
          Reveal(
            index: 3,
            child: _Composer(
              controller: _answer,
              assignment: assignment,
              isRewrite: submission != null,
              onSubmit: _submit,
              onCancel: submission == null
                  ? null
                  : () => setState(() {
                        _editing = false;
                        _error = null;
                      }),
            ),
          ),
      ],
    );
  }
}

class _Brief extends StatelessWidget {
  const _Brief({required this.assignment});

  final Assignment assignment;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(assignment.title, style: t.textTheme.headlineSmall),
          Gap.m,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (assignment.className.isNotEmpty)
                Pill(assignment.className, icon: Icons.class_outlined),
              Pill(
                dueLabel(assignment),
                icon: Icons.event_rounded,
                color: dueColor(scheme, assignment),
              ),
              Pill('${assignment.maxPoints} points',
                  icon: Icons.star_outline_rounded),
            ],
          ),
          if (assignment.instructions.isNotEmpty) ...[
            Gap.l,
            Divider(color: scheme.outlineVariant),
            Gap.m,
            Text(
              assignment.instructions,
              style: t.textTheme.bodyLarge?.copyWith(height: 1.6),
            ),
          ],
        ],
      ),
    );
  }
}

class _StudyMaterial extends StatefulWidget {
  const _StudyMaterial({required this.topic});

  final Topic topic;

  @override
  State<_StudyMaterial> createState() => _StudyMaterialState();
}

class _StudyMaterialState extends State<_StudyMaterial> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    return Panel(
      onTap: () => setState(() => _open = !_open),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.menu_book_rounded, size: 19, color: scheme.primary),
              Gap.m,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Study material', style: t.textTheme.titleMedium),
                    const SizedBox(height: 2),
                    Text(
                      widget.topic.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Icon(
                _open
                    ? Icons.keyboard_arrow_up_rounded
                    : Icons.keyboard_arrow_down_rounded,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
          if (_open && widget.topic.content.isNotEmpty) ...[
            Gap.m,
            Divider(color: scheme.outlineVariant),
            Gap.m,
            SelectableText(
              widget.topic.content,
              style: t.textTheme.bodyMedium?.copyWith(height: 1.65),
            ),
          ],
          if (_open && widget.topic.content.isEmpty) ...[
            Gap.m,
            Text(
              'Your teacher linked this topic but wrote no notes on it.',
              style: t.textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.assignment,
    required this.isRewrite,
    required this.onSubmit,
    this.onCancel,
  });

  final TextEditingController controller;
  final Assignment assignment;
  final bool isRewrite;
  final Future<void> Function() onSubmit;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          isRewrite ? 'Rewrite your answer' : 'Your answer',
          subtitle: isRewrite
              ? 'Handing in again replaces your last attempt and its feedback.'
              : 'Gemma marks this the moment you hand it in.',
        ),
        TextField(
          controller: controller,
          minLines: 8,
          maxLines: 20,
          textCapitalization: TextCapitalization.sentences,
          keyboardType: TextInputType.multiline,
          decoration: const InputDecoration(
            hintText: 'Write your answer here…',
            alignLabelWithHint: true,
          ),
        ),
        Gap.m,
        Row(
          children: [
            Icon(Icons.info_outline_rounded,
                size: 15, color: scheme.onSurfaceVariant),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                'Marking takes a few seconds — Gemma reads the whole answer.',
                style: t.textTheme.bodySmall
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
        Gap.l,
        BusyButton(
          onPressed: onSubmit,
          label: isRewrite ? 'Hand in again' : 'Hand in',
          icon: Icons.send_rounded,
        ),
        if (onCancel != null) ...[
          Gap.s,
          TextButton(onPressed: onCancel, child: const Text('Cancel')),
        ],
      ],
    );
  }
}

class _SubmittedView extends StatelessWidget {
  const _SubmittedView({required this.submission, required this.onResubmit});

  final Submission submission;
  final VoidCallback onResubmit;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final feedback = submission.feedback;
    final at = submission.submittedAt;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          'Gemma\'s marking',
          subtitle:
              at == null ? 'Handed in' : 'Handed in ${formatDateTime(at)}',
          action: const AIBadge(),
        ),
        if (feedback == null)
          Panel(
            child: Row(
              children: [
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2.4),
                ),
                Gap.m,
                Expanded(
                  child: Text(
                    'Handed in. Gemma has not finished marking this one — pull '
                    'to refresh in a moment.',
                    style: t.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          )
        else
          FeedbackView(feedback: feedback, score: submission.aiScore),
        Gap.xl,
        _YourAnswer(content: submission.content),
        Gap.l,
        OutlinedButton.icon(
          onPressed: onResubmit,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(double.infinity, 52),
            foregroundColor: scheme.primary,
          ),
          icon: const Icon(Icons.edit_rounded, size: 18),
          label: const Text('Rewrite and hand in again'),
        ),
      ],
    );
  }
}

class _YourAnswer extends StatelessWidget {
  const _YourAnswer({required this.content});

  final String content;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);

    return Panel(
      child: LabelledSection(
        title: 'What you handed in',
        icon: Icons.description_outlined,
        child: SelectableText(
          content,
          style: t.textTheme.bodyMedium?.copyWith(height: 1.6),
        ),
      ),
    );
  }
}

/// Gemma failed on this submission. The work is safe; the marking is not there.
/// Saying so is the only honest option — a fabricated score would be worse than
/// no score.
class _GradingFailed extends StatelessWidget {
  const _GradingFailed({required this.submission, required this.onRetry});

  final Submission submission;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Panel(
          filled: true,
          tint: scheme.danger,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.error_outline_rounded, color: scheme.danger),
                  Gap.m,
                  Expanded(
                    child: Text('Marking failed',
                        style: t.textTheme.titleLarge),
                  ),
                ],
              ),
              Gap.m,
              Text(
                'Your work was handed in and saved, but Gemma could not finish '
                'marking it. There is no score and no feedback for this attempt '
                '— rather than show you something made up, we are telling you '
                'straight.',
                style: t.textTheme.bodyMedium
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
              Gap.l,
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: scheme.danger),
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Hand in again'),
              ),
            ],
          ),
        ),
        Gap.m,
        _YourAnswer(content: submission.content),
      ],
    );
  }
}
