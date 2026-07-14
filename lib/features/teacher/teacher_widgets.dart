import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../models/models.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';

/// Teacher-only shared pieces.
///
/// Everything here takes its colour from `Theme.of(context).colorScheme`, so the
/// teacher product is dark-mode correct without a single brightness check.

// ---------------------------------------------------------------------------
// Formatting
// ---------------------------------------------------------------------------

String dateShort(DateTime d) => DateFormat('d MMM').format(d);
String dateFull(DateTime d) => DateFormat('d MMM y').format(d);
String dateTimeFull(DateTime d) => DateFormat('d MMM y • HH:mm').format(d);

/// "Due 12 Mar", "Due today", "Overdue by 3 days", or null when there is no
/// deadline. A teacher reads the deadline as a state, not as a date string.
String dueLabel(DateTime? due) {
  if (due == null) return 'No deadline';
  final days = due.difference(DateTime.now()).inHours ~/ 24;
  if (days < -1) return 'Closed ${-days} days ago';
  if (days < 0) return 'Closed yesterday';
  if (days == 0) return 'Due today';
  if (days == 1) return 'Due tomorrow';
  if (days < 8) return 'Due in $days days';
  return 'Due ${dateShort(due)}';
}

bool isOverdue(DateTime? due) => due != null && due.isBefore(DateTime.now());

// ---------------------------------------------------------------------------
// Join code — the single thing a class is useless without
// ---------------------------------------------------------------------------

/// The code students type to enrol. Shown loudly, and always one tap from the
/// clipboard: a class with no students is the most common failure of a teaching
/// app, and it is almost always because nobody could find the code.
class JoinCode extends StatelessWidget {
  const JoinCode(this.code, {super.key, this.compact = false});

  final String code;
  final bool compact;

  Future<void> _copy(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (!context.mounted) return;
    showDone(context, 'Join code $code copied');
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    if (compact) {
      return Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _copy(context),
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(10),
              border:
                  Border.all(color: scheme.primary.withValues(alpha: 0.28)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  code,
                  style: t.textTheme.labelLarge?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.6,
                  ),
                ),
                const SizedBox(width: 6),
                Icon(Icons.copy_rounded, size: 14, color: scheme.primary),
              ],
            ),
          ),
        ),
      );
    }

    return Panel(
      filled: true,
      padding: const EdgeInsets.fromLTRB(18, 14, 12, 14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'JOIN CODE',
                  style: t.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  code.isEmpty ? '—' : code,
                  style: t.textTheme.headlineSmall?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 3,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Students enter this to join the class',
                  style: t.textTheme.bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          IconButton.filledTonal(
            onPressed: code.isEmpty ? null : () => _copy(context),
            icon: const Icon(Icons.copy_rounded, size: 18),
            tooltip: 'Copy join code',
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Small pieces
// ---------------------------------------------------------------------------

class InitialsAvatar extends StatelessWidget {
  const InitialsAvatar(this.initials, {super.key, this.size = 44});

  final String initials;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        shape: BoxShape.circle,
      ),
      child: Text(
        initials,
        style: TextStyle(
          fontSize: size * 0.36,
          fontWeight: FontWeight.w800,
          color: scheme.onPrimaryContainer,
        ),
      ),
    );
  }
}

/// A labelled block of prose. Used everywhere Gemma says something that needs a
/// name on it — "Reason", "Correction", "Recommendation".
class LabelledText extends StatelessWidget {
  const LabelledText({
    super.key,
    required this.label,
    required this.text,
    this.color,
    this.icon,
  });

  final String label;
  final String text;
  final Color? color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tint = color ?? t.colorScheme.onSurfaceVariant;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 13, color: tint),
              const SizedBox(width: 5),
            ],
            Text(
              label.toUpperCase(),
              style: t.textTheme.labelSmall?.copyWith(
                color: tint,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.9,
              ),
            ),
          ],
        ),
        const SizedBox(height: 3),
        Text(text, style: t.textTheme.bodyMedium),
      ],
    );
  }
}

