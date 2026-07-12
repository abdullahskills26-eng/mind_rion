import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/theme.dart';
import '../../../models/models.dart';
import '../../../widgets/kit.dart';

/// Teacher-only building blocks, layered on top of the shared kit.
///
/// The one idea every widget here serves: a class is not 30 individual models a
/// teacher has to hold in their head. It is a handful of concepts, and — where
/// many students share the same wrong rule — a handful of things the TEACHING
/// missed. These widgets always put the shared wrong rule above the score.

// ---------------------------------------------------------------------------
// Defensive readers. The backend may not have populated a field yet; a missing
// field must render as nothing, never as a zero we made up.
// ---------------------------------------------------------------------------

String asText(dynamic value) {
  if (value == null) return '';
  final text = '$value'.trim();
  return text == 'null' ? '' : text;
}

double? asScore(dynamic value) => value is num
    ? value.toDouble()
    : (value is String ? double.tryParse(value) : null);

int? asCount(dynamic value) => value is num
    ? value.toInt()
    : (value is String ? int.tryParse(value) : null);

List<String> asStrings(dynamic value) => value is List
    ? value.map((e) => '$e'.trim()).where((e) => e.isNotEmpty).toList()
    : const <String>[];

List<Map<String, dynamic>> asMaps(dynamic value) => value is List
    ? value
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList()
    : const <Map<String, dynamic>>[];

Map<String, dynamic> asMap(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : const <String, dynamic>{};

String percentOf(double value) => '${(value.clamp(0.0, 1.0) * 100).round()}%';

String initialsOf(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
  if (parts.isEmpty) return '?';
  if (parts.length == 1) return parts.first[0].toUpperCase();
  return (parts.first[0] + parts.last[0]).toUpperCase();
}

void copyCode(BuildContext context, String code, {String? message}) {
  Clipboard.setData(ClipboardData(text: code));
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message ?? 'Join code $code copied')));
}

// ---------------------------------------------------------------------------
// The join code — the only thing standing between a teacher and a full class.
// ---------------------------------------------------------------------------

class JoinCode extends StatelessWidget {
  const JoinCode(this.code, {super.key});

  final String code;

  @override
  Widget build(BuildContext context) {
    if (code.isEmpty) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.hairline),
      ),
      child: Row(
        children: [
          const Icon(Icons.vpn_key_rounded, size: 15, color: AppTheme.inkFaint),
          const SizedBox(width: 9),
          Text('JOIN CODE', style: Theme.of(context).textTheme.labelSmall),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              code,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                letterSpacing: 2.4,
                color: AppTheme.ink,
              ),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Copy join code',
            icon: const Icon(Icons.copy_rounded, size: 17),
            color: AppTheme.teacher,
            onPressed: () => copyCode(context, code),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// The line the whole teacher product exists to show.
// ---------------------------------------------------------------------------

/// A wrong rule that many students hold at once. Rendered loud, on purpose: this
/// is a teaching gap, not thirty weak students, and it is the one thing that
/// changes what gets taught tomorrow.
class SharedBeliefBlock extends StatelessWidget {
  const SharedBeliefBlock(
    this.belief, {
    super.key,
    this.label = 'Most of the class believes',
    this.color = AppTheme.critical,
    this.icon = Icons.psychology_alt_rounded,
  });

  final String belief;
  final String label;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    if (belief.trim().isEmpty) return const SizedBox.shrink();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label.toUpperCase(),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: color,
                        fontWeight: FontWeight.w800,
                      ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            '“$belief”',
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: AppTheme.ink,
                  fontWeight: FontWeight.w600,
                  height: 1.45,
                ),
          ),
        ],
      ),
    );
  }
}

/// The counterpart: what is actually true. Green, quiet, and always paired with
/// the wrong rule above it.
class CorrectionBlock extends StatelessWidget {
  const CorrectionBlock(this.correction, {super.key, this.label = 'The correct rule'});

  final String correction;
  final String label;

  @override
  Widget build(BuildContext context) {
    if (correction.trim().isEmpty) return const SizedBox.shrink();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: AppTheme.good.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.good.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.check_circle_rounded, size: 14, color: AppTheme.good),
              const SizedBox(width: 6),
              Text(
                label.toUpperCase(),
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppTheme.good,
                      fontWeight: FontWeight.w800,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            correction,
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: AppTheme.ink, height: 1.45),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Insight cards
// ---------------------------------------------------------------------------

/// One concept the class has not got, with the wrong rule underneath it and a
/// concrete way to teach it again.
class ReteachCard extends StatelessWidget {
  const ReteachCard(this.item, {super.key});

  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    final concept = asText(item['concept']);
    final mastery = asScore(item['class_mastery']);
    final why = asText(item['why_they_are_failing']);
    final how = asText(item['how_to_reteach']);
    final subject = asText(item['subject']);

