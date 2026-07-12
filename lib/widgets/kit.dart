import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../app/theme.dart';

/// The shared widget kit.
///
/// Three dashboards, one visual language. Every card, stat, meter and empty
/// state in the app comes from here, which is what makes the student, teacher
/// and parent products feel like one thing rather than three.

// ---------------------------------------------------------------------------
// Containers
// ---------------------------------------------------------------------------

class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.onTap,
    this.accent,
    this.tinted = false,
  });

  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final Color? accent;

  /// A tinted panel is how the app says "this one matters" without shouting.
  final bool tinted;

  @override
  Widget build(BuildContext context) {
    final color = accent ?? Theme.of(context).colorScheme.primary;

    final content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: tinted ? color.withValues(alpha: 0.06) : AppTheme.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: tinted ? color.withValues(alpha: 0.22) : AppTheme.hairline,
        ),
      ),
      child: child,
    );

    if (onTap == null) return content;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: content,
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.subtitle, this.action});

  final String title;
  final String? subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleLarge),
                if (subtitle != null) ...[
                  const SizedBox(height: 3),
                  Text(subtitle!, style: Theme.of(context).textTheme.bodySmall),
                ],
              ],
            ),
          ),
          if (action != null) action!,
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Data display
// ---------------------------------------------------------------------------

class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.value,
    required this.label,
    this.icon,
    this.color,
    this.caption,
  });

  final String value;
  final String label;
  final IconData? icon;
  final Color? color;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final tint = color ?? Theme.of(context).colorScheme.primary;

    return Panel(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 19, color: tint),
            const SizedBox(height: 10),
          ],
          Text(
            value,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  color: AppTheme.ink,
                  fontWeight: FontWeight.w800,
                ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          if (caption != null) ...[
            const SizedBox(height: 5),
            Text(
              caption!,
              style: Theme.of(context)
                  .textTheme
                  .labelSmall
                  ?.copyWith(color: tint, fontWeight: FontWeight.w700),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }
}

/// A 0..1 measure as a labelled bar. Colour comes from [AppTheme.scale], so a
/// red bar means the same thing whether it is mastery, retention or readiness.
class Meter extends StatelessWidget {
  const Meter({
    super.key,
    required this.label,
    required this.value,
    this.trailing,
    this.showPercent = true,
    this.color,
  });

  final String label;
  final double value;
  final String? trailing;
  final bool showPercent;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tint = color ?? AppTheme.scale(value);
    final clamped = value.clamp(0.0, 1.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: AppTheme.ink, fontWeight: FontWeight.w600),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              trailing ?? (showPercent ? '${(clamped * 100).round()}%' : ''),
              style: Theme.of(context)
                  .textTheme
                  .labelLarge
                  ?.copyWith(color: tint, fontWeight: FontWeight.w800),
            ),
          ],
        ),
        const SizedBox(height: 7),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(
            value: clamped,
            minHeight: 7,
            backgroundColor: tint.withValues(alpha: 0.13),
            valueColor: AlwaysStoppedAnimation(tint),
          ),
        ),
      ],
    );
  }
}

class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.color, this.icon, this.filled = false});

  final String text;
  final Color? color;
  final IconData? icon;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final tint = color ?? AppTheme.inkSoft;

    return Container(
      padding: EdgeInsets.symmetric(horizontal: icon == null ? 10 : 8, vertical: 5),
      decoration: BoxDecoration(
        color: filled ? tint : tint.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(8),
        border: filled ? null : Border.all(color: tint.withValues(alpha: 0.22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12.5, color: filled ? Colors.white : tint),
            const SizedBox(width: 4),
          ],
          Text(
            text,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: filled ? Colors.white : tint,
            ),
          ),
        ],
      ),
    );
  }
}

/// The Learning DNA radar. Ten measures, one shape — a lopsided polygon is
/// instantly legible in a way that ten progress bars are not.
class DnaRadar extends StatelessWidget {
  const DnaRadar({
    super.key,
    required this.axes,
    this.color,
    this.comparison,
    this.size = 260,
  });

