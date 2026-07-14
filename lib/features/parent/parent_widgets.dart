import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../models/models.dart';
import '../../widgets/kit.dart';

/// Widgets that exist only inside the parent product.
///
/// The parent dashboard is the warmest and narrowest of the three. Nothing in
/// here shouts, nothing in here ranks, and nothing in here puts a raw mark in
/// front of a parent as a verdict. Every colour comes from the ColorScheme, so
/// dark mode is free.

// ---------------------------------------------------------------------------
// Identity
// ---------------------------------------------------------------------------

/// A child's initials in a soft circle. Warmer than an avatar with no photo,
/// and honest — the app never invents a face.
class ChildAvatar extends StatelessWidget {
  const ChildAvatar(this.initials, {super.key, this.size = 52});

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
        shape: BoxShape.circle,
        color: scheme.primaryContainer,
        border: Border.all(
          color: scheme.primary.withValues(alpha: 0.25),
          width: 1.5,
        ),
      ),
      child: Text(
        initials,
        style: TextStyle(
          fontSize: size * 0.34,
          fontWeight: FontWeight.w800,
          color: scheme.onPrimaryContainer,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Period
// ---------------------------------------------------------------------------

/// Week / Month / Term. Changing this re-reads Gemma's summary for that window —
/// a parent asking "how was this month?" is a different question from "how was
/// this week?", and gets a different answer.
class PeriodSelector extends StatelessWidget {
  const PeriodSelector({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final String value;
  final ValueChanged<String> onChanged;

  static const options = <(String, String)>[
    ('week', 'This week'),
    ('month', 'This month'),
    ('term', 'This term'),
  ];

  static String label(String period) => switch (period) {
        'month' => 'this month',
        'term' => 'this term',
        _ => 'this week',
      };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (key, text) in options)
          ChoiceChip(
            label: Text(text),
            selected: value == key,
            onSelected: (_) => onChanged(key),
            showCheckmark: false,
            backgroundColor: Colors.transparent,
            selectedColor: scheme.primaryContainer,
            side: BorderSide(
              color: value == key
                  ? scheme.primary.withValues(alpha: 0.4)
                  : scheme.outlineVariant,
            ),
            labelStyle: TextStyle(
              fontSize: 12.5,
              fontWeight: value == key ? FontWeight.w700 : FontWeight.w600,
              color: value == key
                  ? scheme.onPrimaryContainer
                  : scheme.onSurfaceVariant,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Gemma's translation
// ---------------------------------------------------------------------------

/// One line of "here is what is going well" or "here is what needs practice".
///
/// The colour is the whole message. Strengths get [ColorScheme.success];
/// struggles get [ColorScheme.warning] and never `danger` — a child finding
/// databases hard is not an incident.
class WarmPoint extends StatelessWidget {
  const WarmPoint({
    super.key,
    required this.text,
    required this.icon,
    required this.color,
  });

  final String text;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 15, color: color),
          ),
          Gap.m,
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                text,
                style: t.textTheme.bodyLarge?.copyWith(height: 1.45),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "What you can do this week."
///
/// The single most valuable thing on the parent's screen, and the only card
/// that gets the filled treatment — a parent who reads nothing else should read
/// this.
class HelpCard extends StatelessWidget {
  const HelpCard({super.key, required this.advice});

  final String advice;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    return Panel(
      filled: true,
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(Icons.volunteer_activism_rounded,
                    size: 19, color: scheme.primary),
              ),
              Gap.m,
              Expanded(
                child: Text(
                  'What you can do this week',
                  style: t.textTheme.titleMedium?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          Gap.l,
          Text(
            advice,
            style: t.textTheme.bodyLarge?.copyWith(
              height: 1.6,
              fontSize: 16,
              color: scheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}

/// A quiet, tinted note. Used for the "no work yet" reply from the server and
/// for anything else the parent should read but should not be alarmed by.
class SoftNote extends StatelessWidget {
  const SoftNote({
    super.key,
    required this.text,
    this.icon = Icons.info_outline_rounded,
    this.color,
  });

  final String text;
  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tint = color ?? t.colorScheme.onSurfaceVariant;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tint.withValues(alpha: 0.22)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: tint),
          Gap.m,
          Expanded(
            child: Text(
              text,
              style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// The facts, gently
// ---------------------------------------------------------------------------

/// A number without the drama. No colour-coded verdict, no big red figure —
/// context a parent can glance at and move on from.
class SoftStat extends StatelessWidget {
  const SoftStat({
    super.key,
    required this.value,
    required this.label,
    required this.icon,
  });

  final String value;
  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18, color: scheme.onSurfaceVariant),
        Gap.s,
        Text(
          value,
          style: t.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: t.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}

/// One recent hand-in. Title first, score second and muted — the parent product
/// never leads with a mark.
class SubmissionRow extends StatelessWidget {
  const SubmissionRow({super.key, required this.data});

  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    final title = '${data['assignment_title'] ?? 'Assignment'}';
    final subject = '${data['subject'] ?? ''}';
    final rawScore = data['ai_score'];
    final score = rawScore is num ? rawScore.toDouble() : null;
    final when = DateTime.tryParse('${data['submitted_at']}')?.toLocal();

    final meta = [
      if (subject.isNotEmpty) subject,
      if (when != null) friendlyDate(when),
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Icon(Icons.description_outlined, size: 17, color: scheme.onSurfaceVariant),
          Gap.m,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: t.textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (meta.isNotEmpty)
                  Text(
                    meta,
                    style: t.textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          Gap.s,
          // Deliberately muted. A parent can see it; it is not the headline.
          if (score != null)
            Pill('${score.round()}', color: scheme.onSurfaceVariant)
          else
            Pill(
              '${data['status'] ?? 'submitted'}' == 'failed'
                  ? 'Not graded'
                  : 'Being read',
              color: scheme.onSurfaceVariant,
            ),
        ],
      ),
    );
  }
}

/// One assessment. Tap it to see what Gemma read into how the child answered —
/// the eight measures of the learning profile, as meters.
class AssessmentCard extends StatefulWidget {
  const AssessmentCard({super.key, required this.assessment});

  final AssessmentSummary assessment;

  @override
  State<AssessmentCard> createState() => _AssessmentCardState();
}

class _AssessmentCardState extends State<AssessmentCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final a = widget.assessment;
    final profile = a.profile;

    return Panel(
      onTap: profile == null ? null : () => setState(() => _open = !_open),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      a.subject.isEmpty ? 'Assessment' : a.subject,
                      style: t.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        '${a.correct} of ${a.asked} right',
                        if (a.completedAt != null) friendlyDate(a.completedAt!),
                      ].join(' · '),
                      style: t.textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              if (profile != null)
                Icon(
                  _open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                  size: 20,
                  color: scheme.onSurfaceVariant,
                ),
            ],
          ),
          Gap.l,
          Meter(
            label: 'Answered correctly',
            value: a.accuracy,
            trailing: '${a.accuracy.round()}%',
            color: scheme.primary,
          ),
          if (profile != null && _open) ...[
            Gap.xl,
            Divider(color: scheme.outlineVariant),
            Gap.l,
            Row(
              children: [
                Expanded(
                  child: Text(
                    'How ${a.subject.isEmpty ? 'they' : a.subject.toLowerCase()} '
                    'went, read closely',
                    style: t.textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                const AIBadge(compact: true),
              ],
            ),
            Gap.l,
            for (final (label, value) in profile.metrics) ...[
              Meter(label: label, value: value),
              Gap.m,
            ],
            if (profile.summary.isNotEmpty) ...[
              Gap.s,
              Text(
                profile.summary,
                style: t.textTheme.bodyMedium
                    ?.copyWith(color: scheme.onSurfaceVariant, height: 1.55),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

/// "Today", "Yesterday", "3 days ago", then a plain date. Parents do not want to
/// do arithmetic on a timestamp.
String friendlyDate(DateTime when) {
  final now = DateTime.now();
  final days = DateTime(now.year, now.month, now.day)
      .difference(DateTime(when.year, when.month, when.day))
      .inDays;

  if (days == 0) return 'today';
  if (days == 1) return 'yesterday';
  if (days > 1 && days < 7) return '$days days ago';
  return DateFormat('d MMM').format(when);
}

/// A confirm step before anything destructive. Unlinking is reversible, but a
/// parent doing it by accident on a long-press should still be asked.
Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
}) async {
  final scheme = Theme.of(context).colorScheme;

  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Keep'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          style: FilledButton.styleFrom(
            backgroundColor: scheme.errorContainer,
            foregroundColor: scheme.onErrorContainer,
          ),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );

  return result ?? false;
}