    return Panel(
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
                    Text(
                      concept.isEmpty ? 'Concept' : concept,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    if (subject.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(subject, style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ],
                ),
              ),
              if (mastery != null) ...[
                Gap.s,
                Pill(
                  '${percentOf(mastery)} class mastery',
                  color: AppTheme.scale(mastery),
                ),
              ],
            ],
          ),
          if (mastery != null) ...[
            Gap.l,
            Meter(label: 'Where the class is now', value: mastery),
          ],
          if (why.isNotEmpty) ...[
            Gap.l,
            SharedBeliefBlock(why),
          ],
          if (how.isNotEmpty) ...[
            Gap.m,
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.lightbulb_outline_rounded,
                    size: 16, color: AppTheme.teacher),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'HOW TO RE-TEACH IT',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: AppTheme.teacher,
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                      const SizedBox(height: 4),
                      Text(how, style: Theme.of(context).textTheme.bodyMedium),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Who to pull aside, and what to do with them once you have.
class InterventionGroupCard extends StatelessWidget {
  const InterventionGroupCard(this.group, {super.key, this.onOpenStudent});

  final Map<String, dynamic> group;
  final void Function(String name)? onOpenStudent;

  @override
  Widget build(BuildContext context) {
    final label = asText(group['label']);
    final names = asStrings(group['student_names']);
    final action = asText(group['action']);

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: AppTheme.teacher.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.group_work_rounded,
                    size: 17, color: AppTheme.teacher),
              ),
              Gap.m,
              Expanded(
                child: Text(
                  label.isEmpty ? 'Group' : label,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              if (names.isNotEmpty)
                Pill(
                  '${names.length} student${names.length == 1 ? '' : 's'}',
                  color: AppTheme.inkSoft,
                ),
            ],
          ),
          if (names.isNotEmpty) ...[
            Gap.l,
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final name in names)
                  Pill(name, color: AppTheme.info, icon: Icons.person_rounded),
              ],
            ),
          ],
          if (action.isNotEmpty) ...[
            Gap.l,
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.play_arrow_rounded,
                      size: 16, color: AppTheme.teacher),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      action,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: AppTheme.ink,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The quieter half of the story. A teacher who only ever sees red stops reading.
class DoingWellPanel extends StatelessWidget {
  const DoingWellPanel(this.items, {super.key});

  final List<String> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.verified_rounded, size: 16, color: AppTheme.good),
              const SizedBox(width: 8),
              Text(
                'WHAT IS WORKING',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppTheme.good,
                      fontWeight: FontWeight.w800,
                    ),
              ),
            ],
          ),
          Gap.m,
          for (final item in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Icon(Icons.circle, size: 5, color: AppTheme.good),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(item,
                        style: Theme.of(context).textTheme.bodyMedium),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// The heatmap row — the hero of the class screen.
// ---------------------------------------------------------------------------

class HeatmapBar extends StatelessWidget {
  const HeatmapBar(this.row, {super.key});

  final HeatmapRow row;

  @override
  Widget build(BuildContext context) {
    final tint = AppTheme.scale(row.classMastery);
    final gap = row.isClassWideGap;
    final belief = (row.sharedMisconception ?? '').trim();

    return Panel(
      padding: const EdgeInsets.all(16),
      tinted: gap,
      accent: AppTheme.critical,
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
                    Text(
                      row.concept,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (row.subject.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(row.subject,
                          style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(
                percentOf(row.classMastery),
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(color: tint, fontWeight: FontWeight.w800),
              ),
            ],
          ),
          const SizedBox(height: 11),
          // The bar itself: width IS the class's mastery of this concept.
          Container(
            height: 10,
            decoration: BoxDecoration(
              color: tint.withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(99),
            ),
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: row.classMastery.clamp(0.0, 1.0),
              child: Container(
                decoration: BoxDecoration(
                  color: tint,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
          ),
          const SizedBox(height: 11),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (gap)
                const Pill(
                  'Class-wide gap',
                  color: AppTheme.critical,
                  icon: Icons.flag_rounded,
                  filled: true,
                ),
              if (row.studentsAssessed > 0)
                Text(
                  '${row.studentsStruggling} of ${row.studentsAssessed} '
                  'student${row.studentsAssessed == 1 ? '' : 's'} struggling',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
            ],
          ),
          if (belief.isNotEmpty) ...[
            Gap.m,
            SharedBeliefBlock(belief),
            const SizedBox(height: 6),
            Text(
              'That is a teaching gap, not a weak class. Re-teach the rule, not the topic.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Small shared bits
// ---------------------------------------------------------------------------

class Avatar extends StatelessWidget {
  const Avatar(this.name, {super.key, this.size = 40, this.color});

  final String name;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tint = color ?? AppTheme.teacher;

    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(size / 3),
      ),
      child: Text(
        initialsOf(name),
        style: TextStyle(
          fontSize: size * 0.34,
          fontWeight: FontWeight.w800,
          color: tint,
        ),
      ),
    );
  }
}

/// A short, honest line where a section has nothing to show yet — used inside a
/// screen that does have other content, so a full EmptyState would be wrong.
class QuietNote extends StatelessWidget {
  const QuietNote(this.message, {super.key, this.icon = Icons.info_outline_rounded});

  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Panel(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: AppTheme.inkFaint),
          const SizedBox(width: 10),
          Expanded(
            child: Text(message, style: Theme.of(context).textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }
}
