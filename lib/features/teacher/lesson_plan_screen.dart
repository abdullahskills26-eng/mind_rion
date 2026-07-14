import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../models/models.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';
import 'widgets/teacher_kit.dart';

/// Tomorrow's lesson, built around what this class actually got wrong.
///
/// When no model is connected the backend returns a `note` and no segments. We
/// print that note verbatim and show nothing else — a plausible-looking lesson
/// plan the model never wrote would be the single most dishonest thing this app
/// could do to a teacher standing in front of a class.
class LessonPlanScreen extends ConsumerStatefulWidget {
  const LessonPlanScreen({super.key});

  @override
  ConsumerState<LessonPlanScreen> createState() => _LessonPlanScreenState();
}

class _LessonPlanScreenState extends ConsumerState<LessonPlanScreen> {
  final _scroll = ScrollController();
  final _topic = TextEditingController();

  String? _classId;
  int _minutes = 40;
  String _level = 'secondary';

  bool _busy = false;
  String? _error;
  Map<String, dynamic>? _plan;

  static const _levels = <String, String>{
    'primary': 'Primary',
    'secondary': 'Secondary',
    'advanced': 'Advanced',
  };

  @override
  void dispose() {
    _scroll.dispose();
    _topic.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    final topic = _topic.text.trim();
    if (topic.isEmpty) {
      setState(() => _error = 'Give the lesson a topic first.');
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final plan = await ref.read(teacherActionsProvider).lessonPlan(
            topic: topic,
            classId: _classId,
            minutes: _minutes,
            classLevel: _level,
          );
      if (!mounted) return;
      setState(() {
        _plan = plan;
        _busy = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '$error';
      });
    }
  }