  final List<(String, double)> axes;
  final Color? color;

  /// An optional second polygon — used to show growth against a month ago.
  final List<(String, double)>? comparison;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tint = color ?? Theme.of(context).colorScheme.primary;

    if (axes.length < 3) return const SizedBox.shrink();

    return SizedBox(
      height: size,
      child: RadarChart(
        RadarChartData(
          radarShape: RadarShape.polygon,
          radarBorderData: BorderSide(
            color: tint.withValues(alpha: 0.55),
            width: 2,
          ),
          gridBorderData: const BorderSide(color: AppTheme.hairline, width: 1),
          tickBorderData: const BorderSide(color: Colors.transparent),
          ticksTextStyle: const TextStyle(color: Colors.transparent, fontSize: 0),
          tickCount: 4,
          radarBackgroundColor: Colors.transparent,
          titlePositionPercentageOffset: 0.16,
          getTitle: (index, angle) => RadarChartTitle(
            text: axes[index].$1,
            angle: 0,
          ),
          titleTextStyle: const TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
            color: AppTheme.inkSoft,
            height: 1.15,
          ),
          dataSets: [
            if (comparison != null && comparison!.length == axes.length)
              RadarDataSet(
                fillColor: AppTheme.inkFaint.withValues(alpha: 0.07),
                borderColor: AppTheme.inkFaint.withValues(alpha: 0.45),
                borderWidth: 1.5,
                entryRadius: 0,
                dataEntries: [
                  for (final axis in comparison!)
                    RadarEntry(value: axis.$2.clamp(0.02, 1.0)),
                ],
              ),
            RadarDataSet(
              fillColor: tint.withValues(alpha: 0.18),
              borderColor: tint,
              borderWidth: 2.2,
              entryRadius: 2.5,
              dataEntries: [
                // A true zero collapses the polygon to a point and looks broken,
                // so floor it just above zero for rendering only.
                for (final axis in axes) RadarEntry(value: axis.$2.clamp(0.02, 1.0)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Retention decaying over time. Shows exactly when a concept crosses the line
/// into "forgotten" — because a date is a claim you can check, and a vibe is not.
class DecayCurve extends StatelessWidget {
  const DecayCurve({
    super.key,
    required this.retentionNow,
    required this.daysUntilForgotten,
    this.threshold = 0.65,
    this.height = 90,
  });

  final double retentionNow;
  final double daysUntilForgotten;
  final double threshold;
  final double height;

  @override
  Widget build(BuildContext context) {
    // Project the curve out far enough to show the crossing plus some tail.
    final horizon = math.max(7.0, daysUntilForgotten * 2);

    // Recover the stability constant S from where the curve is right now:
    // R = exp(-t/S). We only know R today, so anchor at t=0 and decay forward
    // using the same S the backend used to produce daysUntilForgotten.
    final stability = daysUntilForgotten <= 0
        ? 1.0
        : daysUntilForgotten / math.max(1e-3, -math.log(threshold / math.max(retentionNow, 1e-3)));

    final points = <FlSpot>[
      for (var day = 0.0; day <= horizon; day += horizon / 24)
        FlSpot(day, (retentionNow * math.exp(-day / math.max(stability, 0.1))).clamp(0.0, 1.0)),
    ];

    return SizedBox(
      height: height,
      child: LineChart(
        LineChartData(
          minY: 0,
          maxY: 1,
          minX: 0,
          maxX: horizon,
          gridData: const FlGridData(show: false),
          titlesData: const FlTitlesData(show: false),
          borderData: FlBorderData(show: false),
          lineTouchData: const LineTouchData(enabled: false),
          extraLinesData: ExtraLinesData(
            horizontalLines: [
              HorizontalLine(
                y: threshold,
                color: AppTheme.critical.withValues(alpha: 0.35),
                strokeWidth: 1.2,
                dashArray: [4, 4],
              ),
            ],
          ),
          lineBarsData: [
            LineChartBarData(
              spots: points,
              isCurved: true,
              barWidth: 2.4,
              color: AppTheme.scale(retentionNow),
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(
                show: true,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    AppTheme.scale(retentionNow).withValues(alpha: 0.22),
                    AppTheme.scale(retentionNow).withValues(alpha: 0.01),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A metric over time — the growth curve behind "confidence +18%".
class TrendLine extends StatelessWidget {
  const TrendLine({
    super.key,
    required this.values,
    this.color,
    this.height = 60,
  });

  final List<double> values;
  final Color? color;
  final double height;

  @override
  Widget build(BuildContext context) {
    if (values.length < 2) {
      return SizedBox(
        height: height,
        child: Center(
          child: Text(
            'Not enough history yet',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      );
    }

    final tint = color ?? Theme.of(context).colorScheme.primary;

    return SizedBox(
      height: height,
      child: LineChart(
        LineChartData(
          minY: 0,
          maxY: 1,
          gridData: const FlGridData(show: false),
          titlesData: const FlTitlesData(show: false),
          borderData: FlBorderData(show: false),
          lineTouchData: const LineTouchData(enabled: false),
          lineBarsData: [
            LineChartBarData(
              spots: [
                for (var i = 0; i < values.length; i++)
                  FlSpot(i.toDouble(), values[i].clamp(0.0, 1.0)),
              ],
              isCurved: true,
              curveSmoothness: 0.3,
              barWidth: 2.5,
              color: tint,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(
                show: true,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    tint.withValues(alpha: 0.20),
                    tint.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// States
// ---------------------------------------------------------------------------

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.08),
                shape: BoxShape.circle,
              ),
              child: Icon(icon,
                  size: 28, color: Theme.of(context).colorScheme.primary),
            ),
            const SizedBox(height: 18),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            if (action != null) ...[const SizedBox(height: 24), action!],
          ],
        ),
      ),
    );
  }
}

class ErrorState extends StatelessWidget {
  const ErrorState({super.key, required this.error, this.onRetry});

  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_rounded, size: 40, color: AppTheme.inkFaint),
            const SizedBox(height: 16),
            Text('Could not load this',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              '$error',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 20),
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Try again'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class Loading extends StatelessWidget {
  const Loading({super.key, this.message});

  final String? message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
          if (message != null) ...[
            const SizedBox(height: 16),
            Text(message!, style: Theme.of(context).textTheme.bodySmall),
          ],
        ],
      ),
    );
  }
}

/// Shows whether a piece of output came from Gemma 4 or the deterministic
/// engine. The app should never blur that line — a student is entitled to know
/// what wrote their exam.
class SourceBadge extends StatelessWidget {
  const SourceBadge(this.generatedBy, {super.key});

  final String generatedBy;

  @override
  Widget build(BuildContext context) {
    final byModel = generatedBy.contains('gemma') ||
        generatedBy.contains('ollama') ||
        generatedBy.contains('google');

    return Pill(
      byModel ? 'Gemma 4' : 'Engine',
      icon: byModel ? Icons.auto_awesome_rounded : Icons.functions_rounded,
      color: byModel ? AppTheme.student : AppTheme.inkFaint,
    );
  }
}

/// Confidence in the twin itself. A profile built on one quiz must not be
/// presented with the same authority as one built on fifty.
class ModelConfidenceNote extends StatelessWidget {
  const ModelConfidenceNote({
    super.key,
    required this.confidence,
    required this.dataPoints,
  });

  final double confidence;
  final int dataPoints;

  @override
  Widget build(BuildContext context) {
    if (confidence > 0.75) return const SizedBox.shrink();

    final message = dataPoints == 0
        ? 'This profile is not measured yet — every value below is a placeholder. '
            'Take an assessment and it becomes real.'
        : 'Built on $dataPoints data point${dataPoints == 1 ? '' : 's'}. '
            'Treat it as a first sketch, not a verdict — it sharpens with every assessment.';

    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: AppTheme.warning.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.warning.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline_rounded, size: 16, color: AppTheme.warning),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: const Color(0xFF8A5A00),
                    height: 1.4,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
