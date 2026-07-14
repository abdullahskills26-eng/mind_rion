import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';
import 'teacher_widgets.dart';

/// Set work.
///
/// The instructions field is doing more work than it looks like it is: Gemma
/// reads it when it grades, so it is the difference between "vague answer, 60"
/// and "you have confused mass with weight, here is why". The screen says so.
class AssignmentEditorScreen extends ConsumerStatefulWidget {
  const AssignmentEditorScreen({super.key, required this.classId});

  final String classId;

  @override
  ConsumerState<AssignmentEditorScreen> createState() =>
      _AssignmentEditorScreenState();
}

class _AssignmentEditorScreenState
    extends ConsumerState<AssignmentEditorScreen> {
  final _title = TextEditingController();
  final _instructions = TextEditingController();
  final _points = TextEditingController(text: '100');
  final _form = GlobalKey<FormState>();

  String? _topicId;
  DateTime? _dueAt;

  @override
  void dispose() {
    _title.dispose();
    _instructions.dispose();
    _points.dispose();
    super.dispose();
  }

  Future<void> _pickDue() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _dueAt ?? now.add(const Duration(days: 7)),
      firstDate: now.subtract(const Duration(days: 1)),
      lastDate: now.add(const Duration(days: 730)),
      helpText: 'Due date',
    );
    if (date == null || !mounted) return;

    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(
        _dueAt ?? DateTime(date.year, date.month, date.day, 23, 59),
      ),
      helpText: 'Due time',
    );
    if (!mounted) return;

    setState(() {
      _dueAt = DateTime(
        date.year,
        date.month,
        date.day,
        time?.hour ?? 23,
        time?.minute ?? 59,
      );
    });
  }

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;

    try {
      await ref.read(teacherActionsProvider).createAssignment(
            widget.classId,
            title: _title.text.trim(),
            instructions: _instructions.text.trim(),
            topicId: _topicId,
            dueAt: _dueAt,
            maxPoints: int.tryParse(_points.text.trim()) ?? 100,
          );
      if (!mounted) return;
      context.pop();
      showDone(context, 'Assignment set — students see it now');
    } catch (error) {
      if (!mounted) return;
      showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final topics = ref.watch(teacherTopicsProvider(widget.classId));

    return Scaffold(
      appBar: AppBar(title: const Text('New assignment')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
          children: [
            Reveal(
              index: 0,
              child: TextFormField(
                controller: _title,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Title',
                  hintText: 'e.g. Forces — problem set 2',
                  prefixIcon: Icon(Icons.title_rounded),
                ),
                validator: (v) => (v ?? '').trim().isEmpty
                    ? 'Give the assignment a title'
                    : null,
              ),
            ),
            Gap.l,

            // The one field that decides how good the feedback is.
            Reveal(
              index: 1,
              child: Panel(
                filled: true,
                padding: const EdgeInsets.all(14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.auto_awesome_rounded,
                        size: 17, color: scheme.primary),
                    Gap.m,
                    Expanded(
                      child: Text(
                        'Gemma reads these instructions when it grades. Say what '
                        'a right answer must contain, and the feedback stops '
                        'being generic.',
                        style: t.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Gap.m,
            Reveal(
              index: 2,
              child: TextFormField(
                controller: _instructions,
                minLines: 7,
                maxLines: 18,
                textCapitalization: TextCapitalization.sentences,
                keyboardType: TextInputType.multiline,
                decoration: const InputDecoration(
                  labelText: 'Instructions',
                  alignLabelWithHint: true,
                  hintText:
                      'What must the student do, and what does a full-marks '
                      'answer look like?',
                ),
                validator: (v) => (v ?? '').trim().isEmpty
                    ? 'Without instructions the AI has nothing to grade against'
                    : null,
              ),
            ),
            Gap.l,

            Reveal(
              index: 3,
              child: topics.when(
                loading: () => const Padding(
                  padding: EdgeInsets.symmetric(vertical: 18),
                  child: Loading(),
                ),
                error: (error, _) => Panel(
                  child: Text(
                    'Could not load topics: $error',
                    style: t.textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
                data: (list) => list.isEmpty
                    ? Panel(
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          children: [
                            Icon(Icons.menu_book_outlined,
                                size: 17, color: scheme.onSurfaceVariant),
                            Gap.m,
                            Expanded(
                              child: Text(
                                'No topics in this class yet, so there is nothing '
                                'to link to. You can still set the work.',
                                style: t.textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant),
                              ),
                            ),
                          ],
                        ),
                      )
                    : DropdownButtonFormField<String?>(
                        initialValue: _topicId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Linked topic (optional)',
                          prefixIcon: Icon(Icons.menu_book_outlined),
                        ),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('No topic'),
                          ),
                          for (final topic in list)
                            DropdownMenuItem<String?>(
                              value: topic.id,
                              child: Text(
                                topic.title,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (value) => setState(() => _topicId = value),
                      ),
              ),
            ),
            Gap.l,

            Reveal(
              index: 4,
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: _DueField(dueAt: _dueAt, onPick: _pickDue, onClear: () {
                      setState(() => _dueAt = null);
                    }),
                  ),
                  Gap.m,
                  Expanded(
                    flex: 2,
                    child: TextFormField(
                      controller: _points,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Max points',
                      ),
                      validator: (v) {
                        final n = int.tryParse((v ?? '').trim());
                        if (n == null || n <= 0) return 'Must be > 0';
                        return null;
                      },
                    ),
                  ),
                ],
              ),
            ),
            Gap.xl,

            BusyButton(
              onPressed: _save,
              icon: Icons.send_rounded,
              label: 'Set assignment',
            ),
          ],
        ),
      ),
    );
  }
}

class _DueField extends StatelessWidget {
  const _DueField({
    required this.dueAt,
    required this.onPick,
    required this.onClear,
  });

  final DateTime? dueAt;
  final VoidCallback onPick;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    return InkWell(
      onTap: onPick,
      borderRadius: BorderRadius.circular(14),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: 'Due date (optional)',
          prefixIcon: const Icon(Icons.event_rounded),
          suffixIcon: dueAt == null
              ? null
              : IconButton(
                  onPressed: onClear,
                  icon: const Icon(Icons.close_rounded, size: 18),
                  tooltip: 'Clear',
                ),
        ),
        child: Text(
          dueAt == null ? 'No deadline' : dateTimeFull(dueAt!),
          style: t.textTheme.bodyMedium?.copyWith(
            color: dueAt == null ? scheme.onSurfaceVariant : scheme.onSurface,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}