  void _show(Map<String, dynamic> plan) {
    setState(() => _plan = plan);
    if (_scroll.hasClients) {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _deletePlan(Map<String, dynamic> item) async {
    final planId = item['id'] as String?;
    if (planId == null) return;

    final topic = (item['topic'] as String?)?.isNotEmpty == true
        ? item['topic'] as String
        : 'this lesson plan';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete lesson plan?'),
        content: Text('"$topic" will be permanently removed.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppTheme.critical),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      await ref.read(teacherActionsProvider).deleteLessonPlan(planId);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not delete: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final classes =
        ref.watch(teacherDashboardProvider).valueOrNull?.classes ?? const <SchoolClass>[];
    final past = ref.watch(lessonPlansProvider);

    // A class that was archived underneath us must not blow up the dropdown:
    // drop a selection that is no longer in the list.
    if (_classId != null && !classes.any((c) => c.id == _classId)) {
      _classId = null;
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Lesson plans')),
      body: ListView(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        children: [
          // ----------------------------------------------------------- the form
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Plan tomorrow',
                    style: Theme.of(context).textTheme.titleLarge),
                Gap.s,
                Text(
                  'Pick a class and the plan is built around that class\'s measured weak '
                  'concepts — the ones sitting red in its heatmap — not the syllabus order.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                Gap.l,
                TextField(
                  controller: _topic,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Topic',
                    hintText: 'Solving quadratic equations',
                    prefixIcon: Icon(Icons.topic_outlined),
                  ),
                ),
                Gap.m,
                DropdownButtonFormField<String?>(
                  key: ValueKey(classes.map((c) => c.id).join(',')),
                  initialValue: _classId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Class',
                    prefixIcon: Icon(Icons.groups_2_outlined),
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('No class — general lesson'),
                    ),
                    for (final schoolClass in classes)
                      DropdownMenuItem<String?>(
                        value: schoolClass.id,
                        child: Text(
                          '${schoolClass.name} · ${schoolClass.subject}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (value) => setState(() => _classId = value),
                ),
                if (classes.isEmpty) ...[
                  Gap.s,
                  Text(
                    'You have no classes yet, so this plan will be a general one. '
                    'Create a class and Mindrion can aim the plan at its real gaps.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                Gap.l,
                Text('Lesson length',
                    style: Theme.of(context).textTheme.labelLarge),
                Gap.s,
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final minutes in [20, 30, 40, 60, 90])
                      ChoiceChip(
                        label: Text('$minutes min'),
                        selected: _minutes == minutes,
                        onSelected: (_) => setState(() => _minutes = minutes),
                      ),
                  ],
                ),
                Gap.l,
                Text('Class level',
                    style: Theme.of(context).textTheme.labelLarge),
                Gap.s,
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final entry in _levels.entries)
                      ChoiceChip(
                        label: Text(entry.value),
                        selected: _level == entry.key,
                        onSelected: (_) => setState(() => _level = entry.key),
                      ),
                  ],
                ),
                if (_error != null) ...[
                  Gap.l,
                  Text(
                    _error!,
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: AppTheme.critical),
                  ),
                ],
                Gap.l,
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _busy ? null : _generate,
                    icon: _busy
                        ? const SizedBox(
                            width: 17,
                            height: 17,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.auto_awesome_rounded, size: 18),
                    label: Text(_busy ? 'Building the lesson…' : 'Build the lesson'),
                  ),
                ),
              ],
            ),
          ),

          if (_plan != null) ...[
            Gap.xxl,
            _PlanView(_plan!),
          ],

          // ------------------------------------------------------- past plans
          Gap.xxl,
          const SectionHeader('Past plans'),
          past.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Loading(),
            ),
            error: (error, _) => ErrorState(
              error: error,
              onRetry: () => ref.invalidate(lessonPlansProvider),
            ),
            data: (plans) {
              if (plans.isEmpty) {
                return const QuietNote(
                  'No lesson plans yet. Every plan you build is kept here, so you can '
                  'reuse the one that worked.',
                  icon: Icons.menu_book_outlined,
                );
              }
              return Column(
                children: [
                  for (final item in plans) ...[
                    _PastPlanTile(
                      item: item,
                      onOpen: () => _show(planPayload(item)),
                      onDelete: () => _deletePlan(item),
                    ),
                    Gap.m,
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// A stored plan may wrap its content under `plan`, or be the plan itself.
Map<String, dynamic> planPayload(Map<String, dynamic> item) {
  final inner = item['plan'];
  if (inner is Map) {
    final payload = Map<String, dynamic>.from(inner);
    for (final key in ['topic', 'generated_by', 'minutes', 'created_at']) {
      if (payload[key] == null && item[key] != null) payload[key] = item[key];
    }
    return payload;
  }
  return item;
}

class _PastPlanTile extends StatelessWidget {
  const _PastPlanTile({
    required this.item,
    required this.onOpen,
    required this.onDelete,
  });

  final Map<String, dynamic> item;
  final VoidCallback onOpen;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final topic = asText(item['topic']).isNotEmpty
        ? asText(item['topic'])
        : asText(item['title']);
    final minutes = asCount(item['minutes']);
    final created = _when(asText(item['created_at']));
    final generatedBy = asText(item['generated_by']);

    return Panel(
      padding: const EdgeInsets.all(16),
      onTap: onOpen,
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppTheme.teacher.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.menu_book_rounded,
                size: 18, color: AppTheme.teacher),
          ),
          Gap.m,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  topic.isEmpty ? 'Lesson plan' : topic,
                  style: Theme.of(context).textTheme.titleMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (minutes != null || created.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    [
                      if (minutes != null) '$minutes min',
                      if (created.isNotEmpty) created,
                    ].join(' · '),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
          if (generatedBy.isNotEmpty) ...[
            Gap.s,
            SourceBadge(generatedBy),
          ],
          Gap.s,
          // Delete button
          IconButton(
            onPressed: onDelete,
            icon: const Icon(Icons.delete_outline_rounded),
            iconSize: 20,
            color: AppTheme.critical,
            tooltip: 'Delete plan',
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
          ),
        ],
      ),
    );
  }

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  String _when(String raw) {
    if (raw.isEmpty) return '';
    final date = DateTime.tryParse(raw);
    if (date == null) return '';
    final local = date.toLocal();
    return '${local.day} ${_months[local.month - 1]}';
  }
}

