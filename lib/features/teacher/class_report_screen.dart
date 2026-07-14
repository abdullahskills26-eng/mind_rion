import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../models/models.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';
import 'teacher_widgets.dart';

/// The hero of the teacher product.
///
/// A gradebook tells a teacher that Aisha got 54. It does not tell them that
/// Aisha thinks acceleration and velocity are the same thing, that four other
/// students think so too, and that this is a hole in the lesson rather than five
/// weak children. That is what this screen is for.
///
/// Every word below is Gemma's, generated from the actual submissions. When the
/// model cannot answer, the screen says so — it never fills the gap.
class ClassReportScreen extends ConsumerStatefulWidget {
  const ClassReportScreen({super.key, required this.classId});

  final String classId;

  @override
  ConsumerState<ClassReportScreen> createState() => _ClassReportScreenState();
}

class _ClassReportScreenState extends ConsumerState<ClassReportScreen> {
  bool _generating = false;
  Object? _error;

  Future<void> _generate() async {
    setState(() {
      _generating = true;
      _error = null;
    });

    try {
      await ref.read(teacherActionsProvider).generateReport(widget.classId);
      if (!mounted) return;
      setState(() => _generating = false);
      showDone(context, 'Gemma has read the class');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _generating = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final report = ref.watch(classReportProvider(widget.classId));
    final cls = ref.watch(teacherClassProvider(widget.classId));

    return Scaffold(
      appBar: AppBar(
        title: const Text('AI class report'),
        actions: [
          if (report.hasValue && report.value != null && !_generating)
            IconButton(
              onPressed: _generate,
              icon: const Icon(Icons.refresh_rounded),
              tooltip: 'Regenerate',
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: _body(context, report, cls.valueOrNull),
    );
  }

  Widget _body(
    BuildContext context,
    AsyncValue<ClassReport?> report,
    SchoolClass? cls,
  ) {
    // Generating takes real seconds. Say what is happening rather than spinning.
    if (_generating) {
      return const Padding(
        padding: EdgeInsets.all(32),
        child: AIThinking(message: 'Gemma is reading every submission…'),
      );
    }

    // A failed generation is the model's failure, not the teacher's. ErrorView
    // words the "no API key" case correctly on its own.
    if (_error != null) {
      return ErrorView(error: _error!, onRetry: _generate);
    }

    return report.when(
      loading: () => const Loading(message: 'Looking for the last report…'),
      error: (error, _) => ErrorView(
        error: error,
        onRetry: () => ref.invalidate(classReportProvider(widget.classId)),
      ),
      data: (data) {
        // Never generated — an empty state, not an error.
        if (data == null || data.isEmpty) {
          return _EmptyReport(
            cls: cls,
            onGenerate: _generate,
          );
        }
        return _Report(report: data, onRegenerate: _generate);
      },
    );
  }
}

class _EmptyReport extends StatelessWidget {
  const _EmptyReport({required this.cls, required this.onGenerate});

  final SchoolClass? cls;
  final Future<void> Function() onGenerate;

  @override
  Widget build(BuildContext context) {
    final ready = cls?.hasSubmissions ?? true;

    if (!ready) {
      return const EmptyState(
        icon: Icons.inbox_rounded,
        title: 'Nothing to read yet',
        message:
            'The report is built from what your students actually wrote. Until '
            'somebody submits an assignment, Gemma has nothing to go on — and '
            'Mindrion will not invent it.',
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
      children: [
        EmptyState(
          icon: Icons.auto_awesome_rounded,
          title: 'No report yet',
          message:
              'Gemma will read every submission in this class and tell you who '
              'is struggling, the wrong idea behind it, and what to do about it '
              'in your next lesson.',
        ),
        Gap.l,
        BusyButton(
          onPressed: onGenerate,
          icon: Icons.auto_awesome_rounded,
          label: 'Generate report',
        ),
      ],
    );
  }
}

class _Report extends StatelessWidget {
  const _Report({required this.report, required this.onRegenerate});

  final ClassReport report;
  final Future<void> Function() onRegenerate;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 48),
      children: [
        // ---- Headline: the one sentence a teacher would repeat in the staff
        // room. It gets the space to be read.
        Reveal(
          child: Panel(
            filled: true,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const AIBadge(),
                    const Spacer(),
                    if (report.createdAt != null)
                      Text(
                        dateTimeFull(report.createdAt!),
                        style: t.textTheme.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                  ],
                ),
                Gap.l,
                Text(
                  report.headline.isEmpty
                      ? 'Gemma returned no headline for this class.'
                      : report.headline,
                  style: t.textTheme.headlineSmall?.copyWith(height: 1.3),
                ),
              ],
            ),
          ),
        ),
        Gap.xl,

        // ---- The point of the whole product.
        if (report.students.isNotEmpty) ...[
          const SectionHeader(
            'Who needs you, and why',
            subtitle: 'Not a ranking. The specific wrong idea each one is holding.',
          ),
          for (final (i, s) in report.students.indexed) ...[
            Reveal(index: i, child: _InsightCard(insight: s)),
            Gap.m,
          ],
          Gap.l,
        ],

        // ---- Shared mistakes are a teaching gap, and the copy says so.
        if (report.commonMistakes.isNotEmpty) ...[
          const SectionHeader(
            'Where the lesson did not land',
            subtitle:
                'When several students make the same mistake, it is the teaching '
                'that has a hole in it — not the students.',
          ),
          for (final (i, m) in report.commonMistakes.indexed) ...[
            Reveal(index: i, child: _CommonMistakeCard(mistake: m)),
            Gap.m,
          ],
          Gap.l,
        ],

        if (report.classRecommendations.isNotEmpty) ...[
          const SectionHeader(
            'What to do next lesson',
            subtitle: 'Concrete moves, for this class, this week.',
          ),
          Reveal(
            child: Panel(
              child: BulletList(
                items: report.classRecommendations,
                icon: Icons.arrow_forward_rounded,
                color: scheme.primary,
              ),
            ),
          ),
          Gap.xl,
        ],

        if (report.doingWell.isNotEmpty) ...[
          const SectionHeader('What is working'),
          Reveal(
            child: Panel(
              tint: scheme.success,
              filled: true,
              child: BulletList(
                items: report.doingWell,
                color: scheme.success,
              ),
            ),
          ),
          Gap.xl,
        ],

        BusyButton(
          onPressed: onRegenerate,
          icon: Icons.refresh_rounded,
          label: 'Regenerate from the latest work',
        ),
        Gap.m,
        Center(
          child: Text(
            report.generatedBy.isEmpty
                ? 'Generated by Gemma from the submissions in this class.'
                : 'Generated by ${report.generatedBy} from the submissions in this class.',
            textAlign: TextAlign.center,
            style: t.textTheme.bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

/// One student, as Gemma understands them. The reason line is the product.
class _InsightCard extends StatelessWidget {
  const _InsightCard({required this.insight});

  final StudentInsight insight;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    return Panel(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              InitialsAvatar(_initials(insight.studentName), size: 40),
              Gap.m,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      insight.studentName.isEmpty
                          ? 'Student'
                          : insight.studentName,
                      style: t.textTheme.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (insight.weakIn.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Pill(
                        'Weak in: ${insight.weakIn}',
                        icon: Icons.warning_amber_rounded,
                        color: scheme.warning,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),

          if (insight.reason.isNotEmpty) ...[
            Gap.l,
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: scheme.warning.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(14),
                border:
                    Border.all(color: scheme.warning.withValues(alpha: 0.28)),
              ),
              child: LabelledText(
                label: 'Reason — the wrong idea they are holding',
                text: insight.reason,
                color: scheme.warning,
                icon: Icons.psychology_alt_rounded,
              ),
            ),
          ],

          if (insight.recommendation.isNotEmpty) ...[
            Gap.m,
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.09),
                borderRadius: BorderRadius.circular(14),
                border:
                    Border.all(color: scheme.primary.withValues(alpha: 0.25)),
              ),
              child: LabelledText(
                label: 'Recommendation',
                text: insight.recommendation,
                color: scheme.primary,
                icon: Icons.lightbulb_outline_rounded,
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _initials(String name) {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }
}

class _CommonMistakeCard extends StatelessWidget {
  const _CommonMistakeCard({required this.mistake});

  final CommonMistake mistake;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final affected = mistake.studentsAffected;

    return Panel(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(mistake.mistake, style: t.textTheme.titleMedium),
              ),
              Gap.s,
              if (affected > 0)
                Pill(
                  affected == 1 ? '1 student' : '$affected students',
                  icon: Icons.groups_2_rounded,
                  color: affected > 2 ? scheme.danger : scheme.warning,
                ),
            ],
          ),
          if (affected > 2) ...[
            Gap.s,
            Text(
              'Enough of the class made this mistake that it is a gap in the '
              'teaching, not in them.',
              style: t.textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
          if (mistake.teachingNote.isNotEmpty) ...[
            Gap.m,
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.09),
                borderRadius: BorderRadius.circular(14),
                border:
                    Border.all(color: scheme.primary.withValues(alpha: 0.25)),
              ),
              child: LabelledText(
                label: 'How to teach against it',
                text: mistake.teachingNote,
                color: scheme.primary,
                icon: Icons.school_rounded,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
