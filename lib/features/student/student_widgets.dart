import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../models/models.dart';
import '../../widgets/kit.dart';

/// Shared pieces of the student product.
///
/// The tab index lives here rather than in the shell so that a screen can move
/// the student to another tab without importing the shell that imports it.

final studentTabProvider = StateProvider<int>((ref) => 0);

const int tabHome = 0;
const int tabTwin = 1;
const int tabExam = 2;
const int tabCoach = 3;
const int tabTimeline = 4;

// ---------------------------------------------------------------------------
// Defensive readers
//
// Several endpoints hand back loosely-shaped maps (scenarios, plan skips,
// flashcards, timeline events). The rule everywhere: read what is there, render
// nothing when it is not. Never fabricate a field to fill a layout.
// ---------------------------------------------------------------------------

String? pickString(Map<String, dynamic> map, List<String> keys) {
  for (final key in keys) {
    final value = map[key];
    if (value == null) continue;
    final text = '$value'.trim();
    if (text.isNotEmpty) return text;
  }
  return null;
}

double? pickDouble(Map<String, dynamic> map, List<String> keys) {
  for (final key in keys) {
    final value = map[key];
    if (value is num) return value.toDouble();
    if (value is String) {
      final parsed = double.tryParse(value);
      if (parsed != null) return parsed;
    }
  }
  return null;
}

/// Everything else in a loose map, as label/value rows — used as the fallback so
/// an unexpected shape still shows the student the truth of what came back.
List<MapEntry<String, String>> remainingEntries(
  Map<String, dynamic> map,
  Set<String> consumed,
) {
  return [
    for (final entry in map.entries)
      if (!consumed.contains(entry.key) &&
          entry.value != null &&
          '${entry.value}'.trim().isNotEmpty)
        MapEntry(prettyKey(entry.key), '${entry.value}'),
  ];
}

String prettyKey(String key) {
  final words = key.replaceAll('_', ' ').trim();
  if (words.isEmpty) return key;
  return words[0].toUpperCase() + words.substring(1);
}

// ---------------------------------------------------------------------------
// Semantics
// ---------------------------------------------------------------------------

Color severityColor(String severity) => switch (severity) {
      'high' => AppTheme.critical,
      'medium' => AppTheme.warning,
      _ => AppTheme.info,
    };

Color urgencyColor(String urgency) => switch (urgency) {
      'critical' => AppTheme.critical,
      'soon' => AppTheme.warning,
      _ => AppTheme.good,
    };

String urgencyLabel(String urgency) => switch (urgency) {
      'critical' => 'Forgetting now',
      'soon' => 'Fading soon',
      _ => 'Stable',
    };

Color wellbeingColor(String status) => switch (status) {
      'at_risk' => AppTheme.critical,
      'watch' => AppTheme.warning,
      _ => AppTheme.good,
    };

Color blockColor(String kind) => switch (kind) {
      'practice' => AppTheme.student,
      'review' => AppTheme.info,
      'learn' => AppTheme.good,
      'break' => AppTheme.inkFaint,
      _ => AppTheme.inkSoft,
    };

IconData blockIcon(String kind) => switch (kind) {
      'practice' => Icons.edit_note_rounded,
      'review' => Icons.history_rounded,
      'learn' => Icons.school_rounded,
      'break' => Icons.self_improvement_rounded,
      _ => Icons.circle_outlined,
    };

// ---------------------------------------------------------------------------
// Motion
// ---------------------------------------------------------------------------

/// A short rise-and-fade on first build. Staggering it down a list is what makes
/// a dashboard feel assembled rather than dumped.
class Reveal extends StatelessWidget {
  const Reveal({super.key, required this.child, this.delay = Duration.zero});

  final Widget child;
  final Duration delay;

  @override
  Widget build(BuildContext context) {
    const base = Duration(milliseconds: 420);
    final total = base + delay;
    final start = delay.inMilliseconds / total.inMilliseconds;

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: total,
      curve: Interval(start.clamp(0.0, 0.9), 1, curve: Curves.easeOutCubic),
      builder: (context, t, inner) => Opacity(
        opacity: t.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(0, 14 * (1 - t)),
          child: inner,
        ),
      ),
      child: child,
    );
  }
}

// ---------------------------------------------------------------------------
// Honesty
// ---------------------------------------------------------------------------