// ---------------------------------------------------------------------------
// The plan
// ---------------------------------------------------------------------------

class _PlanView extends StatelessWidget {
  const _PlanView(this.plan);

  final Map<String, dynamic> plan;

  @override
  Widget build(BuildContext context) {
    final generatedBy = asText(plan['generated_by']);
    final note = asText(plan['note']);
    final objectives = asStrings(plan['objectives']);
    final hook = asText(plan['hook']);
    final segments = asMaps(plan['segments']);
    final checks = asMaps(plan['misconception_checks']);
    final exitTicketRaw = plan['exit_ticket'];
    final exitTicket = exitTicketRaw is Map<String, dynamic>
        ? (exitTicketRaw['text'] as String? ?? asText(exitTicketRaw))
        : asText(exitTicketRaw);
    final homework = asText(plan['homework']);
    final topic = asText(plan['topic']);

    // A note records the generation path. It does not mean Gemma is offline:
    // the engine can produce a complete heatmap-based plan if the local model
    // times out or returns incomplete JSON.
    final generationNote = note.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          topic.isEmpty ? 'Your lesson' : topic,
          subtitle: _lengthLabel,
          action: generatedBy.isEmpty ? null : SourceBadge(generatedBy),
        ),

        if (generationNote) ...[
          _GenerationNote(note),
          Gap.l,
        ],

        _Weaknesses(plan),

        if (objectives.isNotEmpty) ...[
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('OBJECTIVES', style: Theme.of(context).textTheme.labelSmall),
                Gap.m,
                for (final objective in objectives)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 6),
                          child: Icon(Icons.circle, size: 5, color: AppTheme.teacher),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(objective,
                              style: Theme.of(context).textTheme.bodyLarge),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          Gap.m,
        ],

        if (hook.isNotEmpty) ...[
          Panel(
            tinted: true,
            accent: AppTheme.teacher,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.flash_on_rounded,
                        size: 15, color: AppTheme.teacher),
                    const SizedBox(width: 6),
                    Text(
                      'THE HOOK — FIRST 60 SECONDS',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: AppTheme.teacher,
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                  ],
                ),
                Gap.s,
                Text(hook,
                    style: Theme.of(context)
                        .textTheme
                        .bodyLarge
                        ?.copyWith(fontWeight: FontWeight.w600)),
              ],
            ),
          ),
          Gap.m,
        ],

        if (segments.isNotEmpty) ...[
          Gap.l,
          const SectionHeader('The lesson, minute by minute'),
          for (final segment in segments) ...[
            _SegmentCard(segment),
            Gap.m,
          ],
        ],

        if (checks.isNotEmpty) ...[
          Gap.l,
          const SectionHeader(
            'Misconception checks',
            subtitle: 'Ask these mid-lesson. The wrong answer tells you what they believe.',
          ),
          for (final check in checks) ...[
            _CheckCard(check),
            Gap.m,
          ],
        ],

        if (exitTicket.isNotEmpty) ...[
          Gap.l,
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.confirmation_number_outlined,
                        size: 15, color: AppTheme.info),
                    const SizedBox(width: 6),
                    Text(
                      'EXIT TICKET',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: AppTheme.info,
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                  ],
                ),
                Gap.s,
                Text(exitTicket, style: Theme.of(context).textTheme.bodyLarge),
                if (plan['exit_ticket'] is Map<String, dynamic>) ...[
                  Gap.m,
                  _ExitTicketOptions(plan['exit_ticket'] as Map<String, dynamic>),
                ],
              ],
            ),
          ),
          Gap.m,
        ],

        if (homework.isNotEmpty)
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.home_work_outlined,
                        size: 15, color: AppTheme.inkSoft),
                    const SizedBox(width: 6),
                    Text('HOMEWORK',
                        style: Theme.of(context).textTheme.labelSmall),
                  ],
                ),
                Gap.s,
                Text(homework, style: Theme.of(context).textTheme.bodyLarge),
              ],
            ),
          ),
      ],
    );
  }

  String? get _lengthLabel {
    final minutes = asCount(plan['minutes']);
    return minutes == null ? null : 'Built for a $minutes-minute lesson';
  }
}