class BulletList extends StatelessWidget {
  const BulletList({
    super.key,
    required this.items,
    this.icon = Icons.check_circle_rounded,
    this.color,
  });

  final List<String> items;
  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tint = color ?? t.colorScheme.primary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final item in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(icon, size: 15, color: tint),
                ),
                Gap.m,
                Expanded(child: Text(item, style: t.textTheme.bodyMedium)),
              ],
            ),
          ),
      ],
    );
  }
}

/// A quiet metric: "12 students", "3 topics".
class CountChip extends StatelessWidget {
  const CountChip({super.key, required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: scheme.onSurfaceVariant),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Dialogs
// ---------------------------------------------------------------------------

/// A yes/no the user cannot mis-tap their way through.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Confirm',
  bool danger = false,
}) async {
  final scheme = Theme.of(context).colorScheme;
  final answer = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          style: danger
              ? FilledButton.styleFrom(
                  backgroundColor: scheme.error,
                  foregroundColor: scheme.onError,
                )
              : null,
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return answer ?? false;
}

/// Create or edit a class. One form, two jobs — a teacher should not have to
/// learn a second layout to rename something.
Future<SchoolClass?> showClassForm(
  BuildContext context, {
  SchoolClass? existing,
}) {
  return showDialog<SchoolClass>(
    context: context,
    builder: (_) => _ClassFormDialog(existing: existing),
  );
}

class _ClassFormDialog extends ConsumerStatefulWidget {
  const _ClassFormDialog({this.existing});

  final SchoolClass? existing;

  @override
  ConsumerState<_ClassFormDialog> createState() => _ClassFormDialogState();
}

class _ClassFormDialogState extends ConsumerState<_ClassFormDialog> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _subject =
      TextEditingController(text: widget.existing?.subject ?? '');
  late final _description =
      TextEditingController(text: widget.existing?.description ?? '');
  late final _grade =
      TextEditingController(text: widget.existing?.gradeLevel ?? '');

  final _form = GlobalKey<FormState>();

  bool get _isEdit => widget.existing != null;

  @override
  void dispose() {
    _name.dispose();
    _subject.dispose();
    _description.dispose();
    _grade.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final actions = ref.read(teacherActionsProvider);

    try {
      final result = _isEdit
          ? await actions.updateClass(
              widget.existing!.id,
              name: _name.text.trim(),
              subject: _subject.text.trim(),
              description: _description.text.trim(),
              gradeLevel: _grade.text.trim(),
            )
          : await actions.createClass(
              name: _name.text.trim(),
              subject: _subject.text.trim(),
              description: _description.text.trim(),
              gradeLevel: _grade.text.trim(),
            );

      if (!mounted) return;
      Navigator.of(context).pop(result);
      showDone(
        context,
        _isEdit ? 'Class updated' : 'Class created — share the join code',
      );
    } catch (error) {
      if (!mounted) return;
      showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_isEdit ? 'Edit class' : 'New class'),
      content: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _name,
                autofocus: !_isEdit,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Class name',
                  hintText: 'e.g. Year 10 Physics',
                ),
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Give the class a name' : null,
              ),
              Gap.m,
              TextFormField(
                controller: _subject,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Subject',
                  hintText: 'e.g. Physics',
                ),
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Name the subject' : null,
              ),
              Gap.m,
              TextFormField(
                controller: _grade,
                decoration: const InputDecoration(
                  labelText: 'Grade level (optional)',
                  hintText: 'e.g. Grade 10',
                ),
              ),
              Gap.m,
              TextFormField(
                controller: _description,
                maxLines: 3,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Description (optional)',
                  alignLabelWithHint: true,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        BusyButton(
          expand: false,
          onPressed: _save,
          icon: _isEdit ? Icons.check_rounded : Icons.add_rounded,
          label: _isEdit ? 'Save' : 'Create class',
        ),
      ],
    );
  }
}