/// The backend sends a `note` when no model is connected. Showing it plainly is
/// the honest move — an error toast would imply something broke, and a fabricated
/// result would be worse than either.
class HonestNote extends StatelessWidget {
  const HonestNote(this.message, {super.key, this.title});

  final String message;
  final String? title;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.info.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.info.withValues(alpha: 0.22)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.cloud_off_rounded, size: 17, color: AppTheme.info),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null) ...[
                  Text(
                    title!,
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(color: AppTheme.ink),
                  ),
                  Gap.xs,
                ],
                Text(
                  message,
                  style: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.copyWith(color: AppTheme.inkSoft),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class InlineError extends StatelessWidget {
  const InlineError(this.message, {super.key, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.critical.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.critical.withValues(alpha: 0.22)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline_rounded,
              size: 17, color: AppTheme.critical),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// The misconception card
//
// The headline is the wrong RULE, not the concept. "Fractions" tells a student
// nothing; "you add denominators when adding fractions" tells them everything.
// ---------------------------------------------------------------------------

class MisconceptionCard extends StatelessWidget {
  const MisconceptionCard(this.misconception, {super.key, this.dense = false});

  final Misconception misconception;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final tint = severityColor(misconception.severity);
    final text = Theme.of(context).textTheme;

    return Panel(
      padding: EdgeInsets.all(dense ? 16 : 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  misconception.concept.isEmpty
                      ? 'MISCONCEPTION'
                      : misconception.concept.toUpperCase(),
                  style: text.labelSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Pill('${misconception.severity} severity', color: tint),
            ],
          ),
          Gap.m,
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.close_rounded, size: 17, color: tint),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  misconception.wrongRule,
                  style: text.titleMedium?.copyWith(height: 1.4),
                ),
              ),
            ],
          ),
          if (misconception.correction.isNotEmpty) ...[
            Gap.m,
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.good.withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.check_rounded,
                      size: 16, color: AppTheme.good),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      misconception.correction,
                      style: text.bodyMedium?.copyWith(
                        color: const Color(0xFF0F6E4E),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (!dense && misconception.evidence.isNotEmpty) ...[
            Gap.s,
            Text(misconception.evidence, style: text.bodySmall),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Small building blocks
// ---------------------------------------------------------------------------

class ChoiceChips<T> extends StatelessWidget {
  const ChoiceChips({
    super.key,
    required this.values,
    required this.selected,
    required this.onChanged,
    required this.label,
  });

  final List<T> values;
  final T selected;
  final ValueChanged<T> onChanged;
  final String Function(T) label;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final value in values)
          GestureDetector(
            onTap: () => onChanged(value),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding:
                  const EdgeInsets.symmetric(horizontal: 15, vertical: 9),
              decoration: BoxDecoration(
                color: value == selected
                    ? accent
                    : AppTheme.card,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(
                  color: value == selected
                      ? accent
                      : AppTheme.hairline,
                ),
              ),
              child: Text(
                label(value),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: value == selected ? Colors.white : AppTheme.inkSoft,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// A labelled key/value row, used wherever a loose map has to be shown verbatim.
class FactRow extends StatelessWidget {
  const FactRow(this.label, this.value, {super.key, this.color});

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 96,
            child: Text(label, style: Theme.of(context).textTheme.bodySmall),
          ),
          Expanded(
            child: Text(
              value,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: color ?? AppTheme.ink,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class QuickAction extends StatelessWidget {
  const QuickAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tint = color ?? Theme.of(context).colorScheme.primary;

    return Panel(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: tint.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 19, color: tint),
          ),
          Gap.s,
          Text(
            label,
            textAlign: TextAlign.center,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: AppTheme.ink, fontWeight: FontWeight.w700),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

/// A busy-aware primary button. Every action in this product hits a model that
/// can take a few seconds, so the wait has to be visible.
class BusyButton extends StatelessWidget {
  const BusyButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
    this.icon,
    this.busyLabel,
  });

  final String label;
  final String? busyLabel;
  final VoidCallback? onPressed;
  final bool busy;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        onPressed: busy ? null : onPressed,
        child: busy
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation(Colors.white),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(busyLabel ?? 'Working…'),
                ],
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 18),
                    const SizedBox(width: 8),
                  ],
                  Text(label),
                ],
              ),
      ),
    );
  }
}