/// Describes a fallback without falsely claiming the local model is offline.
class _GenerationNote extends StatelessWidget {
  const _GenerationNote(this.note);

  final String note;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.warning.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.warning.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_awesome_outlined, size: 15, color: AppTheme.warning),
              const SizedBox(width: 7),
              Text(
                'EVIDENCE-BASED PLAN',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: const Color(0xFF8A5A00),
                      fontWeight: FontWeight.w800,
                    ),
              ),
            ],
          ),
          Gap.s,
          Text(
            note,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: const Color(0xFF8A5A00),
                  height: 1.45,
                ),
          ),
        ],
      ),
    );
  }
}

/// Whatever real, measured weaknesses came back with the plan — these exist even
/// when the model does not.
class _Weaknesses extends StatelessWidget {
  const _Weaknesses(this.plan);

  final Map<String, dynamic> plan;

  @override
  Widget build(BuildContext context) {
    final raw = plan['class_weaknesses'] ?? plan['weaknesses'] ?? plan['targets'];
    final rows = asMaps(raw);
    final labels = rows.isEmpty ? asStrings(raw) : const <String>[];

    if (rows.isEmpty && labels.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.track_changes_rounded,
                      size: 15, color: AppTheme.critical),
                  const SizedBox(width: 6),
                  Text(
                    'THIS CLASS\'S MEASURED WEAKNESSES',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppTheme.critical,
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                ],
              ),
              Gap.l,
              for (final label in labels)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(label,
                      style: Theme.of(context).textTheme.bodyMedium),
                ),
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0) Gap.l,
                _WeaknessRow(rows[i]),
              ],
            ],
          ),
        ),
        Gap.m,
      ],
    );
  }
}

class _WeaknessRow extends StatelessWidget {
  const _WeaknessRow(this.row);

  final Map<String, dynamic> row;

  @override
  Widget build(BuildContext context) {
    final concept = asText(row['concept']);
    final mastery = asScore(row['class_mastery']) ?? asScore(row['mastery']);
    final belief = asText(row['shared_misconception']);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (mastery != null)
          Meter(label: concept.isEmpty ? 'Concept' : concept, value: mastery)
        else
          Text(
            concept.isEmpty ? 'Concept' : concept,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        if (belief.isNotEmpty) ...[
          Gap.s,
          SharedBeliefBlock(belief),
        ],
      ],
    );
  }
}

class _SegmentCard extends StatelessWidget {
  const _SegmentCard(this.segment);

  final Map<String, dynamic> segment;

