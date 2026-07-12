import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../models/models.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';

/// The parent product's shared parts.
///
/// Everything here exists to keep one promise: a parent is shown *movement and
/// wellbeing*, never a scoreboard. No marks, no percentages presented as a
/// verdict, no ranking against other children. If a widget in this file would
/// let a number become a judgement, it does not belong here.

// ---------------------------------------------------------------------------
// Language
// ---------------------------------------------------------------------------

/// The ten Learning DNA metrics, in words a parent actually uses.
///
/// The backend speaks snake_case. A parent never should — `memory_retention`
/// means nothing at a kitchen table, "how well things stick" means everything.
const Map<String, String> parentMetricLabels = {
  'confidence': 'Confidence',
  'memory_retention': 'How well things stick',
  'attention_span': 'Focus',
  'critical_thinking': 'Reasoning',
  'consistency': 'Steady habits',
  'motivation': 'Self-motivation',
  'learning_speed': 'How quickly new ideas land',
  'exam_readiness': 'Exam readiness',
  'revision_quality': 'Getting value from revision',
  'resilience': 'Bouncing back',
};

/// Never renders a raw key. An unknown metric is humanised rather than dumped.
String metricLabel(String key) {
  final known = parentMetricLabels[key];
  if (known != null) return known;

  final words = key
      .split(RegExp(r'[_\s-]+'))
      .where((w) => w.isNotEmpty)
      .map((w) => w[0].toUpperCase() + w.substring(1).toLowerCase());

  return words.isEmpty ? 'This area' : words.join(' ');
}

/// Percentage-point movement, spoken plainly. Zero is "no change", not "0%",
/// because a bare zero reads like a failing mark.
String formatDelta(double value) {
  final abs = value.abs();
  if (abs < 0.05) return 'no change';

  final text = abs == abs.roundToDouble()
      ? abs.round().toString()
      : abs.toStringAsFixed(1);

  return value > 0 ? '+$text%' : '-$text%';
}

String parentGreeting() {
  final hour = DateTime.now().hour;
  if (hour < 12) return 'Good morning';
  if (hour < 18) return 'Good afternoon';
  return 'Good evening';
}

// ---------------------------------------------------------------------------
// Wellbeing
// ---------------------------------------------------------------------------

/// One status, one colour, one word — used identically on the home card, the
/// wellbeing tab and the child report, so a parent learns it once.
class WellbeingTone {
  const WellbeingTone(this.color, this.label, this.icon);

  final Color color;
  final String label;
  final IconData icon;

  static WellbeingTone of(String status) => switch (status) {
        'at_risk' =>
          const WellbeingTone(AppTheme.critical, 'Needs support', Icons.favorite_rounded),
        'watch' =>
          const WellbeingTone(AppTheme.warning, 'Worth watching', Icons.visibility_outlined),
        _ => const WellbeingTone(AppTheme.good, 'Doing well', Icons.spa_rounded),
      };
}

class WellbeingBadge extends StatelessWidget {
  const WellbeingBadge(this.status, {super.key});

  final String status;

  @override
  Widget build(BuildContext context) {
    final tone = WellbeingTone.of(status);
    return Pill(tone.label, color: tone.color, icon: tone.icon);
  }
}

/// The full wellbeing read-out.
///
/// Quiet and reassuring when things are fine; unmissable when they are not.
/// This is the one place the parent product raises its voice — burnout is the
/// thing a parent can actually act on today.
class WellbeingCard extends StatelessWidget {
  const WellbeingCard({
    super.key,
    required this.wellbeing,
    this.childName,
    this.note = '',
  });

  final Wellbeing wellbeing;
  final String? childName;

  /// `report.wellbeing_note` — the warm one-liner, used when the engine has not
  /// raised anything specific.
  final String note;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final tone = WellbeingTone.of(wellbeing.status);
    final loud = wellbeing.isAtRisk;
    final who = childName == null ? 'Your child' : childName!;

    final body = wellbeing.message.isNotEmpty
        ? wellbeing.message
        : (note.isNotEmpty
            ? note
            : '$who is studying at a healthy pace. Nothing here needs your '
                'attention right now.');

    return Panel(
      tinted: loud || wellbeing.status == 'watch',
      accent: tone.color,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: tone.color.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(tone.icon, size: 17, color: tone.color),
              ),
              Gap.m,
              Expanded(
                child: Text('Wellbeing', style: text.titleLarge),
              ),
              WellbeingBadge(wellbeing.status),
            ],
          ),
          Gap.m,
          Text(
            body,
            style: loud
                ? text.bodyLarge?.copyWith(height: 1.55)
                : text.bodyMedium,
          ),
          if (wellbeing.action.isNotEmpty) ...[
            Gap.l,
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppTheme.card,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: tone.color.withValues(alpha: 0.22)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.volunteer_activism_rounded, size: 17, color: tone.color),
                  Gap.m,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'What helps',
                          style: text.labelSmall?.copyWith(color: tone.color),
                        ),
                        const SizedBox(height: 3),
                        Text(wellbeing.action, style: text.bodyMedium),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (loud && wellbeing.signals.isNotEmpty) ...[
            Gap.l,
            Text('What we noticed', style: text.labelSmall),
            Gap.s,
            for (final signal in wellbeing.signals)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 7),
                      child: Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                          color: tone.color.withValues(alpha: 0.55),
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                    Gap.m,
                    Expanded(child: Text(signal, style: text.bodySmall)),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// A child's wellbeing, fetched on its own so one slow child never blocks the
/// list. Used by the Wellbeing tab.
class ChildWellbeingTile extends ConsumerWidget {
  const ChildWellbeingTile({super.key, required this.child});

  final Child child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wellbeing = ref.watch(childWellbeingProvider(child.id));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            ChildAvatar(child.initials, size: 34),
            Gap.m,
            Text(child.name, style: Theme.of(context).textTheme.titleMedium),
          ],
        ),
        Gap.m,
        wellbeing.when(
          loading: () => const Panel(
            child: SizedBox(height: 64, child: Loading()),
          ),
          error: (error, _) => Panel(
            child: Text(
              'We could not check in on ${child.firstName} just now.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
          data: (data) => WellbeingCard(wellbeing: data, childName: child.firstName),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Growth
// ---------------------------------------------------------------------------

class ChildAvatar extends StatelessWidget {
  const ChildAvatar(this.initials, {super.key, this.size = 52});

  final String initials;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppTheme.parent.withValues(alpha: 0.12),
        shape: BoxShape.circle,
        border: Border.all(color: AppTheme.parent.withValues(alpha: 0.22)),
      ),
      alignment: Alignment.center,
      child: Text(
        initials,
        style: TextStyle(
          fontSize: size * 0.34,
          fontWeight: FontWeight.w800,
          color: AppTheme.parent,
          letterSpacing: -0.3,
        ),
      ),
    );
  }
}

/// A single "improved" line. Deliberately the warmest thing on the report — it
/// leads, always, because what a child is getting better at is the news.
class GrowthRow extends StatelessWidget {
  const GrowthRow(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              color: AppTheme.good.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.arrow_upward_rounded, size: 13, color: AppTheme.good),
          ),
          Gap.m,
          Expanded(
            child: Text(
              text,
              style: Theme.of(context)
                  .textTheme
                  .bodyLarge
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// Movement per metric over the last month, as a diverging bar.
///
/// Percentage *points of movement* — not a score. Up is warm green, down is a
/// muted amber that says "worth a look", never "failure".
class GrowthBars extends StatelessWidget {
  const GrowthBars({super.key, required this.growth});

  final Map<String, double> growth;

  @override
  Widget build(BuildContext context) {
    final entries = growth.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final maxAbs = entries.fold<double>(
      1,
      (max, e) => e.value.abs() > max ? e.value.abs() : max,
    );

    return Column(
      children: [
        for (final entry in entries)
          _Bar(
            label: metricLabel(entry.key),
            value: entry.value,
            maxAbs: maxAbs,
          ),
      ],
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.label, required this.value, required this.maxAbs});

  final String label;
  final double value;
  final double maxAbs;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final flat = value.abs() < 0.05;
    final tint = flat
        ? AppTheme.inkFaint
        : (value > 0 ? AppTheme.good : AppTheme.warning);

    final factor = (value.abs() / maxAbs).clamp(0.0, 1.0);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: text.bodyMedium
                      ?.copyWith(color: AppTheme.ink, fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Gap.s,
              if (!flat)
                Icon(
                  value > 0 ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                  size: 13,
                  color: tint,
                ),
              const SizedBox(width: 3),
              Text(
                formatDelta(value),
                style: text.labelLarge?.copyWith(color: tint, fontWeight: FontWeight.w800),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 8,
            child: Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FractionallySizedBox(
                      widthFactor: value < 0 ? factor : 0.0,
                      child: Container(
                        height: 8,
                        decoration: BoxDecoration(
                          color: tint,
                          borderRadius: const BorderRadius.horizontal(
                            left: Radius.circular(99),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Container(width: 1.5, height: 8, color: AppTheme.hairline),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: value > 0 ? factor : 0.0,
                      child: Container(
                        height: 8,
                        decoration: BoxDecoration(
                          color: tint,
                          borderRadius: const BorderRadius.horizontal(
                            right: Radius.circular(99),
                          ),
                        ),
                      ),
                    ),
                  ),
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
// Plumbing
// ---------------------------------------------------------------------------

/// Pull-to-refresh that still works on an empty or errored screen — the states
/// where a parent is most likely to try it.
class PullToRefresh extends StatelessWidget {
  const PullToRefresh({super.key, required this.onRefresh, required this.child});

  final Future<void> Function() onRefresh;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: onRefresh,
      color: AppTheme.parent,
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: child,
          ),
        ),
      ),
    );
  }
}