  @override
  Widget build(BuildContext context) {
    final minutes = asCount(segment['minutes']);
    final title = asText(segment['title']);
    final teacher = asText(segment['what_teacher_does']);
    final students = asText(segment['what_students_do']);
    final targets = segment['targets_weakness'];

    final targetsText = targets is bool
        ? (targets ? 'Targets a measured gap' : '')
        : (asText(targets).toLowerCase() == 'false' ||
                asText(targets).toLowerCase() == 'true'
            ? (asText(targets).toLowerCase() == 'true'
                ? 'Targets a measured gap'
                : '')
            : asText(targets));

    return Panel(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 48,
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: AppTheme.teacher.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                Text(
                  minutes == null ? '—' : '$minutes',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        color: AppTheme.teacher,
                        fontWeight: FontWeight.w800,
                      ),
                ),
                Text(
                  'min',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppTheme.teacher,
                      ),
                ),
              ],
            ),
          ),
          Gap.l,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title.isNotEmpty)
                  Text(title, style: Theme.of(context).textTheme.titleMedium),
                if (teacher.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _Line(label: 'You', text: teacher, color: AppTheme.teacher),
                ],
                if (students.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  _Line(label: 'Them', text: students, color: AppTheme.info),
                ],
                if (targetsText.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _TargetGap(text: targetsText),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Unlike a short status pill, the model's explanation of a targeted weakness
/// can be a full sentence. Give it the card's available width and let it wrap
/// rather than overflowing a narrow lesson-plan column.
class _TargetGap extends StatelessWidget {
  const _TargetGap({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
      decoration: BoxDecoration(
        color: AppTheme.critical.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppTheme.critical.withValues(alpha: 0.22)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(Icons.track_changes_rounded,
                size: 13, color: AppTheme.critical),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              softWrap: true,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: AppTheme.critical,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.label, required this.text, required this.color});

  final String label;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 44,
          child: Text(
            label.toUpperCase(),
            style: Theme.of(context)
                .textTheme
                .labelSmall
                ?.copyWith(color: color, fontWeight: FontWeight.w800),
          ),
        ),
        Expanded(
          child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
        ),
      ],
    );
  }
}

/// Exit ticket options that can be displayed when exit_ticket is a Map.
class _ExitTicketOptions extends StatelessWidget {
  const _ExitTicketOptions(this.raw);

  final Map<String, dynamic> raw;

  @override
  Widget build(BuildContext context) {
    final options = (raw['options'] as List?)?.cast<String>() ?? const <String>[];
    final correctIndex = raw['correct_index'] as int? ?? 0;

    if (options.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        Text('Options:', style: Theme.of(context).textTheme.labelSmall?.copyWith(color: AppTheme.inkSoft)),
        const SizedBox(height: 6),
        for (var i = 0; i < options.length; i++) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            margin: const EdgeInsets.only(bottom: 6),
            decoration: BoxDecoration(
              color: i == correctIndex
                  ? AppTheme.good.withValues(alpha: 0.08)
                  : AppTheme.surface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: i == correctIndex
                    ? AppTheme.good.withValues(alpha: 0.3)
                    : AppTheme.hairline,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: i == correctIndex ? AppTheme.good : Colors.transparent,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(
                      color: i == correctIndex ? AppTheme.good : AppTheme.inkFaint,
                    ),
                  ),
                  child: Text(
                    String.fromCharCode(65 + i),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: i == correctIndex ? Colors.white : AppTheme.inkFaint,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    options[i],
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: i == correctIndex ? FontWeight.w600 : null,
                        ),
                  ),
                ),
                if (i == correctIndex)
                  const Padding(
                    padding: EdgeInsets.only(left: 6),
                    child: Icon(Icons.check_circle_rounded,
                        size: 16, color: AppTheme.good),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _CheckCard extends StatelessWidget {
  const _CheckCard(this.check);

  final Map<String, dynamic> check;

  @override
  Widget build(BuildContext context) {
    final ask = asText(check['ask']);
    final means = asText(check['wrong_answer_means']);

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.help_outline_rounded,
                  size: 15, color: AppTheme.teacher),
              const SizedBox(width: 6),
              Text(
                'ASK',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppTheme.teacher,
                      fontWeight: FontWeight.w800,
                    ),
              ),
            ],
          ),
          Gap.s,
          Text(
            ask,
            style: Theme.of(context)
                .textTheme
                .bodyLarge
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          if (means.isNotEmpty) ...[
            Gap.m,
            SharedBeliefBlock(
              means,
              label: 'A wrong answer means',
              color: AppTheme.warning,
              icon: Icons.report_gmailerrorred_rounded,
            ),
          ],
        ],
      ),
    );
  }
}
